import 'dart:io';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:open_filex/open_filex.dart';
import 'archive_service.dart';
import '../ui/widgets/progress_dialog.dart';
import 'app_manager_service.dart';
import 'open_with_service.dart';

class ApkInstallerService {
  static const List<String> apkExtensions = ['.apk', '.xapk', '.apks', '.apkm', '.aab'];

  static bool isApk(String path) {
    final ext = p.extension(path).toLowerCase();
    return apkExtensions.contains(ext);
  }

  /// An install package: an Android one ([isApk]) or a J2ME game (.jar). All
  /// are zip files: the built-in viewer shows what they contain.
  static bool isPackage(String path) => isApk(path) || p.extension(path).toLowerCase() == '.jar';

  /// Whether "Install package" is what opening [path] does by default: always
  /// for an Android package, for a .jar only with J2ME Manager installed.
  static Future<bool> installIsDefault(String path) async =>
      isApk(path) || (isPackage(path) && await OpenWithService.j2meManagerPackage() != null);

  /// Installs package [path] ([isPackage]): a .jar with J2ME Manager's
  /// install popup, an Android package with [installApk].
  static Future<void> install(BuildContext context, String path) async {
    if (isApk(path)) return installApk(context, path);
    if (await OpenWithService.installJar(path) || !context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Installing a .jar needs J2ME Manager'), behavior: SnackBarBehavior.floating),
    );
  }

  /// Deletes the bundles extracted for installation (cache/apk_bundles).
  /// Run at start and before each new bundle: an APK handed to the system
  /// installer before then has been copied by it already.
  static Future<void> deleteOldBundles() async {
    try {
      final dir = Directory(p.join((await getTemporaryDirectory()).path, 'apk_bundles'));
      if (!await dir.exists()) return;
      await for (final e in dir.list(followLinks: false)) {
        try {
          await e.delete(recursive: true);
        } catch (_) {}
      }
    } catch (_) {}
  }

  /// A bundle's APK handed to the system installer, deleted once File Manager
  /// is back in front after the installer: the installer copies the APK
  /// before it asks to install, so the extracted one isn't needed then.
  static Directory? _handedOff;
  static bool _left = false;
  static AppLifecycleListener? _lifecycle;

  static void _deleteWhenBack(Directory dir) {
    _handedOff = dir;
    _left = false;
    _lifecycle ??= AppLifecycleListener(onStateChange: (state) {
      if (_handedOff == null) return;
      if (state != AppLifecycleState.resumed) {
        _left = true;
      } else if (_left) {
        final done = _handedOff!;
        _handedOff = null;
        done.delete(recursive: true).catchError((_) => done);
      }
    });
  }

  static Future<void> installApk(BuildContext context, String path) async {
    final ext = p.extension(path).toLowerCase();

    if (ext == '.apk') {
      if (!await OpenWithService.installApk(path)) await OpenFilex.open(path);
      return;
    }

    // For .xapk, .apks, .apkm, .aab bundles
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => const ProgressDialog(message: 'Extracting package bundle for installation...'),
    );

    Directory? extractDir;
    // A single APK is opened by the system installer, which reads it after
    // this returns: deleted when File Manager is back (_deleteWhenBack)
    var keep = false;
    try {
      await deleteOldBundles();
      final tempDir = await getTemporaryDirectory();
      // Its own folder each time: the same bundle opened again must not
      // delete or replace the files an earlier install is still using
      final bundleDirName = '${p.basenameWithoutExtension(path).replaceAll(RegExp(r'[^a-zA-Z0-9]'), '_')}'
          '_${DateTime.now().microsecondsSinceEpoch}';
      extractDir = Directory(p.join(tempDir.path, 'apk_bundles', bundleDirName));
      await extractDir.create(recursive: true);

      // Extract the bundle
      await ArchiveService.extractArchive(
        archivePath: path,
        destinationDir: extractDir.path,
      );

      if (!context.mounted) return;

      List<File> allApks = [];

      final entities = await extractDir.list(recursive: true).toList();
      for (final entity in entities) {
        if (entity is File && p.extension(entity.path).toLowerCase() == '.apk') {
          allApks.add(entity);
        } else if (entity is File && p.extension(entity.path).toLowerCase() == '.obb') {
          // Copy OBB file to Android/obb/ directory if possible
          try {
            final obbFileName = p.basename(entity.path);
            final parentDir = p.basename(p.dirname(entity.path));
            final targetObbDir = Directory('/storage/emulated/0/Android/obb/$parentDir');
            if (!await targetObbDir.exists()) {
              await targetObbDir.create(recursive: true);
            }
            await entity.copy('${targetObbDir.path}/$obbFileName');
          } catch (_) {}
          // Not needed here any more (and often hundreds of MB)
          try {
            await entity.delete();
          } catch (_) {}
        }
      }

      if (allApks.isEmpty) {
        if (!context.mounted) return;
        Navigator.pop(context); // Close loading dialog
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No installable APK found in package bundle')),
        );
        return;
      }

      if (!context.mounted) return;
      Navigator.pop(context); // Close loading dialog

      if (allApks.length == 1) {
        keep = true;
        _deleteWhenBack(extractDir);
        if (!await OpenWithService.installApk(allApks.first.path)) await OpenFilex.open(allApks.first.path);
      } else {
        // Multiple APK splits found! Install them together using our split
        // installer (it copies them into the install session before returning)
        final apkPaths = allApks.map((f) => f.path).toList();
        final success = await AppManagerService.installSplitApks(apkPaths);
        if (!success && context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Failed to trigger split APK installer')),
          );
        }
      }
    } catch (e) {
      if (!context.mounted) return;
      Navigator.pop(context); // Close loading dialog
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to extract package bundle: $e')),
      );
    } finally {
      if (!keep) {
        try {
          await extractDir?.delete(recursive: true);
        } catch (_) {}
      }
    }
  }
}
