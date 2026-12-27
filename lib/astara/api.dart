import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

typedef Json = Map<String, dynamic>;

/// What went wrong, in words for people. [code] is `network` when the server
/// can't be reached.
class AstaraException implements Exception {
  const AstaraException(this.status, this.code, this.message);
  final int status;
  final String code;
  final String message;

  bool get isNetwork => code == 'network';

  /// Whether another try later could work, without anybody changing anything.
  bool get isPassing => isNetwork || status >= 500 || status == 429;

  @override
  String toString() => message;
}

class Account {
  const Account({required this.id, required this.username});
  Account.fromJson(Json json)
    : id = json['id'] as String,
      username = json['username'] as String;
  final String id;
  final String username;

  Json toJson() => {'id': id, 'username': username};
}

/// Talks to Atlantis for whoever is signed in, and renews the sign-in.
class AstaraApi {
  AstaraApi(this.baseUrl, {http.Client? client})
    : _http = client ?? http.Client();

  final Uri baseUrl;
  final http.Client _http;
  static const _timeout = Duration(seconds: 20);

  String? _access;
  String? _refresh;

  /// What Atlantis started the app with, for when nobody signed in here.
  String? launchTicket;
  Future<bool>? _renewing;

  /// Called with each new refresh token, and with null when the sign-in ended.
  Future<void> Function(String? refreshToken)? onSession;

  bool get hasSession => _refresh != null || launchTicket != null;

  /// Whether somebody signed in here, rather than in Atlantis.
  bool get isOwnSession => _refresh != null;

  void keepSession(String refreshToken) => _refresh = refreshToken;

  /// Throws `second_factor_required` if the account needs a [code] as well.
  Future<Account> signIn(
    String username,
    String password, {
    String? code,
  }) async => _signedIn(
    await _json('POST', '/auth/login', {
      'username': username,
      'password': password,
      'code': ?code,
    }),
  );

  Future<Account> register(
    String username,
    String email,
    String password,
  ) async {
    await _json('POST', '/auth/register', {
      'username': username,
      'email': email,
      'password': password,
    });
    return signIn(username, password);
  }

  Future<void> signOut() async {
    final refresh = _refresh;
    await _end();
    if (refresh == null) return;
    try {
      await _json('POST', '/auth/logout', {'refresh_token': refresh});
    } on AstaraException {
      // It is forgotten here, which is what matters.
    }
  }

  Future<void> deleteAccount(String password) async {
    await post('/auth/me/delete', {'password': password});
    await _end();
  }

  Future<Account> _signedIn(Json json) async {
    _access = json['access_token'] as String;
    _refresh = json['refresh_token'] as String;
    launchTicket = null;
    await onSession?.call(_refresh);
    return Account.fromJson(json['account'] as Json);
  }

  Future<void> _end() async {
    _access = _refresh = launchTicket = null;
    await onSession?.call(null);
  }

  /// Finds out whether the sign-in still holds, and ends it here if not.
  Future<void> renew() async {
    if (_refresh != null) await _renew();
  }

  /// One at a time: a refresh token only works once.
  Future<bool> _renew() => _renewing ??= () async {
    try {
      final refresh = _refresh;
      if (refresh == null) return false;
      await _signedIn(
        await _json('POST', '/auth/refresh', {'refresh_token': refresh}),
      );
      return true;
    } on AstaraException catch (e) {
      if (e.isPassing) rethrow;
      await _end();
      return false;
    } finally {
      _renewing = null;
    }
  }();

  Future<Json> get(String path) async => _read(await send('GET', path));

  Future<Json> post(String path, Json body) async => _read(
    await send(
      'POST',
      path,
      body: utf8.encode(jsonEncode(body)),
      contentType: 'application/json',
    ),
  );

  /// A request as whoever is signed in. Anything but success throws.
  Future<http.Response> send(
    String method,
    String path, {
    List<int>? body,
    String? contentType,
  }) async {
    if (_refresh != null && _access == null) await _renew();
    final used = _access;
    final response = await _send(method, path, body, contentType);
    if (response.statusCode != 401 || _refresh == null) return _check(response);
    // Somebody else may have renewed it meanwhile.
    if (_access == used && !await _renew()) return _check(response);
    return _check(await _send(method, path, body, contentType));
  }

  Future<http.Response> _send(
    String method,
    String path,
    List<int>? body,
    String? contentType, {
    bool signedIn = true,
  }) async {
    final request = http.Request(method, baseUrl.resolve(path));
    final token = _access ?? launchTicket;
    if (signedIn && token != null) {
      request.headers['authorization'] = 'Bearer $token';
    }
    if (contentType != null) request.headers['content-type'] = contentType;
    if (body != null) request.bodyBytes = Uint8List.fromList(body);
    try {
      return await http.Response.fromStream(
        await _http.send(request).timeout(_timeout),
      ).timeout(_timeout);
    } on Exception catch (e) {
      if (e is SocketException ||
          e is http.ClientException ||
          e is TimeoutException ||
          e is HandshakeException) {
        throw const AstaraException(
          0,
          'network',
          'The Astara servers can’t be reached right now.',
        );
      }
      rethrow;
    }
  }

  /// A request that needs nobody to be signed in.
  Future<Json> _json(String method, String path, Json body) async => _read(
    _check(
      await _send(
        method,
        path,
        utf8.encode(jsonEncode(body)),
        'application/json',
        signedIn: false,
      ),
    ),
  );

  http.Response _check(http.Response response) {
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return response;
    }
    Object? error;
    try {
      final json = jsonDecode(utf8.decode(response.bodyBytes));
      if (json is Json) error = json['error'];
    } on FormatException {
      // Not from the server itself, but from something in front of it.
    }
    if (error is Json) {
      throw AstaraException(
        response.statusCode,
        '${error['code']}',
        '${error['message']}',
      );
    }
    throw AstaraException(
      response.statusCode,
      response.statusCode >= 500 ? 'network' : 'unexpected',
      response.statusCode >= 500
          ? 'The Astara servers are not available right now.'
          : 'The server gave an answer that this app doesn’t understand.',
    );
  }

  static Json _read(http.Response response) {
    if (response.bodyBytes.isEmpty) return {};
    final json = jsonDecode(utf8.decode(response.bodyBytes));
    return json is Json ? json : {};
  }
}
