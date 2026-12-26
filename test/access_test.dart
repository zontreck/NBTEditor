import 'package:flutter_test/flutter_test.dart';
import 'package:nbteditor/astara/access.dart';
import 'package:nbteditor/astara/api.dart';
import 'package:nbteditor/astara/config.dart';
import 'package:nbteditor/astara/device.dart';
import 'package:nbteditor/astara/ticket.dart';
import 'package:nbteditor/astara/vault.dart';

import 'fake_atlantis.dart';

void main() {
  final start = DateTime.utc(2026);
  late FakeAtlantis server;
  late MemoryVault vault;
  late FakeSubscriptions store;
  late DateTime time;

  setUp(() {
    time = start;
    server = FakeAtlantis()..now = () => time;
    vault = MemoryVault();
    store = FakeSubscriptions();
  });

  Access access({bool inStore = false, AstaraApi? api}) => Access(
    api: api ?? server.api,
    vault: vault,
    version: '1.0.0',
    product: desktopProduct,
    platform: 'linux',
    licenseKey: '',
    deviceId: () async => 'this-device',
    subscriptions: inStore ? store : null,
    now: () => time,
  );

  test('is locked until somebody with a license signs in', () async {
    server.isLicensed = true;
    final a = access();
    await a.start();
    expect(a.state, AccessState.locked);
    await expectLater(
      a.signIn('tara', 'wrong'),
      throwsA(
        isA<AstaraException>().having(
          (e) => e.message,
          'message',
          'Wrong username or password.',
        ),
      ),
    );
    await a.signIn('tara', 'secret');
    expect(a.state, AccessState.licensed);
    expect(a.account!.username, 'tara');
    expect(a.nearbyKey, hasLength(32));
    await a.signOut();
    expect(a.state, AccessState.locked);
    expect(a.nearbyKey, isNull);
    expect(vault.values.keys, ['license-key']);
  });

  test('stays signed in, and renews the sign-in', () async {
    server.isLicensed = true;
    await access().signIn('tara', 'secret');
    final again = access(api: server.newApi());
    await again.start();
    expect(again.state, AccessState.licensed);
    server.expireAccess();
    await again.check();
    expect(again.state, AccessState.licensed);
    expect(vault.values['session'], 'refresh-3');
  });

  test('a license key unlocks it', () async {
    final a = access();
    await a.signIn('tara', 'secret');
    expect(a.state, AccessState.locked);
    await expectLater(a.redeem('BAD'), throwsA(isA<AstaraException>()));
    await a.redeem('GOOD');
    expect(a.state, AccessState.licensed);
  });

  test('starts offline for as long as the server allowed', () async {
    server
      ..isLicensed = true
      ..offlineHours = 48;
    await access().signIn('tara', 'secret');
    server.isDown = true;
    time = start.add(const Duration(hours: 47));
    var a = access(api: server.newApi());
    await a.start();
    expect(a.state, AccessState.licensed);
    time = start.add(const Duration(hours: 49));
    a = access(api: server.newApi());
    await a.start();
    expect(a.state, AccessState.locked);
    expect(a.notice, contains('can’t be reached'));
  });

  test('believes only tickets with the right signature', () async {
    final ticket = await server.ticket(desktopProduct);
    final key = await server.publicKey;
    expect((await LaunchTicket.verify(ticket, key))!.username, 'tara');
    final other = await server.ticket(mobileProduct);
    final mixed = [
      ...other.split('.').take(2),
      ticket.split('.').last,
    ].join('.');
    expect(await LaunchTicket.verify(mixed, key), isNull);
    expect(await LaunchTicket.verify('x.y.z', key), isNull);
  });

  test('a subscription works without an account, and offline', () async {
    server.isDown = true;
    store.own(annualSubscription);
    final a = access(inStore: true);
    await a.start();
    expect(a.state, AccessState.licensed);
    expect(a.desktopKey, isNull);
  });

  test('a subscription gives the account its desktop key', () async {
    final a = access(inStore: true);
    await a.signIn('tara', 'secret');
    expect(a.state, AccessState.locked);
    store.own(monthlySubscription);
    await a.check();
    expect(a.state, AccessState.licensed);
    expect(server.purchases, contains('proof of $monthlySubscription'));
    expect(a.desktopKey, 'AAAAA-BBBBB');
  });

  test('deleting the account signs out', () async {
    final a = access();
    await a.signIn('tara', 'secret');
    await expectLater(a.deleteAccount('no'), throwsA(isA<AstaraException>()));
    expect(a.account, isNotNull);
    await a.deleteAccount('secret');
    expect(server.accountExists, isFalse);
    expect(a.account, isNull);
  });

  test('a new account does not start the demo over', () async {
    server.usedDevices.add('this-device');
    final a = access();
    await a.signIn('tara', 'secret');
    await a.startDemo();
    expect(a.state, AccessState.locked);
    expect(a.demoOver, isTrue);
    expect(a.notice, 'The demo has been used up on this device.');
  });

  test('the device is only told in a scrambled form', () async {
    final hash = await Device.hashId('ABC-123');
    expect(hash, matches(RegExp(r'^[0-9a-f]{64}$')));
    expect(await Device.hashId('ABC-123'), hash);
    expect(await Device.hashId('ABC-124'), isNot(hash));
  });

  group('the demo', () {
    /// Starts one, on the test's own clock.
    Future<Access> begin(WidgetTester tester) async {
      server.now = tester.binding.clock.now;
      final a = Access(
        api: server.api,
        vault: vault,
        version: '1.0.0',
        product: desktopProduct,
        platform: 'linux',
        licenseKey: '',
        deviceId: () async => 'this-device',
        now: server.now,
      );
      addTearDown(a.dispose);
      await tester.finish(a.signIn('tara', 'secret'));
      expect(a.state, AccessState.locked);
      await tester.finish(a.startDemo());
      return a;
    }

    Future<void> pass(WidgetTester tester, int seconds) async {
      for (var i = 0; i < seconds; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
    }

    testWidgets('lasts for as long as the server says', (tester) async {
      final a = await begin(tester);
      expect(a.state, AccessState.demo);
      expect(a.demoLeft.inSeconds, closeTo(1800, 2));
      await pass(tester, 600);
      expect(a.state, AccessState.demo);
      expect(a.demoLeft.inSeconds, closeTo(1200, 2));
      await pass(tester, 1190);
      expect(a.state, AccessState.demo);
      await pass(tester, 20);
      expect(a.state, AccessState.locked);
      expect(a.demoOver, isTrue);
      expect(server.demoUsed, 1800);
    });

    testWidgets('stops without a connection, but can go on later', (
      tester,
    ) async {
      final a = await begin(tester);
      server.isDown = true;
      await pass(tester, 55);
      expect(a.state, AccessState.demo);
      await pass(tester, 15);
      expect(a.state, AccessState.locked);
      expect(a.demoOver, isFalse);
      server.isDown = false;
    });

    testWidgets('goes on when a check finds no license', (tester) async {
      final a = await begin(tester);
      await tester.finish(a.check());
      expect(a.state, AccessState.demo);
    });
  });
}
