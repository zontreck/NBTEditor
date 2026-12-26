import 'package:flutter/foundation.dart';
import 'package:libac_dart/nbt/NbtDocument.dart';
import 'package:libac_dart/nbt/SnbtIo.dart';
import 'package:libac_dart/nbt/Tag.dart';
import 'package:libac_dart/nbt/impl/CompoundTag.dart';
import 'package:libac_dart/nbt/impl/ListTag.dart';
import 'package:libac_dart/nbt/impl/LongTag.dart';

import 'tag_values.dart';

/// A line of the tree.
class TreeRow {
  final Tag tag;
  final int depth;

  /// Where it is in its parent.
  final int index;
  const TreeRow(this.tag, this.depth, this.index);
}

class _Change {
  final String label;
  VoidCallback apply;
  final VoidCallback revert;
  final Tag? selectedBefore;
  Tag? selectedAfter;

  /// Changes in a row with the same key, such as typing, are undone together.
  final Object? key;
  _Change(
    this.label,
    this.apply,
    this.revert,
    this.selectedBefore,
    this.selectedAfter,
    this.key,
  );
}

/// The open document, and everything that can be done to it. Whatever changes
/// it can be undone.
///
/// Undoing puts the same [Tag] objects back, so earlier changes still find the
/// tags they were made to. Never swap a tag that is in the document for a copy
/// except through [replace].
class EditorModel extends ChangeNotifier {
  /// [isSaved] is false for a document that is kept nowhere yet, such as one
  /// that another device sent.
  EditorModel(
    this._document, {
    this.fileName = 'untitled.nbt',
    this.path,
    this.cloudName,
    bool isSaved = true,
  }) : _savedLost = !isSaved {
    _selected = root;
    _expanded.add(root);
    // A file often holds everything in one compound.
    final only = childrenOf(root);
    if (only.length == 1) _expanded.add(only.first);
    _savedFormat = _document.format;
  }

  final NbtDocument _document;
  String fileName;

  /// Where the file is, on desktop.
  String? path;

  /// What the file is called in iCloud, if it is kept there.
  String? cloudName;

  Tag get root => _document.root;
  NbtDocument get document => _document;

  NbtFormat get format => _document.format;
  set format(NbtFormat value) {
    if (value == format) return;
    _document.format = value;
    notifyListeners();
  }

  // Changes and undo

  final _done = <_Change>[];
  final _undone = <_Change>[];
  _Change? _saved;
  bool _savedLost;
  late NbtFormat _savedFormat;

  /// Goes up whenever the contents change.
  int revision = 0;

  bool get isDirty =>
      _savedLost ||
      !identical(_done.lastOrNull, _saved) ||
      format != _savedFormat;
  bool get canUndo => _done.isNotEmpty;
  bool get canRedo => _undone.isNotEmpty;
  String? get undoLabel => _done.lastOrNull?.label;
  String? get redoLabel => _undone.lastOrNull?.label;

  void markSaved() {
    _saved = _done.lastOrNull;
    _savedLost = false;
    _savedFormat = format;
    _merge = false;
    notifyListeners();
  }

  /// Whether typing may still add to the last change.
  bool _merge = false;

  void _do(
    String label,
    VoidCallback apply,
    VoidCallback revert, {
    Tag? select,
    Object? key,
  }) {
    apply();
    final last = _done.lastOrNull;
    if (_merge && key != null && last?.key == key) {
      last!
        ..apply = apply
        ..selectedAfter = select ?? selected;
    } else {
      if (_undone.contains(_saved)) _savedLost = true;
      _done.add(
        _Change(label, apply, revert, selected, select ?? selected, key),
      );
    }
    _undone.clear();
    _merge = key != null;
    _changed(select ?? selected);
  }

  void _changed(Tag? select) {
    revision++;
    _rows = null;
    var tag = select;
    while (tag != null && !isInDocument(tag)) {
      tag = tag.getParent;
    }
    _selected = tag ?? root;
    if (!isInDocument(_folder ?? root)) _folder = selected.getParent;
    notifyListeners();
  }

  void undo() {
    if (!canUndo) return;
    final change = _done.removeLast();
    change.revert();
    _undone.add(change);
    _merge = false;
    reveal(change.selectedBefore, notify: false);
    _changed(change.selectedBefore);
  }

  void redo() {
    if (!canRedo) return;
    final change = _undone.removeLast();
    change.apply();
    _done.add(change);
    _merge = false;
    reveal(change.selectedAfter, notify: false);
    _changed(change.selectedAfter);
  }

  // Selection and what is shown

  Tag? _selected;
  Tag get selected => _selected ?? root;

  void select(Tag tag) {
    if (identical(tag, _selected)) return;
    _selected = tag;
    _merge = false;
    notifyListeners();
  }

  Tag? _folder;

  /// The compound or list that is open where there is no room for a tree.
  Tag get folder => _folder ?? root;

  void openFolder(Tag tag) {
    _folder = tag;
    _selected = tag;
    _merge = false;
    notifyListeners();
  }

  final _expanded = Set<Tag>.identity();
  bool isExpanded(Tag tag) => _expanded.contains(tag);

  void setExpanded(Tag tag, bool expanded) {
    if (expanded ? !_expanded.add(tag) : !_expanded.remove(tag)) return;
    _rows = null;
    // The selection must not be left inside something that is closed.
    if (!expanded && tag != selected && _isInside(selected, tag)) {
      _selected = tag;
    }
    notifyListeners();
  }

  /// Opens everything in [tag], or closes it.
  void setAllExpanded(Tag tag, bool expanded) {
    void visit(Tag tag) {
      if (!tag.getTagType().isContainer) return;
      expanded ? _expanded.add(tag) : _expanded.remove(tag);
      childrenOf(tag).forEach(visit);
    }

    visit(tag);
    if (!expanded) _expanded.add(root);
    _rows = null;
    if (!expanded && _isInside(selected, tag)) _selected = tag;
    notifyListeners();
  }

  /// Opens whatever [tag] is in.
  void reveal(Tag? tag, {bool notify = true}) {
    if (tag == null) return;
    for (var at = tag.getParent; at != null; at = at.getParent) {
      _expanded.add(at);
    }
    _folder = tag.getTagType().isContainer && !tag.hasParent
        ? tag
        : tag.getParent;
    _rows = null;
    if (notify) {
      _selected = tag;
      _merge = false;
      notifyListeners();
    }
  }

  List<TreeRow>? _rows;

  /// The lines of the tree, without what is closed.
  List<TreeRow> get rows {
    if (_rows case final rows?) return rows;
    final rows = <TreeRow>[];
    void visit(Tag tag, int depth, int index) {
      rows.add(TreeRow(tag, depth, index));
      if (!isExpanded(tag)) return;
      var i = 0;
      for (final child in childrenOf(tag)) {
        visit(child, depth + 1, i++);
      }
    }

    visit(root, 0, 0);
    return _rows = rows;
  }

  // Looking around

  static List<Tag> childrenOf(Tag tag) => switch (tag) {
    CompoundTag() => tag.values.toList(),
    ListTag() => tag.value,
    _ => const [],
  };

  static int indexOf(Tag tag) => switch (tag.getParent) {
    CompoundTag parent => parent.indexOfKey(tag.getKey()),
    ListTag parent => parent.value.indexWhere((t) => identical(t, tag)),
    _ => 0,
  };

  static bool _isInside(Tag tag, Tag container) {
    for (Tag? at = tag; at != null; at = at.getParent) {
      if (identical(at, container)) return true;
    }
    return false;
  }

  bool isInDocument(Tag tag) => _isInside(tag, root);

  /// From the root to [tag].
  static List<Tag> trail(Tag tag) =>
      [for (Tag? at = tag; at != null; at = at.getParent) at].reversed.toList();

  /// [wanted], or something like it that [compound] doesn't have yet.
  static String freeName(CompoundTag compound, String wanted) {
    if (!compound.containsKey(wanted)) return wanted;
    final base = wanted.replaceFirst(RegExp(r' \d+$'), '');
    for (var n = 2; ; n++) {
      if (!compound.containsKey('$base $n')) return '$base $n';
    }
  }

  /// Why [name] can't be the name of [tag], or null if it can.
  String? nameProblem(Tag tag, String name) {
    final parent = tag.getParent;
    if (parent is CompoundTag &&
        name != tag.getKey() &&
        parent.containsKey(name)) {
      return 'There already is a “$name” here';
    }
    return parseValue(TagType.String, name).error;
  }

  // Editing. The key joins changes made by typing into one to undo.

  /// Gives a number or a text another value, or an array other numbers.
  void setValue(Tag tag, Object value, {Object? key}) {
    if ((tag is LongTag ? tag.value64 : tag.getValue()) == value) return;
    final before = tag.copy();
    _do(
      'Edit ${_nameOf(tag)}',
      () => tag.setValue(value),
      () => tag.copyValueFrom(before),
      key: key,
      select: tag,
    );
  }

  void setArray(Tag array, List<Object> values, {Object? key}) {
    final before = array.copy();
    final after = NumberArray(array).withValues(values);
    _do(
      'Edit ${_nameOf(array)}',
      () => array.copyValueFrom(after),
      () => array.copyValueFrom(before),
      key: key,
      select: array,
    );
  }

  void setArrayNumber(Tag array, int index, Object value, {Object? key}) {
    final numbers = NumberArray(array);
    final before = numbers[index];
    if (before == value) return;
    _do(
      'Edit ${_nameOf(array)}',
      () => numbers[index] = value,
      () => numbers[index] = before,
      key: key,
      select: array,
    );
  }

  void insertArrayNumber(Tag array, int index, Object value) {
    final numbers = NumberArray(array);
    _do(
      'Add to ${_nameOf(array)}',
      () => numbers.insert(index, value),
      () => numbers.removeAt(index),
      select: array,
    );
  }

  void removeArrayNumber(Tag array, int index) {
    final numbers = NumberArray(array);
    final before = numbers[index];
    _do(
      'Remove from ${_nameOf(array)}',
      () => numbers.removeAt(index),
      () => numbers.insert(index, before),
      select: array,
    );
  }

  /// Returns what is wrong with [name], or null when it's done.
  String? rename(Tag tag, String name, {Object? key}) {
    final before = tag.getKey();
    if (name == before) return null;
    final problem = nameProblem(tag, name);
    if (problem != null) return problem;
    final parent = tag.getParent;
    void set(String name) => parent is CompoundTag
        ? parent.rename(tag.getKey(), name)
        : tag.setKey(name);
    _do(
      'Rename ${_nameOf(tag)}',
      () => set(name),
      () => set(before),
      key: key,
      select: tag,
    );
    return null;
  }

  static void _insert(Tag parent, int index, String name, Tag tag) {
    if (parent is CompoundTag) {
      parent.insert(index, name, tag);
    } else {
      tag.setKey('');
      (parent as ListTag).insert(index, tag);
    }
  }

  static void _remove(Tag parent, Tag tag) {
    if (parent is CompoundTag) {
      parent.remove(tag.getKey());
    } else {
      (parent as ListTag).removeAt(indexOf(tag));
    }
  }

  static bool accepts(Tag parent, TagType type) =>
      parent is CompoundTag || parent is ListTag && parent.accepts(type);

  /// Puts [tag] into [parent], at the end unless [index] says otherwise, and
  /// selects it. Returns false if [parent] is a list of another type.
  bool insert(
    Tag parent,
    Tag tag, {
    String name = '',
    int? index,
    String what = 'Add',
  }) {
    if (!accepts(parent, tag.getTagType())) return false;
    final at = index ?? childrenOf(parent).length;
    if (parent is CompoundTag) name = freeName(parent, name);
    _expanded.add(parent);
    _do(
      parent is CompoundTag ? '$what “$name”' : '$what entry',
      () => _insert(parent, at, name, tag),
      () => _remove(parent, tag),
      select: tag,
    );
    return true;
  }

  void delete(Tag tag) {
    final parent = tag.getParent;
    if (parent == null) return;
    final index = indexOf(tag);
    final name = tag.getKey();
    final siblings = childrenOf(parent);
    final next = index + 1 < siblings.length
        ? siblings[index + 1]
        : index > 0
        ? siblings[index - 1]
        : parent;
    _do(
      'Delete ${_nameOf(tag)}',
      () => _remove(parent, tag),
      () => _insert(parent, index, name, tag),
      select: next,
    );
  }

  bool canMove(Tag tag, int by) {
    final parent = tag.getParent;
    if (parent == null) return false;
    final to = indexOf(tag) + by;
    return to >= 0 && to < childrenOf(parent).length;
  }

  /// Moves [tag] up or down among its siblings.
  void move(Tag tag, int by) {
    if (!canMove(tag, by)) return;
    final parent = tag.getParent!;
    final from = indexOf(tag);
    final name = tag.getKey();
    void put(int index) {
      _remove(parent, tag);
      _insert(parent, index, name, tag);
    }

    _do('Move ${_nameOf(tag)}', () => put(from + by), () => put(from));
  }

  void duplicate(Tag tag) {
    final parent = tag.getParent;
    if (parent == null) return;
    insert(
      parent,
      tag.copy(),
      name: tag.getKey(),
      index: indexOf(tag) + 1,
      what: 'Duplicate',
    );
  }

  /// Why [type] can't take the place of [tag], or null if it can.
  String? replaceProblem(Tag tag, TagType type) {
    final parent = tag.getParent;
    if (parent == null && !type.isContainer) {
      return 'A file has to hold a Compound or a List';
    }
    if (parent is ListTag &&
        parent.size() > 1 &&
        type != parent.getListTagType) {
      return 'This list can only hold ${parent.getListTagType.label} entries';
    }
    return null;
  }

  /// Puts [other] in the place of [tag], under the same name. Returns what is
  /// wrong, or null when it's done.
  String? replace(Tag tag, Tag other, {String? label}) {
    final problem = replaceProblem(tag, other.getTagType());
    if (problem != null) return problem;
    final parent = tag.getParent;
    final name = tag.getKey();
    final index = indexOf(tag);
    other.setKey(name);
    void put(Tag from, Tag to) {
      if (parent == null) {
        _document.root = to;
      } else {
        _remove(parent, from);
        _insert(parent, index, name, to);
      }
      if (_expanded.contains(from)) _expanded.add(to);
      if (identical(_folder, from)) _folder = to;
    }

    _do(
      label ?? 'Edit ${_nameOf(tag)}',
      () => put(tag, other),
      () => put(other, tag),
      select: other,
    );
    return null;
  }

  /// The types [tag] could be turned into without losing anything.
  List<TagType> conversions(Tag tag) => [
    for (final type in tagTypes)
      if (replaceProblem(tag, type) == null && convertTag(tag, type) != null)
        type,
  ];

  void convert(Tag tag, TagType type) {
    final other = convertTag(tag, type);
    if (other != null) {
      replace(tag, other, label: 'Turn ${_nameOf(tag)} into ${type.label}');
    }
  }

  static String _nameOf(Tag tag) {
    final parent = tag.getParent;
    if (parent == null) return 'the root';
    if (parent is ListTag) return 'entry ${indexOf(tag)}';
    return '“${drawable(tag.getKey())}”';
  }

  // Copying. The text goes to the system's clipboard, so it can be pasted
  // elsewhere, such as into a command.

  static ({String name, Tag tag, String text})? _clip;

  String copy(Tag tag) {
    final text = SnbtIo.writeToString(
      tag,
      pretty: tag.getTagType().isContainer,
    );
    _clip = (name: tag.getKey(), tag: tag.copy(), text: text);
    return text;
  }

  /// Pastes [text] into [at], or after it if nothing can go into it. Returns
  /// what is wrong, or null when it's done.
  String? paste(Tag at, String text) {
    final clip = _clip;
    Tag tag;
    var name = 'pasted';
    if (clip != null && clip.text == text) {
      tag = clip.tag.copy();
      if (clip.name.isNotEmpty) name = clip.name;
    } else {
      try {
        tag = SnbtIo.readValueFromString(text);
      } on FormatException {
        try {
          tag = SnbtIo.readFromString(text);
          name = tag.getKey();
        } on FormatException {
          return 'What you copied is not SNBT';
        }
      }
    }
    final type = tag.getTagType();
    final inside = at.getTagType().isContainer;
    final parent = inside ? at : at.getParent!;
    if (!accepts(parent, type)) {
      return 'This list can only hold '
          '${(parent as ListTag).getListTagType.label} entries, '
          'and you copied a ${type.label}';
    }
    insert(
      parent,
      tag,
      name: name,
      index: inside ? null : indexOf(at) + 1,
      what: 'Paste',
    );
    return null;
  }

  // Searching

  static const maxHits = 1000;

  /// The tags whose name or value has [query] in it, at most [maxHits].
  List<Tag> search(String query) {
    final wanted = query.trim().toLowerCase();
    final hits = <Tag>[];
    if (wanted.isEmpty) return hits;
    void visit(Tag tag) {
      if (hits.length >= maxHits) return;
      final type = tag.getTagType();
      if (tag.getKey().toLowerCase().contains(wanted) ||
          (type.isNumber || type.isText) &&
              valueText(tag).toLowerCase().contains(wanted) ||
          uuidOf(tag)?.toString().contains(wanted) == true) {
        hits.add(tag);
      }
      childrenOf(tag).forEach(visit);
    }

    visit(root);
    return hits;
  }
}
