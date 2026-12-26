import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:libac_dart/nbt/NbtDocument.dart';
import 'package:libac_dart/nbt/SnbtIo.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nbteditor/example.dart';
import 'package:nbteditor/main.dart';
import 'package:nbteditor/model/editor_model.dart';
import 'package:nbteditor/ui/folder_view.dart';
import 'package:nbteditor/ui/home_page.dart';
import 'package:nbteditor/ui/tree_view.dart';

const wide = Size(1200, 800);
const phone = Size(360, 700);

void main() {
  Future<EditorModel> open(
    WidgetTester tester,
    Size size, [
    String snbt = exampleSnbt,
  ]) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const NbtEditorApp(splash: false));
    final model = EditorModel(
      NbtDocument(SnbtIo.readFromString(snbt), NbtFormat.java),
      fileName: 'test.dat',
    );
    tester.state<HomePageState>(find.byType(HomePage)).show(model);
    await tester.pumpAndSettle();
    return model;
  }

  String text(EditorModel model) =>
      SnbtIo.writeToString(model.root, pretty: false);

  Finder field(String label) => find.widgetWithText(TextField, label);

  Finder line(String text) => find.descendant(
    of: find.byType(TagTree),
    matching: find.textContaining(text),
  );

  testWidgets('starts with a welcome that leads to an example', (tester) async {
    for (final size in [wide, phone, const Size(320, 480)]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      await tester.pumpWidget(NbtEditorApp(key: UniqueKey(), splash: false));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Look around in an example'));
      await tester.tap(find.text('Look around in an example'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Alex'), findsWidgets);
    }
    addTearDown(tester.view.reset);
  });

  testWidgets('wide: edits a value and undoes it', (tester) async {
    final model = await open(tester, wide, '{a: 1, b: "x"}');
    expect(find.byType(TagTree), findsOneWidget);
    await tester.tap(line('a   1'));
    await tester.pumpAndSettle();
    await tester.enterText(field('Value'), '42');
    await tester.pumpAndSettle();
    expect(text(model), '{a: 42, b: "x"}');
    expect(line('a   42'), findsOneWidget);
    expect(find.text('Not saved'), findsOneWidget);

    await tester.enterText(field('Value'), '4.2');
    await tester.pumpAndSettle();
    expect(find.text('Enter a whole number'), findsOneWidget);
    expect(text(model), '{a: 42, b: "x"}');

    await tester.tap(find.byIcon(Icons.undo_rounded));
    await tester.pumpAndSettle();
    expect(text(model), '{a: 1, b: "x"}');
    expect(find.text('Not saved'), findsNothing);
  });

  testWidgets('wide: works with the keyboard', (tester) async {
    final model = await open(tester, wide, '{a: {x: 1}, b: 2}');
    Future<void> press(LogicalKeyboardKey key) async {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
    }

    await press(LogicalKeyboardKey.arrowDown);
    expect(model.selected.getKey(), 'a');
    await press(LogicalKeyboardKey.arrowRight);
    await press(LogicalKeyboardKey.arrowRight);
    expect(model.selected.getKey(), 'x');
    await press(LogicalKeyboardKey.enter);
    tester.testTextInput.enterText('7');
    await tester.pumpAndSettle();
    expect(text(model), '{a: {x: 7}, b: 2}');
    await press(LogicalKeyboardKey.escape);
    await press(LogicalKeyboardKey.arrowLeft);
    expect(model.selected.getKey(), 'a');
    await press(LogicalKeyboardKey.delete);
    expect(text(model), '{b: 2}');
  });

  testWidgets('typing in a field does not trigger the keys of the tree', (
    tester,
  ) async {
    final model = await open(tester, wide, '{a: "text"}');
    await tester.tap(line('a   '));
    await tester.pumpAndSettle();
    await tester.tap(field('Text'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    await tester.pumpAndSettle();
    expect(model.at0.getKey(), 'a');
  });

  testWidgets('folding: keeps its place, and clear of the status bar', (
    tester,
  ) async {
    // The screens of the iPhone Duo, which has the status bar on the right.
    const open_ = Size(951, 669), closed = Size(466, 678);
    void screen(Size size) {
      tester.view
        ..physicalSize = size
        ..padding = const FakeViewPadding(right: 84, bottom: 34);
    }

    final model = await open(tester, open_);
    screen(open_);
    await tester.pumpAndSettle();
    model.select(
      EditorModel.childrenOf(model.root)
          .firstWhere((tag) => tag.getKey() == 'Health'),
    );
    await tester.pumpAndSettle();
    expect(line('Health'), findsWidgets);
    expect(tester.getRect(field('Value')).right, lessThan(951 - 84));
    expect(tester.getRect(find.byTooltip('Menu')).right, lessThan(951 - 84));
    await tester.enterText(field('Value'), '7');

    screen(closed);
    await tester.pumpAndSettle();
    expect(find.byType(FolderView), findsOneWidget);
    expect(tester.getRect(find.byTooltip('Menu')).right, lessThan(466 - 84));
    expect(text(model), contains('Health: 7.0f'));

    screen(open_);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(field('Value')).controller!.text, '7.0');
  });

  testWidgets('adds a tag', (tester) async {
    for (final size in [wide, phone]) {
      final model = await open(tester, size, '{a: 1}');
      await tester.tap(
        size == wide
            ? find.widgetWithText(FilledButton, 'Add tag')
            : find.byType(FloatingActionButton),
      );
      await tester.pumpAndSettle();
      await tester.enterText(field('Name'), 'a');
      await tester.tap(find.widgetWithText(ChoiceChip, 'Long'));
      await tester.pumpAndSettle();
      await tester.enterText(field('Value'), '9223372036854775807');
      await tester.tap(find.widgetWithText(FilledButton, 'Add'));
      await tester.pumpAndSettle();
      expect(find.textContaining('already'), findsOneWidget);
      await tester.enterText(field('Name'), 'big');
      await tester.tap(find.widgetWithText(FilledButton, 'Add'));
      await tester.pumpAndSettle();
      expect(text(model), '{a: 1, big: 9223372036854775807L}');
    }
  });

  testWidgets('phone: goes into folders and back', (tester) async {
    final model = await open(tester, phone);
    expect(find.byType(FolderView), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Inventory'),
      200,
      scrollable: find
          .descendant(
            of: find.byType(ListView),
            matching: find.byType(Scrollable),
          )
          .last,
    );
    await tester.tap(find.text('Inventory'));
    await tester.pumpAndSettle();
    expect(model.folder.getKey(), 'Inventory');
    await tester.tap(find.text('Entry 0'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(model.folder.getKey(), 'Inventory');
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(model.folder, model.root);
  });

  testWidgets('phone: edits a value in a sheet', (tester) async {
    final model = await open(tester, phone, '{a: 1b, b: "x"}');
    await tester.tap(find.text('a'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(text(model), '{a: 0b, b: "x"}');
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.text('Done'), findsNothing);
  });

  testWidgets('edits the numbers of an array', (tester) async {
    for (final size in [wide, phone]) {
      final model = await open(tester, size, '{n: [L; 1, 2, 3]}');
      await tester.tap(size == wide ? line('n   ') : find.text('n'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), null);
      await tester.enterText(
        find.byWidgetPredicate(
          (widget) => widget is TextField && widget.controller?.text == '2',
        ),
        '9223372036854775807',
      );
      await tester.pumpAndSettle();
      expect(text(model), contains('9223372036854775807'));
    }
  });

  testWidgets('searches', (tester) async {
    for (final size in [wide, phone]) {
      final model = await open(tester, size);
      if (size == phone) {
        await tester.tap(find.byTooltip('Search'));
        await tester.pumpAndSettle();
      }
      await tester.enterText(
        find.widgetWithText(TextField, 'Search names and values'),
        'diamond',
      );
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(model.selected.getValue(), contains('diamond'));
      if (size == phone) expect(find.text('Done'), findsOneWidget);
    }
  });

  testWidgets('edits as text', (tester) async {
    final model = await open(tester, wide, '{a: 1}');
    await tester.tap(find.text('Edit as text'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '{a: 1');
    // The text is checked after a pause in typing.
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('line 1'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, '{a: [1, 2]}');
    await tester.pumpAndSettle();
    await tester.tap(find.byType(FilledButton).last);
    await tester.pumpAndSettle();
    expect(text(model), '{a: [1, 2]}');
  });

  testWidgets('asks before changes are lost', (tester) async {
    final model = await open(tester, wide, '{a: 1}');
    model.setValue(model.at0, 2);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Save your changes'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(line('a   2'), findsOneWidget);
  });

  testWidgets('the compression can be chosen', (tester) async {
    for (final size in [wide, phone]) {
      final model = await open(tester, size);
      Future<void> choose(List<String> labels) async {
        await tester.tap(find.byTooltip('Menu'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('File format…'));
        await tester.pumpAndSettle();
        for (final label in [...labels, 'Use this']) {
          await tester.ensureVisible(find.text(label));
          await tester.tap(find.text(label));
          await tester.pumpAndSettle();
        }
      }

      await choose(['None']);
      expect(model.format, const NbtFormat(NbtEncoding.java));
      // Nothing is usual for Bedrock.
      await choose(['Bedrock NBT']);
      expect(model.format, const NbtFormat(NbtEncoding.bedrock));
      await choose(['ZLib']);
      expect(model.format.compression, NbtCompression.zlib);
      await choose(['Stringified NBT (SNBT)']);
      expect(model.format, NbtFormat.snbt);
      await choose(['NBT']);
      expect(model.format, NbtFormat.java);
    }
  });

  testWidgets('menus fit', (tester) async {
    for (final size in [wide, phone]) {
      await open(tester, size);
      await tester.tap(find.byTooltip('Menu'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('File format…'));
      await tester.pumpAndSettle();
      for (final name in ['NBT', 'Bedrock NBT', 'Stringified NBT (SNBT)']) {
        expect(find.text(name), findsOneWidget);
      }
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      if (size == phone) {
        await tester.tap(find.byTooltip('More').first);
        await tester.pumpAndSettle();
        expect(find.text('Duplicate'), findsOneWidget);
        await tester.tapAt(const Offset(2, 2));
        await tester.pumpAndSettle();
      }
    }
  });
}

extension on EditorModel {
  dynamic get at0 => EditorModel.childrenOf(root).first;
}
