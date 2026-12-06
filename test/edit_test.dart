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
import 'dart:typed_data';

import 'package:audio_metadata_reader/audio_metadata_reader.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:retro_phalene/edit/id3.dart';
import 'package:retro_phalene/edit/mp4.dart';
import 'package:retro_phalene/edit/tags.dart';
import 'package:retro_phalene/edit/writer.dart';

const audio = [0xff, 0xfb, 0x90, 0x00, 1, 2, 3, 4];

List<int> frame(String id, List<int> body) => [
  ...ascii.encode(id),
  0,
  0,
  0,
  body.length,
  0,
  0,
  ...body,
];

Uint8List id3(int version, List<int> frames) => Uint8List.fromList([
  ...ascii.encode('ID3'),
  version,
  0,
  0,
  0,
  0,
  0,
  frames.length,
  ...frames,
  ...audio,
]);

bool contains(List<int> all, List<int> part) {
  for (var i = 0; i + part.length <= all.length; i++) {
    var j = 0;
    while (j < part.length && all[i + j] == part[j]) {
      j++;
    }
    if (j == part.length) return true;
  }
  return false;
}

List<int> box(String name, List<int> data) => [
  0,
  0,
  (data.length + 8) >> 8,
  (data.length + 8) & 0xff,
  ...latin1.encode(name),
  ...data,
];

List<int> u32(int n) => [n >> 24, n >> 16 & 0xff, n >> 8 & 0xff, n & 0xff];

/// An M4A whose audio offset is written before the audio itself.
Uint8List m4a() {
  List<int> moov(int offset) => box('moov', [
    ...box('mvhd', [
      ...List.filled(12, 0),
      ...u32(1000),
      ...List.filled(84, 0),
    ]),
    ...box(
      'trak',
      box(
        'mdia',
        box(
          'minf',
          box('stbl', box('stco', [0, 0, 0, 0, ...u32(1), ...u32(offset)])),
        ),
      ),
    ),
  ]);
  final ftyp = box('ftyp', ascii.encode('M4A \u0000\u0000\u0000\u0000'));
  final offset = ftyp.length + moov(0).length + 8;
  return Uint8List.fromList([...ftyp, ...moov(offset), ...box('mdat', audio)]);
}

/// The bytes the only audio offset points at.
List<int> pointed(Uint8List file) {
  final at = latin1.decode(file).indexOf('stco') + 12;
  final offset = ByteData.sublistView(file).getUint32(at);
  return file.sublist(offset, offset + audio.length);
}

void main() {
  final comment = frame('COMM', [0, 101, 110, 103, 0, 65]);
  final chapter = frame('CHAP', [99, 0, 1, 2, 3]);

  for (final version in [3, 4]) {
    test('ID3v2.$version: only the edited frames change', () {
      final file = id3(version, [
        ...frame('TIT2', [0, 65]),
        ...comment,
        ...frame('TRCK', [0, 50, 47, 57]),
        ...chapter,
      ]);
      final after = editId3(
        file,
        const Edit({
          Field.title: 'Été 東京',
          Field.track: '3',
          Field.year: '2026',
        }),
      );
      final read = readId3(after);
      expect(
        (read[Field.title], read[Field.track], read[Field.year]),
        ('Été 東京', '3/9', '2026'),
      );
      expect(after[3], version);
      expect(contains(after, comment), isTrue);
      expect(contains(after, chapter), isTrue);
      expect(after.sublist(after.length - audio.length), audio);
      expect(
        readId3(editId3(after, const Edit({Field.title: ''})))[Field.title],
        '',
      );
    });
  }

  test('an MP3 without a tag receives one, a damaged one is refused', () {
    final after = editId3(
      Uint8List.fromList(audio),
      const Edit({Field.artist: 'A'}),
    );
    expect(readId3(after)[Field.artist], 'A');
    expect(after.sublist(after.length - audio.length), audio);
    expect(
      () => editId3(
        id3(3, [...ascii.encode('TIT2'), 0, 0, 9, 9, 0, 0]),
        const Edit({Field.artist: 'A'}),
      ),
      throwsFormatException,
    );
  });

  test('M4A: tags are written and the audio is still found', () {
    final cover = Uint8List.fromList([0xff, 0xd8, 0xff, 1]);
    final once = editMp4(
      m4a(),
      Edit(const {Field.title: 'Été', Field.track: '2/8'}, cover: cover),
    );
    expect(pointed(once), audio);
    final twice = editMp4(
      once,
      const Edit({Field.title: 'Un titre plus long'}),
    );
    expect(pointed(twice), audio);
    final read = readMp4(twice);
    expect(
      (read[Field.title], read[Field.track]),
      ('Un titre plus long', '2/8'),
    );
    expect(contains(twice, cover), isTrue);
    expect(
      contains(editMp4(twice, const Edit({}, removeCover: true)), cover),
      isFalse,
    );
  });

  test('a file is replaced only once read back, and other readers agree', () {
    final folder = Directory.systemTemp.createTempSync('edit');
    addTearDown(() => folder.deleteSync(recursive: true));
    final cover = Uint8List.fromList([0xff, 0xd8, 0xff, 7, 7]);
    for (final (name, bytes) in [
      ('a.mp3', id3(3, frame('TIT2', [0, 65]))),
      ('b.m4a', m4a()),
    ]) {
      final file = File('${folder.path}/$name')..writeAsBytesSync(bytes);
      writeFileSync(
        file.path,
        Edit(const {Field.title: 'Nouveau', Field.artist: 'Moi'}, cover: cover),
      );
      final other = readMetadata(file, getImage: true);
      expect((other.title, other.artist), ('Nouveau', 'Moi'), reason: name);
      expect(other.pictures.single.bytes, cover, reason: name);
    }
    final bad = File('${folder.path}/c.mp3')
      ..writeAsBytesSync(id3(2, const []));
    final before = bad.readAsBytesSync();
    expect(
      () => writeFileSync(bad.path, const Edit({Field.title: 'x'})),
      throwsFormatException,
    );
    expect(bad.readAsBytesSync(), before);
    expect(folder.listSync(), hasLength(3));
  });
}
