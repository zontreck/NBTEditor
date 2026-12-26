// ignore_for_file: invalid_use_of_visible_for_testing_member
// The app, set up for one picture for the app stores. store-screenshots.sh
// next to this starts it once for each. Nothing here is part of the app: it
// talks to a pretend server, and the devices nearby are made up.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:libac_dart/nbt/SnbtIo.dart';
import 'package:libac_dart/nbt/Tag.dart';
import 'package:libac_dart/nbt/impl/CompoundTag.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nbteditor/astara/access.dart';
import 'package:nbteditor/astara/config.dart';
import 'package:nbteditor/astara/device.dart';
import 'package:nbteditor/astara/nearby.dart';
import 'package:nbteditor/astara/services.dart';
import 'package:nbteditor/astara/store.dart';
import 'package:nbteditor/astara/sync.dart';
import 'package:nbteditor/astara/vault.dart';
import 'package:nbteditor/example.dart';
import 'package:libac_dart/nbt/NbtDocument.dart';
import 'package:nbteditor/main.dart';
import 'package:nbteditor/model/editor_model.dart';
import 'package:nbteditor/ui/folder_view.dart';
import 'package:nbteditor/ui/home_page.dart';
import 'package:nbteditor/ui/snbt_page.dart';
import 'package:nbteditor/ui/transfer.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../test/fake_atlantis.dart';

class _Nearby extends Nearby {
  _Nearby()
    : super(deviceName: 'x', platform: 'ios', isLicensed: () async => true);
  @override
  List<Peer> get peers => const [
    Peer(
      id: 'a',
      name: 'Desk computer',
      platform: 'windows',
      addresses: [],
      port: 1,
    ),
    Peer(id: 'b', name: 'Laptop', platform: 'macos', addresses: [], port: 1),
    Peer(
      id: 'c',
      name: 'Old phone',
      platform: 'android',
      addresses: [],
      port: 1,
    ),
  ];
  @override
  Future<void> start(List<int> secret) async {}
}

class _ICloud extends ICloud {
  const _ICloud();
  @override
  Future<bool> isAvailable() async => Platform.isIOS || Platform.isMacOS;
}

/// With the prices in the US, as they are in the stores.
class _Subscriptions extends FakeSubscriptions {
  @override
  Future<List<Offer>> offers() async => const [
    Offer(annualSubscription, r'$24.99'),
    Offer(monthlySubscription, r'$2.99'),
  ];
}

final _app = GlobalKey();

T _find<T extends Widget>(bool Function(T widget) test) =>
    _element<T>(test).widget as T;

Element _element<T extends Widget>(bool Function(T widget) test) {
  Element? found;
  void visit(Element element) {
    if (found != null) return;
    final widget = element.widget;
    if (widget is T && test(widget)) {
      found = element;
    } else {
      element.visitChildren(visit);
    }
  }

  _app.currentContext!.visitChildElements(visit);
  return found!;
}

Future<void> _settle() =>
    Future<void>.delayed(const Duration(milliseconds: 900));

/// On a Mac the app prints its own window, without the title bar, so that nobody
/// has to record the screen. One line, for the script to read.
Future<void> _print() async {
  await _settle();
  final view = WidgetsBinding.instance.renderViews.first;
  final image = await (view.debugLayer! as OffsetLayer).toImage(
    Offset.zero & (view.size * view.flutterView.devicePixelRatio),
    pixelRatio: 2 / view.flutterView.devicePixelRatio,
  );
  final png = await image.toByteData(format: ui.ImageByteFormat.png);
  stdout.writeln('PICTURE ${base64.encode(png!.buffer.asUint8List())}');
  await stdout.flush();
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (!Platform.isMacOS) return _show();
  // It shares its settings with the real app on this Mac.
  final settings = SharedPreferencesAsync();
  final theme = await settings.getString('theme');
  try {
    await _show();
    await _print();
  } catch (error) {
    stderr.writeln('NO PICTURE: $error');
  } finally {
    theme == null
        ? await settings.remove('theme')
        : await settings.setString('theme', theme);
  }
  exit(0);
}

Future<void> _show() async {
  final route = WidgetsBinding.instance.platformDispatcher.defaultRouteName;
  // iOS takes arguments of an app as preferences.
  final scene = Platform.isMacOS
      ? Platform.environment['SCENE'] ?? '1-tree'
      : Platform.isIOS
      ? await SharedPreferencesAsync().getString('scene') ?? '1-tree'
      : (route.length > 1 ? route.substring(1) : '1-tree');
  await SharedPreferencesAsync().setString(
    'theme',
    scene.contains('dark') ? 'dark' : 'light',
  );

  final server = FakeAtlantis()
    ..isLicensed = !scene.contains('subscribe')
    ..now = DateTime.now;
  final access = Access(
    api: server.api,
    vault: MemoryVault(),
    version: '1.0.0',
    licenseKey: '',
    deviceId: () async => '',
    subscriptions: isStoreEdition ? _Subscriptions() : null,
  );
  final services = AstaraServices(
    access: access,
    sync: AstaraSync(server.api, deviceName: 'x'),
    nearby: _Nearby(),
    icloud: const _ICloud(),
  );
  await access.start();
  await access.signIn('tara', 'secret');
  await services.refreshICloud();
  runApp(
    NbtEditorApp(key: _app, splash: false, services: Future.value(services)),
  );
  await _settle();

  final page =
      (_element<HomePage>((_) => true) as StatefulElement).state
          as HomePageState;
  if (scene.contains('welcome') || scene.contains('subscribe')) return;
  final root = SnbtIo.readFromString(exampleSnbt) as CompoundTag;
  final model = EditorModel(
    NbtDocument(root, NbtFormat.java),
    fileName: 'player.dat',
  );
  page.show(model);
  await _settle();
  if (!page.mounted) return;
  final wide = MediaQuery.sizeOf(page.context).width >= wideWidth;
  Tag tag(String name) => root.get(name)!;

  model.setExpanded(tag('abilities'), true);
  model.setAllExpanded(tag('Inventory'), true);
  if (wide) model.select(tag('Health'));
  if (scene.contains('value')) {
    if (wide) {
      model.select(tag('recentBiomes'));
    } else {
      // Without the keyboard, which would hide half of it.
      unawaited(
        editTag(_element<FolderView>((_) => true), model, tag('Health')),
      );
      await _settle();
      FocusManager.instance.primaryFocus?.unfocus();
      await SystemChannels.textInput.invokeMethod<void>('TextInput.hide');
    }
  } else if (scene.contains('search')) {
    if (!wide) {
      _find<IconButton>((w) => w.tooltip == 'Search').onPressed!();
      await _settle();
    }
    final field = _find<TextField>(
      (w) => w.decoration?.hintText?.startsWith('Search') ?? false,
    );
    if (wide) field.onTap!();
    field.controller!.text = 'minecraft';
    field.onChanged!('minecraft');
    await _settle();
    FocusManager.instance.primaryFocus?.unfocus();
  } else if (scene.contains('text')) {
    unawaited(
      Navigator.push(
        page.context,
        MaterialPageRoute<void>(
          builder: (_) => SnbtPage(model: model, tag: root),
        ),
      ),
    );
    await _settle();
    FocusManager.instance.primaryFocus?.unfocus();
  } else if (scene.contains('devices')) {
    unawaited(
      Navigator.push(
        page.context,
        MaterialPageRoute<void>(
          builder: (_) => TransferPage(
            services: services,
            model: model,
            encode: () => null,
            onAccount: () {},
            onICloud: () async => false,
          ),
        ),
      ),
    );
  }
}
