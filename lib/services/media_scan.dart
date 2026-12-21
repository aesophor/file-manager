import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Has MediaStore rescan files that got their final name through a rename from
/// a hidden name (a copy's part file, the recycle bin, the vault). MediaStore
/// keeps an entry for them that galleries (Google Photos' device folders) don't
/// see until the file is rescanned.
class MediaScan {
  static const _channel = MethodChannel('dev.aesophor.filemanager/storage');
  static final Set<String> _queue = {};
  static Timer? _timer;

  /// Queues [path] (a file, or a folder: all files in it). Batched, so a move of
  /// many files makes one call.
  static void queue(String path) {
    _queue.add(path);
    _timer ??= Timer(const Duration(seconds: 1), () {
      _timer = null;
      final paths = _queue.toList();
      _queue.clear();
      _channel
          .invokeMethod('scanMedia', {'paths': paths})
          .catchError((Object e) => debugPrint('Media scan failed: $e'));
    });
  }
}
