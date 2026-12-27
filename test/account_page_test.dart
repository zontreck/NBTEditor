import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nbteditor/astara/access.dart';
import 'package:nbteditor/astara/arrival.dart';
import 'package:nbteditor/astara/config.dart' as config;
import 'package:nbteditor/astara/device.dart';
import 'package:nbteditor/astara/nearby.dart';
import 'package:nbteditor/astara/notices.dart';
import 'package:nbteditor/astara/services.dart';
import 'package:nbteditor/astara/sync.dart';
import 'package:nbteditor/astara/vault.dart';
import 'package:nbteditor/main.dart';
import 'package:url_launcher_platform_interface/link.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

import 'fake_atlantis.dart';
import 'fake_notices.dart';

/// Without a real network.
class FakeNearby extends Nearby {
  FakeNearby()
    : super(
        deviceName: 'This',
        platform: 'linux',
        isLicensed: () async => false,
      );
  final found = <Peer>[];
  final sent = <String>[];
  bool licensedPeer = false;
  bool started = false;

  @override
  bool get isRunning => started;
  @override
  List<Peer> get peers => started ? found : const [];
  @override
  Future<void> start(List<int> secret) async {
    if (started) return;
    started = true;
    notifyListeners();
  }

  @override
  Future<void> stop() async {
    started = false;
    notifyListeners();
  }

  @override
  Future<void> send(Peer peer, String name, Uint8List bytes) async =>
      sent.add('$name to ${peer.name}');
  @override
  Future<bool> askForLicense(Peer peer) async => licensedPeer;
}

class FakeICloud extends ICloud {
  FakeICloud();
  bool has = false;
  final stored = <String, Uint8List>{};
  @override
  Future<bool> isAvailable() async => has;
  @override
  Future<List<CloudFile>> files() async => [
    for (final name in stored.keys) CloudFile(name, DateTime.utc(2026)),
  ];
  @override
  Future<Uint8List> read(String name) async => stored[name]!;
  @override
  Future<void> write(String name, Uint8List bytes) async =>
      stored[name] = bytes;
}

/// Without a real browser.
class FakeBrowser extends UrlLauncherPlatform {
  final opened = <String>[];
  @override
  LinkDelegate? get linkDelegate => null;
  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    expect(options.mode, PreferredLaunchMode.externalApplication);
    opened.add(url);
    return true;
  }
}

const phone = Size(375, 812), desktop = Size(1200, 800);
const peer = Peer(
  id: 'peer',
  name: 'Old laptop',
  platform: 'windows',
  addresses: ['127.0.0.1'],
  port: 1,
);

final gift = Arrival(
  name: 'gift.snbt',
  from: 'Phone',
  load: () async => Parcel(
    name: 'gift.snbt',
    from: 'Phone',
    bytes: Uint8List.fromList('{hello: "world"}'.codeUnits),
  ),
);

void main() {
  late FakeAtlantis server;
  late FakeNearby nearby;
  late FakeICloud icloud;
  late FakeSubscriptions store;
  late AstaraServices services;

  setUp(() {
    server = FakeAtlantis();
    nearby = FakeNearby();
    icloud = FakeICloud();
    store = FakeSubscriptions();
  });

  Future<void> open(
    WidgetTester tester, {
    Size size = desktop,
    bool inStore = false,
    bool signedIn = false,
    Notices? notices,
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    server.now = tester.binding.clock.now;
    services = AstaraServices(
      access: Access(
        api: server.api,
        vault: MemoryVault(),
        version: '1.0.0',
        product: config.desktopProduct,
        platform: 'linux',
        licenseKey: '',
        deviceId: () async => 'this-device',
        subscriptions: inStore ? store : null,
        now: server.now,
      ),
      sync: AstaraSync(server.api, deviceName: 'This'),
      nearby: nearby,
      icloud: icloud,
      notices: notices,
    );
    await services.refreshICloud();
    await tester.finish(services.access.start());
    if (notices != null) await tester.finish(notices.start());
    if (signedIn) {
      await tester.finish(services.access.signIn('tara', 'secret'));
    }
    await tester.pumpWidget(
      NbtEditorApp(splash: false, services: Future.value(services)),
    );
    await tester.pumpAndSettle();
  }

  /// Ends what repeats, which tests may not leave behind.
  Future<void> close(WidgetTester tester) =>
      tester.pumpWidget(const SizedBox());

  Future<void> tap(WidgetTester tester, Finder what) async {
    await tester.ensureVisible(what);
    await tester.pumpAndSettle();
    await tester.tap(what);
    await tester.pumpAndSettle();
  }

  /// Files are read on another isolate, which the test's clock knows nothing of.
  Future<void> until(WidgetTester tester, Finder what) async {
    for (var i = 0; i < 1000 && what.evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(what, findsWidgets);
    await tester.pumpAndSettle();
  }

  Future<void> openExample(WidgetTester tester) =>
      tap(tester, find.textContaining('example'));

  for (final (name, size) in [('a phone', phone), ('a desktop', desktop)]) {
    testWidgets('signing in and trying the demo on $name', (tester) async {
      await open(tester, size: size);
      expect(find.textContaining('try it for 30 minutes'), findsOneWidget);
      expect(find.text('Open a file'), findsNothing);

      await tester.enterText(find.byType(TextField).first, 'tara');
      await tester.enterText(find.byType(TextField).last, 'wrong');
      await tap(tester, find.widgetWithText(FilledButton, 'Sign in'));
      expect(find.text('Wrong username or password.'), findsOneWidget);
      await tester.enterText(find.byType(TextField).last, 'secret');
      await tap(tester, find.widgetWithText(FilledButton, 'Sign in'));

      await tap(tester, find.text('Start the demo'));
      expect(services.access.state, AccessState.demo);
      expect(find.text('30 min'), findsOneWidget);
      expect(find.text('Start the demo'), findsNothing);
      await close(tester);
    });

    testWidgets('the subscription is offered on $name', (tester) async {
      await open(tester, size: size, inStore: true);
      expect(find.text(r'Annual: $19.99 per year'), findsOneWidget);
      expect(find.text(r'Monthly: $1.99 per month'), findsOneWidget);
      expect(find.textContaining('renews by itself'), findsOneWidget);
      expect(find.text('Restore purchase'), findsOneWidget);
      expect(find.text('License key'), findsNothing);
      await tap(tester, find.textContaining('Annual'));
      expect(services.access.state, AccessState.licensed);
      expect(find.text('Astara account'), findsNothing);
      await close(tester);
    });
  }

  testWidgets('asks for a two-factor code when the account has them', (
    tester,
  ) async {
    server.code = '123456';
    await open(tester);
    await tester.enterText(find.byType(TextField).first, 'tara');
    await tester.enterText(find.byType(TextField).last, 'secret');
    expect(find.text('Two-factor code'), findsNothing);
    final button = find.widgetWithText(FilledButton, 'Sign in');
    await tap(tester, button);
    expect(find.text('Two-factor code'), findsOneWidget);
    expect(find.text('Update this app.'), findsNothing);
    await tap(tester, button);
    expect(find.text('Enter the code first.'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, '000000');
    await tap(tester, button);
    expect(find.text('That code is wrong.'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, '123456');
    await tap(tester, button);
    expect(services.access.account?.username, 'tara');
    await close(tester);
  });

  for (final (name, size) in [('a phone', phone), ('a desktop', desktop)]) {
    testWidgets('the account is managed in the browser on $name', (
      tester,
    ) async {
      final browser = FakeBrowser(), before = UrlLauncherPlatform.instance;
      UrlLauncherPlatform.instance = browser;
      addTearDown(() => UrlLauncherPlatform.instance = before);
      void state(AppLifecycleState state) =>
          tester.binding.handleAppLifecycleStateChanged(state);

      await open(tester, size: size);
      await tap(tester, find.byTooltip('Menu'));
      await tap(tester, find.text('Astara account').last);
      expect(find.text('Manage account'), findsNothing);
      await tester.finish(services.access.signIn('tara', 'secret'));
      await tester.pumpAndSettle();
      await tap(tester, find.text('Manage account'));
      expect(browser.opened, ['https://atlantis.zontreck.com/account']);

      // Nothing was changed there.
      state(AppLifecycleState.inactive);
      state(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(services.access.account, isNotNull);

      // The password was.
      state(AppLifecycleState.inactive);
      server.endSessions();
      state(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(services.access.account, isNull);
      expect(find.text('Manage account'), findsNothing);
      expect(find.widgetWithText(FilledButton, 'Sign in'), findsWidgets);
      await close(tester);
    });
  }

  testWidgets('a used up demo leaves changes that can be saved', (
    tester,
  ) async {
    server.demoTotal = 60;
    await open(tester, signedIn: true);
    await tap(tester, find.text('Start the demo'));
    nearby.onArrival!(gift);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Open'));
    await until(tester, find.textContaining('hello'));
    for (var i = 0; i < 70; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    await tester.pumpAndSettle();
    expect(find.text('Your demo is over'), findsOneWidget);
    expect(find.text('Start the demo'), findsNothing);
    expect(find.textContaining('hello'), findsNothing);
    expect(
      find.text('Your changes to gift.snbt are not saved yet.'),
      findsOneWidget,
    );
    expect(find.text('Save them'), findsOneWidget);
    await close(tester);
  });

  testWidgets('a license key opens it', (tester) async {
    await open(tester, signedIn: true);
    await tester.enterText(find.byType(TextField), 'NOPE');
    await tap(tester, find.text('Use this key'));
    expect(find.text('That license key does not exist.'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'GOOD');
    await tap(tester, find.text('Use this key'));
    expect(services.access.state, AccessState.licensed);
    await close(tester);
  });

  testWidgets('a licensed phone nearby opens it', (tester) async {
    nearby
      ..found.add(peer)
      ..licensedPeer = false;
    await open(tester, signedIn: true);
    expect(services.access.state, AccessState.locked);
    nearby.licensedPeer = true;
    server.isLicensed = true;
    for (var i = 0; i < 35; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    expect(services.access.state, AccessState.licensed);
    await close(tester);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('sends the document to another device', (tester) async {
    server.isLicensed = true;
    nearby.found.add(peer);
    await open(tester, signedIn: true, size: phone);
    await openExample(tester);
    await tap(tester, find.byTooltip('Menu'));
    await tap(tester, find.text('Continue on another device…'));
    await tap(tester, find.text('Old laptop'));
    expect(nearby.sent.single, endsWith('to Old laptop'));
    await tap(tester, find.byTooltip('Menu'));
    await tap(tester, find.text('Continue on another device…'));
    await tap(tester, find.text('Send to all my devices'));
    expect(server.items, hasLength(2));
    await close(tester);
  });

  testWidgets('opens what another device sent', (tester) async {
    server.isLicensed = true;
    await open(tester, signedIn: true);
    nearby.onArrival!(gift);
    await tester.pumpAndSettle();
    expect(find.text('Continue with gift.snbt?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Open'));
    await until(tester, find.textContaining('hello'));
    expect(find.text('Continue with gift.snbt?'), findsNothing);
    expect(find.textContaining('gift.snbt'), findsWidgets);
    expect(find.textContaining('hello'), findsWidgets);
    await close(tester);
  });

  testWidgets('keeps a file in iCloud', (tester) async {
    server.isLicensed = true;
    // Without one, it goes on looking, and the page never settles.
    nearby.found.add(peer);
    icloud
      ..has = true
      ..stored['old.snbt'] = Uint8List.fromList('{a: 1}'.codeUnits);
    await open(tester, signedIn: true);
    await tap(tester, find.text('Open from iCloud'));
    await tester.tap(find.text('old.snbt'));
    await until(tester, find.byTooltip('Continue on another device'));
    expect(find.textContaining('old.snbt'), findsWidgets);
    await tap(tester, find.byTooltip('Continue on another device'));
    await tap(tester, find.text('Save to iCloud'));
    expect(find.text('Saved old.snbt to iCloud'), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 5));
    await close(tester);
  });

  for (final (name, size) in [('a phone', phone), ('a desktop', desktop)]) {
    testWidgets('announcements on $name', (tester) async {
      server.isLicensed = true;
      nearby.found.add(peer);
      final feed = FakeFeed()..add(1, title: 'Old');
      final notifier = FakeNotifier()..allowed = false;
      final notices = Notices(
        api: feed.api,
        store: MemoryVault(),
        notifier: notifier,
        now: tester.binding.clock.now,
      );
      await open(tester, size: size, signedIn: true, notices: notices);
      expect(find.text('Get notified of announcements?'), findsOneWidget);
      await tap(tester, find.widgetWithText(FilledButton, 'Notify me'));
      expect(find.text('Get notified of announcements?'), findsNothing);
      expect(notifier.watches, isTrue);

      feed.add(2, title: 'Fresh', link: 'https://example.com/more');
      await tester.pump(const Duration(minutes: 30));
      await tester.pumpAndSettle();
      expect(notifier.shown, [2]);
      await tap(tester, find.byTooltip('Menu'));
      expect(find.text('Announcements (1 new)'), findsOneWidget);
      await tap(tester, find.text('Announcements (1 new)'));
      expect(find.text('Old 1'), findsOneWidget);
      expect(find.text('Fresh 2'), findsOneWidget);
      expect(find.textContaining('New · News'), findsOneWidget);
      expect(find.text('Read more'), findsOneWidget);
      expect(notices.unread, 0);
      await tap(tester, find.byType(Switch));
      expect(notifier.watches, isFalse);
      await tap(tester, find.byType(BackButton));

      // Tapping a notification leads there too, once.
      notifier.tap!();
      notifier.tap!();
      await tester.pumpAndSettle();
      expect(find.text('Fresh 2'), findsOneWidget);
      await tap(tester, find.byType(BackButton));
      expect(find.text('Open a file'), findsOneWidget);
      await close(tester);
    });
  }

  testWidgets('phones point to Atlantis, and to no place for donations', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    try {
      store.own(config.annualSubscription);
      await open(tester, size: phone, inStore: true, signedIn: true);
      expect(config.supportLinks, isEmpty);
      await tap(tester, find.byTooltip('Menu'));
      await tap(tester, find.text('Astara account'));
      expect(find.textContaining('atlantis.zontreck.com'), findsOneWidget);
      expect(find.text('AAAAA-BBBBB'), findsOneWidget);
      expect(find.textContaining('Patreon'), findsNothing);
      expect(find.textContaining('Ko-fi'), findsNothing);
      await tap(tester, find.text('Delete account'));
      expect(find.textContaining('Your subscription goes on'), findsOneWidget);
      await close(tester);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('a Mac says when the license is missing, and tries again', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    try {
      server.failsPurchases = true;
      store.own(config.monthlySubscription);
      await open(tester, inStore: true, signedIn: true);
      await tap(tester, find.byTooltip('Menu'));
      await tap(tester, find.text('Astara account'));
      expect(find.textContaining('isn’t ready'), findsOneWidget);
      server.failsPurchases = false;
      await tap(tester, find.text('Try again'));
      expect(find.textContaining('isn’t ready'), findsNothing);
      expect(find.text('AAAAA-BBBBB'), findsOneWidget);
      await close(tester);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('computers show where to support us', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      server.isLicensed = true;
      await open(tester, signedIn: true);
      await tap(tester, find.byTooltip('Menu'));
      await tap(tester, find.text('Astara account'));
      expect(find.text('Patreon'), findsOneWidget);
      expect(find.text('Ko-fi'), findsOneWidget);
      await tap(tester, find.text('Privacy'));
      expect(find.text('Your files'), findsOneWidget);
      await close(tester);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
