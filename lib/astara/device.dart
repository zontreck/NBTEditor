import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/services.dart';

import 'config.dart' as config;
import 'vault.dart';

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

  /// Stands for this device, so that a new account doesn't start the demo over.
  /// Nobody can find out from it what it was made of, and it is of no use to
  /// recognize the device anywhere else.
  static Future<String> demoId(Vault vault) async {
    String? id;
    try {
      id = await _hardwareId();
    } catch (_) {}
    return hashId(id ?? await _keptId(vault));
  }

  static Future<String> hashId(String id) async => [
    for (final byte in (await Sha256().hash(
      utf8.encode('com.zontreck.nbtedit demo $id'),
    )).bytes)
      byte.toRadixString(16).padLeft(2, '0'),
  ].join();

  /// What the system calls this device, which stays when the app is installed
  /// again. Null where there is no such thing, or where Apple doesn't want apps
  /// from its store to use it.
  static Future<String?> _hardwareId() async {
    if (Platform.isAndroid || Platform.isMacOS && !config.isStoreEdition) {
      return _known(await _channel.invokeMethod<String>('id'));
    }
    if (Platform.isLinux) {
      for (final path in ['/etc/machine-id', '/var/lib/dbus/machine-id']) {
        final file = File(path);
        if (await file.exists()) return _known(await file.readAsString());
      }
    }
    if (Platform.isWindows) {
      final root = Platform.environment['SystemRoot'] ?? r'C:\Windows';
      final answer = await Process.run('$root\\System32\\reg.exe', [
        'query',
        r'HKLM\SOFTWARE\Microsoft\Cryptography',
        '/v',
        'MachineGuid',
        '/reg:64',
      ]);
      return RegExp(r'MachineGuid\s+REG_SZ\s+(\S+)')
          .firstMatch('${answer.stdout}')?[1];
    }
    return null;
  }

  static String? _known(String? id) =>
      id == null || id.trim().isEmpty ? null : id.trim();

  static const _kept = 'device';

  /// Made up once and kept with the secrets. On Apple's systems, those stay
  /// when the app is deleted.
  static Future<String> _keptId(Vault vault) async {
    if (await vault.read(_kept) case final id?) return id;
    final random = Random.secure();
    final id = base64Url.encode([
      for (var i = 0; i < 32; i++) random.nextInt(256),
    ]);
    await vault.write(_kept, id);
    return id;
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
