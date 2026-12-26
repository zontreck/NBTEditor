import 'package:libac_dart/nbt/Tag.dart';
import 'package:libac_dart/nbt/impl/CompoundTag.dart';
import 'package:libac_dart/nbt/impl/ListTag.dart';
import 'package:material_ui/material_ui.dart';

import '../model/editor_model.dart';
import '../model/tag_values.dart';
import 'common.dart';
import 'inspector.dart';
import 'tag_actions.dart';

/// One compound or list at a time, for narrow screens: a tree would run out of
/// room after a few levels. Works like folders in a file manager.
class FolderView extends StatelessWidget {
  const FolderView({super.key, required this.model});
  final EditorModel model;

  void _open(BuildContext context, Tag tag) {
    if (tag.getTagType().isContainer) {
      model.openFolder(tag);
    } else {
      editTag(context, model, tag);
    }
  }

  @override
  Widget build(BuildContext context) {
    final folder = model.folder;
    final children = EditorModel.childrenOf(folder);
    final colors = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // At the top, the title already says it.
        if (folder.hasParent)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Breadcrumbs(
                tag: folder,
                fileName: model.fileName,
                onOpen: model.openFolder,
              ),
            ),
          ),
        const Divider(height: 1),
        Expanded(
          child: children.isEmpty
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Nothing in here yet',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        onPressed: TagActions(context, model, folder).add,
                        icon: const Icon(Icons.add_rounded),
                        label: Text(
                          folder is CompoundTag ? 'Add tag' : 'Add entry',
                        ),
                      ),
                    ],
                  ),
                )
              : ListView.builder(
                  // Each folder remembers where it was scrolled to.
                  key: PageStorageKey(identityHashCode(folder)),
                  // The last line stays clear of the add button.
                  padding: EdgeInsets.only(
                    bottom: 88 + MediaQuery.paddingOf(context).bottom,
                  ),
                  itemCount: children.length,
                  itemBuilder: (context, index) {
                    final tag = children[index];
                    final type = tag.getTagType();
                    final actions = TagActions(context, model, tag);
                    return GestureDetector(
                      onSecondaryTapUp: (details) => actions.showMenuAt(
                        details.globalPosition,
                        onEdit: () => editTag(context, model, tag),
                      ),
                      onLongPressStart: (details) => actions.showMenuAt(
                        details.globalPosition,
                        onEdit: () => editTag(context, model, tag),
                      ),
                      child: ListTile(
                        leading: TypeBadge(type, size: 24),
                        title: Text(
                          folder is ListTag ? 'Entry $index' : titleOf(tag),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          describe(tag),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        contentPadding: const EdgeInsets.only(left: 16),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (type.isContainer)
                              Icon(
                                Icons.chevron_right_rounded,
                                color: colors.onSurfaceVariant,
                              ),
                            PopupMenuButton<VoidCallback>(
                              tooltip: 'More',
                              icon: const Icon(Icons.more_vert_rounded),
                              onSelected: (action) => action(),
                              itemBuilder: (_) => actions.menuItems(
                                onEdit: () => editTag(context, model, tag),
                              ),
                            ),
                          ],
                        ),
                        onTap: () => _open(context, tag),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

/// Edits [tag] in a sheet, or on a page of its own if it has many numbers.
Future<void> editTag(BuildContext context, EditorModel model, Tag tag) {
  model.select(tag);
  Widget editor({required bool actions}) => ListenableBuilder(
    listenable: model,
    // It is still there while the sheet closes after a delete or an undo.
    builder: (context, _) => Inspector(
      model: model,
      tag: tag,
      autofocus: true,
      showActions: actions,
    ),
  );
  if (tag.getTagType().isArray) {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          appBar: AppBar(title: Text(titleOf(tag))),
          body: SafeArea(child: editor(actions: false)),
        ),
      ),
    );
  }
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (context) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Flexible(child: editor(actions: false)),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: FilledButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Done'),
            ),
          ),
        ],
      ),
    ),
  );
}
