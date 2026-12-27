import 'package:material_ui/material_ui.dart';

import '../astara/notices.dart';
import 'account.dart' show openLink;

/// What Astara Studios announced, and whether to be notified of more.
class NoticesPage extends StatefulWidget {
  const NoticesPage({super.key, required this.notices});
  final Notices notices;

  @override
  State<NoticesPage> createState() => _NoticesPageState();
}

class _NoticesPageState extends State<NoticesPage> {
  Notices get _notices => widget.notices;

  /// Those that were new when they came on the screen stay marked.
  final _fresh = <int>{};

  @override
  void initState() {
    super.initState();
    _notices.addListener(_look);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _look();
      _notices.check();
    });
  }

  @override
  void dispose() {
    _notices.removeListener(_look);
    super.dispose();
  }

  void _look() {
    final fresh = _notices.all.where(_notices.isUnread).map((n) => n.id);
    if (fresh.isEmpty && !_notices.wantsPage) return;
    setState(() => _fresh.addAll(fresh));
    _notices.markRead();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Announcements')),
    body: SafeArea(
      child: ListenableBuilder(
        listenable: _notices,
        builder: (context, _) => RefreshIndicator(
          onRefresh: () => _notices.check(force: true),
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.symmetric(vertical: 8),
            children: [
              for (final child in [
                SwitchListTile(
                  title: const Text('Notify me'),
                  subtitle: Text(
                    _notices.isBlocked
                        ? 'Notifications for NBT Editor are off in the '
                              'system’s settings.'
                        : 'When there is news, an update, or maintenance',
                  ),
                  value: _notices.isOn,
                  onChanged: _notices.setWanted,
                ),
                if (_notices.isBlocked)
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: TextButton(
                        onPressed: _notices.notifier.openSettings,
                        child: const Text('Open settings'),
                      ),
                    ),
                  ),
                const Divider(),
                if (_notices.all.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(32),
                    child: Text(switch (_notices.reached) {
                      null => 'Looking…',
                      true => 'There are no announcements right now.',
                      false => 'The announcements can’t be loaded right now.',
                    }, textAlign: TextAlign.center),
                  ),
                for (final notice in _notices.all)
                  _NoticeCard(notice, isNew: _fresh.contains(notice.id)),
              ])
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 600),
                    child: child,
                  ),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _NoticeCard extends StatelessWidget {
  const _NoticeCard(this.notice, {required this.isNew});
  final Notice notice;
  final bool isNew;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (icon, kind) = switch (notice.kind) {
      'update' => (Icons.system_update_alt_rounded, 'Update'),
      'maintenance' => (Icons.build_outlined, 'Maintenance'),
      _ => (Icons.campaign_outlined, 'News'),
    };
    final sent = notice.sentAt?.toLocal();
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: theme.colorScheme.primary),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(notice.title, style: theme.textTheme.titleMedium),
                  Text(
                    [
                      if (isNew) 'New',
                      kind,
                      if (sent != null)
                        MaterialLocalizations.of(context)
                            .formatMediumDate(sent),
                    ].join(' · '),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: isNew
                          ? theme.colorScheme.primary
                          : theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  if (notice.body.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    SelectableText(notice.body),
                  ],
                  if (notice.link case final link?) ...[
                    const SizedBox(height: 8),
                    OutlinedButton(
                      onPressed: () => openLink(context, link),
                      child: const Text('Read more'),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Explains what notifications are for, before the system asks.
class NotifyCard extends StatelessWidget {
  const NotifyCard({super.key, required this.notices});
  final Notices notices;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.bottomCenter,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 480),
      child: Card(
        elevation: 3,
        margin: const EdgeInsets.all(12),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Get notified of announcements?',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const Text('Now and then: news, updates and maintenance.'),
              const SizedBox(height: 4),
              OverflowBar(
                alignment: MainAxisAlignment.end,
                overflowAlignment: OverflowBarAlignment.end,
                spacing: 8,
                children: [
                  TextButton(
                    onPressed: () => notices.setWanted(false),
                    child: const Text('No, thanks'),
                  ),
                  FilledButton(
                    onPressed: () => notices.setWanted(true),
                    child: const Text('Notify me'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
