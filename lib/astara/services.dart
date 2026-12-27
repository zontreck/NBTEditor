import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../version.dart';
import 'access.dart';
import 'api.dart';
import 'arrival.dart';
import 'config.dart';
import 'device.dart';
import 'nearby.dart';
import 'notices.dart';
import 'notifier.dart';
import 'store.dart';
import 'sync.dart';
import 'vault.dart';

/// Everything that has to do with the Astara account, for as long as the app
/// runs. The web version does without.
class AstaraServices extends ChangeNotifier with WidgetsBindingObserver {
  AstaraServices({
    required this.access,
    required this.sync,
    required this.nearby,
    this.icloud = const ICloud(),
    this.notices,
  }) {
    notices?.addListener(notifyListeners);
    access.addListener(_accessChanged);
    nearby
      ..addListener(_nearbyChanged)
      ..onArrival = _arrived;
    WidgetsBinding.instance.addObserver(this);
  }

  static Future<AstaraServices> create() async {
    final name = await Device.name();
    final api = AstaraApi(atlantisUrl);
    final access = Access(
      api: api,
      vault: SystemVault(),
      version: appVersion,
      subscriptions: isStoreEdition ? StoreSubscriptions() : null,
    );
    final services = AstaraServices(
      access: access,
      sync: AstaraSync(api, deviceName: name),
      nearby: Nearby(
        deviceName: name,
        platform: platformName,
        allowed: Device.mayUseLocalNetwork,
        isLicensed: () async {
          await access.check();
          return access.state == AccessState.licensed &&
              access.linkProblem == null;
        },
      ),
      notices: Notices(
        api: AstaraApi(atlantisUrl),
        store: Preferences(),
        notifier: SystemNotifier(),
      ),
    );
    await services._start();
    return services;
  }

  final Access access;
  final AstaraSync sync;
  final Nearby nearby;
  final ICloud icloud;
  final Notices? notices;

  /// What other devices sent, until it is opened or put away.
  final arrivals = <Arrival>[];

  bool hasICloud = false;

  static const _nearbyKey = 'nearby';
  static const _lookEvery = Duration(seconds: 15);
  Timer? _look;
  bool _awake = true;
  bool _disposed = false;

  /// Phones ask people before an app may use the network, so there it only
  /// starts once somebody wants to transfer something.
  bool _wantsNearby = !isMobile;

  Future<void> _start() async {
    try {
      _wantsNearby |=
          await SharedPreferencesAsync().getBool(_nearbyKey) ?? false;
    } catch (_) {}
    unawaited(refreshICloud());
    unawaited(notices?.start());
    await access.start(launchTicket: Platform.environment['ATLANTIS_TICKET']);
  }

  Future<void> refreshICloud() async {
    final has = await icloud.isAvailable();
    if (has == hasICloud || _disposed) return;
    hasICloud = has;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    _look?.cancel();
    notices
      ?..removeListener(notifyListeners)
      ..dispose();
    access
      ..removeListener(_accessChanged)
      ..dispose();
    nearby
      ..removeListener(_nearbyChanged)
      ..dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final awake =
        state != AppLifecycleState.paused &&
        state != AppLifecycleState.hidden &&
        state != AppLifecycleState.detached;
    if (awake == _awake) return;
    _awake = awake;
    if (awake) {
      unawaited(access.check());
      unawaited(refreshICloud());
      unawaited(notices?.resumed());
    }
    _accessChanged();
  }

  void _accessChanged() {
    final secret = access.nearbyKey;
    // Computers can go on in the background. Phones are cut off anyway.
    if (secret != null && _wantsNearby && (_awake || !isMobile)) {
      unawaited(nearby.start(secret));
    } else if (nearby.isRunning) {
      unawaited(nearby.stop());
    }
    final looks =
        _awake &&
        access.state == AccessState.licensed &&
        access.account != null;
    if (!looks) {
      _look?.cancel();
      _look = null;
    } else if (_look == null) {
      _look = Timer.periodic(_lookEvery, (_) => lookForArrivals());
      unawaited(lookForArrivals());
    }
    if (access.state == AccessState.licensed) _asked.clear();
    _nearbyChanged();
  }

  /// People want to transfer something, so the network is needed.
  Future<void> wantNearby() async {
    if (!_wantsNearby) {
      _wantsNearby = true;
      try {
        await SharedPreferencesAsync().setBool(_nearbyKey, true);
      } catch (_) {}
    }
    _accessChanged();
  }

  // Getting a license from a phone nearby

  final _asked = <String>{};

  void _nearbyChanged() {
    if (_disposed) return;
    notifyListeners();
    if (access.state == AccessState.licensed || access.account == null) return;
    for (final peer in nearby.peers) {
      if (_asked.add(peer.id)) unawaited(_askForLicense(peer));
    }
  }

  Future<void> _askForLicense(Peer peer) async {
    if (await nearby.askForLicense(peer)) {
      await access.check();
    } else {
      // It may get one while both are open.
      Timer(const Duration(seconds: 30), () {
        _asked.remove(peer.id);
        _nearbyChanged();
      });
    }
  }

  // Receiving

  bool _looking = false;
  Future<void> lookForArrivals() async {
    if (_looking) return;
    _looking = true;
    try {
      (await sync.look()).forEach(_arrived);
    } on AstaraException {
      // The next time, then.
    } finally {
      _looking = false;
    }
  }

  void _arrived(Arrival arrival) {
    if (_disposed) return;
    arrivals.add(arrival);
    notifyListeners();
  }

  void putAway(Arrival arrival) {
    if (arrivals.remove(arrival)) notifyListeners();
  }
}
