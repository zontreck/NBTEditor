import 'dart:io';
import 'dart:typed_data';

/// Whether files have a path that can be written to again. Phones only hand
/// out copies.
final bool hasPaths =
    Platform.isMacOS || Platform.isWindows || Platform.isLinux;

Future<Uint8List> readPath(String path) => File(path).readAsBytes();

Future<void> writePath(String path, Uint8List bytes) =>
    File(path).writeAsBytes(bytes, flush: true);

/// Only the web can lose changes to a closed tab.
void warnBeforeLeaving(bool Function() unsaved) {}
