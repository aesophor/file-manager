import 'dart:typed_data';
import 'package:flutter/material.dart';
import '../../services/app_manager_service.dart';
import '../../services/preferences_service.dart';
import 'context_menu.dart';
import 'file_manager_icon.dart';

class OpenWithApp {
  final String packageName;
  final String activityName;
  final String label;

  /// Takes any file (*/*, application/*, …) rather than declaring this
  /// file's type: listed only with "Show all apps"
  final bool anyFile;
  const OpenWithApp(this.packageName, this.activityName, this.label, {this.anyFile = false});
}

/// [app] null means File Manager's built-in viewer;
/// [OpenWithChooserSheet.editor] its built-in text editor;
/// [OpenWithChooserSheet.install] installing the package.
class OpenWithChoice {
  final OpenWithApp? app;
  final bool always;
  const OpenWithChoice(this.app, this.always);
}

/// App chooser: tap an app to select it, then Just once or Always
/// (tapping the selected app again opens it just once).
class OpenWithChooserSheet extends StatefulWidget {
  final String fileName;
  final List<OpenWithApp> apps;
  final bool includeBuiltIn;
  final bool canRemember;

  /// Name of the built-in entry ("Built-in Text Editor" for text files)
  final String builtInLabel;

  /// Adds "Built-in Text Editor" (open the file as text in the editor)
  final bool includeEditor;

  /// Adds "Install package" at the top (an install package: .apk, .jar, …);
  /// [installSelected]: selected from the start (it's the default)
  final bool includeInstall;
  final bool installSelected;

  /// The app that installs it, under "Install package" (a .jar: J2ME Manager)
  final String installBy;

  /// ⋮ menu (top right): Show all apps, Save as / Info, run over the sheet
  /// (it stays open)
  final void Function(BuildContext context)? onSaveAs;
  final void Function(BuildContext context)? onInfo;

  /// The built-in editor's entry in [OpenWithChoice.app]
  static const editor = OpenWithApp('', 'editor', 'Built-in Text Editor');

  /// "Install package"'s entry in [OpenWithChoice.app]
  static const install = OpenWithApp('', 'install', 'Install package');

  const OpenWithChooserSheet({
    super.key,
    required this.fileName,
    required this.apps,
    required this.includeBuiltIn,
    required this.canRemember,
    this.builtInLabel = 'Built-in Viewer',
    this.includeEditor = false,
    this.includeInstall = false,
    this.installSelected = false,
    this.installBy = 'File Manager',
    this.onSaveAs,
    this.onInfo,
  });

  static Future<OpenWithChoice?> show(
    BuildContext context, {
    required String fileName,
    required List<OpenWithApp> apps,
    required bool includeBuiltIn,
    required bool canRemember,
    String builtInLabel = 'Built-in Viewer',
    bool includeEditor = false,
    bool includeInstall = false,
    bool installSelected = false,
    String installBy = 'File Manager',
    void Function(BuildContext context)? onSaveAs,
    void Function(BuildContext context)? onInfo,
  }) {
    return showModalBottomSheet<OpenWithChoice>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => OpenWithChooserSheet(
        fileName: fileName,
        apps: apps,
        includeBuiltIn: includeBuiltIn,
        canRemember: canRemember,
        builtInLabel: builtInLabel,
        includeEditor: includeEditor,
        includeInstall: includeInstall,
        installSelected: installSelected,
        installBy: installBy,
        onSaveAs: onSaveAs,
        onInfo: onInfo,
      ),
    );
  }

  @override
  State<OpenWithChooserSheet> createState() => _OpenWithChooserSheetState();
}

class _OpenWithChooserSheetState extends State<OpenWithChooserSheet> {
  // Index into the combined list (Install package, then built-in, first when
  // included); -1 = nothing selected
  late int _selected = widget.includeInstall && widget.installSelected ? 0 : -1;
  static final Map<String, Future<Uint8List?>> _iconCache = {};

  // Apps that take any file are hidden unless "Show all apps" is checked (or
  // nothing else would be listed)
  late final bool _forceAll =
      !widget.includeInstall && !widget.includeBuiltIn && !widget.includeEditor && widget.apps.every((a) => a.anyFile);
  late bool _showAll = PreferencesService.getOpenWithShowAllApps() || _forceAll;

  // The ⋮ entry only where it changes the list
  bool get _canToggle => !_forceAll && widget.apps.any((a) => a.anyFile);

  List<OpenWithApp?> get _entries => [
        if (widget.includeInstall) OpenWithChooserSheet.install,
        if (widget.includeBuiltIn) null,
        if (widget.includeEditor) OpenWithChooserSheet.editor,
        ...widget.apps.where((a) => !a.anyFile),
        // "Show all apps": the apps that take any file, last, under "Other apps"
        if (_showAll) ...widget.apps.where((a) => a.anyFile),
      ];

  /// Where "Other apps" goes in the list (before the first app that takes any
  /// file, when there is a row above it), or -1
  int _otherAppsAt(List<OpenWithApp?> entries) {
    final i = entries.indexWhere((e) => e != null && e.anyFile);
    return i > 0 ? i : -1;
  }

  void _toggleShowAll() {
    final before = _entries;
    final selected = _selected < 0 ? null : before[_selected];
    setState(() {
      _showAll = !_showAll;
      // Keep the selected row selected (-1 if it's now hidden)
      _selected = _selected < 0 ? -1 : _entries.indexWhere((e) => identical(e, selected));
    });
    PreferencesService.setOpenWithShowAllApps(_showAll);
  }

  void _finish(bool always) {
    if (_selected < 0) return;
    Navigator.pop(context, OpenWithChoice(_entries[_selected], always));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final entries = _entries;
    final otherAppsAt = _otherAppsAt(entries);
    final maxListHeight = MediaQuery.of(context).size.height * 0.55;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: theme.colorScheme.onSurface.withOpacity(0.2),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: Text('Open with', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold, fontSize: 18)),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: Text(
                          widget.fileName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, color: theme.colorScheme.onSurface.withOpacity(0.5)),
                        ),
                      ),
                    ],
                  ),
                ),
                // Same menu style as the folder view's file ⋮
                if (_canToggle || widget.onSaveAs != null || widget.onInfo != null)
                  PopupMenuButton<String>(
                    icon: const FileManagerIcon(Icons.more_vert, size: 22),
                    shape: ContextMenu.shape,
                    position: ContextMenu.position,
                    elevation: ContextMenu.elevation,
                    onSelected: (action) {
                      if (action == 'show_all') _toggleShowAll();
                      if (action == 'save_as') widget.onSaveAs?.call(context);
                      if (action == 'info') widget.onInfo?.call(context);
                    },
                    itemBuilder: (_) => [
                      if (_canToggle) ContextMenu.item('show_all', _showAll ? Icons.check_box_outlined : Icons.check_box_outline_blank, 'Show all apps'),
                      if (widget.onSaveAs != null) ContextMenu.item('save_as', Icons.save_as_outlined, 'Save as'),
                      if (widget.onInfo != null) ContextMenu.item('info', Icons.info_outline, 'Info'),
                    ],
                  ),
              ],
            ),
            const SizedBox(height: 8),
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: maxListHeight),
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: entries.length + (otherAppsAt < 0 ? 0 : 1),
                itemBuilder: (_, row) {
                  if (row == otherAppsAt) {
                    return Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                      child: Text(
                        'Other apps',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: theme.colorScheme.onSurface.withOpacity(0.5)),
                      ),
                    );
                  }
                  final i = otherAppsAt >= 0 && row > otherAppsAt ? row - 1 : row;
                  final app = entries[i];
                  final selected = i == _selected;
                  return ListTile(
                    dense: true,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    selected: selected,
                    selectedTileColor: theme.colorScheme.primary.withOpacity(0.12),
                    leading: SizedBox(width: 36, height: 36, child: _icon(theme, app)),
                    title: Text(app == null ? widget.builtInLabel : app.label, style: const TextStyle(fontSize: 15)),
                    subtitle: identical(app, OpenWithChooserSheet.install)
                        ? Text(widget.installBy)
                        : app == null || app.packageName.isEmpty
                            ? const Text('File Manager')
                            : null,
                    onTap: () {
                      if (selected) {
                        _finish(false);
                      } else {
                        setState(() => _selected = i);
                      }
                    },
                  );
                },
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: _selected < 0 ? null : () => _finish(false),
                    child: const Text('Just once'),
                  ),
                ),
                if (widget.canRemember) ...[
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton(
                      onPressed: _selected < 0 ? null : () => _finish(true),
                      child: const Text('Always'),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _icon(ThemeData theme, OpenWithApp? app) {
    final isEditor = identical(app, OpenWithChooserSheet.editor) || (app == null && widget.builtInLabel == 'Built-in Text Editor');
    final isInstall = identical(app, OpenWithChooserSheet.install);
    if (app == null || isEditor || isInstall) {
      return CircleAvatar(
        backgroundColor: theme.colorScheme.primary.withOpacity(0.12),
        child: Icon(
          isInstall
              ? Icons.install_mobile
              : isEditor
                  ? Icons.edit_note
                  : Icons.visibility_outlined,
          color: theme.colorScheme.primary,
          size: 20,
        ),
      );
    }
    final future = _iconCache.putIfAbsent(app.packageName, () => AppManagerService.getAppIcon(app.packageName));
    return FutureBuilder<Uint8List?>(
      future: future,
      builder: (_, snap) => snap.data != null
          ? Image.memory(snap.data!, gaplessPlayback: true)
          : Icon(Icons.android, color: theme.colorScheme.onSurface.withOpacity(0.4)),
    );
  }
}
