import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:archive/archive_io.dart';

import 'remote/on_phone_files.dart';
import 'open_with_service.dart';
import 'remote/remote_paths.dart';

/// The game icon of a J2ME .jar, shown in file lists like an APK's icon while
/// J2ME Manager is installed. The icon is the image the jar's manifest names
/// (MIDlet-Icon, else the second field of MIDlet-1).
class JarIconService {
  static final Map<String, Uint8List?> _cache = {};

  /// Jars are read one at a time, off the UI thread, so a folder of games
  /// doesn't start dozens of isolates at once.
  static Future<void> _queue = Future.value();

  static Future<bool>? _installed;
  static DateTime _checkedAt = DateTime.fromMillisecondsSinceEpoch(0);

  static bool isJar(String path) => path.toLowerCase().endsWith('.jar');

  /// Its icon, or null: none, not a phone or SD card file, or no J2ME Manager.
  static Future<Uint8List?> icon(String path) async {
    if (RemotePaths.isRemote(path) || OnPhoneFiles.handles(path)) return null;
    if (!await _j2meManagerInstalled()) return null;
    if (_cache.containsKey(path)) return _cache[path];
    final result = _queue.then((_) => Isolate.run(() => _extract(path)));
    _queue = result.then((_) {}, onError: (_) {});
    Uint8List? bytes;
    try {
      bytes = await result;
    } catch (_) {}
    _cache[path] = bytes;
    return bytes;
  }

  /// Checked again after a minute, so installing or removing it shows up.
  static Future<bool> _j2meManagerInstalled() {
    final now = DateTime.now();
    if (_installed == null || now.difference(_checkedAt) > const Duration(minutes: 1)) {
      _checkedAt = now;
      _installed = OpenWithService.j2meManagerPackage().then((p) => p != null);
    }
    return _installed!;
  }

  static Uint8List? _extract(String path) {
    final input = InputFileStream(path);
    try {
      final archive = ZipDecoder().decodeBuffer(input);
      final manifest = archive.findFile('META-INF/MANIFEST.MF');
      if (manifest == null) return null;
      final attributes = _parseManifest(utf8.decode(manifest.content as List<int>, allowMalformed: true));
      var name = attributes['MIDlet-Icon']?.trim() ?? '';
      if (name.isEmpty) {
        final fields = (attributes['MIDlet-1'] ?? '').split(',');
        if (fields.length >= 2) name = fields[1].trim();
      }
      while (name.startsWith('/')) {
        name = name.substring(1);
      }
      if (name.isEmpty) return null;
      final lower = name.toLowerCase();
      final entry = archive.findFile(name) ??
          archive.files.where((f) => f.isFile && f.name.toLowerCase() == lower).firstOrNull;
      if (entry == null) return null;
      final bytes = Uint8List.fromList(entry.content as List<int>);
      return _isImage(bytes) ? bytes : null;
    } catch (_) {
      return null;
    } finally {
      input.closeSync();
    }
  }

  /// "Key: value" lines; a line starting with a space continues the one before.
  static Map<String, String> _parseManifest(String text) {
    final lines = <String>[];
    for (final line in text.split(RegExp(r'\r\n|\n|\r'))) {
      if (line.startsWith(' ') && lines.isNotEmpty) {
        lines[lines.length - 1] += line.substring(1);
      } else {
        lines.add(line);
      }
    }
    final out = <String, String>{};
    for (final line in lines) {
      final i = line.indexOf(':');
      if (i > 0) out[line.substring(0, i).trim()] = line.substring(i + 1).trim();
    }
    return out;
  }

  /// PNG, GIF or JPEG: anything else would show as a broken image.
  static bool _isImage(Uint8List b) =>
      (b.length > 8 && b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47) ||
      (b.length > 6 && b[0] == 0x47 && b[1] == 0x49 && b[2] == 0x46) ||
      (b.length > 3 && b[0] == 0xFF && b[1] == 0xD8);
}
