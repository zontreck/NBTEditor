import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:libac_dart/nbt/NbtDocument.dart';
import 'package:libac_dart/nbt/SnbtIo.dart';
import 'package:nbteditor/cli.dart';

void main() {
  late Directory directory;
  late String file;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('nbtcli');
    file = '${directory.path}/a.dat';
    final root = SnbtIo.readFromString('{a: {"b c": 1}, list: [1, 2, 3]}');
    File(file).writeAsBytesSync(NbtDocument(root, NbtFormat.java).encode());
  });
  tearDown(() => directory.deleteSync(recursive: true));

  Future<(int, String)> run(List<String> args) async {
    final out = StringBuffer();
    final code = await runCli(args, out, out);
    return (code, out.toString().trim());
  }

  Future<String> contents([String? path]) async =>
      (await run([path ?? file, '--compact'])).$2;

  test('prints', () async {
    expect(await contents(), '{a: {"b c": 1}, list: [1, 2, 3]}');
    expect(await run([file, '--path', 'a."b c"']), (0, '1'));
    expect(await run([file, '--path=list[-1]']), (0, '3'));
    expect((await run([file, '--path', 'nope'])).$1, 1);
    expect((await run(['--help'])).$2, contains('--dryrun'));
  });

  test('adds, updates and removes', () async {
    expect((await run([file, '--add', '--path', 'x', '--value', '5b'])).$1, 0);
    expect((await run([file, '--add', '--path', 'list[]', '--value=4'])).$1, 0);
    expect(
      (await run([file, '--update', '--path=list[0]', '--value=9'])).$1,
      0,
    );
    expect((await run([file, '--remove', '--path', 'a'])).$1, 0);
    expect(await contents(), '{list: [9, 2, 3, 4], x: 5b}');
    expect(
      NbtDocument.decode(File(file).readAsBytesSync()).format,
      NbtFormat.java,
    );
  });

  test('refuses what makes no sense, and leaves the file alone', () async {
    final before = File(file).readAsBytesSync();
    for (final (args, code) in [
      (['--add', '--path', 'a', '--value', '1'], 1),
      (['--update', '--path', 'x', '--value', '1'], 1),
      (['--update', '--path', 'list[0]', '--value', 'text'], 1),
      (['--update', '--path', 'a', '--value', '{'], 1),
      (['--add', '--path', 'x'], 2),
      (['--add', '--remove', '--path', 'x'], 2),
      (['--what'], 2),
    ]) {
      expect((await run([file, ...args])).$1, code, reason: '$args');
    }
    await run([file, '--dryrun', '--remove', '--path', 'a']);
    expect(File(file).readAsBytesSync(), before);
  });

  test('converts', () async {
    final to = '${directory.path}/b.snbt';
    expect((await run([file, '--output', to, '--format', 'snbt'])).$1, 0);
    expect(File(to).readAsStringSync(), startsWith('{\n'));
    expect(await contents(to), await contents());
  });
}
