import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../astara/access.dart';
import '../astara/api.dart';
import '../astara/config.dart' as config;
import '../astara/store.dart';
import 'common.dart';

Future<void> openLink(BuildContext context, Uri link) async {
  var opened = false;
  try {
    opened = await launchUrl(link, mode: LaunchMode.externalApplication);
  } catch (_) {}
  if (!opened && context.mounted) showMessage(context, '$link');
}

/// Minutes, rounded up, so that it says 1 until the end.
String minutesOf(Duration time) {
  final minutes = (time.inSeconds / 60).ceil();
  return minutes == 1 ? '1 minute' : '$minutes minutes';
}

/// A button that is busy for as long as what it does takes, and shows what
/// went wrong below.
class _Action extends StatefulWidget {
  const _Action(this.label, this.action, {super.key, this.outlined = false});
  final String label;
  final Future<void> Function() action;
  final bool outlined;

  @override
  State<_Action> createState() => _ActionState();
}

class _ActionState extends State<_Action> {
  bool _busy = false;
  String? _problem;

  Future<void> _run() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _problem = null;
    });
    try {
      await widget.action();
    } on AstaraException catch (e) {
      _problem = e.message;
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final child = _busy
        ? const SizedBox.square(
            dimension: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        : Text(widget.label);
    const size = Size.fromHeight(48);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.outlined)
          OutlinedButton(
            style: OutlinedButton.styleFrom(minimumSize: size),
            onPressed: _busy ? null : _run,
            child: child,
          )
        else
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: size),
            onPressed: _busy ? null : _run,
            child: child,
          ),
        if (_problem != null) _Problem(_problem!),
      ],
    );
  }
}

class _Problem extends StatelessWidget {
  const _Problem(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Semantics(
      liveRegion: true,
      child: Text(
        text,
        style: TextStyle(color: Theme.of(context).colorScheme.error),
      ),
    ),
  );
}

class _Section extends StatelessWidget {
  const _Section(this.title, this.children);
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 28),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(title, style: Theme.of(context).textTheme.titleMedium),
        ),
        const SizedBox(height: 8),
        ...children,
      ],
    ),
  );
}

/// Signs in, or makes an account.
class SignInForm extends StatefulWidget {
  const SignInForm({super.key, required this.access});
  final Access access;

  @override
  State<SignInForm> createState() => _SignInFormState();
}

class _SignInFormState extends State<SignInForm> {
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _code = TextEditingController();
  bool _isNew = false;

  /// Whether the account has two-factor codes, which the server only says once
  /// the password is right.
  bool _needsCode = false;

  /// The button, for the return key. Another one for a new account, so that
  /// what went wrong with the last doesn't stay.
  final _signIn = GlobalKey<_ActionState>();
  final _register = GlobalKey<_ActionState>();
  GlobalKey<_ActionState> get _button => _isNew ? _register : _signIn;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final name = _name.text.trim(), password = _password.text;
    if (name.isEmpty ||
        password.isEmpty ||
        _isNew && _email.text.trim().isEmpty) {
      throw const AstaraException(0, 'empty', 'Fill in every field first.');
    }
    if (_isNew) {
      await widget.access.register(name, _email.text.trim(), password);
    } else {
      final code = _code.text.trim();
      if (_needsCode && code.isEmpty) {
        throw const AstaraException(0, 'empty', 'Enter the code first.');
      }
      try {
        await widget.access.signIn(
          name,
          password,
          code: _needsCode ? code : null,
        );
      } on AstaraException catch (e) {
        if (e.code != 'second_factor_required') rethrow;
        if (mounted) setState(() => _needsCode = true);
        return;
      }
    }
    TextInput.finishAutofillContext();
  }

  @override
  Widget build(BuildContext context) {
    InputDecoration look(String label, [String? help]) => InputDecoration(
      labelText: label,
      helperText: help,
      helperMaxLines: 2,
      border: const OutlineInputBorder(),
    );
    return AutofillGroup(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _name,
            decoration: look(
              _isNew ? 'Username' : 'Username or email',
              _isNew ? '3 to 16 letters, digits or underscores' : null,
            ),
            autocorrect: false,
            textInputAction: TextInputAction.next,
            autofillHints: [
              _isNew ? AutofillHints.newUsername : AutofillHints.username,
            ],
          ),
          if (_isNew) ...[
            const SizedBox(height: 12),
            TextField(
              controller: _email,
              decoration: look('Email'),
              autocorrect: false,
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.next,
              autofillHints: const [AutofillHints.email],
            ),
          ],
          const SizedBox(height: 12),
          TextField(
            controller: _password,
            decoration: look('Password'),
            obscureText: true,
            onSubmitted: (_) => _button.currentState?._run(),
            autofillHints: [
              _isNew ? AutofillHints.newPassword : AutofillHints.password,
            ],
          ),
          if (_needsCode && !_isNew) ...[
            const SizedBox(height: 12),
            TextField(
              controller: _code,
              decoration: look(
                'Two-factor code',
                'From your authenticator app, or one of your recovery codes',
              ),
              autofocus: true,
              autocorrect: false,
              onSubmitted: (_) => _button.currentState?._run(),
              autofillHints: const [AutofillHints.oneTimeCode],
            ),
          ],
          const SizedBox(height: 16),
          _Action(key: _button, _isNew ? 'Create account' : 'Sign in', _submit),
          TextButton(
            onPressed: () => setState(() => _isNew = !_isNew),
            child: Text(
              _isNew ? 'I already have an account' : 'Create an Astara account',
            ),
          ),
        ],
      ),
    );
  }
}

/// Sells the subscription, with everything the stores want people to know
/// before they buy.
class SubscribeSection extends StatefulWidget {
  const SubscribeSection({super.key, required this.subscriptions});
  final Subscriptions subscriptions;

  @override
  State<SubscribeSection> createState() => _SubscribeSectionState();
}

class _SubscribeSectionState extends State<SubscribeSection> {
  late Future<List<Offer>> _offers = widget.subscriptions.offers();

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).textTheme.bodySmall
        ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant);
    final store = config.isApple ? 'the App Store' : 'Google Play';
    return ListenableBuilder(
      listenable: widget.subscriptions,
      builder: (context, _) => FutureBuilder(
        future: _offers,
        builder: (context, snapshot) {
          final offers = snapshot.data;
          final buying = widget.subscriptions.isBuying;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Unlocks NBT Editor on your phone, tablet and computer for as '
                'long as you are subscribed.',
              ),
              const SizedBox(height: 12),
              if (offers == null)
                const Center(child: CircularProgressIndicator())
              else if (offers.isEmpty) ...[
                Text(
                  'The subscriptions can’t be loaded from $store right now.',
                ),
                TextButton(
                  onPressed: () =>
                      setState(() => _offers = widget.subscriptions.offers()),
                  child: const Text('Try again'),
                ),
              ] else
                for (final offer in offers)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: FilledButton.tonal(
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(52),
                      ),
                      onPressed: buying
                          ? null
                          : () => widget.subscriptions.buy(offer),
                      child: Text(
                        offer.isAnnual
                            ? 'Annual: ${offer.price} per year'
                            : 'Monthly: ${offer.price} per month',
                      ),
                    ),
                  ),
              if (widget.subscriptions.problem case final problem?)
                _Problem(problem),
              _Action('Restore purchase', () async {
                await widget.subscriptions.refresh();
                if (widget.subscriptions.active == null) {
                  throw AstaraException(
                    0,
                    'none',
                    'There is no subscription with this '
                        '${config.isApple ? 'Apple' : 'Google'} account.',
                  );
                }
              }, outlined: true),
              const SizedBox(height: 8),
              Text(
                'It renews by itself until you cancel it, which you can do in '
                '$store at least 24 hours before it ends.',
                style: muted,
              ),
              Wrap(
                children: [
                  if (config.isApple)
                    TextButton(
                      onPressed: () => openLink(context, config.appleTerms),
                      child: const Text('Terms of use'),
                    ),
                  const PrivacyButton(),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

class PrivacyButton extends StatelessWidget {
  const PrivacyButton({super.key});

  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: () => Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (context) => Scaffold(
          appBar: AppBar(title: const Text('Privacy')),
          body: SafeArea(
            child: FutureBuilder(
              future: DefaultAssetBundle.of(context).loadString('PRIVACY.md'),
              builder: (context, text) => _Narrow([
                for (final part in (text.data ?? '').trim().split('\n\n'))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: part.startsWith('#')
                        ? Text(
                            part.replaceFirst(RegExp(r'^#+ '), ''),
                            style: Theme.of(context).textTheme.titleMedium,
                          )
                        : SelectableText(part.replaceAll('\n', ' ')),
                  ),
              ]),
            ),
          ),
        ),
      ),
    ),
    child: const Text('Privacy'),
  );
}

/// One column, as wide as is good to read.
class _Narrow extends StatelessWidget {
  const _Narrow(this.children);
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: const EdgeInsets.all(24),
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    ),
  );
}

class _RedeemField extends StatefulWidget {
  const _RedeemField(this.access);
  final Access access;

  @override
  State<_RedeemField> createState() => _RedeemFieldState();
}

class _RedeemFieldState extends State<_RedeemField> {
  final _key = TextEditingController();

  @override
  void dispose() {
    _key.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      TextField(
        controller: _key,
        autocorrect: false,
        textCapitalization: TextCapitalization.characters,
        decoration: const InputDecoration(
          labelText: 'License key',
          hintText: 'XXXXX-XXXXX-XXXXX-XXXXX-XXXXX',
          border: OutlineInputBorder(),
        ),
      ),
      const SizedBox(height: 8),
      _Action('Use this key', () async {
        if (_key.text.trim().isEmpty) {
          throw const AstaraException(0, 'empty', 'Enter your key first.');
        }
        await widget.access.redeem(_key.text.trim());
        if (mounted) _key.clear();
      }, outlined: true),
    ],
  );
}

/// What there is instead of the editor while it may not be used.
class LockPage extends StatelessWidget {
  const LockPage({
    super.key,
    required this.access,
    required this.menu,
    this.unsaved,
    this.onSave,
  });
  final Access access;
  final Widget menu;

  /// The name of a file with changes, which can still be saved.
  final String? unsaved;
  final VoidCallback? onSave;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (access.state == AccessState.checking) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final account = access.account;
    final store = access.subscriptions;
    return Scaffold(
      appBar: AppBar(actions: [menu, const SizedBox(width: 4)]),
      body: SafeArea(
        child: _Narrow([
          if (unsaved != null)
            Card(
              margin: const EdgeInsets.only(bottom: 24),
              color: theme.colorScheme.tertiaryContainer,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('Your changes to $unsaved are not saved yet.'),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: onSave,
                      child: const Text('Save them'),
                    ),
                  ],
                ),
              ),
            ),
          Image.asset(
            'Icons/app/logo.png',
            height: 88,
            excludeFromSemantics: true,
          ),
          const SizedBox(height: 16),
          Text(
            access.demoOver ? 'Your demo is over' : 'NBT Editor',
            textAlign: TextAlign.center,
            style: theme.textTheme.headlineMedium,
          ),
          const SizedBox(height: 8),
          Text(
            account == null
                ? 'Sign in with your Astara account to use NBT Editor, or to '
                      'try it for 30 minutes.'
                : access.notice ??
                      '${account.username}, you have no license for NBT Editor '
                          'yet.',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyLarge?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 28),
          if (account == null)
            _Section('Astara account', [SignInForm(access: access)])
          else ...[
            if (!access.demoOver && access.notice == null)
              _Section('Try it', [
                const Text(
                  'The demo does everything except Astara Sync. It lasts 30 '
                  'minutes in all, and time only counts while the app is open.',
                ),
                const SizedBox(height: 12),
                _Action('Start the demo', access.startDemo),
              ])
            else
              Padding(
                padding: const EdgeInsets.only(bottom: 28),
                child: _Action('Check again', access.check, outlined: true),
              ),
          ],
          if (store != null)
            _Section('Subscribe', [SubscribeSection(subscriptions: store)])
          else if (account != null)
            _Section('Get the full version', [
              const Text(
                'Enter a license key, or subscribe in NBT Editor on your phone '
                'or tablet with this account. This computer unlocks by itself '
                'when both are on the same network.',
              ),
              const SizedBox(height: 12),
              _RedeemField(access),
            ]),
          if (account != null)
            TextButton(
              onPressed: access.signOut,
              child: Text('Sign out ${account.username}'),
            ),
          // The subscription has one of its own.
          if (store == null) const Center(child: PrivacyButton()),
        ]),
      ),
    );
  }
}

/// Leads to the account's page in the browser, and finds out afterwards whether
/// the sign-in here still holds.
class _ManageAccount extends StatefulWidget {
  const _ManageAccount(this.access);
  final Access access;

  @override
  State<_ManageAccount> createState() => _ManageAccountState();
}

class _ManageAccountState extends State<_ManageAccount> {
  late final AppLifecycleListener _lifecycle;
  bool _wentThere = false;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onResume: () {
        if (_wentThere) unawaited(widget.access.recheck());
      },
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _Section('Manage your account', [
    const Text(
      'Change your password, or protect your account with two-factor codes. '
      'This opens your browser, where you sign in once more.',
    ),
    const SizedBox(height: 12),
    OutlinedButton.icon(
      style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
      onPressed: () {
        _wentThere = true;
        openLink(context, config.accountPage);
      },
      icon: const Icon(Icons.open_in_new_rounded, size: 18),
      label: const Text('Manage account'),
    ),
  ]);
}

/// The account, its license, and how to get the app on other devices.
class AccountPage extends StatelessWidget {
  const AccountPage({super.key, required this.access});
  final Access access;

  Future<void> _delete(BuildContext context) async {
    final password = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete your Astara account?'),
        scrollable: true,
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'The account and its licenses for all Astara Studios apps are '
                'gone for good. Your files stay.'
                '${access.subscriptions?.active != null ? ' Your subscription goes on until you cancel it in the store.' : ''}',
              ),
              const SizedBox(height: 16),
              TextField(
                controller: password,
                obscureText: true,
                autofillHints: const [AutofillHints.password],
                decoration: const InputDecoration(
                  labelText: 'Your password',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),
              _Action('Delete for good', () async {
                await access.deleteAccount(password.text);
                if (context.mounted) Navigator.pop(context);
              }),
            ],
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
    password.dispose();
  }

  String get _license => switch (access.state) {
    AccessState.licensed when access.subscriptions?.active != null =>
      'You are subscribed. Thank you!',
    AccessState.licensed => 'This account has a license for NBT Editor.',
    AccessState.demo =>
      'This is the demo. ${minutesOf(access.demoLeft)} are left.',
    _ => access.notice ?? 'There is no license yet.',
  };

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Astara account')),
    body: SafeArea(
      child: ListenableBuilder(
        listenable: access,
        builder: (context, _) {
          final account = access.account;
          final store = access.subscriptions;
          // Not to people who have a license already, for them to pay twice.
          final sells =
              store != null &&
              store.active == null &&
              access.state != AccessState.licensed;
          return _Narrow([
            if (account == null)
              _Section('Sign in', [
                Text(
                  store?.active != null
                      ? 'With an account you get a license for your computer, '
                            'and can send files to your other devices.'
                      : 'With an account you can send files to your other '
                            'devices.',
                ),
                const SizedBox(height: 16),
                SignInForm(access: access),
              ])
            else
              _Section(account.username, [Text(_license)]),
            if (account != null) _ManageAccount(access),
            if (sells)
              _Section('Subscribe', [SubscribeSection(subscriptions: store)]),
            if (store == null &&
                account != null &&
                access.state != AccessState.licensed)
              _Section('License key', [_RedeemField(access)]),
            if (config.isMobile)
              _onComputer(context)
            else if (account != null && _hasDesktopLicense)
              _Section('On your other computers', _desktopLicense(context)),
            if (config.supportLinks.isNotEmpty)
              _Section('Support Astara Studios', [
                const Text('Help us make more like this.'),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final (name, link) in config.supportLinks)
                      OutlinedButton(
                        onPressed: () => openLink(context, link),
                        child: Text(name),
                      ),
                  ],
                ),
              ]),
            if (!sells)
              const Align(
                alignment: AlignmentDirectional.centerStart,
                child: PrivacyButton(),
              ),
            if (account != null && access.api.isOwnSession) ...[
              const SizedBox(height: 12),
              _Action('Sign out', access.signOut, outlined: true),
              const SizedBox(height: 8),
              TextButton(
                style: TextButton.styleFrom(
                  foregroundColor: Theme.of(context).colorScheme.error,
                ),
                onPressed: () => _delete(context),
                child: const Text('Delete account'),
              ),
            ],
          ]);
        },
      ),
    ),
  );

  Widget _onComputer(BuildContext context) => _Section('On your computer', [
    Text(
      'Get Atlantis, our app for Mac, Windows and Linux, at '
      '${config.atlantisAddress}. It installs NBT Editor and all other '
      'software by Astara Studios, and keeps it up to date.',
    ),
    const SizedBox(height: 8),
    if (access.subscriptions?.active != null && access.account == null)
      const Text(
        'Your subscription includes a license for it. Sign in above to '
        'get it.',
      )
    else
      ..._desktopLicense(context),
  ]);

  bool get _hasDesktopLicense =>
      access.linkProblem != null || access.desktopKey != null;

  /// The license that comes with the subscription, or why there is none.
  List<Widget> _desktopLicense(BuildContext context) {
    if (access.linkProblem case final problem?) {
      return [
        _Problem('Your license for the computer isn’t ready: $problem'),
        const SizedBox(height: 8),
        _Action('Try again', access.check, outlined: true),
      ];
    }
    final key = access.desktopKey;
    if (key == null) return const [];
    return [
      const Text(
        'Your license for NBT Editor there is ready. Sign in with this account, '
        'and it unlocks by itself. This is its key, for this account only:',
      ),
      const SizedBox(height: 8),
      Row(
        children: [
          Expanded(child: SelectableText(key, style: monospace)),
          IconButton(
            tooltip: 'Copy',
            icon: const Icon(Icons.copy_rounded),
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: key));
              if (context.mounted) showMessage(context, 'Copied the key');
            },
          ),
        ],
      ),
    ];
  }
}

/// Says how much is left of the demo.
class DemoChip extends StatefulWidget {
  const DemoChip({super.key, required this.access, required this.onTap});
  final Access access;
  final VoidCallback onTap;

  @override
  State<DemoChip> createState() => _DemoChipState();
}

class _DemoChipState extends State<DemoChip> {
  late final Timer _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 10), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _tick.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final left = widget.access.demoLeft;
    final colors = Theme.of(context).colorScheme;
    final short = left < const Duration(minutes: 5);
    return ActionChip(
      tooltip: 'Demo: ${minutesOf(left)} left',
      visualDensity: VisualDensity.compact,
      avatar: const Icon(Icons.timer_outlined, size: 16),
      backgroundColor: short ? colors.errorContainer : null,
      label: Text('${(left.inSeconds / 60).ceil()} min'),
      onPressed: widget.onTap,
    );
  }
}
