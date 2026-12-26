import 'package:libac_dart/nbt/Tag.dart';
import 'package:material_ui/material_ui.dart';

import '../model/editor_model.dart';
import '../model/tag_values.dart';
import 'live_field.dart';

/// The numbers of an array, one to a line. Only those on screen are built, so
/// thousands are no problem.
class ArrayEditor extends StatefulWidget {
  const ArrayEditor({super.key, required this.model, required this.array});
  final EditorModel model;
  final Tag array;

  @override
  State<ArrayEditor> createState() => _ArrayEditorState();
}

class _ArrayEditorState extends State<ArrayEditor> {
  static const _rowHeight = 52.0;
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _add() {
    final numbers = NumberArray(widget.array);
    widget.model.insertArrayNumber(widget.array, numbers.length, numbers.zero);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.jumpTo(_scroll.position.maxScrollExtent);
      }
    });
  }

  Future<void> _editAll() async {
    final numbers = NumberArray(widget.array);
    final values = await showDialog<List<Object>>(
      context: context,
      builder: (_) => _AllNumbersDialog(numbers: numbers),
    );
    if (values != null) widget.model.setArray(widget.array, values);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final numbers = NumberArray(widget.array);
    final type = numbers.elementType;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  numbers.length == 0
                      ? 'No numbers yet'
                      : count(numbers.length, 'number'),
                  style: theme.textTheme.titleSmall,
                ),
              ),
              TextButton.icon(
                onPressed: _editAll,
                icon: const Icon(Icons.edit_note_rounded),
                label: const Text('Edit all'),
              ),
              IconButton.filledTonal(
                tooltip: 'Add a number',
                onPressed: _add,
                icon: const Icon(Icons.add_rounded),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: ListView.builder(
            controller: _scroll,
            itemExtent: _rowHeight,
            padding: const EdgeInsets.fromLTRB(16, 0, 8, 16),
            itemCount: numbers.length,
            itemBuilder: (context, index) => Row(
              children: [
                SizedBox(
                  width: 52,
                  child: Text(
                    '$index',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                Expanded(
                  child: _NumberRow(
                    key: ValueKey(index),
                    model: widget.model,
                    array: widget.array,
                    index: index,
                    type: type,
                    text: '${numbers[index]}',
                  ),
                ),
                IconButton(
                  tooltip: 'Remove',
                  icon: const Icon(Icons.close_rounded, size: 18),
                  onPressed: () =>
                      widget.model.removeArrayNumber(widget.array, index),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _NumberRow extends StatelessWidget {
  const _NumberRow({
    super.key,
    required this.model,
    required this.array,
    required this.index,
    required this.type,
    required this.text,
  });
  final EditorModel model;
  final Tag array;
  final int index;
  final TagType type;
  final String text;

  @override
  Widget build(BuildContext context) => LiveField(
    text: text,
    dense: true,
    number: true,
    inline: true,
    check: (text) => parseValue(type, text).error,
    onChanged: (text, key) => model.setArrayNumber(
      array,
      index,
      parseValue(type, text).value!,
      key: (key, index),
    ),
  );
}

class _AllNumbersDialog extends StatefulWidget {
  const _AllNumbersDialog({required this.numbers});
  final NumberArray numbers;

  @override
  State<_AllNumbersDialog> createState() => _AllNumbersDialogState();
}

class _AllNumbersDialogState extends State<_AllNumbersDialog> {
  late final _text = TextEditingController(text: widget.numbers.text);
  String? _error;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _apply() {
    final (:values, :error) = widget.numbers.parse(_text.text);
    if (error != null) {
      setState(() => _error = error);
    } else {
      Navigator.pop(context, values);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Edit all numbers'),
    content: SizedBox(
      width: 520,
      child: TextField(
        controller: _text,
        autofocus: true,
        minLines: 4,
        maxLines: 12,
        decoration: InputDecoration(
          helperText: 'Put commas, spaces or new lines between them',
          errorText: _error,
          errorMaxLines: 3,
          border: const OutlineInputBorder(),
        ),
        onChanged: (_) {
          if (_error != null) setState(() => _error = null);
        },
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(onPressed: _apply, child: const Text('Apply')),
    ],
  );
}
