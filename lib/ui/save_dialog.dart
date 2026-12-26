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
  late var _compression = _encoding == NbtEncoding.snbt
      ? NbtCompression.gzip
      : widget.current.compression;
  late var _levelDat = widget.current.bedrockVersion != null;

  NbtFormat get _format => switch (_encoding) {
    NbtEncoding.snbt => NbtFormat.snbt,
    NbtEncoding.java => NbtFormat(NbtEncoding.java, compression: _compression),
    NbtEncoding.bedrock => NbtFormat(
      NbtEncoding.bedrock,
      // Bedrock does not compress its files.
      compression: widget.current.encoding == NbtEncoding.bedrock
          ? widget.current.compression
          : NbtCompression.none,
      bedrockVersion: _levelDat ? widget.current.bedrockVersion ?? 10 : null,
    ),
  };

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
          if (_encoding == NbtEncoding.java) ...[
            const Divider(),
            SwitchListTile(
              title: const Text('Compress'),
              subtitle: Text(
                _compression == NbtCompression.zlib
                    ? 'With ZLib, as this file was'
                    : 'With GZip, as most NBT files are',
              ),
              value: _compression != NbtCompression.none,
              onChanged: (on) => setState(
                () => _compression = !on
                    ? NbtCompression.none
                    : widget.current.compression == NbtCompression.zlib
                    ? NbtCompression.zlib
                    : NbtCompression.gzip,
              ),
            ),
          ],
          if (_encoding == NbtEncoding.bedrock) ...[
            const Divider(),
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
