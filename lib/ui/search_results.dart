import 'package:libac_dart/nbt/Tag.dart';
import 'package:material_ui/material_ui.dart';

import '../model/editor_model.dart';
import '../model/nbt_path.dart';
import '../model/tag_values.dart';
import 'common.dart';

/// Everything found, each with where it is.
class SearchResults extends StatefulWidget {
  const SearchResults({
    super.key,
    required this.model,
    required this.query,
    required this.onOpen,
  });
  final EditorModel model;
  final String query;
  final ValueChanged<Tag> onOpen;

  @override
  State<SearchResults> createState() => _SearchResultsState();
}

class _SearchResultsState extends State<SearchResults> {
  late var _revision = widget.model.revision;
  late var _hits = widget.model.search(widget.query);

  @override
  void didUpdateWidget(SearchResults old) {
    super.didUpdateWidget(old);
    if (old.query != widget.query || _revision != widget.model.revision) {
      _revision = widget.model.revision;
      _hits = widget.model.search(widget.query);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    if (_hits.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            'No name or value has “${widget.query.trim()}” in it',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    return ListView.builder(
      itemCount: _hits.length + 1,
      itemBuilder: (context, index) {
        if (index == 0) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Text(
              _hits.length == EditorModel.maxHits
                  ? 'The first ${grouped(_hits.length)} results'
                  : count(_hits.length, 'result'),
              style: theme.textTheme.bodySmall?.copyWith(color: muted),
            ),
          );
        }
        final tag = _hits[index - 1];
        final path = NbtPath.of(tag);
        return ListTile(
          leading: TypeBadge(tag.getTagType(), size: 22),
          title: Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: titleOf(tag, fileName: widget.model.fileName),
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                TextSpan(text: '   ${describe(tag)}'),
              ],
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: Text(
            path.isEmpty ? 'The root' : drawable(path),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: muted),
          ),
          onTap: () => widget.onOpen(tag),
        );
      },
    );
  }
}
