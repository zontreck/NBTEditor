import 'package:material_ui/material_ui.dart';

import 'common.dart';

/// What there is to see while nothing is open.
class Welcome extends StatelessWidget {
  const Welcome({
    super.key,
    required this.onOpen,
    required this.onNew,
    required this.onExample,
    required this.canDrop,
    this.onICloud,
    this.canSend = false,
  });
  final VoidCallback onOpen;
  final VoidCallback onNew;
  final VoidCallback onExample;

  /// Whether files can be dragged here.
  final bool canDrop;

  /// Opens a file from iCloud, where there is one.
  final VoidCallback? onICloud;

  /// Whether there is a way to send files to other devices.
  final bool canSend;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final stay = canSend
        ? 'Files stay on your device unless you send them somewhere.'
        : 'Files never leave your device.';
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Image.asset(
                'Icons/app/logo.png',
                height: 112,
                excludeFromSemantics: true,
              ),
              const SizedBox(height: 20),
              Text(
                'NBT Editor',
                textAlign: TextAlign.center,
                style: theme.textTheme.headlineMedium,
              ),
              const SizedBox(height: 8),
              Text(
                'Open and edit any NBT or SNBT file, including those of '
                'Minecraft Java and Bedrock Edition.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyLarge?.copyWith(color: muted),
              ),
              const SizedBox(height: 28),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(52),
                ),
                onPressed: onOpen,
                icon: const Icon(Icons.folder_open_rounded),
                label: const Text('Open a file'),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(52),
                ),
                onPressed: onNew,
                icon: const Icon(Icons.add_rounded),
                label: const Text('Start a new one'),
              ),
              if (onICloud != null) ...[
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(52),
                  ),
                  onPressed: onICloud,
                  icon: const Icon(Icons.cloud_outlined),
                  label: const Text('Open from iCloud'),
                ),
              ],
              const SizedBox(height: 8),
              TextButton(
                onPressed: onExample,
                child: const Text('Look around in an example'),
              ),
              const SizedBox(height: 20),
              Text(
                canDrop
                    ? 'You can also drop a file anywhere in this window, or '
                          'press ${shortcut('O')}. $stay'
                    : stay,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(color: muted),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
