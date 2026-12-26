import 'package:material_ui/material_ui.dart';

/// A text field that applies what is typed right away, as long as it is valid.
/// There is nothing to confirm, and so nothing to lose by clicking elsewhere.
class LiveField extends StatefulWidget {
  const LiveField({
    super.key,
    required this.text,
    required this.check,
    required this.onChanged,
    this.label,
    this.focusNode,
    this.autofocus = false,
    this.multiline = false,
    this.number = false,
    this.dense = false,
    this.inline = false,
  });

  /// What the document holds. Typing something that means the same, such as
  /// `+5` or `5.0` for `5`, leaves the typed text alone.
  final String text;

  /// What is wrong with a text, or null.
  final String? Function(String text) check;

  /// Called with valid text only. [key] is the same until the field loses the
  /// focus, so that everything typed until then is undone at once.
  final void Function(String text, Object key) onChanged;
  final String? label;
  final FocusNode? focusNode;
  final bool autofocus;
  final bool multiline;
  final bool number;
  final bool dense;

  /// Shows a mistake as an icon with a tooltip, where there is no room below.
  final bool inline;

  @override
  State<LiveField> createState() => _LiveFieldState();
}

class _LiveFieldState extends State<LiveField> {
  late final _controller = TextEditingController(text: widget.text);
  FocusNode? _ownFocus;
  FocusNode get _focus => widget.focusNode ?? (_ownFocus ??= FocusNode());
  Object _key = Object();
  bool _typing = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _focus.addListener(_focusChanged);
  }

  @override
  void didUpdateWidget(LiveField old) {
    super.didUpdateWidget(old);
    if (old.focusNode != widget.focusNode) {
      (old.focusNode ?? _ownFocus)?.removeListener(_focusChanged);
      _focus.addListener(_focusChanged);
    }
    // Changed by something else, such as undo.
    if (old.text != widget.text && !_typing) {
      _controller.text = widget.text;
      _error = null;
    }
  }

  void _focusChanged() {
    if (_focus.hasFocus) return;
    _key = Object();
    // What could not be applied is not in the document, so don't pretend.
    if (mounted) {
      setState(() {
        _error = null;
        if (_controller.text != widget.text) _controller.text = widget.text;
      });
    }
  }

  @override
  void dispose() {
    _focus.removeListener(_focusChanged);
    _ownFocus?.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _changed(String text) {
    final error = widget.check(text);
    setState(() => _error = error);
    if (error != null) return;
    // The document answers with a rebuild, now or in the next frame.
    _typing = true;
    widget.onChanged(text, _key);
    WidgetsBinding.instance.addPostFrameCallback((_) => _typing = false);
  }

  @override
  Widget build(BuildContext context) => TextField(
    controller: _controller,
    focusNode: _focus,
    autofocus: widget.autofocus,
    autocorrect: false,
    enableSuggestions: !widget.number,
    minLines: 1,
    maxLines: widget.multiline ? 12 : 1,
    keyboardType: widget.number
        ? const TextInputType.numberWithOptions(signed: true, decimal: true)
        : widget.multiline
        ? TextInputType.multiline
        : TextInputType.text,
    decoration: InputDecoration(
      labelText: widget.label,
      errorText: widget.inline ? null : _error,
      suffixIcon: widget.inline && _error != null
          ? Tooltip(
              message: _error,
              child: Icon(
                Icons.error_outline_rounded,
                color: Theme.of(context).colorScheme.error,
              ),
            )
          : null,
      errorMaxLines: 3,
      isDense: widget.dense,
      border: const OutlineInputBorder(),
    ),
    onChanged: _changed,
  );
}
