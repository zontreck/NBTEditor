import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nbteditor/astara/api.dart';
import 'package:nbteditor/astara/config.dart' as config;
import 'package:nbteditor/astara/notices.dart';
import 'package:nbteditor/astara/vault.dart';

import 'fake_notices.dart';

void main() {
  late FakeFeed feed;
  late FakeNotifier notifier;
  late MemoryVault store;
  late DateTime now;

  setUp(() {
    feed = FakeFeed();
    notifier = FakeNotifier();
    store = MemoryVault();
    now = DateTime.utc(2026, 12, 27);
  });

  Notices make({String product = config.desktopProduct}) {
    final notices = Notices(
      api: feed.api,
      store: store,
      notifier: notifier,
      product: product,
      now: () => now,
    );
    addTearDown(notices.dispose);
    return notices;
  }

  void later() => now = now.add(const Duration(minutes: 30));

  test('gets what is for everyone and for its own product', () async {
    feed
      ..add(1)
      ..add(2, product: config.desktopProduct)
      ..add(3, product: config.mobileProduct)
      ..add(4, product: 'forkcraft');
    final desktop = make();
    await desktop.start();
    expect(desktop.all.map((n) => n.id), [2, 1]);
    final mobile = make(product: config.mobileProduct);
    await mobile.start();
    expect(mobile.all.map((n) => n.id), [3, 1]);
  });

  test(
    'a product that the server lacks still gets those for everyone',
    () async {
      feed.add(1);
      final notices = make(product: 'unknown');
      await notices.start();
      expect(notices.all.single.id, 1);
    },
  );

  test('tells of each new one once, and of none from before', () async {
    feed.add(1);
    final notices = make();
    await notices.start();
    expect(notifier.shown, isEmpty);
    expect(notices.unread, 0);

    feed
      ..add(2)
      ..add(3);
    later();
    await notices.check();
    expect(notifier.shown, [2, 3]);
    expect(notices.unread, 2);
    later();
    await notices.check();
    await make().start();
    expect(notifier.shown, [2, 3]);

    await notices.markRead();
    expect(notices.unread, 0);
    final again = make();
    await again.start();
    expect(again.unread, 0);
  });

  test('the first one ever counts as new', () async {
    final notices = make();
    await notices.start();
    feed.add(7);
    later();
    await notices.check();
    expect(notifier.shown, [7]);
  });

  test('many at once don’t flood', () async {
    final notices = make();
    await notices.start();
    for (var id = 1; id <= 10; id++) {
      feed.add(id);
    }
    later();
    await notices.check();
    expect(notifier.shown, [8, 9, 10]);
    expect(notices.unread, 10);
  });

  test('asks the server every five minutes at most', () async {
    final notices = make();
    await notices.start();
    await notices.check();
    await notices.resumed();
    expect(feed.asked, 1);
    await notices.check(force: true);
    expect(feed.asked, 2);
  });

  test('without a connection, keeps what it has and tells later', () async {
    feed.add(1);
    final notices = make();
    await notices.start();
    feed
      ..add(2)
      ..isDown = true;
    later();
    await notices.check();
    expect(notices.reached, isFalse);
    expect(notices.all, hasLength(1));
    feed.isDown = false;
    later();
    await notices.check();
    expect(notifier.shown, [2]);
  });

  test('withdrawn ones go away', () async {
    feed.add(1);
    final notices = make();
    await notices.start();
    feed.notices.clear();
    later();
    await notices.check();
    expect(notices.all, isEmpty);
  });

  test('looks in the background once people want it', () async {
    notifier
      ..allowed = false
      ..answer = true;
    final notices = make();
    await notices.start();
    expect(notices.shouldAsk, isTrue);
    expect(notifier.watches, isFalse);
    await notices.setWanted(true);
    expect(notices.shouldAsk, isFalse);
    expect(notices.isOn, isTrue);
    expect(notifier.watches, isTrue);

    feed.add(1);
    await make().checkInBackground();
    await make().checkInBackground();
    expect(notifier.shown, [1]);
    // The app still says that it is new, but doesn't notify again.
    later();
    await notices.check();
    expect(notices.unread, 1);
    expect(notifier.shown, [1]);

    await notices.setWanted(false);
    expect(notifier.watches, isFalse);
    feed.add(2);
    await make().checkInBackground();
    later();
    await notices.check();
    expect(notifier.shown, [1]);
    expect(notices.unread, 2);
  });

  test(
    'knows when the system forbids it, and when it no longer does',
    () async {
      notifier
        ..allowed = false
        ..answer = false;
      final notices = make();
      await notices.start();
      await notices.setWanted(true);
      expect(notices.isOn, isFalse);
      expect(notices.isBlocked, isTrue);
      notifier.allowed = true;
      await notices.resumed();
      expect(notices.isOn, isTrue);
      expect(notifier.watches, isTrue);
    },
  );

  test('never says who is asking', () async {
    final notices = make();
    await notices.start();
    expect(feed.authorized, isFalse);
  });

  test('only opens web pages, and none for donations from a store', () {
    Uri? link(String? link) =>
        Notice.fromJson({'id': 1, 'title': 'x', 'link': link}).link;
    const patreon = 'https://www.patreon.com/c/astarastudios';
    expect(link(null), isNull);
    expect(link('javascript:alert(1)'), isNull);
    expect(link('https://example.com/x'), isNotNull);
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    expect(link(patreon), isNull);
    expect(link('https://ko-fi.com/zontreck'), isNull);
    expect(link('https://example.com/x'), isNotNull);
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    expect(link(patreon), isNotNull);
    debugDefaultTargetPlatformOverride = null;
  });

  test('puts up with an answer that makes no sense', () async {
    final notices = Notices(
      api: AstaraApi(
        Uri.parse('http://atlantis.test'),
        client: MockClient(
          (_) async => http.Response(jsonEncode({'notices': 'x'}), 200),
        ),
      ),
      store: store,
      notifier: notifier,
      now: () => now,
    );
    addTearDown(notices.dispose);
    await notices.start();
    expect(notices.reached, isFalse);
  });
}
