import 'package:libac_dart/nbt/Tag.dart';
import 'package:libac_dart/nbt/impl/CompoundTag.dart';
import 'package:libac_dart/nbt/impl/ListTag.dart';

/// Where a tag is, written as Minecraft's `/data` command does:
/// `Inventory[0].tag."my mod"`. No Flutter in here: the command line uses it.
class NbtPath {
  static final _plain = RegExp(r'^[A-Za-z0-9_+-]+$');

  static String of(Tag tag) {
    final parts = <String>[];
    var at = tag;
    while (at.getParent != null) {
      final parent = at.getParent!;
      if (parent is ListTag) {
        parts.add('[${parent.value.indexWhere((t) => identical(t, at))}]');
      } else {
        final name = at.getKey();
        final text = _plain.hasMatch(name)
            ? name
            : '"${name.replaceAll(r'\', r'\\').replaceAll('"', r'\"')}"';
        parts.add(parent.hasParent ? '.$text' : text);
      }
      at = parent;
    }
    return parts.reversed.join();
  }

  /// The names (String) and list positions (int) in [path]. An empty path, or
  /// `/`, is the root.
  static List<Object> parse(String path) {
    final parts = <Object>[];
    if (path == '/') return parts;
    var i = 0;
    while (i < path.length) {
      if (path[i] == '.') {
        i++;
        if (i == path.length) throw FormatException('Nothing after "."', path);
      }
      if (path[i] == '[') {
        final end = path.indexOf(']', i);
        final index = end < 0 ? null : int.tryParse(path.substring(i + 1, end));
        if (index == null) {
          throw FormatException('Expected a number between "[" and "]"', path);
        }
        parts.add(index);
        i = end + 1;
      } else if (path[i] == '"') {
        final name = StringBuffer();
        i++;
        while (i < path.length && path[i] != '"') {
          if (path[i] == r'\' && i + 1 < path.length) i++;
          name.write(path[i++]);
        }
        if (i == path.length) {
          throw FormatException('A quote is never closed', path);
        }
        i++;
        parts.add(name.toString());
      } else {
        final start = i;
        while (i < path.length && !'.['.contains(path[i])) {
          i++;
        }
        parts.add(path.substring(start, i));
      }
    }
    return parts;
  }

  static Tag? child(Tag parent, Object part) => switch ((parent, part)) {
    (CompoundTag compound, String name) => compound.get(name),
    (ListTag list, int index) when index < 0 && -index <= list.size() =>
      list.get(list.size() + index),
    (ListTag list, int index) when index >= 0 && index < list.size() =>
      list.get(index),
    _ => null,
  };

  /// The tag at [path], or null if there is none.
  static Tag? find(Tag root, List<Object> path) {
    Tag? at = root;
    for (final part in path) {
      if (at == null) return null;
      at = child(at, part);
    }
    return at;
  }
}
