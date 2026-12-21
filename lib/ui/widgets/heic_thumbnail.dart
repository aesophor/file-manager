import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Thumbnail of a HEIC / HEIF photo, made by Android on a background thread.
///
/// Flutter can't decode HEIF itself: Image.file hands it to Android's decoder on
/// the main thread, so each full-size photo froze the whole app for a moment
/// (a few HEIC photos in Recents held Home back by 1-2 seconds on launch).
class HeicThumbnail extends StatefulWidget {
  final String path;

  /// Longest side wanted, in pixels.
  final int size;

  /// Shown while the thumbnail loads and when it can't be made.
  final Widget fallback;

  const HeicThumbnail({super.key, required this.path, required this.size, required this.fallback});

  static final _heif = RegExp(r'\.(heic|heif)$', caseSensitive: false);

  static bool handles(String path) => _heif.hasMatch(path);

  static const _channel = MethodChannel('dev.aesophor.filemanager/storage');
  static const _maxCached = 300;
  // Insertion-ordered: most recently used last
  static final _cache = <String, Uint8List>{};
  static final _pending = <String, Future<Uint8List?>>{};

  static String _key(String path, int size) => '$size|$path';

  static Uint8List? _cached(String key) {
    final bytes = _cache.remove(key);
    if (bytes != null) _cache[key] = bytes;
    return bytes;
  }

  static Future<Uint8List?> _load(String path, int size) {
    final key = _key(path, size);
    return _pending[key] ??= () async {
      try {
        final bytes = await _channel.invokeMethod<Uint8List>('imageThumbnail', {'path': path, 'size': size});
        if (bytes != null) {
          _cache[key] = bytes;
          if (_cache.length > _maxCached) _cache.remove(_cache.keys.first);
        }
        return bytes;
      } catch (_) {
        return null;
      } finally {
        _pending.remove(key);
      }
    }();
  }

  @override
  State<HeicThumbnail> createState() => _HeicThumbnailState();
}

class _HeicThumbnailState extends State<HeicThumbnail> {
  Uint8List? _bytes;

  @override
  void initState() {
    super.initState();
    _fetch();
  }

  @override
  void didUpdateWidget(covariant HeicThumbnail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.path != widget.path || oldWidget.size != widget.size) {
      _bytes = null;
      _fetch();
    }
  }

  void _fetch() {
    final path = widget.path;
    final size = widget.size;
    _bytes = HeicThumbnail._cached(HeicThumbnail._key(path, size));
    if (_bytes != null) return;
    HeicThumbnail._load(path, size).then((bytes) {
      // (The tile may show another file by now)
      if (mounted && bytes != null && widget.path == path && widget.size == size) {
        setState(() => _bytes = bytes);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final bytes = _bytes;
    if (bytes == null) return widget.fallback;
    return Image.memory(
      bytes,
      fit: BoxFit.cover,
      width: double.infinity,
      height: double.infinity,
      gaplessPlayback: true,
      errorBuilder: (context, error, stackTrace) => widget.fallback,
    );
  }
}
