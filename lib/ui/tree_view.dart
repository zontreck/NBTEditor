import 'package:flutter/services.dart';
import 'package:libac_dart/nbt/Tag.dart';
import 'package:libac_dart/nbt/impl/ListTag.dart';
import 'package:material_ui/material_ui.dart';

import '../model/editor_model.dart';
import '../model/tag_values.dart';
import 'common.dart';
import 'tag_actions.dart';

/// The whole document as a tree, for wide windows. Works with the mouse and,
/// like a file manager, with the keyboard.
class TagTree extends StatefulWidget {
  const TagTree({
    super.key,
    required this.model,
    required this.focusNode,
    required this.onEdit,
    required this.onRename,
  });
  final EditorModel model;
  final FocusNode focusNode;

  /// Moves on to the value, or the name, of the selected tag.
  final VoidCallback onEdit;
  final VoidCallback onRename;

  @override
  State<TagTree> createState() => _TagTreeState();
}

class _TagTreeState extends State<TagTree> {
  static const _rowHeight = 34.0;
  final _scroll = ScrollController();
  late Tag _shown = widget.model.selected;
  late int _shownRevision = widget.model.revision;

  EditorModel get _model => widget.model;

  @override
  void initState() {
    super.initState();
    _model.addListener(_modelChanged);
    // Such as after opening a search result.
    WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToSelected());
  }

  @override
  void dispose() {
    _model.removeListener(_modelChanged);
    _scroll.dispose();
    super.dispose();
  }

  void _modelChanged() {
    if (identical(_shown, _model.selected) &&
        _shownRevision == _model.revision) {
      return;
    }
    _shown = _model.selected;
    _shownRevision = _model.revision;
    WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToSelected());
  }

  void _scrollToSelected() {
    if (!mounted || !_scroll.hasClients) return;
    final index = _selectedIndex;
    if (index < 0) return;
    final top = index * _rowHeight;
    final view = _scroll.position;
    if (top < view.pixels) {
      _scroll.jumpTo(top);
    } else if (top + _rowHeight > view.pixels + view.viewportDimension) {
      _scroll.jumpTo(
        (top + _rowHeight * 2 - view.viewportDimension).clamp(
          0,
          view.maxScrollExtent,
        ),
      );
    }
  }

  int get _selectedIndex =>
      _model.rows.indexWhere((row) => identical(row.tag, _model.selected));

  void _step(int by) {
    final rows = _model.rows;
    _model.select(rows[(_selectedIndex + by).clamp(0, rows.length - 1)].tag);
  }

  void _toggle(Tag tag) => _model.setExpanded(tag, !_model.isExpanded(tag));

  void _open(Tag tag) =>
      tag.getTagType().isContainer ? _toggle(tag) : widget.onEdit();

  KeyEventResult _key(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final tag = _model.selected;
    final actions = TagActions(context, _model, tag);
    final keys = HardwareKeyboard.instance;
    final command = usesCommandKey ? keys.isMetaPressed : keys.isControlPressed;
    final isOpen = tag.getTagType().isContainer && _model.isExpanded(tag);

    final VoidCallback? action;
    if (command) {
      action = switch (event.logicalKey) {
        LogicalKeyboardKey.keyC => actions.copy,
        LogicalKeyboardKey.keyX => tag.hasParent ? actions.cut : null,
        LogicalKeyboardKey.keyV => actions.paste,
        LogicalKeyboardKey.keyD => () => _model.duplicate(tag),
        _ => null,
      };
    } else if (keys.isAltPressed) {
      action = switch (event.logicalKey) {
        LogicalKeyboardKey.arrowUp => () => _model.move(tag, -1),
        LogicalKeyboardKey.arrowDown => () => _model.move(tag, 1),
        _ => null,
      };
    } else {
      action = switch (event.logicalKey) {
        LogicalKeyboardKey.arrowUp => () => _step(-1),
        LogicalKeyboardKey.arrowDown => () => _step(1),
        LogicalKeyboardKey.pageUp => () => _step(-15),
        LogicalKeyboardKey.pageDown => () => _step(15),
        LogicalKeyboardKey.home => () => _model.select(_model.root),
        LogicalKeyboardKey.end => () => _model.select(_model.rows.last.tag),
        LogicalKeyboardKey.arrowLeft =>
          isOpen
              ? () => _toggle(tag)
              : () => _model.select(tag.getParent ?? tag),
        LogicalKeyboardKey.arrowRight => () {
          if (!tag.getTagType().isContainer) return;
          isOpen ? _step(1) : _toggle(tag);
        },
        LogicalKeyboardKey.enter ||
        LogicalKeyboardKey.numpadEnter => () => _open(tag),
        LogicalKeyboardKey.f2 =>
          tag.getParent is ListTag ? null : widget.onRename,
        LogicalKeyboardKey.delete ||
        LogicalKeyboardKey.backspace => tag.hasParent ? actions.delete : null,
        LogicalKeyboardKey.insert =>
          tag.getTagType().isContainer ? actions.add : null,
        _ => null,
      };
    }
    if (action == null) return KeyEventResult.ignored;
    action();
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) => Focus(
    focusNode: widget.focusNode,
    onKeyEvent: _key,
    child: ListenableBuilder(
      listenable: Listenable.merge([_model, widget.focusNode]),
      builder: (context, _) {
        final rows = _model.rows;
        return Scrollbar(
          controller: _scroll,
          child: ListView.builder(
            controller: _scroll,
            itemExtent: _rowHeight,
            itemCount: rows.length,
            itemBuilder: (context, index) => _TreeLine(
              model: _model,
              row: rows[index],
              hasFocus: widget.focusNode.hasFocus,
              onSelect: () {
                widget.focusNode.requestFocus();
                _model.select(rows[index].tag);
              },
              onToggle: () => _toggle(rows[index].tag),
              onOpen: () => _open(rows[index].tag),
            ),
          ),
        );
      },
    ),
  );
}

class _TreeLine extends StatefulWidget {
  const _TreeLine({
    required this.model,
    required this.row,
    required this.hasFocus,
    required this.onSelect,
    required this.onToggle,
    required this.onOpen,
  });
  final EditorModel model;
  final TreeRow row;
  final bool hasFocus;
  final VoidCallback onSelect;
  final VoidCallback onToggle;
  final VoidCallback onOpen;

  @override
  State<_TreeLine> createState() => _TreeLineState();
}

class _TreeLineState extends State<_TreeLine> {
  bool _hovered = false;
  DateTime _lastTap = DateTime(0);

  /// Selecting must not wait to see whether a second click follows, as it
  /// would with a double tap recognizer.
  void _tap() {
    final now = DateTime.now();
    final twice = now.difference(_lastTap) < const Duration(milliseconds: 350);
    _lastTap = twice ? DateTime(0) : now;
    widget.onSelect();
    if (twice) widget.onOpen();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final model = widget.model;
    final tag = widget.row.tag;
    final type = tag.getTagType();
    final selected = identical(tag, model.selected);
    final actions = TagActions(context, model, tag);
    final expandable =
        type.isContainer && EditorModel.childrenOf(tag).isNotEmpty;
    final inList = tag.getParent is ListTag;
    final foreground = selected
        ? colors.onSecondaryContainer
        : colors.onSurface;

    return Semantics(
      selected: selected,
      expanded: expandable ? model.isExpanded(tag) : null,
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _tap,
          onSecondaryTapUp: (details) {
            widget.onSelect();
            actions.showMenuAt(details.globalPosition);
          },
          onLongPressStart: (details) {
            widget.onSelect();
            actions.showMenuAt(details.globalPosition);
          },
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
            padding: EdgeInsets.only(left: widget.row.depth * 18.0),
            decoration: BoxDecoration(
              color: selected
                  ? colors.secondaryContainer
                  : _hovered
                  ? colors.onSurface.withValues(alpha: 0.06)
                  : null,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: selected && widget.hasFocus
                    ? colors.primary
                    : Colors.transparent,
              ),
            ),
            child: Row(
              children: [
                SizedBox(
                  width: 28,
                  child: expandable
                      ? IconButton(
                          padding: EdgeInsets.zero,
                          iconSize: 20,
                          focusNode: _noFocus,
                          tooltip: model.isExpanded(tag) ? 'Close' : 'Open',
                          color: foreground,
                          icon: Icon(
                            model.isExpanded(tag)
                                ? Icons.expand_more_rounded
                                : Icons.chevron_right_rounded,
                          ),
                          onPressed: widget.onToggle,
                        )
                      : null,
                ),
                TypeBadge(type, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: inList
                              ? '${widget.row.index}'
                              : titleOf(tag, fileName: model.fileName),
                          style: TextStyle(
                            color: inList
                                ? colors.onSurfaceVariant
                                : foreground,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        TextSpan(
                          text: '   ${describe(tag)}',
                          style: TextStyle(
                            color: type.isContainer || type.isArray
                                ? colors.onSurfaceVariant
                                : foreground,
                          ),
                        ),
                      ],
                    ),
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ),
                if (_hovered || selected) ...[
                  if (type.isContainer)
                    _LineButton(
                      icon: Icons.add_rounded,
                      tooltip: tag is! ListTag ? 'Add tag' : 'Add entry',
                      color: foreground,
                      onPressed: () {
                        widget.onSelect();
                        actions.add();
                      },
                    ),
                  Builder(
                    builder: (context) => _LineButton(
                      icon: Icons.more_horiz_rounded,
                      tooltip: 'More',
                      color: foreground,
                      onPressed: () {
                        widget.onSelect();
                        final box = context.findRenderObject()! as RenderBox;
                        actions.showMenuAt(
                          box.localToGlobal(box.size.bottomLeft(Offset.zero)),
                        );
                      },
                    ),
                  ),
                  const SizedBox(width: 4),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  // The tree is one stop for the Tab key, not hundreds.
  final _noFocus = FocusNode(skipTraversal: true, canRequestFocus: false);

  @override
  void dispose() {
    _noFocus.dispose();
    super.dispose();
  }
}

class _LineButton extends StatefulWidget {
  const _LineButton({
    required this.icon,
    required this.tooltip,
    required this.color,
    required this.onPressed,
  });
  final IconData icon;
  final String tooltip;
  final Color color;
  final VoidCallback onPressed;

  @override
  State<_LineButton> createState() => _LineButtonState();
}

class _LineButtonState extends State<_LineButton> {
  final _noFocus = FocusNode(skipTraversal: true, canRequestFocus: false);

  @override
  void dispose() {
    _noFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 30,
    child: IconButton(
      focusNode: _noFocus,
      padding: EdgeInsets.zero,
      iconSize: 18,
      tooltip: widget.tooltip,
      color: widget.color,
      icon: Icon(widget.icon),
      onPressed: widget.onPressed,
    ),
  );
}
