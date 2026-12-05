/// What can be edited in a file. Everything else is copied untouched.
library;

import '../i18n.dart';
import 'dart:typed_data';

enum Field {
  title('Titre'),
  artist('Artiste'),
  album('Album'),
  albumArtist('Artiste de l’album'),
  genre('Genre'),
  year('Année'),
  track('Piste'),
  disc('Disque'),
  composer('Compositeur');

  const Field(this._label);

  final String _label;
  String get label => tr(_label);
}

/// A change: only the fields given are touched, an empty one is removed.
class Edit {
  const Edit(this.fields, {this.cover, this.removeCover = false});

  final Map<Field, String> fields;

  /// A new JPEG or PNG picture.
  final Uint8List? cover;
  final bool removeCover;

  bool get isEmpty => fields.isEmpty && cover == null && !removeCover;
}

String mimeOf(Uint8List picture) =>
    picture.length > 4 && picture[0] == 0x89 && picture[1] == 0x50
    ? 'image/png'
    : 'image/jpeg';

/// "3" keeps the total of an existing "2/12".
String withTotal(String value, String? old) {
  final slash = old?.indexOf('/') ?? -1;
  return value.isEmpty || value.contains('/') || slash < 0
      ? value
      : '$value${old!.substring(slash)}';
}
