import 'package:libac_dart/nbt/Tag.dart';
import 'package:libac_dart/nbt/impl/CompoundTag.dart';
import 'package:libac_dart/nbt/impl/IntArrayTag.dart';
import 'package:libac_dart/nbt/impl/ListTag.dart';
import 'package:libac_dart/utils/uuid/NbtUUID.dart';
import 'package:libac_dart/utils/uuid/UUID.dart';
import 'package:material_ui/material_ui.dart';

import '../model/editor_model.dart';
import '../model/tag_values.dart';
import 'array_editor.dart';
import 'common.dart';
import 'live_field.dart';
import 'tag_actions.dart';

/// Shows one tag and edits it. Changes count as soon as they are typed.
class Inspector extends StatelessWidget {
  const Inspector({
    super.key,
    required this.model,
    required this.tag,
    this.valueFocus,
    this.nameFocus,
    this.autofocus = false,
    this.showActions = true,
  });
  final EditorModel model;
  final Tag tag;
  final FocusNode? valueFocus;
  final FocusNode? nameFocus;

  /// Starts with the cursor in the value.
  final bool autofocus;
  final bool showActions;

  @override
  Widget build(BuildContext context) {
    final type = tag.getTagType();
    final head = <Widget>[
      _Header(model: model, tag: tag, showActions: showActions),
      const SizedBox(height: 16),
      if (tag.getParent is! ListTag)
        Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: LiveField(
            key: ValueKey(('name', identityHashCode(tag))),
            label: tag.hasParent ? 'Name' : 'Name (usually empty)',
            text: tag.getKey(),
            focusNode: nameFocus,
            check: (text) => model.nameProblem(tag, text),
            onChanged: (text, key) => model.rename(tag, text, key: key),
          ),
        ),
      if (type.isNumber || type.isText)
        _ScalarField(
          model: model,
          tag: tag,
          focusNode: valueFocus,
          autofocus: autofocus,
        ),
      if (tag case final IntArrayTag array when array.value.length == 4)
        Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: LiveField(
            key: ValueKey(('uuid', identityHashCode(tag))),
            label: 'As a UUID',
            text: '${uuidOf(tag)}',
            check: (text) => UUID.validate(text.trim())
                ? null
                : 'This is not a complete UUID',
            onChanged: (text, key) => model.setArray(
              tag,
              NbtUUID.fromUUID(UUID.parse(text.trim())).toInts(),
              key: key,
            ),
          ),
        ),
    ];

    if (type.isArray) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: head,
            ),
          ),
          Expanded(
            child: ArrayEditor(
              key: ValueKey(identityHashCode(tag)),
              model: model,
              array: tag,
            ),
          ),
        ],
      );
    }
    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.all(16),
      children: [
        ...head,
        if (type.isContainer) _Contents(model: model, tag: tag),
      ],
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.model,
    required this.tag,
    required this.showActions,
  });
  final EditorModel model;
  final Tag tag;
  final bool showActions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final actions = TagActions(context, model, tag);
    final type = tag.getTagType();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            TypeBadge(type, size: 26),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    titleOf(tag, fileName: model.fileName),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleMedium,
                  ),
                  Text(
                    type.label,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            if (showActions)
              PopupMenuButton<VoidCallback>(
                tooltip: 'More',
                icon: const Icon(Icons.more_vert_rounded),
                onSelected: (action) => action(),
                itemBuilder: (_) => actions.menuItems(),
              ),
          ],
        ),
      ],
    );
  }
}

class _ScalarField extends StatelessWidget {
  const _ScalarField({
    required this.model,
    required this.tag,
    required this.focusNode,
    required this.autofocus,
  });
  final EditorModel model;
  final Tag tag;
  final FocusNode? focusNode;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final type = tag.getTagType();
    final text = valueText(tag);
    final theme = Theme.of(context);
    if (type.isText && drawable(text) != text) {
      return Text(
        'This holds raw bytes that are not text, so it can’t be edited here. '
        'It is kept as it is.\n\n${drawable(text)}',
        style: theme.textTheme.bodyMedium,
      );
    }
    final isSwitch = type == TagType.Byte && (text == '0' || text == '1');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LiveField(
          key: ValueKey(('value', identityHashCode(tag))),
          label: type.isText ? 'Text' : 'Value',
          text: text,
          focusNode: focusNode,
          autofocus: autofocus,
          multiline: type.isText,
          number: type.isNumber,
          check: (text) => parseValue(type, text).error,
          onChanged: (text, key) =>
              model.setValue(tag, parseValue(type, text).value!, key: key),
        ),
        if (isSwitch)
          SwitchListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 4),
            title: Text(text == '1' ? 'On' : 'Off'),
            subtitle: const Text('Most Bytes with 0 or 1 mean no or yes'),
            value: text == '1',
            onChanged: (on) => model.setValue(tag, on ? 1 : 0),
          )
        else if (!type.isText)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
            child: Text(
              type.hint,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
      ],
    );
  }
}

class _Contents extends StatelessWidget {
  const _Contents({required this.model, required this.tag});
  final EditorModel model;
  final Tag tag;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final actions = TagActions(context, model, tag);
    final tag_ = tag;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(switch (tag_) {
          CompoundTag(isEmpty: true) => 'Nothing in here yet.',
          CompoundTag() => 'Holds ${count(tag_.length, 'tag')}.',
          ListTag() when tag_.size() == 0 =>
            'Nothing in here yet. The first entry decides which type the list '
                'holds.',
          ListTag() =>
            'Holds ${count(tag_.size(), 'entry', 'entries')} of type '
                '${tag_.getListTagType.label}.',
          _ => '',
        }, style: theme.textTheme.bodyMedium),
        const SizedBox(height: 16),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              onPressed: actions.add,
              icon: const Icon(Icons.add_rounded),
              label: Text(tag is CompoundTag ? 'Add tag' : 'Add entry'),
            ),
            OutlinedButton.icon(
              onPressed: actions.editAsText,
              icon: const Icon(Icons.code_rounded),
              label: const Text('Edit as text'),
            ),
          ],
        ),
      ],
    );
  }
}
