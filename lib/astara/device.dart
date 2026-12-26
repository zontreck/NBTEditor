import 'dart:io';

import 'package:flutter/services.dart';

/// What the app asks the system for by itself, without a plugin.
abstract final class Device {
  static const _channel = MethodChannel('nbtedit/device');

  /// What to call this device when talking to others.
  static Future<String> name() async {
    if (Platform.isIOS || Platform.isAndroid) {
      try {
        final name = await _channel.invokeMethod<String>('name');
        if (name != null && name.isNotEmpty) return name;
      } catch (_) {}
      return Platform.isIOS ? 'iPhone' : 'Android device';
    }
    final host = Platform.localHostname.replaceFirst(
      RegExp(r'\.(local|lan|home)\.?$'),
      '',
    );
    return host.isEmpty ? 'Computer' : host;
  }

  /// Newer Android versions ask people before an app may use the local
  /// network. Apple's systems ask by themselves.
  static Future<bool> mayUseLocalNetwork() async {
    if (!Platform.isAndroid) return true;
    try {
      return await _channel.invokeMethod<bool>('localNetwork') ?? true;
    } catch (_) {
      return true;
    }
  }
}

class CloudFile {
  const CloudFile(this.name, this.modified);
  final String name;
  final DateTime modified;
}

/// The app's folder in iCloud Drive, which Apple keeps the same on all devices
/// of one Apple account.
class ICloud {
  const ICloud();
  static const _channel = MethodChannel('nbtedit/icloud');

  /// False when nobody is signed in to iCloud, it is switched off for this
  /// app, or this copy of the app was signed without it.
  Future<bool> isAvailable() async {
    if (!Platform.isIOS && !Platform.isMacOS) return false;
    try {
      return await _channel.invokeMethod<bool>('available') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// The newest first.
  Future<List<CloudFile>> files() async => [
    for (final file in await _channel.invokeListMethod<Map>('list') ?? const [])
      CloudFile(
        file['name'] as String,
        DateTime.fromMillisecondsSinceEpoch(file['modified'] as int),
      ),
  ]..sort((a, b) => b.modified.compareTo(a.modified));

  /// It may have to be downloaded, which never ends without a connection.
  Future<Uint8List> read(String name) async => (await _channel
      .invokeMethod<Uint8List>('read', {'name': name})
      .timeout(
        const Duration(minutes: 1),
        onTimeout: () => throw PlatformException(
          code: 'icloud',
          message: 'iCloud didn’t send it. Are you online?',
        ),
      ))!;

  Future<void> write(String name, Uint8List bytes) =>
      _channel.invokeMethod('write', {'name': name, 'bytes': bytes});
}
