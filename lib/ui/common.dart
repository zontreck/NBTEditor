import 'package:flutter/foundation.dart';
import 'package:libac_dart/nbt/Tag.dart';
import 'package:libac_dart/nbt/impl/ListTag.dart';
import 'package:material_ui/material_ui.dart';

import '../model/editor_model.dart';
import '../model/tag_values.dart';

const monospace = TextStyle(fontFamily: 'RobotoMono');

/// Apple keyboards have a command key.
bool get usesCommandKey =>
    defaultTargetPlatform == TargetPlatform.macOS ||
    defaultTargetPlatform == TargetPlatform.iOS;

/// A shortcut as it is shown: `⌘S` or `Ctrl+S`.
String shortcut(String key, {bool shift = false}) => usesCommandKey
    ? '${shift ? '⇧' : ''}⌘$key'
    : 'Ctrl+${shift ? 'Shift+' : ''}$key';

/// The little colored tile that stands for a type, everywhere.
class TypeBadge extends StatelessWidget {
  const TypeBadge(this.type, {super.key, this.size = 20});
  final TagType type;
  final double size;

  static (String, Color) lookOf(TagType type) => switch (type) {
    TagType.Byte => ('B', const Color(0xFFB5152E)),
    TagType.Short => ('S', const Color(0xFF9C00A6)),
    TagType.Int => ('I', const Color(0xFF3630B6)),
    TagType.Long => ('L', const Color(0xFF007079)),
    TagType.Float => ('F', const Color(0xFF8A6D00)),
    TagType.Double => ('D', const Color(0xFF127A2B)),
    TagType.String => ('“”', const Color(0xFF5F6672)),
    TagType.List => ('☰', const Color(0xFFB25600)),
    TagType.Compound => ('{ }', const Color(0xFF46627F)),
    TagType.ByteArray => ('[B]', const Color(0xFFB5152E)),
    TagType.IntArray => ('[I]', const Color(0xFF3630B6)),
    TagType.LongArray => ('[L]', const Color(0xFF007079)),
    TagType.End => ('', const Color(0xFF000000)),
  };

  @override
  Widget build(BuildContext context) {
    final (glyph, color) = lookOf(type);
    return Tooltip(
      message: type.label,
      excludeFromSemantics: true,
      child: Semantics(
        label: type.label,
        excludeSemantics: true,
        child: Container(
          width: size * 1.3,
          height: size,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(size * 0.25),
          ),
          child: type == TagType.List
              ? Icon(
                  Icons.format_list_bulleted_rounded,
                  size: size * 0.75,
                  color: Colors.white,
                )
              : Text(
                  glyph,
                  textScaler: TextScaler.noScaling,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: size * 0.6,
                    height: 1,
                    fontWeight: FontWeight.w700,
                  ),
                ),
        ),
      ),
    );
  }
}

/// What a tag is called where it is listed: its name, or its number in a list.
String titleOf(Tag tag, {String? fileName}) {
  final parent = tag.getParent;
  if (parent is ListTag) return 'Entry ${EditorModel.indexOf(tag)}';
  final name = drawable(tag.getKey());
  if (name.isNotEmpty) return name;
  return parent == null ? (fileName ?? 'Root') : '(no name)';
}

void showMessage(BuildContext context, String text, {bool isError = false}) {
  final scheme = Theme.of(context).colorScheme;
  ScaffoldMessenger.of(context)
    ..clearSnackBars()
    ..showSnackBar(
      SnackBar(
        content: Text(
          text,
          style: isError ? TextStyle(color: scheme.onErrorContainer) : null,
        ),
        backgroundColor: isError ? scheme.errorContainer : null,
        behavior: SnackBarBehavior.floating,
        width: MediaQuery.sizeOf(context).width > 560 ? 480 : null,
        duration: Duration(seconds: isError ? 6 : 3),
      ),
    );
}

/// The path from the root to a tag. Each step can be opened.
class Breadcrumbs extends StatelessWidget {
  const Breadcrumbs({
    super.key,
    required this.tag,
    required this.onOpen,
    this.fileName,
  });
  final Tag tag;
  final String? fileName;
  final ValueChanged<Tag> onOpen;

  @override
  Widget build(BuildContext context) {
    final trail = EditorModel.trail(tag);
    final colors = Theme.of(context).colorScheme;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      reverse: true, // the end matters most
      child: Row(
        children: [
          for (final (i, step) in trail.indexed) ...[
            if (i > 0)
              Icon(
                Icons.chevron_right_rounded,
                size: 16,
                color: colors.onSurfaceVariant,
              ),
            TextButton(
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                minimumSize: const Size(0, 36),
                padding: const EdgeInsets.symmetric(horizontal: 6),
                foregroundColor: i == trail.length - 1
                    ? colors.onSurface
                    : colors.onSurfaceVariant,
              ),
              onPressed: i == trail.length - 1 ? null : () => onOpen(step),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 180),
                child: Text(
                  i == 0 ? (fileName ?? 'Root') : titleOf(step),
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: i == trail.length - 1 ? colors.onSurface : null,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
