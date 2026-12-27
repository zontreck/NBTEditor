import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nbteditor/astara/api.dart';
import 'package:nbteditor/astara/config.dart';
import 'package:nbteditor/astara/store.dart';

/// As much of Atlantis as the app uses, with one account: `tara`, `secret`.
class FakeAtlantis {
  bool isDown = false;
  bool isLicensed = false;
  int offlineHours = 0;

  /// The server's own clock.
  DateTime Function() now = () => DateTime.utc(2026);

  int demoTotal = 1800;
  int demoUsed = 0;

  /// Devices on which others have used up the demo.
  final usedDevices = <String>{};
  DateTime? demoPaid;

  final purchases = <String>[];

  /// As if purchases couldn't be checked.
  bool failsPurchases = false;
  final items = <String, Uint8List>{};
  final calls = <String>[];
  bool accountExists = true;

  /// The two-factor code, if the account has them on.
  String? code;

  /// As if the password had been changed in a browser.
  void endSessions() => _refresh = _access = null;

  int _sessions = 0;
  String? _refresh;
  String? _access;

  /// As if a quarter of an hour had passed.
  void expireAccess() => _access = null;

  late final AstaraApi api = newApi();
  AstaraApi newApi() =>
      AstaraApi(Uri.parse('http://atlantis.test'), client: MockClient(_answer));

  // Not shared: a future belongs to the test that made it.
  late final _signer = Ed25519().newKeyPairFromSeed(List.filled(32, 7));
  Future<String> get publicKey async =>
      _text((await (await _signer).extractPublicKey()).bytes);
  static String _text(List<int> bytes) =>
      base64Url.encode(bytes).replaceAll('=', '');

  Future<String> ticket(String product) async {
    int seconds(DateTime t) => t.millisecondsSinceEpoch ~/ 1000;
    final until = now().add(Duration(hours: offlineHours));
    final said = [
      {'alg': 'EdDSA', 'typ': 'JWT'},
      {
        'iss': 'atlantis-license',
        'aud': 'atlantis-app',
        'typ': 'launch',
        'sub': 'account-1',
        'username': 'tara',
        'product': product,
        'exp': seconds(until),
        'offline_until': seconds(until),
      },
    ].map((part) => _text(utf8.encode(jsonEncode(part)))).join('.');
    final signature = await Ed25519().sign(
      utf8.encode(said),
      keyPair: await _signer,
    );
    return '$said.${_text(signature.bytes)}';
  }

  http.Response _json(Object? json, [int status = 200]) =>
      http.Response.bytes(utf8.encode(jsonEncode(json)), status);
  http.Response _error(int status, String code, [String? message]) => _json({
    'error': {'code': code, 'message': message ?? code},
  }, status);

  http.Response _session() {
    _sessions++;
    _refresh = 'refresh-$_sessions';
    _access = 'access-$_sessions';
    return _json({
      'access_token': _access,
      'refresh_token': _refresh,
      'account': {'id': 'account-1', 'username': 'tara'},
    });
  }

  Future<http.Response> _answer(http.Request request) async {
    final path = request.url.path;
    calls.add('${request.method} $path');
    if (isDown) throw http.ClientException('down');
    Json body() => jsonDecode(request.body) as Json;
    switch (path) {
      case '/auth/login':
        if (body()['password'] != 'secret') {
          return _error(
            401,
            'invalid_credentials',
            'Wrong username or password.',
          );
        }
        if (code != null && body()['code'] != code) {
          return body()['code'] == null
              ? _error(401, 'second_factor_required', 'Update this app.')
              : _error(401, 'invalid_code', 'That code is wrong.');
        }
        return _session();
      case '/auth/refresh':
        return body()['refresh_token'] == _refresh
            ? _session()
            : _error(401, 'invalid_refresh_token');
      case '/auth/logout':
        return http.Response('', 204);
      case '/license/.well-known/jwks.json':
        return _json({
          'keys': [
            {'x': await publicKey},
          ],
        });
    }
    if (request.headers['authorization'] != 'Bearer $_access') {
      return _error(401, 'invalid_token');
    }
    switch (path) {
      case '/auth/me/delete':
        if (body()['password'] != 'secret') {
          return _error(403, 'invalid_credentials', 'Your password is wrong.');
        }
        accountExists = false;
        return http.Response('', 204);
      case '/license/launch':
        return isLicensed
            ? _json({
                'allowed': true,
                'ticket': await ticket(body()['product'] as String),
              })
            : _json({
                'allowed': false,
                'code': 'no_license',
                'message': 'None',
              });
      case '/license/redeem':
        if (body()['key'] != 'GOOD') {
          return _error(404, 'not_found', 'That license key does not exist.');
        }
        isLicensed = true;
        return _json({'license': <String, Object?>{}});
      case '/license/nearby-key':
        return _json({'key': base64.encode(List.filled(32, 9))});
      case '/license/purchase':
        if (failsPurchases) {
          return _error(500, 'internal_error', 'Something went wrong.');
        }
        purchases.add(body()['proof'] as String);
        isLicensed = true;
        return _json({
          'license': {'key': 'AAAAA-BBBBB'},
        });
      case '/license/demo':
        if (usedDevices.contains(body()['device'])) {
          return _json({
            'allowed': false,
            'code': 'demo_over',
            'message': 'The demo has been used up on this device.',
          });
        }
        final time = now();
        if (!(demoPaid?.isAfter(time) ?? false)) demoPaid = null;
        if (demoUsed < demoTotal &&
            (demoPaid == null || demoPaid!.difference(time).inSeconds <= 15)) {
          demoUsed += 60;
          demoPaid = (demoPaid ?? time).add(const Duration(minutes: 1));
        }
        final paid = demoPaid?.difference(time).inSeconds ?? 0;
        return _json({
          'allowed': paid > 0,
          'code': paid > 0 ? 'ok' : 'demo_over',
          'message': paid > 0 ? null : 'Used up',
          'seconds_left': demoTotal - demoUsed + paid,
          'seconds_paid': paid,
        });
    }
    if (path.startsWith('/sync/$desktopProduct')) {
      final name = path.substring('/sync/$desktopProduct'.length);
      if (name.isEmpty) {
        return _json({
          'items': [
            for (final item in items.keys) {'name': item},
          ],
        });
      }
      if (request.method == 'PUT') {
        if (request.bodyBytes.length > 256 * 1024) {
          return _error(413, 'payload_too_large');
        }
        items[name.substring(1)] = request.bodyBytes;
        return _json({'revision': '1'});
      }
      final item = items[name.substring(1)];
      return item == null
          ? _error(404, 'not_found')
          : http.Response.bytes(item, 200);
    }
    return _error(404, 'not_found');
  }
}

class FakeSubscriptions extends Subscriptions {
  @override
  Future<void> start() async {}
  @override
  Future<List<Offer>> offers() async => const [
    Offer(annualSubscription, r'$19.99'),
    Offer(monthlySubscription, r'$1.99'),
  ];
  @override
  Future<void> buy(Offer offer) async => own(offer.id);
  @override
  Future<void> refresh() async {}

  void own(String? id) {
    active = id == null
        ? null
        : ActiveSubscription(store: 'apple', id: id, proof: 'proof of $id');
    notifyListeners();
  }
}

extension Finish on WidgetTester {
  /// Waits for something that needs the test's clock to go on.
  Future<void> finish(Future<void> work) async {
    var done = false;
    Object? problem;
    work.then(
      (_) => done = true,
      onError: (Object e) {
        problem = e;
        done = true;
      },
    );
    for (var i = 0; !done && i < 200; i++) {
      await pump(const Duration(milliseconds: 1));
    }
    expect(done, isTrue, reason: 'it never finished');
    if (problem != null) throw problem!;
  }
}
