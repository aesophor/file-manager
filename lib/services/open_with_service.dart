import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';
import '../providers/file_manager_provider.dart';
import '../ui/widgets/info_dialog.dart';
import '../ui/widgets/open_with_chooser_sheet.dart';
import 'remote/on_phone_files.dart';
import 'remote/remote_paths.dart';
import 'package:url_launcher/url_launcher.dart';
import 'save_copy_service.dart';
import 'apk_installer_service.dart';
import 'preferences_service.dart';

/// "Open with": File Manager's own app chooser. Every app (and the built-in viewer)
/// can be picked Just once or Always; Always is remembered per file extension.
class OpenWithService {
  static const _channel = MethodChannel('dev.aesophor.filemanager/root_shizuku');

  /// Opens [path] with the remembered app for its extension, or shows the chooser.
  /// [ask] always shows the chooser (the explicit "Open with" menu item).
  /// [infoPath]: the file the chooser's Info shows (a network file's remote
  /// path, when [path] is its local cache file).
  /// [path] may be a network file: it's downloaded only once a choice needs
  /// it (an app, the built-in viewer), after the chooser.
  static Future<void> open(BuildContext context, String path, {bool ask = false, String? infoPath}) async {
    final provider = context.read<FileManagerProvider>();
    final network = RemotePaths.isRemote(path) && !OnPhoneFiles.handles(path);
    // (Its local cache file, downloaded now, once; null: failed or cancelled)
    String? got;
    Future<String?> file() async => !network ? path : (got ??= await provider.localPathFor(context, path));
    // No extension: its content tells its type (text or not), so it's
    // downloaded first and the chooser is the local file's
    if (network && p.extension(path).isEmpty) {
      final local = await file();
      if (local != null && context.mounted) await open(context, local, ask: ask, infoPath: infoPath ?? path);
      return;
    }
    final ext = p.extension(path).toLowerCase().replaceAll('.', '');
    final builtInAvailable = provider.hasNativeViewer(path) && !provider.shouldOpenExternally(path);
    // Text files' built-in viewer is the editor; other files get it as an extra
    // choice ("open as text"), when the editor is turned on
    final isText = provider.viewerKindFor(path) == 'text';
    final editorAvailable = provider.isBuiltInViewerEnabled('text') && !(builtInAvailable && isText);
    // An install package (.apk, .jar, …): "Install package" first; the
    // built-in viewer shows what it contains
    final isPackage = ApkInstallerService.isPackage(path);

    if (!ask && ext.isNotEmpty) {
      final saved = PreferencesService.getDefaultApp(ext);
      if (saved != null) {
        if (saved == 'builtin' && builtInAvailable) {
          final local = await file();
          if (local != null && context.mounted) await provider.openFileNatively(context, local, viewContents: true);
          return;
        }
        // (A .jar's install needs J2ME Manager: gone, ask again)
        if (saved == 'install' && isPackage && await ApkInstallerService.installIsDefault(path)) {
          final local = await file();
          if (local != null && context.mounted) await provider.installPackage(context, local);
          return;
        }
        if (!context.mounted) return;
        if (saved == 'editor' && editorAvailable) {
          await provider.openInTextEditor(context, path);
          return;
        }
        final parts = saved.split('|');
        if (parts.length >= 2 && await _installed(parts[0], parts[1])) {
          final local = await file();
          if (local == null || !context.mounted) return;
          if (await _launch(local, parts[0], parts[1])) return;
        }
        // Remembered app gone (uninstalled / built-in turned off): ask again
        await PreferencesService.clearDefaultApp(ext);
      }
    }

    List<OpenWithApp> apps = const [];
    try {
      final res = await _channel.invokeMethod<List<dynamic>>(
          'queryViewers', {'path': path, 'mime': network ? null : _mimeOverride(path)});
      apps = (res ?? [])
          .map((e) => Map<String, String>.from(e as Map))
          .map((m) => OpenWithApp(m['packageName']!, m['activityName']!, m['label'] ?? m['packageName']!,
              anyFile: m['anyFile'] == 'true'))
          .toList();
    } catch (_) {}

    if (!context.mounted) return;
    final installSelected = isPackage && await ApkInstallerService.installIsDefault(path);
    // The app that installs it: J2ME Manager for a .jar
    final installBy = ext != 'jar' ? 'File Manager' : await j2meManagerLabel() ?? 'J2ME Manager not installed';
    if (!context.mounted) return;
    if (apps.isEmpty && !builtInAvailable && !editorAvailable && !isPackage) {
      _snack(context, 'No app available to open this file');
      return;
    }

    final choice = await OpenWithChooserSheet.show(
      context,
      fileName: p.basename(path),
      apps: apps,
      includeBuiltIn: builtInAvailable,
      canRemember: ext.isNotEmpty,
      builtInLabel: isText ? 'Built-in Text Editor' : 'Built-in Viewer',
      includeEditor: editorAvailable,
      includeInstall: isPackage,
      installSelected: installSelected,
      installBy: installBy,
      onSaveAs: (ctx) async {
        final local = await file();
        if (local != null && ctx.mounted) await SaveCopyService.saveTo(ctx, [local]);
      },
      onInfo: (ctx) => InfoDialog.show(ctx, [infoPath ?? path]),
    );
    if (choice == null || !context.mounted) return;

    final app = choice.app;
    final isEditor = identical(app, OpenWithChooserSheet.editor);
    final isInstall = identical(app, OpenWithChooserSheet.install);
    Future<void> remember() async {
      if (!choice.always) return;
      await PreferencesService.saveDefaultApp(
        ext,
        app == null
            ? 'builtin'
            : isEditor
                ? 'editor'
                : isInstall
                    ? 'install'
                    : '${app.packageName}|${app.activityName}|${app.label}',
      );
    }
    if (isEditor) {
      await remember();
      if (context.mounted) await provider.openInTextEditor(context, path); // (a network file: downloads it itself)
      return;
    }
    // (Remembered once the file is there: a cancelled download saves nothing)
    final local = await file();
    if (local == null || !context.mounted) return;
    await remember();
    if (!context.mounted) return;
    if (isInstall) {
      await provider.installPackage(context, local);
    } else if (app == null) {
      await provider.openFileNatively(context, local, viewContents: true);
    } else if (!await _launch(local, app.packageName, app.activityName) && context.mounted) {
      _snack(context, 'Could not open with ${app.label}');
    }
  }

  /// Open with for Google Docs file [path] (a network file, "Notes.gdoc"):
  /// the apps that open its page (Google Drive, Docs, browsers), and Export:
  /// download it as [exportName] ("Notes.docx") and pick an app for that.
  /// Nothing is downloaded unless Export is picked. Not [ask] (a tap): the
  /// app remembered for its type (Always), else Android's handler for the page.
  static Future<void> openGoogleDoc(BuildContext context, String path, String url, String exportName,
      {bool ask = true}) async {
    final provider = context.read<FileManagerProvider>();
    // Remembered under "gdrive-gdoc" (-gsheet, -gslides, -gdraw): apart from
    // real files named .gdoc, whose choice is an app for files
    final type = 'gdrive-${p.extension(path).toLowerCase().replaceAll('.', '')}';
    Future<void> export() async {
      final local = await provider.localPathFor(context, path);
      // (A tap: the app remembered for the export's type opens it; Open with
      // asks)
      if (local != null && context.mounted) await open(context, local, ask: ask, infoPath: path);
    }

    if (!ask) {
      final saved = PreferencesService.getDefaultApp(type);
      if (saved == 'export') return export();
      final parts = saved?.split('|') ?? const [];
      if (parts.length >= 2) {
        try {
          await _channel.invokeMethod('openUrlWith', {'url': url, 'packageName': parts[0], 'activityName': parts[1]});
          return;
        } catch (_) {
          // Remembered app gone: Android's handler from now on
          await PreferencesService.clearDefaultApp(type);
        }
      }
      try {
        if (await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication)) return;
      } catch (_) {}
      if (context.mounted) _snack(context, 'No app can open $url');
      return;
    }

    List<OpenWithApp> apps = const [];
    try {
      final res = await _channel.invokeMethod<List<dynamic>>('queryUrlViewers', {'url': url});
      apps = (res ?? [])
          .map((e) => Map<String, String>.from(e as Map))
          .map((m) => OpenWithApp(m['packageName']!, m['activityName']!, m['label'] ?? m['packageName']!))
          .toList();
    } catch (_) {}
    if (!context.mounted) return;
    final choice = await OpenWithChooserSheet.show(
      context,
      fileName: p.basename(path),
      apps: apps,
      // (The built-in entry: Export)
      includeBuiltIn: true,
      builtInLabel: 'Export as ${p.extension(exportName)}',
      canRemember: true,
      onInfo: (ctx) => InfoDialog.show(ctx, [path]),
    );
    if (choice == null || !context.mounted) return;
    final app = choice.app;
    if (choice.always) {
      await PreferencesService.saveDefaultApp(
          type, app == null ? 'export' : '${app.packageName}|${app.activityName}|${app.label}');
    }
    if (!context.mounted) return;
    if (app == null) return export();
    try {
      await _channel.invokeMethod('openUrlWith', {'url': url, 'packageName': app.packageName, 'activityName': app.activityName});
    } catch (_) {
      if (context.mounted) _snack(context, 'Could not open with ${app.label}');
    }
  }

  /// Opens [path] with Android's own app chooser. False if it couldn't.
  static Future<bool> openSystem(String path) async {
    try {
      await _channel.invokeMethod('imageIntent', {
        'path': path,
        'mime': _mimeOverride(path),
        'action': 'view',
        ...await _inPlace(path),
      });
      return true;
    } catch (_) {
      return false;
    }
  }

  /// An APK: Android's package installer asks to install it (opened in it
  /// directly, not through Android's chooser). False: no installer found.
  static Future<bool> installApk(String path) async {
    try {
      final c = await _channel.invokeMapMethod<String, String>('systemInstaller');
      if (c == null) return false;
      return await _launch(path, c['packageName']!, c['activityName']!);
    } catch (_) {
      return false;
    }
  }

  /// Name of the installed J2ME Manager (J2ME), or null without one
  static Future<String?> j2meManagerLabel() async {
    final pkg = await j2meManagerPackage();
    if (pkg == null) return null;
    try {
      return await _channel.invokeMethod<String>('appLabel', {'packageName': pkg});
    } catch (_) {
      return null;
    }
  }

  // J2ME (renamed from J2ME Manager), then the older builds' names
  static const _j2mePackages = ['dev.aesophor.j2me', 'ru.playsoftware.j2meloader', 'ru.playsoftware.j2meloader.debug'];
  static const _j2meInstaller = 'ru.woesss.j2me.installer.InstallActivity';

  /// J2ME Manager's package, if it is installed with its install popup.
  static Future<String?> j2meManagerPackage() async {
    for (final pkg in _j2mePackages) {
      try {
        if (await _channel.invokeMethod<bool>('hasActivity', {'packageName': pkg, 'activityName': _j2meInstaller}) == true) {
          return pkg;
        }
      } catch (_) {}
    }
    return null;
  }

  /// A J2ME game (.jar): J2ME Manager's popup over File Manager asks to install
  /// it, or to update it if installed, like an APK. False: no J2ME Manager.
  static Future<bool> installJar(String path) async {
    final pkg = await j2meManagerPackage();
    return pkg != null && await _launch(path, pkg, _j2meInstaller);
  }

  /// Whether a remembered app's activity is still there (checked before a
  /// network file is downloaded for it).
  static Future<bool> _installed(String packageName, String activityName) async {
    try {
      return await _channel.invokeMethod<bool>('hasActivity', {'packageName': packageName, 'activityName': activityName}) ?? false;
    } catch (_) {
      return true; // (unknown: try it)
    }
  }

  static Future<bool> _launch(String path, String packageName, String activityName) async {
    try {
      await _channel.invokeMethod('imageIntent', {
        'path': path,
        'mime': _mimeOverride(path),
        'action': 'view',
        'packageName': packageName,
        'activityName': activityName,
        ...await _inPlace(path),
      });
      return true;
    } catch (_) {
      return false;
    }
  }

  /// A file of a folder on this phone (Termux): the app gets its own content
  /// URI and opens it in place, no copy. Else nothing extra.
  static Future<Map<String, String>> _inPlace(String path) async =>
      OnPhoneFiles.handles(path) ? await OnPhoneFiles.intentArgs(path) : const {};

  /// Files without an extension have no MIME type; offer text apps when the
  /// content is text instead of every app that accepts anything.
  static String? _mimeOverride(String path) {
    if (p.extension(path).isNotEmpty) return null;
    return FileManagerProvider.looksLikeTextFile(path) ? 'text/plain' : null;
  }

  static void _snack(BuildContext context, String text) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text), behavior: SnackBarBehavior.floating),
    );
  }
}
