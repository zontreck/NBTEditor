import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:libacflutter/splash/AstaraSplash.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'astara/services.dart';
import 'ui/home_page.dart';

/// [args]: a file to open, as Windows and Linux pass one that was opened with
/// this app.
void main(List<String> args) {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(const [
      'Roboto Mono',
    ], await rootBundle.loadString('assets/fonts/RobotoMono-LICENSE.txt'));
  });
  // The app has menus of its own.
  if (kIsWeb) BrowserContextMenu.disableContextMenu();
  runApp(
    NbtEditorApp(
      openAtStart: args.where((arg) => !arg.startsWith('-')).firstOrNull,
      // On the web, everything is free and nobody signs in.
      services: kIsWeb ? null : AstaraServices.create(),
    ),
  );
}

class NbtEditorApp extends StatefulWidget {
  const NbtEditorApp({
    super.key,
    this.openAtStart,
    this.splash = true,
    this.services,
  });
  final String? openAtStart;

  /// The account and the license. Without it, nobody needs one.
  final Future<AstaraServices>? services;
  final bool splash;

  @override
  State<NbtEditorApp> createState() => _NbtEditorAppState();
}

class _NbtEditorAppState extends State<NbtEditorApp> {
  static const _themeKey = 'theme';
  var _theme = ThemeMode.system;

  @override
  void initState() {
    super.initState();
    _loadTheme();
  }

  Future<void> _loadTheme() async {
    try {
      final name = await SharedPreferencesAsync().getString(_themeKey);
      final theme = ThemeMode.values.asNameMap()[name];
      if (theme != null && mounted) setState(() => _theme = theme);
    } catch (_) {
      // Without it, the app follows the system.
    }
  }

  Future<void> _setTheme(ThemeMode theme) async {
    setState(() => _theme = theme);
    try {
      await SharedPreferencesAsync().setString(_themeKey, theme.name);
    } catch (_) {
      // It then only lasts until the app is closed.
    }
  }

  static ThemeData _themeFor(Brightness brightness) => ThemeData(
    colorScheme: ColorScheme.fromSeed(
      seedColor: const Color(0xFF0B7A75),
      brightness: brightness,
    ),
    visualDensity: VisualDensity.standard,
  );

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'NBT Editor',
    debugShowCheckedModeBanner: false,
    theme: _themeFor(Brightness.light),
    darkTheme: _themeFor(Brightness.dark),
    themeMode: _theme,
    home: AstaraIntro(
      enabled: widget.splash,
      child: HomePage(
        openAtStart: widget.openAtStart,
        services: widget.services,
        theme: _theme,
        onTheme: _setTheme,
      ),
    ),
  );
}
