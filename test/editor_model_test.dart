import 'dart:io';

import 'package:fixnum/fixnum.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:libac_dart/nbt/NbtDocument.dart';
import 'package:libac_dart/nbt/SnbtIo.dart';
import 'package:libac_dart/nbt/Tag.dart';
import 'package:libac_dart/nbt/impl/CompoundTag.dart';
import 'package:libac_dart/nbt/impl/ListTag.dart';
import 'package:nbteditor/example.dart';
import 'package:nbteditor/files/documents.dart';
import 'package:nbteditor/model/editor_model.dart';
import 'package:nbteditor/model/nbt_path.dart';
import 'package:nbteditor/model/tag_values.dart';
import 'package:nbteditor/version.dart';

EditorModel open(String snbt) =>
    EditorModel(NbtDocument(SnbtIo.readFromString(snbt), NbtFormat.java));

extension on EditorModel {
  String get text => SnbtIo.writeToString(root, pretty: false);
  Tag at(String path) => NbtPath.find(root, NbtPath.parse(path))!;
}

void main() {
  test('the version is the one in pubspec.yaml', () {
    final version = RegExp(
      r'^version: (.*)\+\d+$',
      multiLine: true,
    ).firstMatch(File('pubspec.yaml').readAsStringSync())![1];
    expect(appVersion, version);
  });

  test('every kind of change is undone and redone', () {
    final model = open('{a: 1b, b: "x", list: [1, 2, 3], c: {d: [I; 1, 2]}}');
    final states = [model.text];
    void step(void Function() change) {
      change();
      expect(model.text, isNot(states.last));
      states.add(model.text);
    }

    step(() => model.setValue(model.at('a'), 5));
    step(() => model.rename(model.at('b'), 'z'));
    step(() => model.setValue(model.at('z'), 'y'));
    step(() => model.insert(model.root, CompoundTag(), name: 'a'));
    step(() => model.delete(model.at('list[1]')));
    step(() => model.move(model.at('list[0]'), 1));
    step(() => model.duplicate(model.at('c')));
    step(() => model.setArrayNumber(model.at('c.d'), 0, 7));
    step(() => model.insertArrayNumber(model.at('c.d'), 1, 8));
    step(() => model.removeArrayNumber(model.at('c.d'), 0));
    step(() => model.setArray(model.at('c.d'), [1, 2, 3, 4]));
    step(() => model.convert(model.at('a'), TagType.Int));
    step(() => model.replace(model.at('c'), SnbtIo.readFromString('{n: 1}')));
    step(() => model.setValue(model.at('c.n'), 2));
    step(() => model.replace(model.root, SnbtIo.readFromString('{new: 1}')));
    step(() => model.delete(model.at('new')));

    for (final state in states.reversed.skip(1)) {
      model.undo();
      expect(model.text, state);
      expect(model.isInDocument(model.selected), true);
    }
    expect(model.canUndo, false);
    expect(model.isDirty, false);
    for (final state in states.skip(1)) {
      model.redo();
      expect(model.text, state);
    }
    expect(model.canRedo, false);
  });

  test('a long mix of changes can all be undone', () {
    final model = open(exampleSnbt);
    final start = model.text;
    for (var i = 0; i < 500; i++) {
      final tags = <Tag>[];
      void visit(Tag tag) {
        tags.add(tag);
        EditorModel.childrenOf(tag).forEach(visit);
      }

      visit(model.root);
      final tag = tags[i * 31 % tags.length];
      switch (i % 7) {
        case 0:
          model.delete(tag);
        case 1:
          model.duplicate(tag);
        case 2:
          model.move(tag, i.isEven ? 1 : -1);
        case 3:
          if (tag.getParent is! ListTag) model.rename(tag, 'n$i');
        case 4:
          final types = model.conversions(tag);
          if (types.isNotEmpty) model.convert(tag, types.first);
        case 5:
          model.replace(tag, tag.copy());
        case 6:
          model.undo();
      }
    }
    final end = model.text;
    while (model.canUndo) {
      model.undo();
    }
    expect(model.text, start);
    while (model.canRedo) {
      model.redo();
    }
    expect(model.text, end);
  });

  test('typing is one change until the field is left', () {
    final model = open('{a: 1}');
    model.setValue(model.at('a'), 12, key: 'typing');
    model.setValue(model.at('a'), 123, key: 'typing');
    model.setValue(model.at('a'), 5, key: 'again');
    model.undo();
    expect(model.text, '{a: 123}');
    model.undo();
    expect(model.text, '{a: 1}');
    expect(model.canUndo, false);
    model.redo();
    expect(model.text, '{a: 123}');
  });

  test('knows whether there is something to save', () {
    final model = open('{a: 1}');
    model.setValue(model.at('a'), 2, key: 'typing');
    expect(model.isDirty, true);
    model.markSaved();
    expect(model.isDirty, false);
    // Going on typing in the same field after saving.
    model.setValue(model.at('a'), 23, key: 'typing');
    expect(model.isDirty, true);
    model.undo();
    expect(model.isDirty, false);
    model.undo();
    expect(model.isDirty, true);
    // The saved state can't be reached any more.
    model.setValue(model.at('a'), 9);
    model.undo();
    expect(model.isDirty, true);
    model.markSaved();
    model.format = NbtFormat.snbt;
    expect(model.isDirty, true);
  });

  test('names stay unique', () {
    final model = open('{a: 1, "a 2": 2}');
    model.duplicate(model.at('a'));
    expect(model.text, '{a: 1, "a 3": 1, "a 2": 2}');
    expect(model.rename(model.at('a'), 'a 2'), contains('already'));
    expect(model.rename(model.at('a'), 'a'), null);
  });

  test('copies and pastes', () {
    final model = open('{a: {x: 1}, list: [1], b: 2}');
    final text = model.copy(model.at('a'));
    expect(model.paste(model.root, text), null);
    expect((model.root as CompoundTag).containsKey('a 2'), true);
    expect(model.paste(model.at('list'), text), contains('only hold Int'));
    expect(model.paste(model.at('list[0]'), '5'), null);
    expect(model.text, contains('list: [1, 5]'));
    expect(model.paste(model.root, '}{'), contains('not SNBT'));
    expect(model.paste(model.root, 'speed: 5'), null);
    expect(model.at('speed').asInt(), 5);
  });

  test('converts only without a loss', () {
    TagType? types(String value, TagType to) =>
        convertTag(SnbtIo.readValueFromString(value), to)?.getTagType();
    expect(types('5', TagType.Byte), TagType.Byte);
    expect(types('300', TagType.Byte), null);
    expect(types('5.0d', TagType.Int), TagType.Int);
    expect(types('5.5d', TagType.Int), null);
    expect(types('0.4931287132182315d', TagType.Float), null);
    expect(types('9007199254740993L', TagType.Double), null);
    expect(types('9007199254740993L', TagType.String), TagType.String);
    expect(types('"12"', TagType.Long), TagType.Long);
    expect(types('"twelve"', TagType.Long), null);
    expect(types('[1, 2]', TagType.IntArray), TagType.IntArray);
    expect(types('[1, 300]', TagType.ByteArray), null);
    expect(types('[L; 5L]', TagType.List), TagType.List);
    expect(types('{}', TagType.List), null);
  });

  test('checks what is typed', () {
    expect(parseValue(TagType.Byte, '128').error, contains('127'));
    expect(parseValue(TagType.Byte, ' -128 ').value, -128);
    expect(parseValue(TagType.Int, '1.5').error, contains('whole'));
    expect(
      parseValue(TagType.Long, '9223372036854775807').value,
      Int64.MAX_VALUE,
    );
    expect(parseValue(TagType.Long, '9223372036854775808').error, isNotNull);
    expect(parseValue(TagType.Float, '1e39').error, contains('large'));
    expect(parseValue(TagType.String, 'é' * 40000).error, contains('long'));
  });

  test('paths lead back to the tag', () {
    final model = open(r'{a: {"b.c": [[1, 2]], "q\"": 1, "": 3}}');
    void visit(Tag tag) {
      final path = NbtPath.of(tag);
      expect(identical(model.at(path), tag), true, reason: path);
      EditorModel.childrenOf(tag).forEach(visit);
    }

    visit(model.root);
    expect(NbtPath.of(model.at('a."b.c"[0][1]')), 'a."b.c"[0][1]');
  });

  test('searches names, values and UUIDs', () {
    final model = open(exampleSnbt);
    expect(model.search('DIAMOND').single.getKey(), 'id');
    expect(model.search('health').single.getKey(), 'Health');
    expect(model.search('f81d4fae').single.getKey(), 'UUID');
    expect(model.search('  '), isEmpty);
  });

  test('describes', () {
    final model = open(exampleSnbt);
    expect(describe(model.at('Inventory[1]')), 'minecraft:torch · 3 tags');
    expect(describe(model.at('Pos')), '128.5, 71.0, -342.25');
    expect(describe(model.at('Inventory')), '3 Compounds');
    expect(describe(model.at('UUID')), startsWith('UUID f81d4fae'));
    expect(grouped(1234567), '1,234,567');
  });

  test('formats have the names they are offered by', () {
    expect(formatName(NbtFormat.java), 'NBT, GZip');
    expect(formatName(const NbtFormat(NbtEncoding.java)), 'NBT');
    expect(formatName(const NbtFormat(NbtEncoding.bedrock)), 'Bedrock NBT');
    expect(formatName(NbtFormat.snbt), 'SNBT');
  });

  test('file names follow the format', () {
    expect(fileNameFor('level.dat', NbtFormat.snbt), 'level.snbt');
    expect(fileNameFor('level.dat', NbtFormat.java), 'level.dat');
    expect(fileNameFor('a.snbt', NbtFormat.java), 'a.nbt');
    expect(fileNameFor('level', NbtFormat.java), 'level');
  });
}
