import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:nbteditor/astara/api.dart';
import 'package:nbteditor/astara/arrival.dart';
import 'package:nbteditor/astara/channel.dart';
import 'package:nbteditor/astara/nearby.dart';
import 'package:nbteditor/astara/sync.dart';

import 'fake_atlantis.dart';

/// Bytes that can't be compressed, but are always the same.
Uint8List noise(int length) {
  var state = 1;
  return Uint8List.fromList([
    for (var i = 0; i < length; i++)
      (state = (state * 1103515245 + 12345) & 0x7fffffff) >> 16 & 0xff,
  ]);
}

void main() {
  final secret = List.filled(32, 1), other = List.filled(32, 2);

  group('Astara Sync', () {
    late FakeAtlantis server;
    late AstaraSync phone, computer;
    setUp(() async {
      server = FakeAtlantis();
      await server.api.signIn('tara', 'secret');
      phone = AstaraSync(server.api, deviceName: 'Phone');
      computer = AstaraSync(server.api, deviceName: 'Computer');
    });

    test('takes a document to the other devices, once', () async {
      final bytes = noise(600000);
      await phone.send('level.dat', bytes);
      expect(server.items.length, 4);
      expect(await phone.look(), isEmpty);
      final arrival = (await computer.look()).single;
      expect((arrival.name, arrival.from), ('level.dat', 'Phone'));
      expect((await arrival.load()).bytes, bytes);
      expect(await computer.look(), isEmpty);
    });

    test('takes an empty one', () async {
      await phone.send('a.snbt', Uint8List(0));
      expect((await (await computer.look()).single.load()).bytes, isEmpty);
    });

    test('says what is too large, or gone', () async {
      await expectLater(
        phone.send('big', noise(5000000)),
        throwsA(isA<AstaraException>().having((e) => e.code, '', 'too_large')),
      );
      await phone.send('a', noise(10));
      final arrival = (await computer.look()).single;
      server.items.clear();
      await expectLater(
        arrival.load(),
        throwsA(isA<AstaraException>().having((e) => e.code, '', 'gone')),
      );
    });

    test('ignores what it does not understand', () async {
      server.items['t.0123456789abcdef'] = utf8.encode('nonsense');
      server.items['t.0123456789abcdee'] = jsonBytes({'v': 2});
      server.items['something'] = Uint8List(3);
      expect(await computer.look(), isEmpty);
    });
  });

  group('A secure channel', () {
    late ServerSocket listener;
    setUp(() async {
      listener = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    });
    tearDown(() => listener.close());

    Future<Socket> connect([int? port]) =>
        Socket.connect(InternetAddress.loopbackIPv4, port ?? listener.port);

    test('takes messages of any size both ways', () async {
      final answer = listener.first.then(
        (s) => SecureChannel.answer(s, secret),
      );
      final a = await SecureChannel.call(await connect(), secret);
      final b = await answer;
      final large = noise(200000);
      final got = b.receive(limit: 200000);
      await a.send(large);
      expect(await got, large);
      await b.send(Uint8List(0));
      expect(await a.receive(limit: 0), isEmpty);
      await a.send(noise(11));
      await expectLater(b.receive(limit: 10), throwsA(isA<ChannelException>()));
      await a.close();
      await b.close();
    });

    test('refuses whoever has another secret', () async {
      final answer = listener.first.then((s) => SecureChannel.answer(s, other));
      final refused = expectLater(answer, throwsA(isA<ChannelException>()));
      await expectLater(
        SecureChannel.call(await connect(), secret),
        throwsA(isA<ChannelException>()),
      );
      await refused;
    });

    test('hides what is said, and notices changes to it', () async {
      // Somebody in between, who changes the last message.
      final between = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final seen = BytesBuilder();
      var change = false;
      between.listen((caller) async {
        final onward = await connect();
        caller.listen(
          (data) {
            seen.add(data);
            final copy = Uint8List.fromList(data);
            if (change) copy.last ^= 1;
            onward.add(copy);
          },
          onDone: onward.destroy,
          onError: (_) {},
        );
        onward.listen(caller.add, onDone: caller.destroy, onError: (_) {});
      });
      final answer = listener.first.then(
        (s) => SecureChannel.answer(s, secret),
      );
      final a = await SecureChannel.call(await connect(between.port), secret);
      final b = await answer;
      await a.send(utf8.encode('something private'));
      expect(utf8.decode(await b.receive(limit: 100)), 'something private');
      expect(latin1.decode(seen.toBytes()), isNot(contains('private')));
      change = true;
      final got = expectLater(
        b.receive(limit: 100),
        throwsA(isA<ChannelException>()),
      );
      await a.send(utf8.encode('more'));
      await got;
      await a.close();
      await b.close();
      await between.close();
    });
  });

  group('Nearby', () {
    Nearby device(String name, {bool licensed = false}) {
      final device = Nearby(
        deviceName: name,
        platform: 'linux',
        isLicensed: () async => licensed,
        discover: false,
      );
      addTearDown(device.dispose);
      return device;
    }

    Peer peerOf(Nearby device) => Peer(
      id: device.id,
      name: device.deviceName,
      platform: device.platform,
      addresses: const ['127.0.0.1'],
      port: device.port,
    );

    test('sends a document straight to the other device', () async {
      final a = device('Phone'), b = device('Computer');
      await a.start(secret);
      await b.start(secret);
      final arrived = Completer<Arrival>();
      b.onArrival = arrived.complete;
      final bytes = noise(300000);
      await a.send(peerOf(b), '../level.dat', bytes);
      final parcel = await (await arrived.future).load();
      expect((parcel.name, parcel.from), ('level.dat', 'Phone'));
      expect(parcel.bytes, bytes);
    });

    test('refuses devices of other accounts', () async {
      final a = device('Phone'), b = device('Computer', licensed: true);
      await a.start(secret);
      await b.start(other);
      var arrived = false;
      b.onArrival = (_) => arrived = true;
      await expectLater(
        a.send(peerOf(b), 'a', Uint8List(1)),
        throwsA(isA<ChannelException>()),
      );
      expect(arrived, isFalse);
      expect(await a.askForLicense(peerOf(b)), isFalse);
    });

    test('finds out about a license on another device', () async {
      final computer = device('Computer');
      final phone = device('Phone', licensed: true);
      await computer.start(secret);
      await phone.start(secret);
      expect(await computer.askForLicense(peerOf(phone)), isTrue);
      expect(await phone.askForLicense(peerOf(computer)), isFalse);
      await phone.stop();
      expect(phone.isRunning, isFalse);
    });
  });

  test('tries the addresses that likely work first', () {
    expect(
      Nearby.inOrder([
        '::1',
        // An interface that no computer has.
        'fe80::1%nowhere0',
        '2600::1',
        '127.0.0.1',
        '10.0.0.2',
      ]),
      ['10.0.0.2', '2600::1', 'fe80::1%nowhere0', '::1', '127.0.0.1'],
    );
  });

  test('names from elsewhere are made safe', () {
    expect(Parcel.safeName(r'C:\a\..\level.dat'), 'level.dat');
    expect(Parcel.safeName('../..'), 'document.nbt');
    expect(Parcel.safeName('a\u0000:b'), 'a__b');
    expect(Parcel.safeDevice('  '), 'Another device');
  });

  test('unpacking stops at the limit', () async {
    final packed = pack(Uint8List(100000));
    expect(await unpack(packed), hasLength(100000));
    await expectLater(unpack(packed, limit: 1000), throwsFormatException);
  });
}
