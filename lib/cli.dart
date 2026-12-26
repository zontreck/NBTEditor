import 'dart:io';

import 'package:libac_dart/nbt/NbtDocument.dart';
import 'package:libac_dart/nbt/SnbtIo.dart';
import 'package:libac_dart/nbt/Tag.dart';
import 'package:libac_dart/nbt/impl/CompoundTag.dart';
import 'package:libac_dart/nbt/impl/ListTag.dart';

import 'model/nbt_path.dart';
import 'model/tag_values.dart';
import 'version.dart';

const _usage =
    '''
NBT Editor $appVersion, command line
Copyright 2025-2026 Piccari Creations. Licensed under the GPL.

  nbteditor-cli get     <file> [path]           print a file, or a part of it
  nbteditor-cli set     <file> <path> <value>   change a tag, or make a new one
  nbteditor-cli add     <file> <path> <value>   make a new tag, or add to a list
  nbteditor-cli remove  <file> <path>           remove a tag
  nbteditor-cli convert <file> <new file>       save in another format
  nbteditor-cli edit    <file> [path]           change it in your text editor

Paths
  Names with dots between them: Data.Player.Pos.1 is the second number of Pos.
  Pos[1] is the same, but many shells want quotes around it. [-1] is the last
  entry of a list. Names with dots or spaces need quotes: 'Data."my.tag"'

Values
  A plain number or text keeps the type that is there: set ... 1 leaves a byte
  a byte. For a new tag, or another type, write SNBT: 1b, 5s, 10L, 1.5f, 2.0d,
  '"some text"', '[1, 2]', '{id: "minecraft:stone"}'

Options
  --compact          get: print on one line
  --dry-run          set, add, remove: say what would change, write nothing
  --format <format>  convert: nbt, bedrock, bedrock-level or snbt. Default: snbt
                     for a new file that ends in .snbt, otherwise what the file
                     is, or nbt if it is snbt
  --compression <c>  convert: none, gzip or zlib. Default: gzip for nbt and none
                     for bedrock, or what the file has without --format
  --force            convert: replace the new file if it exists

edit uses the editor in VISUAL or EDITOR, such as "code --wait".
''';

const _formats = {
  'nbt': NbtFormat.java,
  'bedrock': NbtFormat(NbtEncoding.bedrock),
  'bedrock-level': NbtFormat(NbtEncoding.bedrock, bedrockVersion: 10),
  'snbt': NbtFormat.snbt,
};

/// What each command takes: how many words at least and at most, and options.
const _commands = {
  'get': (1, 2, {'compact'}),
  'set': (3, 3, {'dry-run'}),
  'add': (3, 3, {'dry-run'}),
  'remove': (2, 2, {'dry-run'}),
  'convert': (2, 2, {'format', 'compression', 'force'}),
  'edit': (1, 2, <String>{}),
};

class _Problem implements Exception {
  final String text;

  /// Whether the command itself was wrong, rather than something in the file.
  final bool usage;
  const _Problem(this.text, {this.usage = false});
}

/// Returns the exit code: 0, 1 if it didn't work, or 2 for a wrong command.
///
/// [openEditor] lets the user change a file and returns whether that worked,
/// and [ask] shows a question and returns the answer, or null without one.
Future<int> runCli(
  List<String> args,
  StringSink out,
  StringSink err, {
  Future<bool> Function(String path) openEditor = _openEditor,
  String? Function(String question) ask = _ask,
}) async {
  try {
    await _Cli(out, err, openEditor, ask).run(args);
    return 0;
  } on _Problem catch (e) {
    err.writeln(e.text);
    if (e.usage) err.writeln('See nbteditor-cli help.');
    return e.usage ? 2 : 1;
  } on FormatException catch (e) {
    err.writeln(_message(e));
    return 1;
  } on FileSystemException catch (e) {
    err.writeln('${e.path}: ${e.osError?.message ?? e.message}');
    return 1;
  }
}

/// Without the whole text it is about, which other exceptions than those of
/// SNBT would add.
String _message(FormatException e) =>
    e.runtimeType == FormatException ? e.message : '$e';

class _Cli {
  final StringSink out;
  final StringSink err;
  final Future<bool> Function(String path) openEditor;
  final String? Function(String question) ask;
  _Cli(this.out, this.err, this.openEditor, this.ask);

  Future<void> run(List<String> args) async {
    final words = <String>[];
    final options = <String, String>{};
    var onlyWords = false;
    for (var i = 0; i < args.length; i++) {
      final arg = args[i];
      if (onlyWords || !arg.startsWith('--')) {
        words.add(arg);
        continue;
      }
      if (arg == '--') {
        onlyWords = true;
        continue;
      }
      final equals = arg.indexOf('=');
      final name = arg.substring(2, equals < 0 ? null : equals);
      if (name != 'format' && name != 'compression') {
        if (equals >= 0) {
          throw _Problem('--$name takes no value', usage: true);
        }
        options[name] = '';
      } else if (equals >= 0) {
        options[name] = arg.substring(equals + 1);
      } else if (++i < args.length) {
        options[name] = args[i];
      } else {
        throw _Problem('--$name needs a value', usage: true);
      }
    }

    if (args.isEmpty ||
        options.containsKey('help') ||
        {'help', '-h'}.contains(words.firstOrNull)) {
      out.write(_usage);
      return;
    }
    if (options.containsKey('version')) {
      out.writeln(appVersion);
      return;
    }
    // Only a file: print it.
    if (words.length == 1 &&
        !_commands.containsKey(words[0]) &&
        File(words[0]).existsSync()) {
      words.insert(0, 'get');
    }
    final name = words.isEmpty ? '' : words.removeAt(0);
    final command = _commands[name];
    if (command == null) {
      throw _Problem(
        name.isEmpty ? 'Which command?' : 'There is no command "$name"',
        usage: true,
      );
    }
    final (least, most, allowed) = command;
    for (final option in options.keys) {
      if (!allowed.contains(option)) {
        throw _Problem('$name has no option --$option', usage: true);
      }
    }
    if (words.length < least) {
      throw _Problem('$name needs more than that', usage: true);
    }
    if (words.length > most) {
      throw _Problem(
        '$name takes no "${words[most]}". Put quotes around anything with '
        'spaces in it.',
        usage: true,
      );
    }

    final file = words[0];
    final path = words.length > 1 ? words[1] : '';
    switch (name) {
      case 'get':
        final tag = _Place.find((await _read(file)).root, path).existing;
        out.writeln(
          SnbtIo.writeToString(tag, pretty: !options.containsKey('compact')),
        );
      case 'convert':
        await _convert(file, words[1], options);
      case 'edit':
        await _edit(file, path);
      default:
        final document = await _read(file);
        final said = switch (name) {
          'set' => _set(document, path, words[2]),
          'add' => _add(document, path, words[2]),
          _ => _remove(document, path),
        };
        final dry = options.containsKey('dry-run');
        if (!dry) await _write(document, file);
        out.writeln(dry ? '$said (not written)' : said);
    }
  }

  Future<NbtDocument> _read(String file) async =>
      NbtDocument.decode(await File(file).readAsBytes());

  /// Back to where it came from.
  Future<void> _write(NbtDocument document, String file) async {
    if (document.extraBytes > 0) {
      throw _Problem(
        '$file has ${document.extraBytes} more bytes after the NBT data, '
        'which would be lost. Nothing was written.',
      );
    }
    // All of it before the file is touched.
    final bytes = document.encode();
    await File(file).writeAsBytes(bytes, flush: true);
  }

  // Changing one tag

  String _set(NbtDocument document, String path, String text) {
    final place = _Place.find(document.root, path);
    final old = place.tag;
    if (old == null) return _put(place, _valueFor(null, text));

    final value = _valueFor(old, text);
    final before = _short(old);
    if (place.parent == null) {
      _setRoot(document, value);
    } else {
      _replace(place, value);
    }
    return '${place.name}: $before -> ${_short(value)}';
  }

  String _add(NbtDocument document, String path, String text) {
    final append = path.endsWith('[]');
    final place = _Place.find(
      document.root,
      append ? path.substring(0, path.length - 2) : path,
    );
    final old = place.tag;
    if (old is ListTag) {
      final like = old.size() > 0 ? old.get(0) : null;
      final value = _valueFor(like, text);
      if (!old.add(value)) throw _wrongType(old);
      return '${place.name}[${old.size() - 1}]: ${_short(value)}';
    }
    if (append) throw _Problem('${place.name} is not a list');
    if (old != null) {
      throw _Problem('There already is something at ${place.name}. Use set');
    }
    return _put(place, _valueFor(null, text));
  }

  String _remove(NbtDocument document, String path) {
    final place = _Place.find(document.root, path);
    final tag = place.existing;
    switch ((place.parent, place.last)) {
      case (CompoundTag parent, String name):
        parent.remove(name);
      case (ListTag parent, int index):
        parent.removeAt(index);
      default:
        throw const _Problem('The whole file can’t be removed');
    }
    return '${place.name}: removed ${_short(tag)}';
  }

  /// Makes a new tag.
  String _put(_Place place, Tag value) {
    switch ((place.parent, place.last)) {
      case (CompoundTag parent, String name):
        parent.put(name, value);
      case (ListTag parent, _):
        throw _Problem(
          'The list only has ${count(parent.size(), 'entry', 'entries')}. Use '
          'add with the path of the list to add to its end',
        );
      default:
        throw _Problem('Nothing can be put at ${place.name}');
    }
    return '${place.name}: ${_short(value)}';
  }

  static void _replace(_Place place, Tag value) {
    switch ((place.parent, place.last)) {
      case (CompoundTag parent, String name):
        parent.put(name, value);
      case (ListTag parent, int index):
        // The only entry can have any type.
        if (parent.size() > 1 && value.getTagType() != parent.getListTagType) {
          throw _wrongType(parent);
        }
        parent.removeAt(index);
        parent.insert(index, value);
    }
  }

  static void _setRoot(NbtDocument document, Tag value) {
    if (value is! CompoundTag && value is! ListTag) {
      throw const _Problem('A file has to hold a compound or a list');
    }
    document.root = value..setKey(document.root.getKey());
  }

  static _Problem _wrongType(ListTag list) =>
      _Problem('This list only holds ${list.getListTagType.label}');

  static final _plainNumber = RegExp(r'^[+-]?(\d+\.?\d*|\.\d+)$');

  /// The value that [text] stands for. Where it goes in place of [old], or next
  /// to it in a list, a plain number or text has the same type: programs
  /// such as Minecraft ignore or drop tags of another type than they expect.
  static Tag _valueFor(Tag? old, String text) {
    final type = old?.getTagType();
    final plain =
        type != null &&
        (type.isNumber
            ? _plainNumber.hasMatch(text)
            : type.isText && !text.startsWith(RegExp('["\']')));
    if (!plain) return SnbtIo.readValueFromString(text);
    final (:value, :error) = parseValue(type, text);
    if (error != null) {
      throw _Problem(
        '"$text" doesn’t fit the ${type.label} that is there: $error',
      );
    }
    return Tag.makeTagOfType(type)..setValue(value);
  }

  static String _short(Tag tag) {
    final text = SnbtIo.writeToString(tag, pretty: false);
    return text.length <= 60 ? text : '${text.substring(0, 57)}...';
  }

  // Whole files

  Future<void> _convert(
    String file,
    String target,
    Map<String, String> options,
  ) async {
    final wanted = options['format'];
    if (wanted != null && !_formats.containsKey(wanted)) {
      throw _Problem(
        'Unknown format. Use one of: ${_formats.keys.join(', ')}',
        usage: true,
      );
    }
    final packing = options['compression'];
    final compression = NbtCompression.values.asNameMap()[packing];
    if (packing != null && compression == null) {
      throw const _Problem(
        'Unknown compression. Use one of: none, gzip, zlib',
        usage: true,
      );
    }
    if (File(target).existsSync() && !options.containsKey('force')) {
      throw _Problem('$target already exists. Replace it with --force');
    }
    final document = await _read(file);
    var format =
        _formats[wanted] ??
        (target.toLowerCase().endsWith('.snbt')
            ? NbtFormat.snbt
            : document.format.encoding == NbtEncoding.snbt
            ? NbtFormat.java
            : document.format);
    if (compression != null) {
      if (format.encoding == NbtEncoding.snbt) {
        throw const _Problem('SNBT is text, and never compressed', usage: true);
      }
      format = NbtFormat(
        format.encoding,
        compression: compression,
        bedrockVersion: format.bedrockVersion,
      );
    }
    if (document.extraBytes > 0) {
      err.writeln(
        'Left out ${document.extraBytes} bytes after the NBT data of $file',
      );
    }
    final bytes = document.encode(format);
    await File(target).writeAsBytes(bytes, flush: true);
    out.writeln('Wrote $target (${formatName(format)})');
  }

  Future<void> _edit(String file, String path) async {
    final document = await _read(file);
    final before = await File(file).readAsBytes();
    final place = _Place.find(document.root, path);
    final original = SnbtIo.writeToString(place.existing);

    final directory = await Directory.systemTemp.createTemp('nbteditor');
    final draft = File('${directory.path}${Platform.pathSeparator}edit.snbt');
    var keep = false;
    try {
      await draft.writeAsString(original, flush: true);
      while (true) {
        if (!await openEditor(draft.path)) {
          throw const _Problem(
            'The text editor didn’t work. Set EDITOR to the one you want',
          );
        }
        final text = await draft.readAsString();
        if (text.trimRight() == original.trimRight()) {
          out.writeln('Nothing changed');
          return;
        }
        try {
          final value = SnbtIo.readValueFromString(text);
          place.parent == null
              ? _setRoot(document, value)
              : _replace(_Place.find(document.root, path), value);
          break;
        } on FormatException catch (e) {
          err.writeln(_message(e));
        } on _Problem catch (e) {
          err.writeln(e.text);
        }
        final answer = ask('Enter: go on editing, q: give up ');
        if (answer == null || answer.trim().toLowerCase().startsWith('q')) {
          throw const _Problem('Nothing was written');
        }
      }
      // The game, for one, may have saved the world in the meantime.
      final now = await File(file).readAsBytes();
      if (!_same(before, now)) {
        throw _Problem(
          '$file was changed by something else in the meantime. Nothing was '
          'written',
        );
      }
      await _write(document, file);
      out.writeln('Wrote $file');
    } catch (e) {
      // What was typed must not be lost with it.
      if (await draft.exists() && await draft.readAsString() != original) {
        keep = true;
        final where = 'Your text is still in ${draft.path}';
        if (e is _Problem) throw _Problem('${e.text}\n$where');
        err.writeln(where);
      }
      rethrow;
    } finally {
      if (!keep) await directory.delete(recursive: true);
    }
  }

  static bool _same(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

/// Where a path leads. Only the last part of it may be missing.
class _Place {
  /// As it is shown to the user.
  final String name;

  /// Null for the whole file.
  final Tag? parent;

  /// The name or the position in [parent].
  final Object? last;
  final Tag? tag;
  const _Place(this.name, this.parent, this.last, this.tag);

  Tag get existing => tag ?? (throw _Problem(_missing(name, parent!)));

  static _Place find(Tag root, String path) {
    Tag? parent;
    Object? last;
    Tag? at = root;
    var name = '';
    for (var part in NbtPath.parse(path)) {
      if (at == null) throw _Problem(_missing(name, parent!));
      parent = at;
      // Pos.1 is Pos[1].
      if (parent is ListTag && part is String) {
        part = int.tryParse(part) ?? part;
      }
      if (parent is ListTag && part is int && part < 0) part += parent.size();
      if (!(parent is CompoundTag && part is String ||
          parent is ListTag && part is int)) {
        throw _Problem(
          '${name.isEmpty ? 'The file' : name} is a '
          '${parent.getTagType().label}, so there is no '
          '${part is int ? '[$part]' : '"$part"'} in it',
        );
      }
      last = part;
      at = NbtPath.child(parent, part);
      name = at != null
          ? NbtPath.of(at)
          : part is int
          ? '$name[$part]'
          : '$name${name.isEmpty ? '' : '.'}$part';
    }
    return _Place(name.isEmpty ? 'The file' : name, parent, last, at);
  }

  static String _missing(String name, Tag parent) {
    final has = switch (parent) {
      CompoundTag(isEmpty: true) => 'It is empty there',
      CompoundTag() => 'There is: ${_list(parent.keys.toList())}',
      ListTag() => 'The list has ${count(parent.size(), 'entry', 'entries')}',
      _ => '',
    };
    return 'There is nothing at $name. $has';
  }

  static String _list(List<String> names) => names.length <= 12
      ? names.join(', ')
      : '${names.take(12).join(', ')} and ${names.length - 12} more';
}

Future<bool> _openEditor(String path) async {
  String? set(String name) {
    final value = Platform.environment[name]?.trim() ?? '';
    return value.isEmpty ? null : value;
  }

  final editor =
      set('VISUAL') ?? set('EDITOR') ?? (Platform.isWindows ? 'notepad' : 'vi');
  // The setting can have options in it.
  final Process process;
  if (Platform.isWindows) {
    final parts = File(editor).existsSync()
        ? [editor]
        : editor.split(RegExp(r'\s+'));
    process = await Process.start(
      parts.first,
      [...parts.skip(1), path],
      runInShell: true,
      mode: ProcessStartMode.inheritStdio,
    );
  } else {
    process = await Process.start('/bin/sh', [
      '-c',
      '$editor "\$1"',
      'sh',
      path,
    ], mode: ProcessStartMode.inheritStdio);
  }
  return await process.exitCode == 0;
}

String? _ask(String question) {
  stdout.write(question);
  return stdin.readLineSync();
}
