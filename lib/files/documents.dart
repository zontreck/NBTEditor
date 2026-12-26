import 'package:flutter/foundation.dart';
import 'package:libac_dart/nbt/InvalidNBTDataException.dart';
import 'package:libac_dart/nbt/NbtDocument.dart';
import 'package:libac_dart/nbt/SnbtParser.dart';

/// A file that can't be opened, in words for the person who tried.
class OpenException implements Exception {
  final String message;
  const OpenException(this.message);
  @override
  String toString() => message;
}

/// Reads a file away from the interface, so that a large one doesn't freeze it.
Future<NbtDocument> readDocument(String fileName, Uint8List bytes) async {
  if (RegExp(r'\.mc[ar]$', caseSensitive: false).hasMatch(fileName)) {
    throw const OpenException(
      'This is a region file. It holds many chunks of a world, each with its '
      'own data, and can’t be opened as one NBT file.',
    );
  }
  try {
    return await compute(NbtDocument.decode, bytes);
  } on SnbtException catch (e) {
    throw OpenException('This SNBT text has a mistake in it.\n\n$e');
  } on InvalidNbtDataException catch (e) {
    throw OpenException(
      e.message == 'This is not an NBT file'
          ? 'This doesn’t look like an NBT or SNBT file.'
          : 'This file is damaged, or is not NBT.\n\n$e',
    );
  }
}

/// [name] with the ending that goes with [format].
String fileNameFor(String name, NbtFormat format) {
  final isText = RegExp(r'\.(snbt|txt)$', caseSensitive: false).hasMatch(name);
  if (isText == (format.encoding == NbtEncoding.snbt)) return name;
  final dot = name.lastIndexOf('.');
  final base = dot > 0 ? name.substring(0, dot) : name;
  return format.encoding == NbtEncoding.snbt ? '$base.snbt' : '$base.nbt';
}
