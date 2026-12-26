import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

/// The other side is not one of this account's devices, or broke the rules.
class ChannelException implements Exception {
  const ChannelException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// An encrypted connection between two devices that know the same secret.
///
/// Both make a new key pair (X25519) for each connection, and prove that they
/// know the secret with a code (HMAC-SHA256) over everything said so far. What
/// follows is encrypted (ChaCha20-Poly1305), with a key for each direction
/// that comes from both. Somebody who only listens, or doesn't know the
/// secret, learns nothing, also not later.
///
///     caller  -> version, public key, nonce
///     answer  -> public key, nonce, code
///     caller  -> code
class SecureChannel {
  SecureChannel._(this._socket, this._reader, this._sendKey, this._receiveKey);

  final Socket _socket;
  final _Reader _reader;
  final SecretKey _sendKey;
  final SecretKey _receiveKey;
  int _sent = 0;
  int _received = 0;

  static const _version = 1;
  static const _patience = Duration(seconds: 10);
  static const _pieceBytes = 64 * 1024;
  static final _cipher = Chacha20.poly1305Aead();
  static const _stranger = ChannelException(
    'This device is signed in to another Astara account.',
  );

  static Future<SecureChannel> call(Socket socket, List<int> secret) =>
      _open(socket, () async {
        final reader = _Reader(socket);
        final mine = await X25519().newKeyPair();
        final hello = Uint8List.fromList([
          _version,
          ...(await mine.extractPublicKey()).bytes,
          ..._nonce(),
        ]);
        socket.add(hello);
        final theirs = await reader.take(48);
        final code = await reader.take(32);
        final said = [...hello, ...theirs];
        if (!_same(code, await _code(secret, 'answer', said))) throw _stranger;
        socket.add(await _code(secret, 'caller', said));
        final (outward, inward) = await _keys(
          mine,
          theirs.sublist(0, 32),
          secret,
          said,
        );
        return SecureChannel._(socket, reader, outward, inward);
      });

  static Future<SecureChannel> answer(Socket socket, List<int> secret) => _open(
    socket,
    () async {
      final reader = _Reader(socket);
      final hello = await reader.take(49);
      if (hello.first != _version) {
        throw const ChannelException('The other device has another version.');
      }
      final mine = await X25519().newKeyPair();
      final reply = [...(await mine.extractPublicKey()).bytes, ..._nonce()];
      final said = [...hello, ...reply];
      socket.add([...reply, ...await _code(secret, 'answer', said)]);
      if (!_same(await reader.take(32), await _code(secret, 'caller', said))) {
        throw _stranger;
      }
      final (inward, outward) = await _keys(
        mine,
        hello.sublist(1, 33),
        secret,
        said,
      );
      return SecureChannel._(socket, reader, outward, inward);
    },
  );

  static Future<SecureChannel> _open(
    Socket socket,
    Future<SecureChannel> Function() shake,
  ) async {
    // Errors also reach the reader; nobody waits for this one.
    unawaited(socket.done.then((_) {}, onError: (_) {}));
    try {
      return await shake().timeout(_patience);
    } catch (_) {
      socket.destroy();
      rethrow;
    }
  }

  static final _random = Random.secure();
  static List<int> _nonce() => [
    for (var i = 0; i < 16; i++) _random.nextInt(256),
  ];

  static Future<List<int>> _code(
    List<int> secret,
    String who,
    List<int> said,
  ) async => (await Hmac.sha256().calculateMac([
    ...utf8.encode('nbtedit $who '),
    ...said,
  ], secretKey: SecretKey(secret))).bytes;

  static bool _same(List<int> a, List<int> b) {
    var difference = a.length ^ b.length;
    for (var i = 0; i < min(a.length, b.length); i++) {
      difference |= a[i] ^ b[i];
    }
    return difference == 0;
  }

  static Future<(SecretKey, SecretKey)> _keys(
    SimpleKeyPair mine,
    List<int> theirs,
    List<int> secret,
    List<int> said,
  ) async {
    final shared = await X25519().sharedSecretKey(
      keyPair: mine,
      remotePublicKey: SimplePublicKey(theirs, type: KeyPairType.x25519),
    );
    final both = await (await Hkdf(
      hmac: Hmac.sha256(),
      outputLength: 64,
    ).deriveKey(secretKey: shared, nonce: secret, info: said)).extractBytes();
    return (SecretKey(both.sublist(0, 32)), SecretKey(both.sublist(32)));
  }

  /// Every piece has its own number, so none can be left out or repeated.
  static List<int> _number(int n) =>
      Uint8List(12)..buffer.asByteData().setUint64Safe(n);

  /// Sends a message of any size.
  Future<void> send(Uint8List message) async {
    final length = Uint8List(4)
      ..buffer.asByteData().setUint32(0, message.length);
    await _sendPiece(length);
    for (var i = 0; i < message.length; i += _pieceBytes) {
      await _sendPiece(
        Uint8List.sublistView(message, i, min(i + _pieceBytes, message.length)),
      );
      await _socket.flush();
    }
    await _socket.flush();
  }

  Future<void> _sendPiece(Uint8List piece) async {
    final box = await _cipher.encrypt(
      piece,
      secretKey: _sendKey,
      nonce: _number(_sent++),
    );
    _socket
      ..add(box.cipherText)
      ..add(box.mac.bytes);
  }

  /// The next message, which may have at most [limit] bytes.
  Future<Uint8List> receive({
    required int limit,
    Duration patience = _patience,
  }) async {
    final length = (await _receivePiece(
      4,
      patience,
    )).buffer.asByteData().getUint32(0);
    if (length > limit) throw const ChannelException('This is too large.');
    final message = BytesBuilder(copy: false);
    while (message.length < length) {
      message.add(
        await _receivePiece(
          min(_pieceBytes, length - message.length),
          patience,
        ),
      );
    }
    return message.takeBytes();
  }

  Future<Uint8List> _receivePiece(int length, Duration patience) async {
    final text = await _reader.take(length).timeout(patience);
    final mac = await _reader.take(16).timeout(patience);
    try {
      return Uint8List.fromList(
        await _cipher.decrypt(
          SecretBox(text, nonce: _number(_received++), mac: Mac(mac)),
          secretKey: _receiveKey,
        ),
      );
    } on SecretBoxAuthenticationError {
      throw const ChannelException('The connection was tampered with.');
    }
  }

  Future<void> close() async {
    try {
      await _socket.close();
    } catch (_) {
      // Already gone.
    }
    await _reader.cancel();
    _socket.destroy();
  }
}

extension on ByteData {
  /// In two halves: nothing here comes near the upper one.
  void setUint64Safe(int n) {
    setUint32(4, n ~/ 0x100000000);
    setUint32(8, n % 0x100000000);
  }
}

/// Takes a number of bytes at a time from a connection.
class _Reader {
  _Reader(Stream<Uint8List> stream) : _parts = StreamIterator(stream);
  final StreamIterator<Uint8List> _parts;
  Uint8List _rest = Uint8List(0);

  Future<Uint8List> take(int count) async {
    final out = BytesBuilder(copy: false);
    while (out.length < count) {
      if (_rest.isEmpty) {
        if (!await _parts.moveNext()) {
          throw const ChannelException(
            'The other device ended the connection.',
          );
        }
        _rest = _parts.current;
      }
      final n = min(count - out.length, _rest.length);
      out.add(Uint8List.sublistView(_rest, 0, n));
      _rest = Uint8List.sublistView(_rest, n);
    }
    return out.toBytes();
  }

  Future<void> cancel() async => _parts.cancel();
}
