import 'package:fixnum/fixnum.dart';
import 'package:libac_dart/nbt/Int64Text.dart';
import 'package:libac_dart/nbt/NbtDocument.dart';
import 'package:libac_dart/nbt/SnbtWriter.dart';
import 'package:libac_dart/nbt/Stream.dart';
import 'package:libac_dart/nbt/Tag.dart';
import 'package:libac_dart/nbt/impl/ByteArrayTag.dart';
import 'package:libac_dart/nbt/impl/CompoundTag.dart';
import 'package:libac_dart/nbt/impl/IntArrayTag.dart';
import 'package:libac_dart/nbt/impl/ListTag.dart';
import 'package:libac_dart/nbt/impl/LongArrayTag.dart';
import 'package:libac_dart/nbt/impl/LongTag.dart';
import 'package:libac_dart/nbt/impl/StringTag.dart';
import 'package:libac_dart/utils/uuid/NbtUUID.dart';

/// What a format is called, in the same words as where it is chosen.
String formatName(NbtFormat format) => [
  switch (format.encoding) {
    NbtEncoding.java => 'NBT',
    NbtEncoding.bedrock when format.bedrockVersion != null =>
      'Bedrock NBT, level.dat',
    NbtEncoding.bedrock => 'Bedrock NBT',
    NbtEncoding.snbt => 'SNBT',
  },
  if (format.compression == NbtCompression.gzip) 'GZip',
  if (format.compression == NbtCompression.zlib) 'ZLib',
].join(', ');

/// Every type a tag can have, in the order they are offered.
const tagTypes = [
  TagType.String,
  TagType.Int,
  TagType.Byte,
  TagType.Double,
  TagType.Float,
  TagType.Short,
  TagType.Long,
  TagType.Compound,
  TagType.List,
  TagType.ByteArray,
  TagType.IntArray,
  TagType.LongArray,
];

extension TagTypeInfo on TagType {
  String get label => switch (this) {
    TagType.ByteArray => 'Byte array',
    TagType.IntArray => 'Int array',
    TagType.LongArray => 'Long array',
    _ => name,
  };

  /// For someone who has not seen NBT before.
  String get hint => switch (this) {
    TagType.Byte =>
      'A whole number from −128 to 127. Also used for yes (1) and no (0).',
    TagType.Short => 'A whole number from −32,768 to 32,767.',
    TagType.Int =>
      'A whole number up to about 2 billion. The usual choice for numbers.',
    TagType.Long =>
      'A very large whole number, such as a time or a world seed.',
    TagType.Float => 'A number with decimals, such as health.',
    TagType.Double =>
      'A number with many decimals, such as a position in the world.',
    TagType.String => 'Text, such as a name or minecraft:stone.',
    TagType.List => 'Entries in order, without names, all of one type.',
    TagType.Compound => 'A group of named tags, like a folder.',
    TagType.ByteArray => 'A compact row of Bytes.',
    TagType.IntArray => 'A compact row of Ints. UUIDs are kept as four.',
    TagType.LongArray => 'A compact row of Longs, such as block data.',
    TagType.End => '',
  };

  bool get isWhole => const [
    TagType.Byte,
    TagType.Short,
    TagType.Int,
    TagType.Long,
  ].contains(this);

  bool get isDecimal => this == TagType.Float || this == TagType.Double;
  bool get isNumber => isWhole || isDecimal;
  bool get isText => this == TagType.String;
  bool get isArray => elementType != null;
  bool get isContainer => this == TagType.Compound || this == TagType.List;

  /// What an array holds, or null for anything else.
  TagType? get elementType => switch (this) {
    TagType.ByteArray => TagType.Byte,
    TagType.IntArray => TagType.Int,
    TagType.LongArray => TagType.Long,
    _ => null,
  };

  int get bits => switch (this) {
    TagType.Byte => 8,
    TagType.Short => 16,
    TagType.Int => 32,
    _ => 64,
  };
}

/// What someone typed, as a value of [type]: either the value or what is wrong
/// with it.
({Object? value, String? error}) parseValue(TagType type, String text) {
  if (type.isText) {
    try {
      ByteLayer().writeString(text);
      return (value: text, error: null);
    } on FormatException {
      return (value: null, error: 'Too long: NBT allows 65,535 bytes of text');
    }
  }
  final trimmed = text.trim().replaceAll('−', '-');
  if (trimmed.isEmpty) return (value: null, error: 'Enter a number');
  if (type.isWhole) {
    final value = tryParseInt64(trimmed);
    if (value == null) {
      return (
        value: null,
        error: RegExp(r'^[+-]?[0-9]+$').hasMatch(trimmed)
            ? _range(type)
            : 'Enter a whole number',
      );
    }
    if (type.bits < 64 && value.toSigned(type.bits) != value) {
      return (value: null, error: _range(type));
    }
    return (value: type == TagType.Long ? value : value.toInt(), error: null);
  }
  final value = double.tryParse(trimmed);
  if (value == null) return (value: null, error: 'Enter a number');
  final finite = !value.isInfinite || trimmed.contains('Infinity');
  if (!finite ||
      type == TagType.Float &&
          value.isFinite &&
          value.abs() > 3.4028235677973366e38) {
    return (value: null, error: 'Too large for a ${type.label}');
  }
  return (value: type == TagType.Float ? _asFloat(value) : value, error: null);
}

double _asFloat(double value) {
  final data = ByteLayer()..writeFloat(value);
  data.resetPosition();
  return data.readFloat();
}

String _range(TagType type) => switch (type) {
  TagType.Byte => 'A Byte goes from −128 to 127',
  TagType.Short => 'A Short goes from −32,768 to 32,767',
  TagType.Int => 'An Int goes from −2,147,483,648 to 2,147,483,647',
  _ => 'Too large, even for a Long',
};

/// The value of a number or text, as it is typed.
String valueText(Tag tag) => switch (tag) {
  LongTag() => '${tag.value64}',
  StringTag() => tag.value,
  _ when tag.getTagType().isDecimal => SnbtWriter.number(
    tag.getValue() as double,
  ),
  _ => '${tag.getValue() ?? ''}',
};

/// Reads and changes the three kinds of arrays in the same way.
class NumberArray {
  final Tag tag;
  NumberArray(this.tag);

  TagType get elementType => tag.getTagType().elementType!;

  List<Object> get _list => switch (tag) {
    ByteArrayTag(:final value) || IntArrayTag(:final value) => value,
    LongArrayTag(:final value64) => value64,
    _ => throw ArgumentError.value(tag, 'tag', 'is not an array'),
  };

  int get length => _list.length;
  Object operator [](int index) => _list[index];
  void operator []=(int index, Object value) => _list[index] = value;
  void insert(int index, Object value) => _list.insert(index, value);
  void removeAt(int index) => _list.removeAt(index);

  /// Zero, as this array holds it.
  Object get zero => tag is LongArrayTag ? Int64.ZERO : 0;

  String get text => _list.join(', ');

  /// The numbers in [text], apart by spaces or commas.
  ({List<Object>? values, String? error}) parse(String text) {
    final values = <Object>[];
    for (final word in text.split(RegExp(r'[\s,;]+'))) {
      if (word.isEmpty) continue;
      final (:value, :error) = parseValue(elementType, word);
      if (error != null) {
        return (values: null, error: '“$word”: $error');
      }
      values.add(value!);
    }
    return (values: values, error: null);
  }

  /// A new array with [values], of the same type.
  Tag withValues(List<Object> values) => tag is LongArrayTag
      ? LongArrayTag.valueOf64(values.cast())
      : tag is ByteArrayTag
      ? ByteArrayTag.valueOf(values.cast())
      : IntArrayTag.valueOf(values.cast());
}

/// The UUID in an array of four Ints, or null if [tag] is something else.
NbtUUID? uuidOf(Tag tag) => tag is IntArrayTag && tag.value.length == 4
    ? NbtUUID.fromInts(tag.value)
    : null;

String count(int n, String one, [String? many]) =>
    '${grouped(n)} ${n == 1 ? one : many ?? '${one}s'}';

String grouped(int n) =>
    '$n'.replaceAllMapped(RegExp(r'(?<=\d)(?=(\d{3})+$)'), (_) => ',');

/// Flutter can't draw text with half a character in it, which Bedrock files
/// can hold.
String drawable(String text) {
  final units = text.codeUnits;
  var broken = false;
  for (var i = 0; i < units.length && !broken; i++) {
    final kind = units[i] & 0xFC00;
    if (kind == 0xD800 &&
        i + 1 < units.length &&
        units[i + 1] & 0xFC00 == 0xDC00) {
      i++;
    } else if (kind == 0xD800 || kind == 0xDC00) {
      broken = true;
    }
  }
  return broken
      ? String.fromCharCodes([
          for (final rune in text.runes)
            rune >= 0xD800 && rune <= 0xDFFF ? 0xFFFD : rune,
        ])
      : text;
}

/// One short line about what is in [tag].
String describe(Tag tag) {
  switch (tag) {
    case StringTag():
      var text = tag.value;
      if (text.length > 300) text = '${text.substring(0, 300)}…';
      return '“${drawable(text).replaceAll(RegExp(r'\s*\n\s*'), ' ⏎ ')}”';
    case CompoundTag():
      final size = tag.isEmpty ? 'empty' : count(tag.length, 'tag');
      // What most things in Minecraft are recognized by.
      for (final name in const [
        'id',
        'Name',
        'name',
        'CustomName',
        'type',
        'Id',
      ]) {
        final id = tag.get(name);
        if (id is StringTag && id.value.isNotEmpty) {
          final short = id.value.length > 60
              ? '${id.value.substring(0, 60)}…'
              : id.value;
          return '${drawable(short).replaceAll('\n', ' ')} · $size';
        }
      }
      return size;
    case ListTag():
      if (tag.size() == 0) return 'empty';
      final type = tag.getListTagType;
      if (type.isNumber && tag.size() <= 4) {
        return tag.value.map(valueText).join(', ');
      }
      return count(
        tag.size(),
        type.label,
        type == TagType.Compound ? 'Compounds' : null,
      );
    default:
      if (tag.getTagType().isArray) {
        final id = uuidOf(tag);
        if (id != null) return 'UUID $id';
        final length = NumberArray(tag).length;
        return length == 0 ? 'empty' : count(length, 'number');
      }
      return valueText(tag);
  }
}

/// [tag] as another type, or null if that would lose something.
Tag? convertTag(Tag tag, TagType to) {
  final from = tag.getTagType();
  if (from == to) return null;

  Tag? scalar(String text) {
    // 3.0 is as good as 3.
    if (to.isWhole && text.endsWith('.0')) {
      text = text.substring(0, text.length - 2);
    }
    final value = parseValue(to, text).value;
    if (value == null) return null;
    return Tag.makeTagOfType(to)..setValue(value);
  }

  if ((from.isNumber || from.isText) && (to.isNumber || to.isText)) {
    final result = scalar(valueText(tag));
    if (result != null && from.isNumber && to.isNumber) {
      final before = double.parse(valueText(tag));
      final after = double.parse(valueText(result));
      if (before.isFinite && before != after) return null;
      if (from.isWhole && to.isDecimal) {
        // Large whole numbers can fall between two decimals.
        final back = parseValue(
          from,
          double.parse(valueText(result)).toStringAsFixed(0),
        ).value;
        if ('$back' != valueText(tag)) return null;
      }
    }
    return result;
  }

  final values = switch (tag) {
    ListTag() when tag.value.every((t) => t.getTagType().isWhole) => [
      for (final t in tag.value) valueText(t),
    ],
    _ when from.isArray => [
      for (var i = 0; i < NumberArray(tag).length; i++)
        '${NumberArray(tag)[i]}',
    ],
    _ => null,
  };
  if (values == null) return null;
  if (to.isArray) {
    final empty = NumberArray(Tag.makeTagOfType(to));
    final numbers = empty.parse(values.join(' ')).values;
    return numbers == null ? null : empty.withValues(numbers);
  }
  if (to == TagType.List && from.isArray) {
    final list = ListTag();
    for (final value in values) {
      final element = Tag.makeTagOfType(from.elementType!)
        ..setValue(parseValue(from.elementType!, value).value);
      list.add(element);
    }
    return list;
  }
  return null;
}
