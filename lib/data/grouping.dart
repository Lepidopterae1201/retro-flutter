import 'package:path/path.dart' as p;

import 'database.dart';

const unknownAlbum = 'Album inconnu';
const unknownArtist = 'Artiste inconnu';

/// A named set of songs: an album, an artist or a folder.
class Group {
  Group(this.title, this.subtitle, this.songs);

  final String title, subtitle;
  final List<Song> songs;
}

int _byName(Group a, Group b) =>
    a.title.toLowerCase().compareTo(b.title.toLowerCase());

String artistOf(Song song) => song.artist.isEmpty ? unknownArtist : song.artist;

/// Songs of an album are in disc then track order. Two albums with the same
/// name by different album artists stay apart.
List<Group> albums(Iterable<Song> songs) {
  final found = <(String, String), List<Song>>{};
  for (final song in songs) {
    found
        .putIfAbsent((
          song.album.toLowerCase(),
          song.albumArtist.toLowerCase(),
        ), () => [])
        .add(song);
  }
  return [
    for (final list in found.values)
      () {
        list.sort((a, b) {
          final disc = a.disc.compareTo(b.disc);
          return disc != 0 ? disc : a.track.compareTo(b.track);
        });
        final first = list.first;
        final artists = list.map(artistOf).toSet();
        return Group(
          first.album.isEmpty ? unknownAlbum : first.album,
          first.albumArtist.isNotEmpty
              ? first.albumArtist
              : artists.length == 1
              ? artists.first
              : 'Artistes variés',
          list,
        );
      }(),
  ]..sort(_byName);
}

List<Group> _by(
  Iterable<Song> songs,
  String Function(Song) name,
  String Function(String, List<Song>) title,
) {
  final found = <String, List<Song>>{};
  for (final song in songs) {
    found.putIfAbsent(name(song), () => []).add(song);
  }
  return [
    for (final entry in found.entries)
      Group(
        title(entry.key, entry.value),
        count(entry.value.length),
        entry.value,
      ),
  ]..sort(_byName);
}

String count(int songs) => songs > 1 ? '$songs titres' : '$songs titre';

/// One entry for each artist, whatever the capitals.
List<Group> artists(Iterable<Song> songs) => _by(
  songs,
  (s) => artistOf(s).toLowerCase(),
  (_, list) => artistOf(list.first),
);

List<Group> folders(Iterable<Song> songs) =>
    _by(songs, (s) => p.dirname(s.path), (path, _) => p.basename(path));

/// Without capitals or French accents, to search.
String fold(String text) {
  const from = 'àâäáãéèêëíìîïóòôöõúùûüçñÿ';
  const to = 'aaaaaeeeeiiiiooooouuuucny';
  return text.toLowerCase().split('').map((c) {
    final i = from.indexOf(c);
    return i < 0 ? c : to[i];
  }).join();
}

/// Songs where every word of [query] appears in the title, artist or album.
List<Song> search(Iterable<Song> songs, String query) {
  final words = fold(query).split(' ').where((w) => w.isNotEmpty).toList();
  if (words.isEmpty) return [];
  return songs.where((s) {
    final text = fold('${s.title} ${s.artist} ${s.album}');
    return words.every(text.contains);
  }).toList();
}
