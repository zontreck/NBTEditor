import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'api.dart';
import 'arrival.dart';
import 'config.dart';

/// Hands documents to the other devices of the account, through Astara's
/// servers. They keep what is sent for about five minutes.
class AstaraSync {
  AstaraSync(
    this.api, {
    required this.deviceName,
    String? deviceId,
    Random? random,
  }) : _random = random ?? Random.secure() {
    this.deviceId = deviceId ?? _newId();
  }

  final AstaraApi api;
  final String deviceName;
  final Random _random;

  /// Tells apart what was sent from here. New with every start.
  late final String deviceId;

  /// The server takes pieces of up to 256 KiB, and 4 MiB in all.
  static const pieceBytes = 250000;
  static const maxBytes = 4 * 1024 * 1024 - 8192;
  static final _manifest = RegExp(r'^t\.([0-9a-f]{16})$');
  static const _path = '/sync/$desktopProduct';

  final _known = <String>{};

  String _newId() =>
      [for (var i = 0; i < 16; i++) _random.nextInt(16).toRadixString(16)]
          .join();

  /// Sends a document to all devices.
  Future<void> send(String name, Uint8List bytes) async {
    final packed = pack(bytes);
    if (packed.length > maxBytes) {
      throw const AstaraException(
        413,
        'too_large',
        'This file is too large for Astara Sync, which takes about 4 MB '
            'compressed. Send it to a device nearby instead.',
      );
    }
    final id = _newId();
    _known.add(id);
    final pieces = (packed.length / pieceBytes).ceil();
    try {
      for (var i = 0; i < pieces; i++) {
        final start = i * pieceBytes;
        await _put(
          't.$id.$i',
          Uint8List.sublistView(
            packed,
            start,
            min(start + pieceBytes, packed.length),
          ),
        );
      }
      // Last, so that nobody sees it before all of it is there.
      await _put(
        't.$id',
        jsonBytes({
          'v': 1,
          'name': name,
          'from': deviceName,
          'device': deviceId,
          'pieces': pieces,
          'size': packed.length,
        }),
      );
    } on AstaraException catch (e) {
      if (e.code != 'quota_exceeded') rethrow;
      throw const AstaraException(
        413,
        'quota_exceeded',
        'There is no more room until what you sent before is gone, which '
            'takes about five minutes.',
      );
    }
  }

  Future<void> _put(String name, Uint8List bytes) => api.send(
    'PUT',
    '$_path/$name',
    body: bytes,
    contentType: 'application/octet-stream',
  );

  /// What other devices sent since the last time.
  Future<List<Arrival>> look() async {
    final items = (await api.get(_path))['items'] as List? ?? const [];
    final found = <Arrival>[];
    for (final item in items.cast<Json>()) {
      final id = _manifest.firstMatch('${item['name']}')?[1];
      if (id == null || _known.contains(id)) continue;
      final Json about;
      try {
        about = jsonDecode(
          utf8.decode((await api.send('GET', '$_path/t.$id')).bodyBytes),
        ) as Json;
      } on AstaraException catch (e) {
        if (e.isPassing) rethrow;
        _known.add(id);
        continue;
      } on FormatException {
        _known.add(id);
        continue;
      }
      _known.add(id);
      final pieces = about['pieces'], size = about['size'];
      if (about['v'] != 1 ||
          about['device'] == deviceId ||
          pieces is! int ||
          size is! int ||
          pieces < 1 ||
          pieces > 100) {
        continue;
      }
      final name = Parcel.safeName('${about['name']}');
      final from = Parcel.safeDevice(about['from']);
      found.add(
        Arrival(
          name: name,
          from: from,
          load: () async => Parcel(
            name: name,
            from: from,
            bytes: await _load(id, pieces, size),
          ),
        ),
      );
    }
    return found;
  }

  Future<Uint8List> _load(String id, int pieces, int size) async {
    final packed = BytesBuilder(copy: false);
    try {
      for (var i = 0; i < pieces; i++) {
        packed.add((await api.send('GET', '$_path/t.$id.$i')).bodyBytes);
      }
    } on AstaraException catch (e) {
      if (e.status != 404) rethrow;
      throw const AstaraException(
        404,
        'gone',
        'This is no longer there. Send it again from the other device.',
      );
    }
    try {
      if (packed.length != size) throw const FormatException();
      return await unpack(packed.takeBytes());
    } on FormatException {
      throw const AstaraException(0, 'damaged', 'This did not arrive whole.');
    }
  }
}
