import 'package:libac_dart/nbt/Tag.dart';
import 'package:libac_dart/nbt/impl/CompoundTag.dart';
import 'package:libac_dart/nbt/impl/ListTag.dart';
import 'package:material_ui/material_ui.dart';

import '../model/tag_values.dart';
import 'common.dart';

/// Asks for a type, a name and a value all at once.
class AddTagDialog extends StatefulWidget {
  const AddTagDialog({super.key, required this.parent});
  final Tag parent;

  @override
  State<AddTagDialog> createState() => _AddTagDialogState();
}

class _AddTagDialogState extends State<AddTagDialog> {
  static TagType _last = TagType.String;

  late final _fixed = switch (widget.parent) {
    ListTag list when list.size() > 0 => list.getListTagType,
    _ => null,
  };
  late final bool _named = widget.parent is CompoundTag;
  late TagType _type = _fixed ?? _last;
  final _name = TextEditingController();
  final _value = TextEditingController();

  /// Mistakes are only pointed out after trying to add.
  bool _tried = false;

  @override
  void dispose() {
    _name.dispose();
    _value.dispose();
    super.dispose();
  }

  bool get _hasValue => _type.isNumber || _type.isText;

  String? get _nameError {
    if (!_named) return null;
    if (_name.text.isEmpty) return 'Give it a name';
    if ((widget.parent as CompoundTag).containsKey(_name.text)) {
      return 'There already is a “${_name.text}” here';
    }
    return parseValue(TagType.String, _name.text).error;
  }

  // Left empty, a number is zero.
  ({Object? value, String? error}) get _parsed => parseValue(
    _type,
    _type.isNumber && _value.text.trim().isEmpty ? '0' : _value.text,
  );

  void _add() {
    if (_nameError != null || _hasValue && _parsed.error != null) {
      setState(() => _tried = true);
      return;
    }
    if (_fixed == null) _last = _type;
    final tag = Tag.makeTagOfType(_type);
    if (_hasValue) tag.setValue(_parsed.value);
    Navigator.pop(context, (name: _name.text, tag: tag));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: Text(_named ? 'Add tag' : 'Add entry'),
      scrollable: true,
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_named) ...[
              TextField(
                controller: _name,
                autofocus: true,
                autocorrect: false,
                textInputAction: _hasValue
                    ? TextInputAction.next
                    : TextInputAction.done,
                decoration: InputDecoration(
                  labelText: 'Name',
                  border: const OutlineInputBorder(),
                  errorText: _tried ? _nameError : null,
                ),
                onChanged: (_) => setState(() {}),
                onSubmitted: _hasValue ? null : (_) => _add(),
              ),
              const SizedBox(height: 16),
            ],
            if (_fixed == null) ...[
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final type in tagTypes)
                    ChoiceChip(
                      avatar: TypeBadge(type, size: 16),
                      label: Text(type.label),
                      showCheckmark: false,
                      selected: type == _type,
                      onSelected: (_) => setState(() => _type = type),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                _type.hint,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
            if (_hasValue) ...[
              const SizedBox(height: 16),
              TextField(
                controller: _value,
                autofocus: !_named,
                autocorrect: false,
                keyboardType: _type.isText
                    ? TextInputType.text
                    : const TextInputType.numberWithOptions(
                        signed: true,
                        decimal: true,
                      ),
                decoration: InputDecoration(
                  labelText: _type.isText ? 'Text' : 'Value',
                  hintText: _type.isNumber ? '0' : null,
                  border: const OutlineInputBorder(),
                  errorText: _type.isNumber || _tried ? _parsed.error : null,
                ),
                onChanged: (_) => setState(() {}),
                onSubmitted: (_) => _add(),
              ),
            ] else if (_fixed == null) ...[
              const SizedBox(height: 8),
              Text(
                'It starts out empty. Fill it after adding it.',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _add, child: const Text('Add')),
      ],
    );
  }
}
