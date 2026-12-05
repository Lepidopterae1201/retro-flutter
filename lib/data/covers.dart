import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:audio_metadata_reader/audio_metadata_reader.dart';

/// Pictures embedded in the files, read when first shown.
class Covers {
  static final _cache = <String, Future<Uint8List?>>{};
  static const _kept = 150;

  static Future<Uint8List?> of(String path) {
    final known = _cache.remove(path);
    final found = known ?? Isolate.run(() => _read(path));
    // The most recently used ones are at the end.
    _cache[path] = found;
    if (_cache.length > _kept) _cache.remove(_cache.keys.first);
    return found;
  }

  /// After the file changed.
  static void forget(String path) => _cache.remove(path);

  static Uint8List? _read(String path) {
    try {
      final pictures = readMetadata(File(path), getImage: true).pictures;
      return pictures.isEmpty ? null : pictures.first.bytes;
    } catch (_) {
      return null;
    }
  }
}
