import 'dart:async';

import 'package:flutter/foundation.dart';

import 'api.dart';
import 'config.dart' as config;
import 'vault.dart';

/// An announcement by Astara Studios, to everyone or to who uses one product.
class Notice {
  Notice.fromJson(Json json)
    : id = json['id'] as int,
      kind = json['kind'] as String? ?? 'news',
      title = json['title'] as String,
      body = json['body'] as String? ?? '',
      link = _linkOf(json['link']),
      sentAt = DateTime.tryParse('${json['sent_at']}');

  final int id;

  /// `news`, `update` or `maintenance`. There may be more one day.
  final String kind;
  final String title;
  final String body;
  final Uri? link;
  final DateTime? sentAt;

  static Uri? _linkOf(Object? link) {
    final uri = link is String ? Uri.tryParse(link) : null;
    return uri != null && uri.isScheme('https') && config.mayLinkTo(uri)
        ? uri
        : null;
  }
}

/// Shows notifications, in the way of each system.
abstract class Notifier {
  /// [onTap] is called when somebody taps one, also when that started the app.
  Future<void> start(VoidCallback onTap);

  /// Whether the system lets the app show any.
  Future<bool> isAllowed();

  /// Asks for that, where the system wants it.
  Future<bool> ask();

  Future<void> show(Notice notice);

  /// Where people can allow it after they have said no.
  Future<void> openSettings();

  /// Looks for notices now and then while the app is closed, where that is
  /// possible.
  Future<void> watchInBackground(bool watch);
}

/// What there is to know from Astara Studios. Atlantis has no push service:
/// the app asks now and then, and shows a notification for what is new.
///
/// The feed has what is for everyone, and what is for this product: the
/// desktop or the mobile app. It takes no sign-in.
class Notices extends ChangeNotifier {
  Notices({
    required this.api,
    required this.store,
    required this.notifier,
    String? product,
    DateTime Function()? now,
  }) : product = product ?? config.product,
       _now = now ?? DateTime.now;

  /// Must have no session. One in the background would use up the refresh
  /// token of the app.
  final AstaraApi api;
  final Vault store;
  final Notifier notifier;
  final String product;
  final DateTime Function() _now;

  static const _seenKey = 'notices.seen';
  static const _readKey = 'notices.read';
  static const _wantedKey = 'notices.wanted';

  /// While the app is open.
  static const _every = Duration(minutes: 30);

  /// Atlantis wants to be asked every five minutes at most.
  static const _least = Duration(minutes: 5);

  /// More at once would only be a nuisance. The page has them all.
  static const _most = 3;

  /// The current ones, the newest first.
  List<Notice> all = const [];

  /// Whether the last check worked. Null before the first.
  bool? reached;

  int _read = 0;
  bool? _wanted;
  bool _allowed = false;
  bool _started = false;
  bool _disposed = false;
  DateTime? _asked;
  Timer? _timer;

  /// Set when somebody tapped a notification, until the page was opened.
  bool wantsPage = false;

  /// Whether new ones are shown as notifications.
  bool get isOn => _allowed && _wanted != false;

  /// Whether people have yet to be asked if they want notifications.
  bool get shouldAsk => _started && !_allowed && _wanted == null;

  /// Whether they want them, but the system doesn't let the app.
  bool get isBlocked => _started && !_allowed && _wanted == true;

  int get unread => all.where(isUnread).length;
  bool isUnread(Notice notice) => notice.id > _read;

  Future<void> start() async {
    _read = await _number(_readKey) ?? 0;
    _wanted = await _wants();
    await notifier.start(() {
      wantsPage = true;
      _changed();
    });
    _allowed = await notifier.isAllowed();
    if (_disposed) return;
    _started = true;
    _changed();
    await notifier.watchInBackground(isOn);
    if (_disposed) return;
    _timer = Timer.periodic(_every, (_) => check());
    await check();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    super.dispose();
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  /// Somebody came back to the app, maybe from the system's settings.
  Future<void> resumed() async {
    if (!_started) return;
    final allowed = await notifier.isAllowed();
    if (allowed != _allowed) {
      _allowed = allowed;
      _changed();
      await notifier.watchInBackground(isOn);
    }
    await check();
  }

  Future<void> setWanted(bool wanted) async {
    _wanted = wanted;
    await store.write(_wantedKey, '$wanted');
    if (wanted && !_allowed) _allowed = await notifier.ask();
    _changed();
    await notifier.watchInBackground(isOn);
  }

  /// All of them have been on the screen.
  Future<void> markRead() async {
    wantsPage = false;
    final newest = _newest(all);
    if (newest <= _read) return;
    _read = newest;
    _changed();
    await store.write(_readKey, '$newest');
  }

  /// Gets the current ones, and tells of those that are new. Without [force],
  /// not again within five minutes.
  Future<void> check({bool force = false}) async {
    final now = _now();
    if (!force && _asked != null && now.difference(_asked!) < _least) return;
    _asked = now;
    try {
      final current = await _fetch();
      reached = true;
      // Whoever just installed the app has not missed anything.
      if (await _number(_seenKey) == null) {
        _read = _newest(current);
        await store.write(_readKey, '$_read');
      }
      all = current;
      _changed();
      await _tell(current, show: isOn);
    } on AstaraException {
      reached = false;
      _changed();
    }
  }

  /// The same while the app is closed: there is nobody to see a list.
  Future<void> checkInBackground() async {
    if (await _wants() == false) return;
    final seen = await _number(_seenKey);
    final List<Notice> fresh;
    try {
      fresh = await _fetch(after: seen);
    } on AstaraException {
      return;
    }
    await notifier.start(() {});
    await _tell(fresh, show: await notifier.isAllowed());
  }

  Future<void> _tell(List<Notice> notices, {required bool show}) async {
    // Read again each time, as the check in the background has it too.
    final seen = await _number(_seenKey);
    final newest = _newest(notices);
    if (seen != null && newest <= seen) return;
    // Before showing them: rather none than the same one again and again.
    await store.write(_seenKey, '$newest');
    if (seen == null || !show) return;
    final fresh = notices.where((n) => n.id > seen).take(_most).toList();
    for (final notice in fresh.reversed) {
      await notifier.show(notice);
    }
  }

  Future<List<Notice>> _fetch({int? after}) async {
    Future<Json> ask(String? product) => api.get(
      '${Uri(path: '/notices', queryParameters: {'product': ?product, if (after != null) 'after': '$after'})}',
    );
    Json answer;
    try {
      answer = await ask(product);
    } on AstaraException catch (e) {
      // A product that the server doesn't have yet: those for everyone, then.
      if (e.status != 404) rethrow;
      answer = await ask(null);
    }
    try {
      return [
        for (final notice in answer['notices'] as List)
          Notice.fromJson(notice as Json),
      ]..sort((a, b) => b.id.compareTo(a.id));
    } on TypeError {
      throw const AstaraException(
        0,
        'unexpected',
        'The server gave an answer that this app doesn’t understand.',
      );
    }
  }

  static int _newest(List<Notice> notices) =>
      notices.fold(0, (id, n) => n.id > id ? n.id : id);

  Future<int?> _number(String key) async =>
      int.tryParse(await store.read(key) ?? '');
  Future<bool?> _wants() async =>
      bool.tryParse(await store.read(_wantedKey) ?? '');
}
