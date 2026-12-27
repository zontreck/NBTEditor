import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'api.dart';
import 'config.dart' as config;
import 'device.dart';
import 'store.dart';
import 'ticket.dart';
import 'vault.dart';

enum AccessState {
  /// Not known yet.
  checking,

  /// Everything works.
  licensed,

  /// Everything works, for [Access.demoLeft].
  demo,

  /// Nothing does, until somebody signs in, buys it or starts the demo.
  locked,
}

/// Who is signed in, and whether they may use the app.
class Access extends ChangeNotifier {
  Access({
    required this.api,
    required this.vault,
    required this.version,
    this.subscriptions,
    String? product,
    String? platform,
    this.licenseKey = config.atlantisLicenseKey,
    Future<String> Function()? deviceId,
    DateTime Function()? now,
  }) : product = product ?? config.product,
       platform = platform ?? config.platformName,
       _deviceId = deviceId ?? (() => Device.demoId(vault)),
       _now = now ?? DateTime.now {
    api.onSession = (token) async {
      await vault.write(_session, token);
      if (token == null) await _signedOut();
    };
    subscriptions?.addListener(_subscriptionChanged);
  }

  final AstaraApi api;
  final Vault vault;
  final String version;

  /// Null where the app isn't sold through a store.
  final Subscriptions? subscriptions;
  final String product;
  final String platform;
  final String licenseKey;
  final Future<String> Function() _deviceId;
  final DateTime Function() _now;

  static const _session = 'session';
  static const _account = 'account';
  static const _ticket = 'ticket';
  static const _signer = 'license-key';
  static const _nearby = 'nearby-key';

  AccessState state = AccessState.checking;
  Account? account;

  /// Why it is locked, if there is more to say than that a license is missing.
  String? notice;

  /// Whether the demo can (still) be started, as far as is known.
  bool demoOver = false;

  /// The desktop license that comes with the subscription.
  String? desktopKey;

  /// Why the subscription isn't linked to the account, when it isn't.
  String? linkProblem;

  /// The secret that all devices of this account share.
  List<int>? nearbyKey;

  bool get isUnlocked =>
      state == AccessState.licensed || state == AccessState.demo;

  DateTime? _demoEnds;
  DateTime? _demoPaid;
  Timer? _timer;
  bool _disposed = false;

  /// What is left of the demo.
  Duration get demoLeft {
    final left = _demoEnds?.difference(_now()) ?? Duration.zero;
    return left.isNegative ? Duration.zero : left;
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    subscriptions?.removeListener(_subscriptionChanged);
    super.dispose();
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  /// Reads what is remembered, and finds out what holds. [launchTicket] is
  /// what Atlantis started the app with.
  Future<void> start({String? launchTicket}) async {
    final refresh = await vault.read(_session);
    if (refresh != null) {
      api.keepSession(refresh);
      if (await vault.read(_account) case final text?) {
        account = Account.fromJson(jsonDecode(text) as Json);
      }
      if (await vault.read(_nearby) case final key?) {
        nearbyKey = base64.decode(key);
      }
    } else if (launchTicket != null) {
      api.launchTicket = launchTicket;
      // Only for its name. The server decides what the ticket is good for.
      try {
        final claims = jsonDecode(
          utf8.decode(
            base64Url.decode(base64Url.normalize(launchTicket.split('.')[1])),
          ),
        ) as Json;
        account = Account(
          id: claims['sub'] as String,
          username: claims['username'] as String,
        );
      } catch (_) {
        api.launchTicket = null;
      }
    }
    await subscriptions?.start();
    await check();
  }

  // Signing in

  Future<void> signIn(String username, String password, {String? code}) async =>
      _welcome(await api.signIn(username, password, code: code));

  Future<void> register(String username, String email, String password) async =>
      _welcome(await api.register(username, email, password));

  Future<void> _welcome(Account who) async {
    account = who;
    demoOver = false;
    linkProblem = null;
    await vault.write(_account, jsonEncode(who.toJson()));
    await check();
  }

  Future<void> signOut() => api.signOut();

  Future<void> deleteAccount(String password) => api.deleteAccount(password);

  /// After somebody may have changed their password or deleted their account
  /// elsewhere, which ends the sign-in here.
  Future<void> recheck() async {
    try {
      await api.renew();
    } on AstaraException {
      // Not reached. The check deals with that.
    }
    // One that began before knows nothing of this.
    await _checking;
    await check();
  }

  Future<void> _signedOut() async {
    account = null;
    nearbyKey = null;
    desktopKey = null;
    linkProblem = null;
    demoOver = false;
    for (final name in [_account, _ticket, _nearby]) {
      await vault.write(name, null);
    }
    _set(
      subscriptions?.active != null ? AccessState.licensed : AccessState.locked,
    );
  }

  /// Adds a license key to the account.
  Future<void> redeem(String key) async {
    await api.post('/license/redeem', {'key': key});
    await check();
  }

  // Licenses

  Future<void>? _checking;

  /// Asks whether the app may be used now. A demo that runs goes on.
  Future<void> check() => _checking ??= _check().whenComplete(() {
    _checking = null;
  });

  Future<void> _check() async {
    final subscribed = subscriptions?.active != null;
    if (!api.hasSession) {
      _set(subscribed ? AccessState.licensed : AccessState.locked);
      return;
    }
    // Whoever pays never waits for a server.
    if (subscribed) _set(AccessState.licensed);
    await _link();
    try {
      final answer = await api.post('/license/launch', {
        'product': product,
        'version': version,
      });
      if (answer['allowed'] == true) {
        await vault.write(_ticket, answer['ticket'] as String?);
        await _fetchKeys();
        _set(AccessState.licensed);
        return;
      }
      await vault.write(_ticket, null);
      await _fetchKeys();
      if (subscribed) return;
      if (answer['code'] != 'no_license') {
        _set(AccessState.locked, answer['message'] as String?);
      } else if (state != AccessState.demo) {
        _set(AccessState.locked);
      }
    } on AstaraException catch (e) {
      // The sign-in ended, which has been dealt with.
      if (!api.hasSession || subscribed) return;
      if (e.isPassing && await _mayStayOffline()) {
        _set(AccessState.licensed);
      } else if (state != AccessState.demo) {
        _set(AccessState.locked, e.message);
      }
    }
  }

  Future<bool> _mayStayOffline() async {
    final token = await vault.read(_ticket);
    final signer = licenseKey.isNotEmpty
        ? licenseKey
        : await vault.read(_signer);
    if (token == null || signer == null) return false;
    final ticket = await LaunchTicket.verify(token, signer);
    return ticket != null &&
        ticket.product == product &&
        ticket.accountId == account?.id &&
        ticket.offlineUntil.isAfter(_now());
  }

  /// The key for devices nearby, and the one that tickets are signed with.
  Future<void> _fetchKeys() async {
    try {
      final key =
          (await api.post('/license/nearby-key', {
                'product': config.desktopProduct,
              }))['key']
              as String;
      nearbyKey = base64.decode(key);
      await vault.write(_nearby, key);
      if (licenseKey.isEmpty && await vault.read(_signer) == null) {
        final keys = (await api.get('/license/.well-known/jwks.json'))['keys'];
        await vault.write(
          _signer,
          ((keys as List).first as Json)['x'] as String,
        );
      }
    } on AstaraException {
      // The next check tries again.
    }
  }

  // The subscription

  void _subscriptionChanged() {
    if (_disposed) return;
    unawaited(check());
    _changed();
  }

  /// Tells the server about the subscription, which gives the account its
  /// desktop license, or prolongs it.
  Future<void> _link() async {
    final active = subscriptions?.active;
    if (active == null || !api.isOwnSession) return;
    try {
      final answer = await api.post('/license/purchase', {
        'store': active.store,
        'proof': active.proof,
        if (active.store == 'google') 'app': 'com.zontreck.nbtedit',
      });
      desktopKey = (answer['license'] as Json)['key'] as String;
      linkProblem = null;
    } on AstaraException catch (e) {
      linkProblem = e.message;
    }
    _changed();
  }

  // The demo

  /// Starts the demo, or goes on with it.
  Future<void> startDemo() async {
    try {
      await _useDemo();
    } on AstaraException catch (e) {
      _set(AccessState.locked, e.message);
    }
  }

  Future<void> _useDemo() async {
    final answer = await api.post('/license/demo', {
      'product': product,
      'version': version,
      'platform': platform,
      'device': await _deviceId(),
    });
    if (answer['allowed'] != true) {
      demoOver = answer['code'] == 'demo_over' || answer['code'] == 'no_demo';
      _set(AccessState.locked, answer['message'] as String?);
      return;
    }
    final now = _now();
    _demoEnds = now.add(Duration(seconds: answer['seconds_left'] as int));
    _demoPaid = now.add(Duration(seconds: answer['seconds_paid'] as int));
    _set(AccessState.demo);
  }

  /// The server counts by the minute, and hands out the next one shortly
  /// before the last is over.
  void _demoTick() {
    if (state != AccessState.demo) return;
    unawaited(() async {
      try {
        await _useDemo();
      } on AstaraException catch (e) {
        if (state != AccessState.demo) return;
        if (_demoPaid!.isAfter(_now())) {
          _timer = Timer(const Duration(seconds: 3), _demoTick);
        } else {
          _set(AccessState.locked, e.message);
        }
      }
    }());
  }

  void _set(AccessState next, [String? why]) {
    state = next;
    notice = why;
    _timer?.cancel();
    if (_disposed) return;
    if (next == AccessState.demo) {
      var wait = _demoPaid!.difference(_now());
      // After the last minute there is nothing more to ask for.
      final isLast = !_demoEnds!.isAfter(_demoPaid!);
      if (!isLast) wait -= const Duration(seconds: 10);
      const least = Duration(seconds: 1);
      _timer = Timer(wait < least ? least : wait, _demoTick);
    } else if (next == AccessState.licensed) {
      _timer = Timer(const Duration(hours: 1), check);
    }
    _changed();
  }
}
