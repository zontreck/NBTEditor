import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:bonsoir/bonsoir.dart';
import 'package:cryptography/cryptography.dart' show Hmac, SecretKey;
import 'package:flutter/foundation.dart';

import 'arrival.dart';
import 'channel.dart';

/// A device of the same account on this network.
class Peer {
  const Peer({
    required this.id,
    required this.name,
    required this.platform,
    required this.addresses,
    required this.port,
  });
  final String id;
  final String name;
  final String platform;
  final List<String> addresses;
  final int port;
}

/// Finds this account's other devices on the same network and exchanges
/// documents with them directly. Astara's servers have no part in it, except
/// that they gave the devices the secret they know each other by.
class Nearby extends ChangeNotifier {
  Nearby({
    required this.deviceName,
    required this.platform,
    required this.isLicensed,
    this.allowed,
    this.discover = true,
  });

  final String deviceName;
  final String platform;

  /// What to tell a device that looks for a license.
  final Future<bool> Function() isLicensed;

  /// Asks for the permission to use the network, where one is needed.
  final Future<bool> Function()? allowed;

  /// False in tests, which connect without looking for each other.
  final bool discover;

  /// Called with what another device sent.
  void Function(Arrival arrival)? onArrival;

  static const serviceType = '_astara-nbt._tcp';

  final String id = () {
    final random = Random.secure();
    return [for (var i = 0; i < 16; i++) random.nextInt(16).toRadixString(16)]
        .join();
  }();

  List<int>? _secret;
  ServerSocket? _server;
  BonsoirBroadcast? _broadcast;
  BonsoirDiscovery? _discovery;
  StreamSubscription<BonsoirDiscoveryEvent>? _events;
  final _peers = <String, Peer>{};
  int _guests = 0;
  bool _disposed = false;

  /// Why it doesn't run, if it was started but couldn't.
  String? problem;

  bool get isRunning => _server != null;
  List<Peer> get peers =>
      _peers.values.toList()
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

  @visibleForTesting
  int get port => _server!.port;

  // One after the other, since each step takes a while.
  Future<void> _last = Future.value();
  Future<void> _inTurn(Future<void> Function() step) =>
      _last = _last.then((_) => step(), onError: (_) => step());

  /// Looks for devices that know [secret], and lets them find this one.
  Future<void> start(List<int> secret) => _inTurn(() async {
    if (_disposed || isRunning && listEquals(secret, _secret)) return;
    await _stop();
    _secret = secret;
    problem = null;
    try {
      if (await allowed?.call() == false) {
        problem =
            'NBT Editor may not use the local network. You can allow it '
            'in the settings of this device.';
        return;
      }
      _server = await _bind();
      _server!.listen(_guest, onError: (_) {});
      if (discover) await _announce();
    } catch (_) {
      await _stop();
      problem = 'The local network can’t be used right now.';
    } finally {
      _changed();
    }
  });

  static Future<ServerSocket> _bind() async {
    try {
      return await ServerSocket.bind(InternetAddress.anyIPv6, 0);
    } on SocketException {
      return ServerSocket.bind(InternetAddress.anyIPv4, 0);
    }
  }

  /// Shows that whoever announces [id] knows the secret, without telling it.
  Future<String> _proof(String id) async => base64Url
      .encode(
        (await Hmac.sha256().calculateMac(
          utf8.encode('nbtedit announce $id'),
          secretKey: SecretKey(_secret!),
        )).bytes.sublist(0, 16),
      )
      .replaceAll('=', '');

  Future<void> _announce() async {
    // TXT entries can have 255 bytes, and letters up to four each.
    final name = String.fromCharCodes(deviceName.runes.take(50));
    final broadcast = _broadcast = BonsoirBroadcast(
      printLogs: false,
      service: BonsoirService(
        name: 'NBT Editor ${id.substring(0, 8)}',
        type: serviceType,
        port: _server!.port,
        attributes: {
          'id': id,
          'n': base64Url.encode(utf8.encode(name)).replaceAll('=', ''),
          'p': platform,
          't': await _proof(id),
        },
      ),
    );
    await broadcast.initialize();
    await broadcast.start();
    final discovery = _discovery = BonsoirDiscovery(
      printLogs: false,
      type: serviceType,
    );
    await discovery.initialize();
    _events = discovery.eventStream!.listen((event) {
      switch (event) {
        case BonsoirDiscoveryServiceFoundEvent():
          event.service.resolve(discovery.serviceResolver);
        case BonsoirDiscoveryServiceResolvedEvent():
          unawaited(_found(event.service));
        case BonsoirDiscoveryServiceUpdatedEvent():
          unawaited(_found(event.service));
        case BonsoirDiscoveryServiceLostEvent():
          if (_peers.remove(event.service.name) != null) _changed();
        default:
      }
    });
    await discovery.start();
  }

  Future<void> _found(BonsoirService service) async {
    final about = service.attributes;
    final peerId = about['id'];
    if (peerId == null || peerId == id || service.hostAddresses.isEmpty) return;
    if (_secret == null || about['t'] != await _proof(peerId)) return;
    String name;
    try {
      name = utf8.decode(base64Url.decode(base64Url.normalize(about['n']!)));
    } catch (_) {
      name = '';
    }
    _peers[service.name] = Peer(
      id: peerId,
      name: Parcel.safeDevice(name),
      platform: about['p'] ?? '',
      addresses: service.hostAddresses,
      port: service.port,
    );
    _changed();
  }

  Future<void> stop() => _inTurn(() async {
    await _stop();
    problem = null;
    _changed();
  });

  Future<void> _stop() async {
    _secret = null;
    _peers.clear();
    final (server, broadcast, discovery) = (_server, _broadcast, _discovery);
    _server = _broadcast = _discovery = null;
    await _events?.cancel();
    _events = null;
    try {
      await broadcast?.stop();
      await discovery?.stop();
    } catch (_) {
      // It never got that far.
    }
    await server?.close();
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_inTurn(_stop));
    super.dispose();
  }

  // Being called

  Future<void> _guest(Socket socket) async {
    final secret = _secret;
    if (secret == null || _guests >= 8) {
      socket.destroy();
      return;
    }
    _guests++;
    SecureChannel? channel;
    try {
      channel = await SecureChannel.answer(socket, secret);
      final request = jsonDecode(
        utf8.decode(await channel.receive(limit: 4096)),
      ) as Map<String, dynamic>;
      switch (request['type']) {
        case 'license':
          await channel.send(jsonBytes({'licensed': await isLicensed()}));
        case 'document':
          final name = Parcel.safeName('${request['name']}');
          final from = Parcel.safeDevice(request['from']);
          final bytes = await unpack(
            await channel.receive(limit: maxDocumentBytes),
          );
          await channel.send(jsonBytes({'ok': true}));
          onArrival?.call(
            Arrival(
              name: name,
              from: from,
              load: () async => Parcel(name: name, from: from, bytes: bytes),
            ),
          );
      }
    } catch (_) {
      // Not one of ours, or it went away. It notices by itself.
    } finally {
      _guests--;
      channel == null ? socket.destroy() : await channel.close();
    }
  }

  // Calling

  /// Most likely to work first. Some devices also tell what they call
  /// themselves (127.0.0.1), which is this device from here.
  @visibleForTesting
  static List<String> inOrder(List<String> addresses) {
    int rank(String address) {
      // Without the network interface (`%en0`): Linux only reads the names of
      // interfaces that it has itself.
      final parsed = InternetAddress.tryParse(address.split('%').first);
      if (parsed == null) return 1;
      if (parsed.isLoopback) return 3;
      if (parsed.isLinkLocal) return 2;
      return parsed.type == InternetAddressType.IPv4 ? 0 : 1;
    }

    return [
      for (var i = 0; i < 4; i++) ...addresses.where((a) => rank(a) == i),
    ];
  }

  Future<SecureChannel> _call(Peer peer) async {
    final secret = _secret;
    if (secret == null) throw const ChannelException('Sign in first.');
    ChannelException? refused;
    for (final address in inOrder(peer.addresses)) {
      try {
        return await SecureChannel.call(
          await Socket.connect(
            address,
            peer.port,
            timeout: const Duration(seconds: 4),
          ),
          secret,
        );
      } on SocketException {
        continue; // A device often has several, and not all can be reached.
      } on ChannelException catch (e) {
        refused = e; // Possibly somebody else, with an address like it.
      } on TimeoutException {
        continue;
      }
    }
    if (refused != null) throw refused;
    throw ChannelException('${peer.name} can’t be reached.');
  }

  /// Hands a document to another device, which offers it to whoever is there.
  Future<void> send(Peer peer, String name, Uint8List bytes) async {
    final channel = await _call(peer);
    try {
      await channel.send(
        jsonBytes({'type': 'document', 'name': name, 'from': deviceName}),
      );
      await channel.send(pack(bytes));
      final answer = jsonDecode(
        utf8.decode(
          await channel.receive(
            limit: 4096,
            patience: const Duration(seconds: 60),
          ),
        ),
      );
      if (answer is! Map || answer['ok'] != true) {
        throw ChannelException('${peer.name} didn’t take it.');
      }
    } on SocketException {
      throw ChannelException('The connection to ${peer.name} broke off.');
    } on TimeoutException {
      throw ChannelException('${peer.name} doesn’t answer.');
    } finally {
      await channel.close();
    }
  }

  /// Whether another device has a license. A phone that has bought one but
  /// hasn't told the server yet does so before it answers.
  Future<bool> askForLicense(Peer peer) async {
    try {
      final channel = await _call(peer);
      try {
        await channel.send(jsonBytes({'type': 'license'}));
        final answer = jsonDecode(
          utf8.decode(
            await channel.receive(
              limit: 4096,
              patience: const Duration(seconds: 45),
            ),
          ),
        );
        return answer is Map && answer['licensed'] == true;
      } finally {
        await channel.close();
      }
    } catch (_) {
      return false;
    }
  }
}
