import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

const bool hasPaths = false;

Future<Uint8List> readPath(String path) =>
    throw UnsupportedError('There are no paths on the web');

Future<void> writePath(String path, Uint8List bytes) =>
    throw UnsupportedError('There are no paths on the web');

/// Has the browser ask before the tab is closed while there are changes.
void warnBeforeLeaving(bool Function() unsaved) {
  web.window.addEventListener(
    'beforeunload',
    ((web.Event event) {
      if (unsaved()) event.preventDefault();
    }).toJS,
  );
}
