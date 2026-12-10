import 'dart:async';
import 'dart:collection';

import 'package:flutter/services.dart';

typedef PodFontReader = Future<Uint8List> Function();
typedef PodFontRegistrar = Future<void> Function(
    String family, Uint8List bytes);

/// FontLoader registrations cannot be unloaded. Bound lifetime registrations
/// and bytes, and fetch only the sheet rows Flutter actually builds.
class PodFontPreviewCache {
  PodFontPreviewCache({
    this.maxFonts = 64,
    this.maxBytes = 32 * 1024 * 1024,
    this.concurrency = 2,
    PodFontRegistrar? register,
  }) : _register = register ?? _registerFont;

  static final shared = PodFontPreviewCache();
  static int _serial = 0;
  final int maxFonts, maxBytes, concurrency;
  final PodFontRegistrar _register;
  final _families = <String, String>{};
  final _pending = <String, Future<String?>>{};
  final _jobs = Queue<Future<void> Function()>();
  int _active = 0, _bytes = 0;

  static Future<void> _registerFont(String family, Uint8List bytes) async {
    await (FontLoader(family)
          ..addFont(Future.value(ByteData.sublistView(bytes))))
        .load();
  }

  Future<String?> load(String key, PodFontReader read) {
    if (_pending.containsKey(key)) return _pending[key]!;
    if (_families.containsKey(key)) return Future.value(_families[key]);
    if (_families.length >= maxFonts || _bytes >= maxBytes)
      return Future.value();
    final result = Completer<String?>();
    _pending[key] = result.future;
    _jobs.add(() async {
      try {
        if (_families.length >= maxFonts || _bytes >= maxBytes) return;
        final bytes = await read();
        if (bytes.isEmpty ||
            _families.length >= maxFonts ||
            _bytes + bytes.length > maxBytes) return;
        // Reserve budget before yielding to the engine registration.
        final family = 'PrintineFontPreview_${++_serial}';
        _families[key] = family;
        _bytes += bytes.length;
        try {
          await _register(family, bytes);
          result.complete(family);
        } catch (_) {
          _families.remove(key);
          _bytes -= bytes.length;
        }
      } catch (_) {
        // A font preview failure must not prevent choosing that SDK font.
      } finally {
        _pending.remove(key);
        if (!result.isCompleted) result.complete(null);
      }
    });
    _drain();
    return result.future;
  }

  void _drain() {
    while (_active < concurrency && _jobs.isNotEmpty) {
      _active++;
      final job = _jobs.removeFirst();
      unawaited(job().whenComplete(() {
        _active--;
        _drain();
      }));
    }
  }
}
