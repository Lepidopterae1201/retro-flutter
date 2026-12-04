import 'dart:io';

import 'package:audio_metadata_reader/audio_metadata_reader.dart';
import 'package:path/path.dart' as p;

/// The music kept inside the application: iOS lets it see nothing else.
class Library {
  Library(this.folder);

  final Directory folder;

  static const extensions = ['.mp3', '.m4a', '.flac'];

  List<File> songs() {
    if (!folder.existsSync()) return [];
    return folder
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => extensions.contains(p.extension(f.path).toLowerCase()))
        .toList()
      ..sort((a, b) => p.basename(a.path).compareTo(p.basename(b.path)));
  }

  /// A free place for [name]: nothing already imported is overwritten.
  File place(String name) {
    folder.createSync(recursive: true);
    var file = File(p.join(folder.path, name));
    for (var i = 2; file.existsSync(); i++) {
      file = File(
        p.join(
          folder.path,
          '${p.basenameWithoutExtension(name)} ($i)${p.extension(name)}',
        ),
      );
    }
    return file;
  }

  /// The title written in the file, or its name.
  static String title(File file) {
    try {
      final title = readMetadata(file).title?.trim();
      if (title != null && title.isNotEmpty) return title;
    } catch (_) {
      // Unreadable tags must not hide the song.
    }
    return p.basenameWithoutExtension(file.path);
  }

  /// Changes the title and keeps the other tags. Works on a copy first, so a
  /// failure leaves the original untouched.
  static void rename(File file, String title) {
    final copy = file.copySync('${file.path}.writing${p.extension(file.path)}');
    try {
      updateMetadata(copy, (tags) => tags.setTitle(title));
      copy.renameSync(file.path);
    } finally {
      if (copy.existsSync()) copy.deleteSync();
    }
  }
}
