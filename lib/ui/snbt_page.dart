import 'dart:async';

import 'package:flutter/services.dart';
import 'package:libac_dart/nbt/SnbtIo.dart';
import 'package:libac_dart/nbt/SnbtParser.dart';
import 'package:libac_dart/nbt/Tag.dart';
import 'package:material_ui/material_ui.dart';

import '../model/editor_model.dart';
import 'common.dart';

/// Edits a tag, with everything in it, as SNBT text. Nothing changes until it
/// is applied, and only text without mistakes can be.
class SnbtPage extends StatefulWidget {
  const SnbtPage({super.key, required this.model, required this.tag});
  final EditorModel model;
  final Tag tag;

  /// Text fields get too slow beyond this.
  static const maxLength = 1000000;

  @override
  State<SnbtPage> createState() => _SnbtPageState();
}

class _SnbtPageState extends State<SnbtPage> {
  late final _original = _textOf(widget.tag);
  late final bool _tooLarge = _original.length > SnbtPage.maxLength;
  late final _text = SnbtController(text: _tooLarge ? '' : _original)
    ..selection = const TextSelection.collapsed(offset: 0);
  final _focus = FocusNode();
  final _find = TextEditingController();
  final _findFocus = FocusNode();
  bool _finding = false;
  Timer? _checking;
  String? _problem;
  int? _problemAt;
  late String _lastText;

  @override
  void initState() {
    super.initState();
    _lastText = _text.text;
    _text.addListener(_changed);
  }

  @override
  void dispose() {
    _checking?.cancel();
    _text.dispose();
    _focus.dispose();
    _find.dispose();
    _findFocus.dispose();
    super.dispose();
  }

  /// Text fields have no good tabs. In here they only ever indent, as those in
  /// strings are escaped.
  static String _textOf(Tag tag) =>
      SnbtIo.writeToString(tag).replaceAll('\t', '  ');

  bool get _isChanged => !_tooLarge && _text.text != _original;

  void _changed() {
    if (_text.text == _lastText) return; // only the cursor moved
    _lastText = _text.text;
    _checking?.cancel();
    _checking = Timer(const Duration(milliseconds: 400), () {
      if (mounted) setState(_check);
    });
    setState(() {});
  }

  Tag? _check() {
    _checking?.cancel();
    _problem = null;
    _problemAt = null;
    try {
      final tag = SnbtIo.readValueFromString(_text.text);
      _problem = widget.model.replaceProblem(widget.tag, tag.getTagType());
      return _problem == null ? tag : null;
    } on SnbtException catch (e) {
      _problem = '$e';
      _problemAt = e.offset;
      return null;
    }
  }

  void _select(int from, int to) {
    _focus.requestFocus();
    _text.selection = TextSelection(baseOffset: from, extentOffset: to);
  }

  void _goToProblem() {
    final at = _problemAt!.clamp(0, _text.text.length);
    _select(at, (at + 1).clamp(0, _text.text.length));
  }

  void _findNext() {
    final wanted = _find.text.toLowerCase();
    if (wanted.isEmpty) return;
    final text = _text.text.toLowerCase();
    final from = _text.selection.isValid ? _text.selection.end : 0;
    var at = text.indexOf(wanted, from);
    if (at < 0) at = text.indexOf(wanted);
    if (at < 0) {
      showMessage(context, 'Nothing found');
    } else {
      _select(at, at + wanted.length);
    }
  }

  void _toggleFind() {
    setState(() => _finding = !_finding);
    _finding ? _findFocus.requestFocus() : _focus.requestFocus();
  }

  void _format() {
    final tag = setAndCheck();
    if (tag != null) _text.text = _textOf(tag);
  }

  Tag? setAndCheck() {
    Tag? tag;
    setState(() => tag = _check());
    return tag;
  }

  void _apply() {
    if (!_isChanged) {
      Navigator.pop(context);
      return;
    }
    final tag = setAndCheck();
    if (tag == null) {
      if (_problemAt != null) _goToProblem();
      return;
    }
    widget.model.replace(widget.tag, tag);
    Navigator.pop(context);
  }

  Future<void> _leave() async {
    final leave = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Discard your changes?'),
        content: const Text(
          'What you changed in this text is not applied yet.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep editing'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Discard'),
          ),
        ],
      ),
    );
    if (leave == true && mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final edges = MediaQuery.paddingOf(context);
    final meta = usesCommandKey;
    return PopScope(
      canPop: !_isChanged,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: CallbackShortcuts(
        bindings: {
          SingleActivator(LogicalKeyboardKey.keyF, meta: meta, control: !meta):
              _toggleFind,
          SingleActivator(LogicalKeyboardKey.enter, meta: meta, control: !meta):
              _apply,
        },
        child: Scaffold(
          appBar: AppBar(
            leading: const CloseButton(),
            title: Text(
              '${titleOf(widget.tag, fileName: widget.model.fileName)} as text',
            ),
            actions: _tooLarge
                ? null
                : [
                    IconButton(
                      tooltip: 'Find (${shortcut('F')})',
                      onPressed: _toggleFind,
                      icon: const Icon(Icons.search_rounded),
                    ),
                    IconButton(
                      tooltip: 'Tidy up the text',
                      onPressed: _format,
                      icon: const Icon(Icons.format_align_left_rounded),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: FilledButton(
                        onPressed: _apply,
                        child: const Text('Apply'),
                      ),
                    ),
                  ],
          ),
          body: _tooLarge
              ? Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 440),
                    child: const Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        'This is too much text to edit in one piece. Open a '
                        'smaller part of it as text instead, or save the whole '
                        'file as SNBT.',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
                )
              // The colors go to the edges, and what is in them doesn't.
              : SafeArea(
                  right: false,
                  bottom: false,
                  child: Column(
                    children: [
                      if (_finding)
                        Padding(
                          padding: EdgeInsets.fromLTRB(
                            16,
                            0,
                            8 + edges.right,
                            8,
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: _find,
                                  focusNode: _findFocus,
                                  decoration: const InputDecoration(
                                    hintText: 'Find in this text',
                                    isDense: true,
                                    border: OutlineInputBorder(),
                                  ),
                                  onSubmitted: (_) => _findNext(),
                                ),
                              ),
                              IconButton(
                                tooltip: 'Next',
                                onPressed: _findNext,
                                icon: const Icon(Icons.arrow_downward_rounded),
                              ),
                              IconButton(
                                tooltip: 'Close',
                                onPressed: _toggleFind,
                                icon: const Icon(Icons.close_rounded),
                              ),
                            ],
                          ),
                        ),
                      Expanded(
                        child: ColoredBox(
                          color: colors.surfaceContainerLowest,
                          child: TextField(
                            controller: _text,
                            focusNode: _focus,
                            autofocus: true,
                            expands: true,
                            maxLines: null,
                            autocorrect: false,
                            enableSuggestions: false,
                            smartDashesType: SmartDashesType.disabled,
                            smartQuotesType: SmartQuotesType.disabled,
                            keyboardType: TextInputType.multiline,
                            textAlignVertical: TextAlignVertical.top,
                            style: monospace.copyWith(
                              fontSize: 14,
                              height: 1.45,
                              color: colors.onSurface,
                            ),
                            decoration: InputDecoration(
                              border: InputBorder.none,
                              contentPadding: const EdgeInsets.all(16)
                                  .copyWith(right: 16 + edges.right),
                            ),
                          ),
                        ),
                      ),
                      Material(
                        color: _problem == null
                            ? colors.surfaceContainer
                            : colors.errorContainer,
                        child: Padding(
                          padding: EdgeInsets.fromLTRB(
                            16,
                            0,
                            16 + edges.right,
                            edges.bottom,
                          ),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: 40),
                            child: Row(
                              children: [
                                Icon(
                                  _problem == null
                                      ? Icons.check_circle_outline_rounded
                                      : Icons.error_outline_rounded,
                                  size: 18,
                                  color: _problem == null
                                      ? colors.primary
                                      : colors.onErrorContainer,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    _problem ?? 'No mistakes',
                                    style: TextStyle(
                                      color: _problem == null
                                          ? colors.onSurfaceVariant
                                          : colors.onErrorContainer,
                                    ),
                                  ),
                                ),
                                if (_problemAt != null)
                                  TextButton(
                                    onPressed: _goToProblem,
                                    child: Text(
                                      'Show me',
                                      style: TextStyle(
                                        color: colors.onErrorContainer,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
        ),
      ),
    );
  }
}

/// Colors names, texts and numbers.
class SnbtController extends TextEditingController {
  SnbtController({super.text});

  /// Beyond this, coloring would slow down typing.
  static const maxColored = 60000;

  static final _token = RegExp(
    r'''("(?:[^"\\]|\\.)*"|'(?:[^'\\]|\\.)*'|[A-Za-z0-9_.+-]+)(\s*:)?''',
    dotAll: true,
  );
  static final _number = RegExp(
    r'^([+-]?(\d|\.\d).*|true|false)$',
    dotAll: true,
  );

  String? _coloredText;
  Brightness? _coloredFor;
  TextSpan? _colored;

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final text = this.text;
    if (text.length > maxColored) {
      return TextSpan(text: text, style: style);
    }
    final brightness = Theme.of(context).brightness;
    if (text != _coloredText || brightness != _coloredFor) {
      _coloredText = text;
      _coloredFor = brightness;
      _colored = TextSpan(
        style: style,
        children: _spans(text, brightness == Brightness.dark),
      );
    }
    return _colored!;
  }

  static List<TextSpan> _spans(String text, bool dark) {
    final name = TextStyle(
      color: dark ? const Color(0xFF7FC8FF) : const Color(0xFF0B5394),
    );
    final string = TextStyle(
      color: dark ? const Color(0xFFA5D6A7) : const Color(0xFF1B6E2C),
    );
    final number = TextStyle(
      color: dark ? const Color(0xFFFFCC80) : const Color(0xFF9A4B00),
    );
    final spans = <TextSpan>[];
    var at = 0;
    for (final match in _token.allMatches(text)) {
      if (match.start > at) {
        spans.add(TextSpan(text: text.substring(at, match.start)));
      }
      final word = match[1]!;
      final rest = match[2];
      spans.add(
        TextSpan(
          text: word,
          style: rest != null
              ? name
              : _number.hasMatch(word)
              ? number
              : string,
        ),
      );
      if (rest != null) spans.add(TextSpan(text: rest));
      at = match.end;
    }
    if (at < text.length) spans.add(TextSpan(text: text.substring(at)));
    return spans;
  }
}
