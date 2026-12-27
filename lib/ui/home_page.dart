import 'dart:async';
import 'dart:ui' show AppExitResponse;

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:libac_dart/nbt/NbtDocument.dart';
import 'package:libac_dart/nbt/SnbtIo.dart';
import 'package:libac_dart/nbt/Tag.dart';
import 'package:material_ui/material_ui.dart';

import '../astara/access.dart';
import '../astara/arrival.dart';
import '../astara/config.dart' as config;
import '../astara/services.dart';
import '../example.dart';
import '../files/documents.dart';
import '../files/platform.dart' as platform;
import '../model/editor_model.dart';
import '../model/tag_values.dart';
import '../version.dart';
import 'account.dart';
import 'common.dart';
import 'folder_view.dart';
import 'inspector.dart';
import 'notices.dart';
import 'save_dialog.dart';
import 'search_results.dart';
import 'tag_actions.dart';
import 'transfer.dart';
import 'tree_view.dart';
import 'welcome.dart';

/// Below this there is one compound at a time instead of a tree.
const wideWidth = 760.0;

class HomePage extends StatefulWidget {
  const HomePage({
    super.key,
    this.openAtStart,
    this.services,
    required this.theme,
    required this.onTheme,
  });
  final String? openAtStart;
  final Future<AstaraServices>? services;
  final ThemeMode theme;
  final ValueChanged<ThemeMode> onTheme;

  @override
  State<HomePage> createState() => HomePageState();
}

@visibleForTesting
class HomePageState extends State<HomePage> {
  EditorModel? _model;
  bool _busy = false;
  bool _dropping = false;

  bool _searching = false;
  String _query = '';
  Timer? _queryDelay;
  final _search = TextEditingController();
  final _searchFocus = FocusNode();
  final _treeFocus = FocusNode(debugLabel: 'tree');
  final _valueFocus = FocusNode(debugLabel: 'value');
  final _nameFocus = FocusNode(debugLabel: 'name');
  late final AppLifecycleListener _lifecycle;

  AstaraServices? _services;

  /// Whether the editor may be used.
  bool get _isLocked =>
      widget.services != null && !(_services?.access.isUnlocked ?? false);

  /// How wide the panel next to the tree is.
  double _panel = 360;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onExitRequested: () async =>
          await _mayClose() ? AppExitResponse.exit : AppExitResponse.cancel,
    );
    platform.warnBeforeLeaving(() => _model?.isDirty ?? false);
    widget.services?.then((services) {
      if (!mounted) return services.dispose();
      _services = services..addListener(_servicesChanged);
      _servicesChanged();
    });
    if (widget.openAtStart case final path?) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _openPath(path));
    }
  }

  @override
  void dispose() {
    _services
      ?..removeListener(_servicesChanged)
      ..dispose();
    _lifecycle.dispose();
    _queryDelay?.cancel();
    _search.dispose();
    _searchFocus.dispose();
    _treeFocus.dispose();
    _valueFocus.dispose();
    _nameFocus.dispose();
    _model?.dispose();
    super.dispose();
  }

  void _servicesChanged() {
    setState(() {});
    // Somebody tapped a notification.
    if (_services?.notices case final notices? when notices.wantsPage) {
      notices.wantsPage = false;
      _announcements();
    }
  }

  bool _showsAnnouncements = false;
  Future<void> _announcements() async {
    if (_showsAnnouncements) return;
    _showsAnnouncements = true;
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => NoticesPage(notices: _services!.notices!),
      ),
    );
    _showsAnnouncements = false;
  }

  /// How many announcements are new.
  int get _unread => _services?.notices?.unread ?? 0;

  Widget get _menuIcon => Badge.count(
    count: _unread,
    isLabelVisible: _unread > 0,
    child: const Icon(Icons.more_vert_rounded),
  );

  // The account and other devices

  void _account() => Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (_) => AccountPage(access: _services!.access),
    ),
  );

  void _transfer() {
    final model = _model!;
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => TransferPage(
          services: _services!,
          model: model,
          encode: () => _encode(model, model.format),
          onAccount: _account,
          onICloud: () => _saveToICloud(model),
        ),
      ),
    );
  }

  Future<void> _openArrival(Arrival arrival) async {
    if (_busy || !await _mayClose()) return;
    setState(() => _busy = true);
    try {
      final parcel = await arrival.load();
      final document = await readDocument(parcel.name, parcel.bytes);
      if (!mounted) return;
      show(EditorModel(document, fileName: parcel.name, isSaved: false));
      _services!.putAway(arrival);
    } catch (e) {
      if (mounted) _showProblem('${arrival.name} can’t be opened', '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openFromICloud() async {
    if (_busy || !await _mayClose() || !mounted) return;
    final name = await pickFromICloud(context, _services!);
    if (name == null) return;
    await _load(
      name,
      () => _services!.icloud.read(name),
      null,
      cloudName: name,
    );
  }

  Future<bool> _saveToICloud(EditorModel model) async {
    final name = model.cloudName ?? fileNameFor(model.fileName, model.format);
    final bytes = _encode(model, model.format);
    if (bytes == null) return false;
    try {
      if (model.cloudName == null &&
          (await _services!.icloud.files()).any((f) => f.name == name)) {
        if (!mounted || !await _confirmReplace(name)) return false;
      }
      await _services!.icloud.write(name, bytes);
    } catch (e) {
      final text = e is PlatformException ? e.message ?? '$e' : '$e';
      if (mounted) _showProblem('$name can’t be saved to iCloud', text);
      return false;
    }
    model
      ..cloudName = name
      ..fileName = name
      ..path = null
      ..markSaved();
    if (mounted) showMessage(context, 'Saved $name to iCloud');
    return true;
  }

  Future<bool> _confirmReplace(String name) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('Replace $name?'),
          content: const Text('There is a file with this name in iCloud.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Replace'),
            ),
          ],
        ),
      ) ??
      false;

  // Files

  @visibleForTesting
  EditorModel? get model => _model;

  @visibleForTesting
  void show(EditorModel model) {
    final old = _model;
    setState(() {
      _model = model;
      _closeSearch();
    });
    // The old one is in use until the next frame.
    WidgetsBinding.instance.addPostFrameCallback((_) => old?.dispose());
    _treeFocus.requestFocus();
  }

  Future<void> _new() async {
    if (!await _mayClose() || !mounted) return;
    show(EditorModel(NbtDocument.empty()));
  }

  Future<void> _example() async {
    final root = SnbtIo.readFromString(exampleSnbt);
    show(
      EditorModel(NbtDocument(root, NbtFormat.java), fileName: 'example.dat'),
    );
  }

  Future<void> _open() async {
    if (_busy || !await _mayClose()) return;
    final PlatformFile? file;
    try {
      // No filter: Minecraft and its mods use many endings, and some systems
      // can't filter by one they don't know.
      file = await FilePicker.pickFile(dialogTitle: 'Open an NBT file');
    } catch (e) {
      if (mounted) _showProblem('This file can’t be opened', '$e');
      return;
    }
    if (file == null) return;
    await _load(
      file.name,
      file.readAsBytes,
      platform.hasPaths ? file.path : null,
    );
  }

  Future<void> _openPath(String path) => _load(
    path.split(RegExp(r'[/\\]')).last,
    () => platform.readPath(path),
    path,
  );

  Future<void> _load(
    String name,
    Future<Uint8List> Function() read,
    String? path, {
    String? cloudName,
  }) async {
    setState(() => _busy = true);
    try {
      final document = await readDocument(name, await read());
      if (!mounted) return;
      show(
        EditorModel(document, fileName: name, path: path, cloudName: cloudName),
      );
      if (document.extraBytes > 0) {
        _showProblem(
          'There is more in this file',
          'After the NBT data come ${document.extraBytes} bytes that are '
              'something else. They will be missing if you save over this '
              'file, so save a copy instead.',
        );
      }
    } on OpenException catch (e) {
      if (mounted) _showProblem('$name can’t be opened', e.message);
    } catch (e) {
      if (mounted) _showProblem('$name can’t be read', '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Saves where the file came from if that is possible. Returns whether it
  /// was saved.
  Future<bool> _save() async {
    final model = _model;
    if (model == null || _busy) return false;
    if (model.cloudName != null) return _saveToICloud(model);
    final path = model.path;
    if (path == null) {
      // Where there are no paths, the format is only asked for in Save as.
      return platform.hasPaths ? _saveAs() : _saveCopy(model, model.format);
    }
    final bytes = _encode(model, model.format);
    if (bytes == null) return false;
    try {
      await platform.writePath(path, bytes);
    } catch (e) {
      if (!mounted) return false;
      await _showProblem(
        '${model.fileName} can’t be written',
        '$e\n\nChoose another place to save it.',
      );
      return _saveAs();
    }
    model.markSaved();
    if (mounted) showMessage(context, 'Saved ${model.fileName}');
    return true;
  }

  Future<bool> _saveAs() async {
    final model = _model;
    if (model == null || _busy) return false;
    final format = await askForFormat(
      context,
      model.format,
      title: 'Save as',
      action: kIsWeb ? 'Download' : 'Choose where…',
    );
    if (format == null) return false;
    return _saveCopy(model, format);
  }

  Future<bool> _saveCopy(EditorModel model, NbtFormat format) async {
    final bytes = _encode(model, format);
    if (bytes == null) return false;
    final name = fileNameFor(model.fileName, format);
    try {
      final uri = await FilePicker.saveFile(
        fileName: name,
        bytes: bytes,
        dialogTitle: 'Save',
      );
      // The web doesn't say where a download goes.
      if (uri == null && !kIsWeb) return false;
      if (platform.hasPaths && uri!.scheme == 'file') {
        model.path = uri.toFilePath();
        model.fileName = uri.pathSegments.last;
      } else {
        model.fileName = name;
      }
    } catch (e) {
      if (mounted) _showProblem('This can’t be saved', '$e');
      return false;
    }
    model
      ..format = format
      ..cloudName = null
      ..markSaved();
    if (mounted) {
      showMessage(
        context,
        kIsWeb ? 'Downloaded ${model.fileName}' : 'Saved ${model.fileName}',
      );
    }
    return true;
  }

  /// The whole file at once, so that a problem can't leave half of one behind.
  Uint8List? _encode(EditorModel model, NbtFormat format) {
    try {
      return model.document.encode(format);
    } on FormatException catch (e) {
      _showProblem('This can’t be saved', '$e');
      return null;
    }
  }

  Future<void> _changeFormat() async {
    final model = _model!;
    final format = await askForFormat(
      context,
      model.format,
      title: 'File format',
      action: 'Use this',
    );
    if (format != null) model.format = format;
  }

  /// Asks what to do with changes that are not saved.
  Future<bool> _mayClose() async {
    final model = _model;
    if (model == null || !model.isDirty) return true;
    final save = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Save your changes to ${model.fileName}?'),
        content: const Text('Otherwise they are lost.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Don’t save'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (save == null) return false;
    return save ? _save() : true;
  }

  Future<void> _showProblem(String title, String text) => showDialog(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      scrollable: true,
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: SelectableText(text),
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('OK'),
        ),
      ],
    ),
  );

  Future<void> _dropped(DropDoneDetails details) async {
    setState(() => _dropping = false);
    final file = details.files.firstOrNull;
    if (file == null || _busy || !await _mayClose()) return;
    final bookmark = file.extraAppleBookmark;
    final guarded =
        !kIsWeb &&
        defaultTargetPlatform == TargetPlatform.macOS &&
        bookmark != null &&
        bookmark.isNotEmpty;
    if (guarded) {
      // Kept until the app closes, so that the file can be saved, too.
      await DesktopDrop.instance.startAccessingSecurityScopedResource(
        bookmark: bookmark,
      );
    }
    await _load(
      file.name,
      file.readAsBytes,
      platform.hasPaths && !file.fromPromise ? file.path : null,
    );
  }

  // Searching

  void _startSearch() {
    if (_model == null) return;
    setState(() => _searching = true);
    _searchFocus.requestFocus();
    _search.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _search.text.length,
    );
  }

  void _closeSearch() {
    _queryDelay?.cancel();
    _search.clear();
    _query = '';
    _searching = false;
  }

  void _endSearch() {
    setState(_closeSearch);
    _treeFocus.requestFocus();
  }

  void _queryChanged(String text) {
    _queryDelay?.cancel();
    _queryDelay = Timer(const Duration(milliseconds: 200), () {
      if (mounted) setState(() => _query = text);
    });
  }

  void _openResult(Tag tag, {required bool wide}) {
    final model = _model!;
    model.reveal(tag);
    _endSearch();
    if (wide) return;
    tag.getTagType().isContainer
        ? model.openFolder(tag)
        : editTag(context, model, tag);
  }

  // Appearance

  void _about() => showAboutDialog(
    context: context,
    applicationName: 'NBT Editor',
    applicationVersion: 'Version $appVersion',
    applicationIcon: Image.asset('Icons/app/logo.png', width: 56),
    applicationLegalese:
        '© 2025–2026 Tara Piccari, Astara Studios\n'
        'Licensed under the GPL',
    children: const [
      SizedBox(height: 16),
      Text(
        'Not an official Minecraft product. Not approved by or associated '
        'with Mojang or Microsoft.',
      ),
    ],
  );

  List<PopupMenuEntry<VoidCallback>> _menu(EditorModel? model, bool wide) {
    PopupMenuItem<VoidCallback> item(
      String label,
      IconData icon,
      VoidCallback action, {
      bool enabled = true,
    }) => PopupMenuItem(
      value: action,
      enabled: enabled,
      child: Row(
        children: [
          Icon(icon, size: 20),
          const SizedBox(width: 12),
          Flexible(child: Text(label)),
        ],
      ),
    );

    return [
      item('New', Icons.note_add_outlined, _new),
      if (!wide || model == null)
        item('Open…', Icons.folder_open_rounded, _open),
      if (_services?.hasICloud ?? false)
        item('Open from iCloud…', Icons.cloud_outlined, _openFromICloud),
      if (model != null) ...[
        item('Save as…', Icons.save_as_outlined, _saveAs),
        item('File format…', Icons.tune_rounded, _changeFormat),
        if (_services != null)
          item('Continue on another device…', Icons.devices_rounded, _transfer),
        const PopupMenuDivider(),
        if (!wide)
          item('Redo', Icons.redo_rounded, model.redo, enabled: model.canRedo),
        if (!wide)
          item(
            'Edit as text',
            Icons.code_rounded,
            () => TagActions(context, model, model.folder).editAsText(),
          ),
        if (!wide)
          item(
            'Paste',
            Icons.paste_rounded,
            () => TagActions(context, model, model.folder).paste(),
          ),
        if (wide) ...[
          item(
            'Edit all as text',
            Icons.code_rounded,
            () => TagActions(context, model, model.root).editAsText(),
          ),
          item(
            'Open all',
            Icons.unfold_more_rounded,
            () => model.setAllExpanded(model.root, true),
          ),
          item(
            'Close all',
            Icons.unfold_less_rounded,
            () => model.setAllExpanded(model.root, false),
          ),
        ],
      ],
      const PopupMenuDivider(),
      for (final (mode, label) in const [
        (ThemeMode.system, 'Colors of the system'),
        (ThemeMode.light, 'Light'),
        (ThemeMode.dark, 'Dark'),
      ])
        CheckedPopupMenuItem(
          value: () => widget.onTheme(mode),
          checked: widget.theme == mode,
          child: Text(label),
        ),
      const PopupMenuDivider(),
      if (_services != null)
        item('Astara account', Icons.account_circle_outlined, _account),
      if (_services?.notices != null)
        item(
          _unread > 0 ? 'Announcements ($_unread new)' : 'Announcements',
          Icons.campaign_outlined,
          _announcements,
        ),
      item('About NBT Editor', Icons.info_outline_rounded, _about),
    ];
  }

  Widget _menuButton(EditorModel? model, bool wide) =>
      PopupMenuButton<VoidCallback>(
        tooltip: 'Menu',
        icon: _menuIcon,
        onSelected: (action) => action(),
        itemBuilder: (_) => _menu(model, wide),
      );

  Widget _searchField() => TextField(
    controller: _search,
    focusNode: _searchFocus,
    autocorrect: false,
    textInputAction: TextInputAction.search,
    decoration: InputDecoration(
      hintText: MediaQuery.sizeOf(context).width < 1000 && !_searching
          ? 'Search'
          : 'Search names and values',
      prefixIcon: const Icon(Icons.search_rounded, size: 20),
      suffixIcon: _search.text.isEmpty && !_searching
          ? null
          : IconButton(
              tooltip: 'End search',
              icon: const Icon(Icons.close_rounded, size: 18),
              onPressed: _endSearch,
            ),
      isDense: true,
      filled: true,
      contentPadding: const EdgeInsets.only(right: 12),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(24),
        borderSide: BorderSide.none,
      ),
    ),
    onTap: () => setState(() => _searching = true),
    onChanged: _queryChanged,
    onSubmitted: (text) {
      _queryDelay?.cancel();
      setState(() => _query = text);
      final hits = _model!.search(text);
      if (hits.isEmpty) return;
      _openResult(
        hits.first,
        wide: MediaQuery.sizeOf(context).width >= wideWidth,
      );
    },
  );

  List<Widget> _demo() => [
    if (_services?.access case final access?
        when access.state == AccessState.demo)
      Padding(
        padding: const EdgeInsets.only(right: 8),
        child: DemoChip(access: access, onTap: _account),
      ),
  ];

  PreferredSizeWidget _bar(EditorModel? model, bool wide) {
    if (model == null) {
      return AppBar(
        actions: [
          ..._demo(),
          _menuButton(null, wide),
          const SizedBox(width: 4),
        ],
      );
    }
    final undo = IconButton(
      tooltip: model.canUndo
          ? 'Undo: ${model.undoLabel} (${shortcut('Z')})'
          : 'Undo (${shortcut('Z')})',
      onPressed: model.canUndo ? model.undo : null,
      icon: const Icon(Icons.undo_rounded),
    );
    if (!wide) {
      if (_searching) {
        return AppBar(
          automaticallyImplyLeading: false,
          titleSpacing: 12,
          title: _searchField(),
        );
      }
      return AppBar(
        leading: model.folder.hasParent
            ? IconButton(
                tooltip: 'Back',
                icon: const BackButtonIcon(),
                onPressed: () => model.openFolder(model.folder.getParent!),
              )
            : null,
        title: Text(
          '${model.isDirty ? '• ' : ''}'
          '${titleOf(model.folder, fileName: model.fileName)}',
        ),
        actions: [
          ..._demo(),
          IconButton(
            tooltip: 'Search',
            onPressed: _startSearch,
            icon: const Icon(Icons.search_rounded),
          ),
          undo,
          IconButton(
            tooltip: 'Save',
            onPressed: _save,
            icon: const Icon(Icons.save_outlined),
          ),
          _menuButton(model, wide),
        ],
      );
    }
    final colors = Theme.of(context).colorScheme;
    return AppBar(
      titleSpacing: 16,
      title: Row(
        children: [
          Flexible(
            child: Tooltip(
              message: model.path ?? model.fileName,
              child: Text(
                model.fileName,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
          ),
          if (model.isDirty)
            Padding(
              padding: const EdgeInsets.only(left: 8),
              child: Text(
                'Not saved',
                style: Theme.of(context).textTheme.labelSmall
                    ?.copyWith(color: colors.primary),
              ),
            ),
          const SizedBox(width: 12),
          Flexible(
            child: ActionChip(
              tooltip: 'Change how the file is written',
              label: Text(
                formatName(model.format),
                overflow: TextOverflow.ellipsis,
              ),
              visualDensity: VisualDensity.compact,
              onPressed: _changeFormat,
            ),
          ),
        ],
      ),
      actions: [
        ..._demo(),
        SizedBox(
          // Tablets and foldables have less room than windows.
          width: MediaQuery.sizeOf(context).width < 1000 ? 220 : 272,
          child: _searchField(),
        ),
        const SizedBox(width: 8),
        undo,
        IconButton(
          tooltip: model.canRedo
              ? 'Redo: ${model.redoLabel} (${shortcut('Z', shift: true)})'
              : 'Redo (${shortcut('Z', shift: true)})',
          onPressed: model.canRedo ? model.redo : null,
          icon: const Icon(Icons.redo_rounded),
        ),
        IconButton(
          tooltip: 'Open (${shortcut('O')})',
          onPressed: _open,
          icon: const Icon(Icons.folder_open_rounded),
        ),
        if (_services != null)
          IconButton(
            tooltip: 'Continue on another device',
            onPressed: _transfer,
            icon: const Icon(Icons.devices_rounded),
          ),
        const SizedBox(width: 4),
        Tooltip(
          message: shortcut('S'),
          child: FilledButton.icon(
            onPressed: _save,
            icon: const Icon(Icons.save_outlined, size: 18),
            label: const Text(kIsWeb ? 'Download' : 'Save'),
          ),
        ),
        _menuButton(model, wide),
        const SizedBox(width: 4),
      ],
    );
  }

  Widget _wideBody(EditorModel model) => LayoutBuilder(
    builder: (context, constraints) {
      final colors = Theme.of(context).colorScheme;
      final panel = _panel.clamp(280.0, constraints.maxWidth * 0.6);
      return Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: _query.trim().isNotEmpty
                ? SearchResults(
                    model: model,
                    query: _query,
                    onOpen: (tag) => _openResult(tag, wide: true),
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: Breadcrumbs(
                          tag: model.selected,
                          fileName: model.fileName,
                          onOpen: model.select,
                        ),
                      ),
                      Expanded(
                        child: TagTree(
                          key: ObjectKey(model),
                          model: model,
                          focusNode: _treeFocus,
                          onEdit: _valueFocus.requestFocus,
                          onRename: _nameFocus.requestFocus,
                        ),
                      ),
                    ],
                  ),
          ),
          MouseRegion(
            cursor: SystemMouseCursors.resizeColumn,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onHorizontalDragUpdate: (details) =>
                  setState(() => _panel = panel - details.delta.dx),
              child: const SizedBox(width: 9, child: VerticalDivider(width: 9)),
            ),
          ),
          SizedBox(
            width: panel + MediaQuery.paddingOf(context).right,
            child: ColoredBox(
              color: colors.surfaceContainerLow,
              child: SafeArea(
                left: false,
                top: false,
                child: CallbackShortcuts(
                  bindings: {
                    const SingleActivator(LogicalKeyboardKey.escape):
                        _treeFocus.requestFocus,
                  },
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: Inspector(
                      model: model,
                      tag: model.selected,
                      valueFocus: _valueFocus,
                      nameFocus: _nameFocus,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    },
  );

  Widget _page(BuildContext context) {
    final model = _model;
    final wide = MediaQuery.sizeOf(context).width >= wideWidth;
    final Widget body;
    if (model == null) {
      body = Welcome(
        onOpen: _open,
        onNew: _new,
        onExample: _example,
        canDrop: platform.hasPaths || kIsWeb && wide,
        onICloud: (_services?.hasICloud ?? false) ? _openFromICloud : null,
        canSend: _services != null,
      );
    } else if (wide) {
      body = _wideBody(model);
    } else if (_searching) {
      body = _query.trim().isEmpty
          ? const Center(child: Text('Type part of a name or a value'))
          : SearchResults(
              model: model,
              query: _query,
              onOpen: (tag) => _openResult(tag, wide: false),
            );
    } else {
      body = FolderView(model: model);
    }
    return PopScope(
      canPop:
          model == null ||
          !_searching && !model.folder.hasParent && !model.isDirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop || model == null) return;
        if (_searching) {
          _endSearch();
        } else if (model.folder.hasParent) {
          model.openFolder(model.folder.getParent!);
        } else if (await _mayClose()) {
          await SystemNavigator.pop();
        }
      },
      child: Scaffold(
        appBar: _bar(model, wide),
        // Lists and the panel go to the edges of the screen, and keep only what
        // is in them away from there. The iPhone Duo has the status bar on one
        // side.
        body: SafeArea(
          bottom: model == null,
          right: model == null || !wide,
          child: Stack(
            fit: StackFit.expand,
            children: [
              body,
              if (_busy)
                const ColoredBox(
                  color: Colors.black38,
                  child: Center(child: CircularProgressIndicator()),
                ),
              if (_services?.arrivals.firstOrNull case final arrival?)
                SafeArea(
                  child: ArrivalCard(
                    arrival: arrival,
                    onOpen: () => _openArrival(arrival),
                    onDismiss: () => _services!.putAway(arrival),
                  ),
                ),
              // Not in the way of somebody's work.
              if (_services?.notices case final notices?
                  when model == null && notices.shouldAsk)
                NotifyCard(notices: notices),
              if (_dropping) const _DropHint(),
            ],
          ),
        ),
        floatingActionButton:
            model != null &&
                !wide &&
                !_searching &&
                EditorModel.childrenOf(model.folder).isNotEmpty
            ? FloatingActionButton(
                tooltip: 'Add',
                onPressed: () => TagActions(context, model, model.folder).add(),
                child: const Icon(Icons.add_rounded),
              )
            : null,
      ),
    );
  }

  /// The document stays as it is behind this, and can be saved.
  Widget _lockPage() {
    final access = _services?.access;
    if (access == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final model = _model;
    return ListenableBuilder(
      listenable: model ?? const AlwaysStoppedAnimation(0),
      builder: (context, _) => LockPage(
        access: access,
        menu: PopupMenuButton<VoidCallback>(
          tooltip: 'Menu',
          icon: _menuIcon,
          onSelected: (action) => action(),
          itemBuilder: (_) => [
            PopupMenuItem(value: _account, child: const Text('Astara account')),
            if (_services?.notices != null)
              PopupMenuItem(
                value: _announcements,
                child: const Text('Announcements'),
              ),
            PopupMenuItem(value: _about, child: const Text('About NBT Editor')),
          ],
        ),
        unsaved: model != null && model.isDirty ? model.fileName : null,
        onSave: _save,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isLocked) {
      final page = _lockPage();
      if (defaultTargetPlatform != TargetPlatform.macOS) return page;
      return PlatformMenuBar(menus: _menuBar(null), child: page);
    }
    final command = usesCommandKey;
    SingleActivator key(LogicalKeyboardKey key, {bool shift = false}) =>
        SingleActivator(key, meta: command, control: !command, shift: shift);

    Widget page = CallbackShortcuts(
      bindings: {
        key(LogicalKeyboardKey.keyN): _new,
        key(LogicalKeyboardKey.keyO): _open,
        key(LogicalKeyboardKey.keyS): _save,
        key(LogicalKeyboardKey.keyS, shift: true): _saveAs,
        key(LogicalKeyboardKey.keyF): _startSearch,
        key(LogicalKeyboardKey.keyZ): () => _model?.undo(),
        key(LogicalKeyboardKey.keyZ, shift: true): () => _model?.redo(),
        if (!command) key(LogicalKeyboardKey.keyY): () => _model?.redo(),
        if (_searching)
          const SingleActivator(LogicalKeyboardKey.escape): _endSearch,
      },
      child: Focus(
        autofocus: true,
        child: ListenableBuilder(
          listenable: _model ?? const AlwaysStoppedAnimation(0),
          builder: (context, _) => _page(context),
        ),
      ),
    );
    if (platform.hasPaths || kIsWeb) {
      page = DropTarget(
        onDragEntered: (_) => setState(() => _dropping = true),
        onDragExited: (_) => setState(() => _dropping = false),
        onDragDone: _dropped,
        child: page,
      );
    }
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.macOS) {
      page = PlatformMenuBar(menus: _menuBar(key), child: page);
    }
    return page;
  }

  /// The menus at the top of a Mac's screen. Without [key], only those that
  /// have nothing to do with a document.
  List<PlatformMenuItem> _menuBar(
    SingleActivator Function(LogicalKeyboardKey, {bool shift})? key,
  ) {
    PlatformMenuItem system(PlatformProvidedMenuItemType type) =>
        PlatformProvidedMenuItem(type: type);
    return [
      PlatformMenu(
        label: 'NBT Editor',
        menus: [
          PlatformMenuItemGroup(
            members: [
              PlatformMenuItem(label: 'About NBT Editor', onSelected: _about),
              if (_services != null)
                PlatformMenuItem(
                  label: 'Astara Account…',
                  onSelected: _account,
                ),
              if (_services?.notices != null)
                PlatformMenuItem(
                  label: 'Announcements…',
                  onSelected: _announcements,
                ),
            ],
          ),
          if (config.supportLinks.isNotEmpty && _services != null)
            PlatformMenuItemGroup(
              members: [
                for (final (name, link) in config.supportLinks)
                  PlatformMenuItem(
                    label: 'Support Us on $name',
                    onSelected: () => openLink(context, link),
                  ),
              ],
            ),
          PlatformMenuItemGroup(
            members: [
              system(PlatformProvidedMenuItemType.hide),
              system(PlatformProvidedMenuItemType.hideOtherApplications),
              system(PlatformProvidedMenuItemType.showAllApplications),
            ],
          ),
          PlatformMenuItemGroup(
            members: [system(PlatformProvidedMenuItemType.quit)],
          ),
        ],
      ),
      if (key != null)
        PlatformMenu(
          label: 'File',
          menus: [
            PlatformMenuItem(
              label: 'New',
              shortcut: key(LogicalKeyboardKey.keyN),
              onSelected: _new,
            ),
            PlatformMenuItem(
              label: 'Open…',
              shortcut: key(LogicalKeyboardKey.keyO),
              onSelected: _open,
            ),
            if (_services?.hasICloud ?? false)
              PlatformMenuItem(
                label: 'Open from iCloud…',
                onSelected: _openFromICloud,
              ),
            PlatformMenuItemGroup(
              members: [
                PlatformMenuItem(
                  label: 'Save',
                  shortcut: key(LogicalKeyboardKey.keyS),
                  onSelected: _model == null ? null : _save,
                ),
                PlatformMenuItem(
                  label: 'Save As…',
                  shortcut: key(LogicalKeyboardKey.keyS, shift: true),
                  onSelected: _model == null ? null : _saveAs,
                ),
              ],
            ),
          ],
        ),
      if (key != null)
        PlatformMenu(
          label: 'Edit',
          menus: [
            PlatformMenuItem(
              label: 'Undo',
              onSelected: _model == null ? null : () => _model!.undo(),
            ),
            PlatformMenuItem(
              label: 'Redo',
              onSelected: _model == null ? null : () => _model!.redo(),
            ),
            PlatformMenuItem(
              label: 'Find',
              onSelected: _model == null ? null : _startSearch,
            ),
          ],
        ),
      PlatformMenu(
        label: 'Window',
        menus: [
          system(PlatformProvidedMenuItemType.minimizeWindow),
          system(PlatformProvidedMenuItemType.zoomWindow),
          system(PlatformProvidedMenuItemType.toggleFullScreen),
        ],
      ),
    ];
  }
}

class _DropHint extends StatelessWidget {
  const _DropHint();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return IgnorePointer(
      child: Container(
        margin: const EdgeInsets.all(16),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: colors.primaryContainer.withValues(alpha: 0.92),
          border: Border.all(color: colors.primary, width: 2),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Text(
          'Drop the file to open it',
          style: Theme.of(context).textTheme.headlineSmall
              ?.copyWith(color: colors.onPrimaryContainer),
        ),
      ),
    );
  }
}
