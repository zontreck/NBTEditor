import 'dart:io';

import 'package:libac_dart/nbt/NbtDocument.dart';
import 'package:libac_dart/nbt/SnbtIo.dart';
import 'package:libac_dart/nbt/Tag.dart';
import 'package:libac_dart/nbt/impl/CompoundTag.dart';
import 'package:libac_dart/nbt/impl/ListTag.dart';

import 'model/nbt_path.dart';
import 'version.dart';

const _usage =
    '''
NBT Editor $appVersion, command line
Copyright 2025-2026 Piccari Creations. Licensed under the GPL.

  nbteditor-cli <file> [options]

Prints the file, or the part of it at --path, as SNBT. With --add, --update or
--remove it changes the file instead.

  --path <path>      the tag to work on, such as Data.Player.Pos[1] or
                     Inventory[0]."my tag". Negative positions count from the
                     end of a list. Default: everything
  --add              put --value at --path, where nothing may be yet. In a
                     list, a path that ends in [] adds to the end
  --update           put --value in the place of what is at --path
  --remove           remove what is at --path
  --value <snbt>     such as 5b, 1.5f, "some text" or {id: "minecraft:stone"}
  --output <file>    write here, and leave <file> as it is. Without a change to
                     make, this converts the file to --format
  --format <format>  java, java-uncompressed, bedrock, bedrock-level or snbt.
                     Default: what <file> is
  --compact          print on one line
  --dryrun           print the changed tag, and write nothing
  --help             show this
''';

const _formats = {
  'java': NbtFormat.java,
  'java-uncompressed': NbtFormat(NbtEncoding.java),
  'bedrock': NbtFormat(NbtEncoding.bedrock),
  'bedrock-level': NbtFormat(NbtEncoding.bedrock, bedrockVersion: 10),
  'snbt': NbtFormat.snbt,
};

class _Problem implements Exception {
  final String text;

  /// Whether the command itself was wrong, rather than something in the file.
  final bool usage;
  const _Problem(this.text, {this.usage = false});
}

/// Returns the exit code: 0, 1 if it didn't work, or 2 for a wrong command.
Future<int> runCli(List<String> args, StringSink out, StringSink err) async {
  try {
    await _run(args, out);
    return 0;
  } on _Problem catch (e) {
    err.writeln(e.text);
    if (e.usage) err.writeln('Try --help.');
    return e.usage ? 2 : 1;
  } on FormatException catch (e) {
    err.writeln(e);
    return 1;
  } on FileSystemException catch (e) {
    err.writeln('${e.path}: ${e.osError?.message ?? e.message}');
    return 1;
  }
}

Future<void> _run(List<String> args, StringSink out) async {
  const switches = {'add', 'update', 'remove', 'compact', 'dryrun', 'help'};
  const settings = {'path', 'value', 'output', 'format'};
  final given = <String>{};
  final values = <String, String>{};
  String? file;
  for (var i = 0; i < args.length; i++) {
    final arg = args[i];
    if (!arg.startsWith('--')) {
      if (file != null) {
        throw _Problem('More than one file: $file and $arg', usage: true);
      }
      file = arg;
      continue;
    }
    final equals = arg.indexOf('=');
    final name = arg.substring(2, equals < 0 ? null : equals);
    if (switches.contains(name) && equals < 0) {
      given.add(name);
    } else if (settings.contains(name)) {
      if (equals < 0 && i + 1 == args.length) {
        throw _Problem('--$name needs a value', usage: true);
      }
      values[name] = equals < 0 ? args[++i] : arg.substring(equals + 1);
    } else {
      throw _Problem('Unknown option: $arg', usage: true);
    }
  }
  if (given.contains('help') || args.isEmpty) {
    out.write(_usage);
    return;
  }
  if (file == null) throw const _Problem('Which file?', usage: true);

  final changes = given.intersection({'add', 'update', 'remove'});
  if (changes.length > 1) {
    throw const _Problem(
      'Use only one of --add, --update and --remove',
      usage: true,
    );
  }
  final change = changes.firstOrNull;
  final needsValue = change == 'add' || change == 'update';
  if (needsValue != values.containsKey('value')) {
    throw _Problem(
      needsValue
          ? '--$change needs a --value'
          : '--value needs --add or --update',
      usage: true,
    );
  }
  final format = _formats[values['format']];
  if (format == null && values.containsKey('format')) {
    throw _Problem(
      'Unknown format. Use one of: ${_formats.keys.join(', ')}',
      usage: true,
    );
  }

  final document = NbtDocument.decode(await File(file).readAsBytes());
  final path = values['path'] ?? '';
  final pretty = !given.contains('compact');
  if (change != null) {
    final value = needsValue
        ? SnbtIo.readValueFromString(values['value']!)
        : null;
    _change(document, change, path, value);
  }

  final converts = values.containsKey('output') || format != null;
  if (change == null && !converts || given.contains('dryrun')) {
    final shown = change == null
        ? NbtPath.find(document.root, NbtPath.parse(path))
        : document.root;
    if (shown == null) throw _Problem('There is nothing at $path');
    out.writeln(SnbtIo.writeToString(shown, pretty: pretty));
    return;
  }
  if (document.extraBytes > 0 && !values.containsKey('output')) {
    throw _Problem(
      '$file has ${document.extraBytes} more bytes after the NBT data, which '
      'would be lost. Use --output to write another file.',
    );
  }
  // All of it before the file is touched.
  final bytes = document.encode(format);
  final target = values['output'] ?? file;
  await File(target).writeAsBytes(bytes, flush: true);
  out.writeln('Wrote $target');
}

void _change(NbtDocument document, String change, String path, Tag? value) {
  final append = path.endsWith('[]');
  final parts = NbtPath.parse(
    append ? path.substring(0, path.length - 2) : path,
  );
  if (append) {
    final list = NbtPath.find(document.root, parts);
    if (change != 'add' || list is! ListTag) {
      throw const _Problem('[] only works with --add, at the end of a list');
    }
    if (!list.add(value!)) {
      throw _Problem('This list only holds ${list.getListTagType.name}');
    }
    return;
  }

  if (parts.isEmpty) {
    if (change != 'update') throw _Problem('--$change needs a --path');
    if (value is! CompoundTag && value is! ListTag) {
      throw const _Problem('A file has to hold a compound or a list');
    }
    document.root = value!..setKey(document.root.getKey());
    return;
  }

  final last = parts.removeLast();
  final parent = NbtPath.find(document.root, parts);
  final old = parent == null ? null : NbtPath.child(parent, last);
  if (change == 'add' ? old != null : old == null) {
    throw _Problem(
      change == 'add'
          ? 'There already is something at $path. Use --update'
          : 'There is nothing at $path',
    );
  }
  switch ((parent, last)) {
    case (CompoundTag parent, String name):
      value == null ? parent.remove(name) : parent.put(name, value);
    case (ListTag parent, int index):
      if (old == null) {
        throw const _Problem('Use [] to add to the end of a list');
      }
      final at = index < 0 ? parent.size() + index : index;
      parent.removeAt(at);
      if (value != null && !parent.insert(at, value)) {
        throw _Problem('This list only holds ${parent.getListTagType.name}');
      }
    default:
      throw _Problem('Nothing can be put at $path');
  }
}
