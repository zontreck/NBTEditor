import 'package:flutter/services.dart';
import 'package:libac_dart/nbt/Tag.dart';
import 'package:libac_dart/nbt/impl/CompoundTag.dart';
import 'package:libac_dart/nbt/impl/ListTag.dart';
import 'package:material_ui/material_ui.dart';

import '../model/editor_model.dart';
import '../model/nbt_path.dart';
import '../model/tag_values.dart';
import 'add_dialog.dart';
import 'common.dart';
import 'snbt_page.dart';

/// What can be done to a tag, for menus, buttons and keys alike.
class TagActions {
  final BuildContext context;
  final EditorModel model;
  final Tag tag;
  const TagActions(this.context, this.model, this.tag);

  /// Asks for a new tag and puts it into [tag].
  Future<void> add() async {
    final tag = this.tag;
    // There is nothing to ask when an entry has neither a name nor a value.
    if (tag is ListTag && tag.size() > 0) {
      final type = tag.getListTagType;
      if (type.isContainer || type.isArray) {
        model.insert(tag, Tag.makeTagOfType(type));
        return;
      }
    }
    final result = await showDialog<({String name, Tag tag})>(
      context: context,
      builder: (_) => AddTagDialog(parent: tag),
    );
    if (result != null) model.insert(tag, result.tag, name: result.name);
  }

  Future<void> copy() async {
    await Clipboard.setData(ClipboardData(text: model.copy(tag)));
    if (context.mounted) showMessage(context, 'Copied as SNBT');
  }

  Future<void> cut() async {
    await Clipboard.setData(ClipboardData(text: model.copy(tag)));
    model.delete(tag);
  }

  Future<void> paste() async {
    final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text ?? '';
    if (!context.mounted) return;
    final problem = text.trim().isEmpty
        ? 'There is nothing to paste'
        : model.paste(tag, text);
    if (problem != null) showMessage(context, problem, isError: true);
  }

  Future<void> copyPath() async {
    await Clipboard.setData(ClipboardData(text: NbtPath.of(tag)));
    if (context.mounted) showMessage(context, 'Path copied');
  }

  void delete() {
    final messenger = ScaffoldMessenger.of(context);
    final name = titleOf(tag);
    final large =
        tag.getTagType().isContainer && EditorModel.childrenOf(tag).isNotEmpty;
    model.delete(tag);
    // Deleting a whole group by accident is easy to miss.
    if (large) {
      messenger
        ..clearSnackBars()
        ..showSnackBar(
          SnackBar(
            content: Text('Deleted $name'),
            behavior: SnackBarBehavior.floating,
            width: MediaQuery.sizeOf(context).width > 560 ? 400 : null,
            persist: false,
            action: SnackBarAction(label: 'Undo', onPressed: model.undo),
          ),
        );
    }
  }

  void editAsText() => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => SnbtPage(model: model, tag: tag),
    ),
  );

  /// The menu of [tag], at [position] on the screen.
  Future<void> showMenuAt(Offset position, {VoidCallback? onEdit}) async {
    final action = await showMenu<VoidCallback>(
      context: context,
      position: RelativeRect.fromSize(
        position & Size.zero,
        MediaQuery.sizeOf(context),
      ),
      items: menuItems(onEdit: onEdit),
    );
    action?.call();
  }

  List<PopupMenuEntry<VoidCallback>> menuItems({VoidCallback? onEdit}) {
    final type = tag.getTagType();
    final hasParent = tag.hasParent;
    PopupMenuItem<VoidCallback> item(
      String label,
      IconData icon,
      VoidCallback action, {
      String? keys,
      bool enabled = true,
    }) => PopupMenuItem(
      value: action,
      enabled: enabled,
      height: 40,
      child: Row(
        children: [
          Icon(icon, size: 18),
          const SizedBox(width: 12),
          Expanded(child: Text(label)),
          if (keys != null) ...[
            const SizedBox(width: 24),
            Text(
              keys,
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );

    final conversions = model.conversions(tag);
    return [
      if (onEdit != null) item('Edit', Icons.edit_outlined, onEdit),
      if (type.isContainer)
        item(
          tag is CompoundTag ? 'Add tag' : 'Add entry',
          Icons.add_rounded,
          add,
        ),
      item('Edit as text', Icons.code_rounded, editAsText),
      if (conversions.isNotEmpty)
        item('Change type…', Icons.swap_horiz_rounded, () {
          _chooseType(conversions);
        }),
      const PopupMenuDivider(),
      item('Copy', Icons.copy_rounded, copy, keys: shortcut('C')),
      if (hasParent)
        item('Cut', Icons.content_cut_rounded, cut, keys: shortcut('X')),
      item(
        type.isContainer ? 'Paste into' : 'Paste after',
        Icons.paste_rounded,
        paste,
        keys: shortcut('V'),
      ),
      if (hasParent)
        item(
          'Duplicate',
          Icons.control_point_duplicate_rounded,
          () => model.duplicate(tag),
          keys: shortcut('D'),
        ),
      if (hasParent) item('Copy path', Icons.route_rounded, copyPath),
      if (hasParent) ...[
        const PopupMenuDivider(),
        item(
          'Move up',
          Icons.arrow_upward_rounded,
          () => model.move(tag, -1),
          enabled: model.canMove(tag, -1),
        ),
        item(
          'Move down',
          Icons.arrow_downward_rounded,
          () => model.move(tag, 1),
          enabled: model.canMove(tag, 1),
        ),
        const PopupMenuDivider(),
        item(
          'Delete',
          Icons.delete_outline_rounded,
          delete,
          keys: usesCommandKey ? '⌫' : 'Del',
        ),
      ],
    ];
  }

  Future<void> _chooseType(List<TagType> types) async {
    final type = await showDialog<TagType>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text('Turn ${titleOf(tag)} into'),
        children: [
          for (final type in types)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, type),
              child: Row(
                children: [
                  TypeBadge(type),
                  const SizedBox(width: 12),
                  Text(type.label),
                ],
              ),
            ),
        ],
      ),
    );
    if (type != null) model.convert(tag, type);
  }
}
