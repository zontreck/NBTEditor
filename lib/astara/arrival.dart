import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// A document on its way from one device to another, as it would be saved.
class Parcel {
  const Parcel({required this.name, required this.from, required this.bytes});
  final String name;

  /// The device it comes from.
  final String from;
  final Uint8List bytes;

  /// A file name from somewhere else, without anything that leads out of the
  /// folder it gets saved in.
  static String safeName(String name) {
    final last = name.split(RegExp(r'[/\\]')).last;
    final clean = last.replaceAll(RegExp(r'[\x00-\x1f<>:"|?*]'), '_').trim();
    if (clean.isEmpty || RegExp(r'^\.+$').hasMatch(clean)) {
      return 'document.nbt';
    }
    return clean.length > 120 ? clean.substring(clean.length - 120) : clean;
  }

  static String safeDevice(Object? name) {
    final text = '${name ?? ''}'
        .replaceAll(RegExp(r'[\x00-\x1f\x7f]'), ' ')
        .trim();
    if (text.isEmpty) return 'Another device';
    return text.length > 60 ? text.substring(0, 60) : text;
  }
}

/// No document is anywhere near as large; this keeps a broken or malicious
/// sender from filling up the memory.
const maxDocumentBytes = 128 * 1024 * 1024;

Uint8List pack(List<int> bytes) => Uint8List.fromList(gzip.encode(bytes));

/// The opposite of [pack]. Stops at [limit].
Future<Uint8List> unpack(
  List<int> bytes, {
  int limit = maxDocumentBytes,
}) async {
  final out = BytesBuilder(copy: false);
  await for (final part in Stream.value(bytes).transform(gzip.decoder)) {
    out.add(part);
    if (out.length > limit) throw const FormatException('Too large');
  }
  return out.takeBytes();
}

Uint8List jsonBytes(Object? json) =>
    Uint8List.fromList(utf8.encode(jsonEncode(json)));

/// Something another device sent, which waits for somebody to open it.
class Arrival {
  const Arrival({required this.name, required this.from, required this.load});
  final String name;
  final String from;
  final Future<Parcel> Function() load;
}
