import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../astara/access.dart';
import '../astara/arrival.dart';
import '../astara/nearby.dart';
import '../astara/services.dart';
import '../model/editor_model.dart';
import 'common.dart';

/// Lets people go on with a document on another device.
class TransferPage extends StatefulWidget {
  const TransferPage({
    super.key,
    required this.services,
    required this.model,
    required this.encode,
    required this.onAccount,
    required this.onICloud,
  });
  final AstaraServices services;
  final EditorModel model;

  /// The document as it would be saved, or null if it can't be.
  final Uint8List? Function() encode;
  final VoidCallback onAccount;

  /// Saves it to iCloud.
  final Future<bool> Function() onICloud;

  @override
  State<TransferPage> createState() => _TransferPageState();
}

class _TransferPageState extends State<TransferPage> {
  /// The device it is being sent to, or `sync`.
  String? _sending;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => widget.services.wantNearby(),
    );
  }

  Future<void> _send(
    String to,
    Future<void> Function(Uint8List bytes) send,
    String done,
  ) async {
    final bytes = widget.encode();
    if (bytes == null) return;
    setState(() => _sending = to);
    try {
      await send(bytes);
      if (!mounted) return;
      showMessage(context, done);
      Navigator.pop(context);
    } catch (e) {
      if (!mounted) return;
      showMessage(context, '$e', isError: true);
      setState(() => _sending = null);
    }
  }

  static IconData iconFor(Peer peer) => switch (peer.platform) {
    'ios' || 'android' => Icons.smartphone_rounded,
    _ => Icons.computer_rounded,
  };

  @override
  Widget build(BuildContext context) {
    final services = widget.services;
    final name = widget.model.fileName;
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    Widget title(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
      child: Semantics(
        header: true,
        child: Text(text, style: theme.textTheme.titleMedium),
      ),
    );
    const waiting = SizedBox.square(
      dimension: 20,
      child: CircularProgressIndicator(strokeWidth: 2),
    );

    return Scaffold(
      appBar: AppBar(title: const Text('Continue on another device')),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: ListenableBuilder(
              listenable: services,
              builder: (context, _) {
                final access = services.access;
                final account = access.account;
                final nearby = services.nearby;
                return ListView(
                  padding: const EdgeInsets.only(bottom: 24),
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                      child: Text(
                        '$name goes there as it is now, also with changes that '
                        'are not saved.',
                      ),
                    ),
                    if (account == null) ...[
                      title('Your devices'),
                      ListTile(
                        leading: const Icon(Icons.account_circle_outlined),
                        title: const Text('Sign in'),
                        subtitle: const Text(
                          'Use the same Astara account on all your devices.',
                        ),
                        onTap: widget.onAccount,
                      ),
                    ] else ...[
                      title('On this network'),
                      for (final peer in nearby.peers)
                        ListTile(
                          leading: Icon(iconFor(peer)),
                          title: Text(peer.name),
                          trailing: _sending == peer.id
                              ? waiting
                              : const Icon(Icons.send_rounded),
                          enabled: _sending == null,
                          onTap: () => _send(
                            peer.id,
                            (bytes) => nearby.send(peer, name, bytes),
                            'Sent $name to ${peer.name}',
                          ),
                        ),
                      if (nearby.problem case final problem?)
                        ListTile(
                          leading: const Icon(Icons.wifi_off_rounded),
                          title: Text(problem),
                          trailing: TextButton(
                            onPressed: services.wantNearby,
                            child: const Text('Try again'),
                          ),
                        )
                      else if (nearby.peers.isEmpty)
                        ListTile(
                          leading: waiting,
                          title: const Text('Looking for your devices…'),
                          subtitle: Text(
                            'Open NBT Editor there, signed in as '
                            '${account.username}, on the same network.',
                          ),
                        ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                        child: Text(
                          'Goes directly from device to device, encrypted.',
                          style: muted,
                        ),
                      ),
                      title('Astara Sync'),
                      ListTile(
                        leading: const Icon(Icons.cloud_upload_outlined),
                        title: const Text('Send to all my devices'),
                        subtitle: Text(
                          access.state == AccessState.licensed
                              ? 'Works over the internet. It waits there for '
                                    'five minutes.'
                              : 'Works over the internet. This is not part of '
                                    'the demo.',
                        ),
                        trailing: _sending == 'sync' ? waiting : null,
                        enabled:
                            _sending == null &&
                            access.state == AccessState.licensed,
                        onTap: () => _send(
                          'sync',
                          (bytes) => services.sync.send(name, bytes),
                          'Sent $name. Open NBT Editor on another device '
                              'within five minutes.',
                        ),
                      ),
                    ],
                    if (services.hasICloud) ...[
                      title('iCloud'),
                      ListTile(
                        leading: const Icon(Icons.cloud_outlined),
                        title: Text(
                          widget.model.cloudName == null
                              ? 'Keep it in iCloud'
                              : 'Save to iCloud',
                        ),
                        subtitle: const Text(
                          'On all devices with your Apple account, until you '
                          'delete it.',
                        ),
                        enabled: _sending == null,
                        onTap: () async {
                          if (await widget.onICloud() && context.mounted) {
                            Navigator.pop(context);
                          }
                        },
                      ),
                    ],
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// Offers what another device sent.
class ArrivalCard extends StatelessWidget {
  const ArrivalCard({
    super.key,
    required this.arrival,
    required this.onOpen,
    required this.onDismiss,
  });
  final Arrival arrival;
  final VoidCallback onOpen;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 480),
      child: Semantics(
        liveRegion: true,
        child: Card(
          elevation: 6,
          margin: const EdgeInsets.all(12),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Continue with ${arrival.name}?',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                Text('From ${arrival.from}'),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: onDismiss,
                      child: const Text('Not now'),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(onPressed: onOpen, child: const Text('Open')),
                    const SizedBox(width: 8),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// The files in iCloud. Gives back the name of the chosen one.
Future<String?> pickFromICloud(
  BuildContext context,
  AstaraServices services,
) => showDialog<String>(
  context: context,
  builder: (context) => AlertDialog(
    title: const Text('Open from iCloud'),
    contentPadding: const EdgeInsets.fromLTRB(8, 16, 8, 0),
    content: SizedBox(
      width: 420,
      height: 360,
      child: FutureBuilder(
        future: services.icloud.files(),
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return const Center(child: Text('iCloud can’t be read.'));
          }
          final files = snapshot.data;
          if (files == null) {
            return const Center(child: CircularProgressIndicator());
          }
          if (files.isEmpty) {
            return const Center(
              child: Text(
                'There is nothing here yet.\nWhat you put into the NBT '
                'Editor folder in iCloud Drive shows up, too.',
                textAlign: TextAlign.center,
              ),
            );
          }
          final words = MaterialLocalizations.of(context);
          return Material(
            type: MaterialType.transparency,
            child: ListView(
              children: [
                for (final file in files)
                  ListTile(
                    leading: const Icon(Icons.description_outlined),
                    title: Text(file.name),
                    subtitle: Text(
                      '${words.formatMediumDate(file.modified)}, '
                      '${words.formatTimeOfDay(TimeOfDay.fromDateTime(file.modified))}',
                    ),
                    onTap: () => Navigator.pop(context, file.name),
                  ),
              ],
            ),
          );
        },
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
    ],
  ),
);
