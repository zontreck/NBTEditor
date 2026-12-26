import 'dart:convert';

import 'package:cryptography/cryptography.dart';

/// What the server signed when it let the app start.
class LaunchTicket {
  const LaunchTicket._(
    this.accountId,
    this.username,
    this.product,
    this.expiresAt,
    this.offlineUntil,
  );

  final String accountId;
  final String username;
  final String product;
  final DateTime expiresAt;

  /// Until when the app may start without asking.
  final DateTime offlineUntil;

  /// Reads [token] if it was signed with the Ed25519 key [publicKey], the `x`
  /// of a JWK. Whether it is still good is up to the caller.
  static Future<LaunchTicket?> verify(String token, String publicKey) async {
    try {
      final parts = token.split('.');
      if (parts.length != 3) return null;
      final header = _json(parts[0]);
      if (header['alg'] != 'EdDSA') return null;
      final good = await Ed25519().verify(
        utf8.encode('${parts[0]}.${parts[1]}'),
        signature: Signature(
          _bytes(parts[2]),
          publicKey: SimplePublicKey(
            _bytes(publicKey),
            type: KeyPairType.ed25519,
          ),
        ),
      );
      if (!good) return null;
      final claims = _json(parts[1]);
      final audience = claims['aud'];
      if (claims['iss'] != 'atlantis-license' ||
          claims['typ'] != 'launch' ||
          !(audience == 'atlantis-app' ||
              audience is List && audience.contains('atlantis-app'))) {
        return null;
      }
      DateTime time(String name) => DateTime.fromMillisecondsSinceEpoch(
        (claims[name] as int) * 1000,
        isUtc: true,
      );
      return LaunchTicket._(
        claims['sub'] as String,
        claims['username'] as String,
        claims['product'] as String,
        time('exp'),
        time('offline_until'),
      );
    } catch (_) {
      return null;
    }
  }

  static List<int> _bytes(String text) =>
      base64Url.decode(base64Url.normalize(text));
  static Map<String, dynamic> _json(String part) =>
      jsonDecode(utf8.decode(_bytes(part))) as Map<String, dynamic>;
}
