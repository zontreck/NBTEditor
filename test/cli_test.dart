import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:libac_dart/nbt/NbtDocument.dart';
import 'package:libac_dart/nbt/SnbtIo.dart';
import 'package:nbteditor/cli.dart';

void main() {
  late Directory directory;
  late String file;

  void write(String snbt) => File(file).writeAsBytesSync(
    NbtDocument(SnbtIo.readFromString(snbt), NbtFormat.java).encode(),
  );

  setUp(() {
    directory = Directory.systemTemp.createTempSync('nbtcli');
    file = '${directory.path}/a.dat';
    write('{a: {"b c": 1b}, list: [1, 2, 3], s: "x"}');
  });
  tearDown(() => directory.deleteSync(recursive: true));

  Future<(int, String)> run(
    List<String> args, {
    Future<bool> Function(String path)? openEditor,
    String? Function(String question)? ask,
  }) async {
    final out = StringBuffer();
    final code = await runCli(
      args,
      out,
      out,
      openEditor: openEditor ?? (_) => fail('No editor should open'),
      ask: ask ?? (_) => fail('Nothing should be asked'),
    );
    return (code, out.toString().trim());
  }

  Future<void> ok(List<String> args) async {
    final (code, text) = await run(args);
    expect(code, 0, reason: '$args: $text');
  }

  Future<String> contents([String? path]) async =>
      (await run(['get', path ?? file, '--compact'])).$2;

  test('get', () async {
    expect(await contents(), '{a: {"b c": 1b}, list: [1, 2, 3], s: "x"}');
    expect(await run(['get', file, 'a."b c"']), (0, '1b'));
    expect(await run(['get', file, 'list[-1]']), (0, '3'));
    expect(await run(['get', file, 'list.1']), (0, '2'));
    expect(await run(['get', file, 'list.-1']), (0, '3'));
    expect((await run([file])).$2, startsWith('{\n'));
  });

  test('says what there is when a path leads nowhere', () async {
    expect(await run(['get', file, 'nope.x']), (
      1,
      'There is nothing at nope. There is: a, list, s',
    ));
    expect((await run(['get', file, 'list.7'])).$2, contains('3 entries'));
    expect((await run(['get', file, 's.x'])).$2, contains('s is a String'));
  });

  test('set keeps the type for plain numbers and text', () async {
    expect(await run(['set', file, 'a."b c"', '5']), (0, 'a."b c": 1b -> 5b'));
    await ok(['set', file, 'list.0', '-9']);
    await ok(['set', file, 's', '12 {not SNBT}']);
    expect(
      await contents(),
      '{a: {"b c": 5b}, list: [-9, 2, 3], s: "12 {not SNBT}"}',
    );
    final (code, text) = await run(['set', file, 'a."b c"', '300']);
    expect(code, 1);
    expect(text, contains('Byte'));
  });

  test('set makes new tags, and changes the type if told to', () async {
    await ok(['set', file, 'a.new', '1.5f']);
    await ok(['set', file, 'a."b c"', '7L']);
    await ok(['set', file, 's', '"quoted"']);
    expect(
      await contents(),
      '{a: {"b c": 7L, new: 1.5f}, list: [1, 2, 3], s: "quoted"}',
    );
    expect((await run(['set', file, 'x.y', '1'])).$1, 1);
    expect((await run(['set', file, 'list.9', '1'])).$1, 1);
  });

  test('add', () async {
    write('{list: [1b, 2b], empty: []}');
    expect(await run(['add', file, 'list', '3']), (0, 'list[2]: 3b'));
    await ok(['add', file, 'list[]', '4']);
    await ok(['add', file, 'empty', '"a"']);
    await ok(['add', file, 'empty', 'b']);
    await ok(['add', file, 'new', '{}']);
    expect(
      await contents(),
      '{list: [1b, 2b, 3b, 4b], empty: ["a", "b"], new: {}}',
    );
    expect((await run(['add', file, 'new', '1'])).$2, contains('Use set'));
    expect((await run(['add', file, 'list', '"x"'])).$2, contains('Byte'));
  });

  test('remove', () async {
    await ok(['remove', file, 'a']);
    await ok(['remove', file, 'list.-1']);
    expect(await contents(), '{list: [1, 2], s: "x"}');
  });

  test('keeps the format of the file', () async {
    await ok(['set', file, 's', 'y']);
    expect(
      NbtDocument.decode(File(file).readAsBytesSync()).format,
      NbtFormat.java,
    );
  });

  test('writes nothing when something is wrong', () async {
    final before = File(file).readAsBytesSync();
    for (final (args, code) in [
      (['set', file, 'new', '{'], 1),
      (['set', file, 'list.0', 'text'], 1),
      (['set', file, 'list.0', '"text"'], 1),
      (['remove', file, 'nope'], 1),
      (['remove', file, ''], 1),
      (['get', '${directory.path}/missing'], 1),
      (['set', file, 's'], 2),
      (['set', file, 's', 'two', 'words'], 2),
      (['get', file, '--force'], 2),
      (['frobnicate', file], 2),
      (['set', file, 's', 'y', '--dry-run'], 0),
    ]) {
      expect((await run(args)).$1, code, reason: '$args');
    }
    expect(File(file).readAsBytesSync(), before);
  });

  test('convert goes by the name, and replaces nothing unasked', () async {
    final text = '${directory.path}/b.snbt';
    final back = '${directory.path}/c.dat';
    await ok(['convert', file, text]);
    expect(File(text).readAsStringSync(), startsWith('{\n'));
    await ok(['convert', text, back]);
    expect(File(back).readAsBytesSync(), File(file).readAsBytesSync());
    expect((await run(['convert', file, back])).$2, contains('--force'));
    await ok(['convert', file, back, '--force', '--format', 'bedrock']);
    expect(
      NbtDocument.decode(File(back).readAsBytesSync()).format.encoding,
      NbtEncoding.bedrock,
    );
  });

  test('convert compresses as told', () async {
    final to = '${directory.path}/b.dat';
    for (final format in ['nbt', 'bedrock']) {
      for (final compression in NbtCompression.values) {
        await ok([
          'convert',
          file,
          to,
          '--force',
          '--format=$format',
          '--compression=${compression.name}',
        ]);
        expect(
          NbtDocument.decode(File(to).readAsBytesSync()).format.compression,
          compression,
        );
        expect(await contents(to), await contents());
      }
    }
    final text = '${directory.path}/b.snbt';
    expect((await run(['convert', file, text, '--compression=gzip'])).$1, 2);
    expect((await run(['convert', file, text, '--compression=rar'])).$1, 2);
    expect(File(text).existsSync(), false);
  });

  group('edit', () {
    Future<bool> Function(String) typing(List<String> drafts) => (path) async {
      File(path).writeAsStringSync(drafts.removeAt(0));
      return true;
    };

    test('changes a part, and lets mistakes be fixed', () async {
      final questions = <String>[];
      final (code, text) = await run(
        ['edit', file, 'a'],
        openEditor: typing(['{b: ', '{b: 2}']),
        ask: (question) {
          questions.add(question);
          return '';
        },
      );
      expect(code, 0);
      expect(text, contains('line 1'));
      expect(questions, hasLength(1));
      expect(await contents(), '{a: {b: 2}, list: [1, 2, 3], s: "x"}');
    });

    test('gives up without losing the text', () async {
      final before = File(file).readAsBytesSync();
      final (code, text) = await run(
        ['edit', file],
        openEditor: typing(['{oops']),
        ask: (_) => 'q',
      );
      expect(code, 1);
      expect(File(file).readAsBytesSync(), before);
      final draft = File(text.split('still in ').last);
      expect(draft.readAsStringSync(), '{oops');
      draft.parent.deleteSync(recursive: true);
    });

    test('notices when nothing changed', () async {
      expect(await run(['edit', file], openEditor: (_) async => true), (
        0,
        'Nothing changed',
      ));
    });

    test('does not overwrite what something else wrote meanwhile', () async {
      final (code, text) = await run(
        ['edit', file],
        openEditor: (path) async {
          write('{other: 1}');
          File(path).writeAsStringSync('{mine: 1}');
          return true;
        },
      );
      expect(code, 1);
      expect(await contents(), '{other: 1}');
      File(text.split('still in ').last).parent.deleteSync(recursive: true);
    });
  });
}
