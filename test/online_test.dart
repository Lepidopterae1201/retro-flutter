// Phalène Music, a music player.
// Copyright (C) 2026 Lepidopterae1201
// SPDX-License-Identifier: GPL-3.0-only
//
// This program is free software: you can redistribute it and/or modify it
// under the terms of the GNU General Public License version 3 as published by
// the Free Software Foundation. It is distributed WITHOUT ANY WARRANTY; see
// the file LICENSE for the details.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:retro_phalene/edit/tags.dart';
import 'package:retro_phalene/lyrics/store.dart';
import 'package:retro_phalene/online/lrclib.dart';
import 'package:retro_phalene/online/musicbrainz.dart';

void main() {
  test('timed lines, repeated ones included, come in order', () {
    final lines = parseLrc('[ar: x]\n[00:10.5][01:00]refrain\n[00:20.250]b');
    expect(lines.map((l) => (l.at.inMilliseconds, l.text)), [
      (10500, 'refrain'),
      (20250, 'b'),
      (60000, 'refrain'),
    ]);
    expect(parseLrc('juste du texte'), isEmpty);
  });

  test('lyrics are kept, renamed with the song and restored once', () {
    final folder = Directory.systemTemp.createTempSync('lyrics');
    addTearDown(() => folder.deleteSync(recursive: true));
    final store = LyricsStore(Directory('${folder.path}/l'));
    store.save('a/b', 'x', '[00:01]un');
    expect(File('${folder.path}/l/a_b - x.lrc').existsSync(), isTrue);
    store.renamed('a/b', 'x', 'c', 'x');
    expect(store.of('${folder.path}/none.mp3', 'c', 'x'), '[00:01]un');
    expect(store.restore('lyrics/c - x.lrc', utf8.encode('autre')), isFalse);
    expect(store.restore('lyrics/d - x.txt', utf8.encode('autre')), isTrue);
    store.remove('c', 'x');
    expect(store.kept('c', 'x'), isFalse);
  });

  test('lyrics of the same length come first', () {
    String result(int duration, String? synced, String plain) => jsonEncode({
      'duration': duration,
      'syncedLyrics': synced,
      'plainLyrics': plain,
    });
    final found = parseLyrics(
      '[${result(300, '[00:01]a', 'a')},${result(100, null, 'b')},'
      '${result(101, '[00:01]c', 'c')}]',
    );
    expect(rank(found, 100000).map((r) => r.plain), ['c', 'b', 'a']);
    expect(cleanTitle('Chanson (Official Video)'), 'Chanson');
  });

  test('MusicBrainz: studio albums before compilations', () {
    final found = parseTracks({
      'recordings': [
        {
          'title': 'T',
          'length': 100000,
          'artist-credit': [
            {'name': 'A', 'joinphrase': ' & '},
            {'name': 'B'},
          ],
          'releases': [
            {
              'title': 'Compil',
              'release-group': {
                'primary-type': 'Album',
                'secondary-types': ['Compilation'],
              },
            },
            {
              'title': 'Album',
              'date': '1999-02-01',
              'release-group': {'primary-type': 'Album'},
              'media': [
                {
                  'track': [
                    {'number': '4'},
                  ],
                },
              ],
            },
          ],
        },
      ],
    }, 100000);
    expect(found.map((f) => f[Field.album]), ['Album', 'Compil']);
    expect(
      (found.first[Field.artist], found.first[Field.year]),
      ('A & B', '1999'),
    );
    expect(guess('Qui - Quoi', ''), ('Quoi', 'Qui'));
  });
}
