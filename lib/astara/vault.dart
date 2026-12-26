import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Keeps secrets: in the keychain, or what the system has instead.
abstract class Vault {
  Future<String?> read(String name);
  Future<void> write(String name, String? value);
}

class SystemVault implements Vault {
  static const _storage = FlutterSecureStorage(
    // The other keychain needs an app that is signed with a profile.
    mOptions: MacOsOptions(usesDataProtectionKeychain: false),
    iOptions: IOSOptions(
      accessibility: KeychainAccessibility.first_unlock_this_device,
    ),
  );

  /// For systems without such a store, until the app is closed.
  final _memory = <String, String>{};

  @override
  Future<String?> read(String name) async {
    try {
      return await _storage.read(key: name) ?? _memory[name];
    } catch (_) {
      return _memory[name];
    }
  }

  @override
  Future<void> write(String name, String? value) async {
    value == null ? _memory.remove(name) : _memory[name] = value;
    try {
      value == null
          ? await _storage.delete(key: name)
          : await _storage.write(key: name, value: value);
    } catch (_) {
      // People then have to sign in again the next time.
    }
  }
}

class MemoryVault implements Vault {
  final values = <String, String>{};
  @override
  Future<String?> read(String name) async => values[name];
  @override
  Future<void> write(String name, String? value) async =>
      value == null ? values.remove(name) : values[name] = value;
}
