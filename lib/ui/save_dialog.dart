import 'package:libac_dart/nbt/NbtDocument.dart';
import 'package:material_ui/material_ui.dart';

/// Asks how to write the file. Returns null if cancelled.
Future<NbtFormat?> askForFormat(
  BuildContext context,
  NbtFormat current, {
  required String title,
  required String action,
}) => showDialog(
  context: context,
  builder: (_) => _FormatDialog(current, title, action),
);

class _FormatDialog extends StatefulWidget {
  const _FormatDialog(this.current, this.title, this.action);
  final NbtFormat current;
  final String title;
  final String action;

  @override
  State<_FormatDialog> createState() => _FormatDialogState();
}

class _FormatDialogState extends State<_FormatDialog> {
  late var _encoding = widget.current.encoding;

  /// What the user chose, or null to go with what is usual.
  NbtCompression? _chosen;
  late var _levelDat = widget.current.bedrockVersion != null;

  NbtCompression get _compression =>
      _chosen ??
      (_encoding == widget.current.encoding
          ? widget.current.compression
          : _encoding == NbtEncoding.java
          ? NbtCompression.gzip
          : NbtCompression.none);

  NbtFormat get _format => _encoding == NbtEncoding.snbt
      ? NbtFormat.snbt
      : NbtFormat(
          _encoding,
          compression: _compression,
          bedrockVersion: _encoding == NbtEncoding.bedrock && _levelDat
              ? widget.current.bedrockVersion ?? 10
              : null,
        );

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    scrollable: true,
    content: SizedBox(
      width: 420,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          RadioGroup<NbtEncoding>(
            groupValue: _encoding,
            onChanged: (value) => setState(() => _encoding = value!),
            child: const Column(
              children: [
                RadioListTile(
                  value: NbtEncoding.java,
                  title: Text('NBT'),
                  subtitle: Text(
                    'The usual kind, for Minecraft: Java Edition and most '
                    'other programs',
                  ),
                ),
                RadioListTile(
                  value: NbtEncoding.bedrock,
                  title: Text('Bedrock NBT'),
                  subtitle: Text(
                    'Little-endian, for Minecraft: Bedrock Edition',
                  ),
                ),
                RadioListTile(
                  value: NbtEncoding.snbt,
                  title: Text('Stringified NBT (SNBT)'),
                  subtitle: Text('Text, to read or to edit in any text editor'),
                ),
              ],
            ),
          ),
          if (_encoding != NbtEncoding.snbt) ...[
            const Divider(),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Compression',
                    style: Theme.of(context).textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 8),
                  SegmentedButton<NbtCompression>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(
                        value: NbtCompression.none,
                        label: Text('None'),
                      ),
                      ButtonSegment(
                        value: NbtCompression.gzip,
                        label: Text('GZip'),
                      ),
                      ButtonSegment(
                        value: NbtCompression.zlib,
                        label: Text('ZLib'),
                      ),
                    ],
                    selected: {_compression},
                    onSelectionChanged: (chosen) =>
                        setState(() => _chosen = chosen.single),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _encoding == NbtEncoding.java
                        ? 'Most programs expect GZip'
                        : 'Minecraft: Bedrock Edition expects none',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ],
          if (_encoding == NbtEncoding.bedrock) ...[
            SwitchListTile(
              title: const Text('This is a level.dat'),
              subtitle: const Text('Adds the header that only that file has'),
              value: _levelDat,
              onChanged: (on) => setState(() => _levelDat = on),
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
      FilledButton(
        onPressed: () => Navigator.pop(context, _format),
        child: Text(widget.action),
      ),
    ],
  );
}
