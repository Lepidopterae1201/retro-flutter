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

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:retro_phalene/data/database.dart';
import 'package:retro_phalene/data/library.dart';
import 'package:retro_phalene/data/scanner.dart';
import 'package:audio_metadata_reader/audio_metadata_reader.dart';
import 'package:path/path.dart' as p;

/// An MP3 with tags, followed by silent frames.
Uint8List mp3(String title, {String artist = 'x', String album = 'y'}) {
  List<int> frame(String id, String text) {
    final body = [3, ...utf8.encode(text)];
    return [...ascii.encode(id), 0, 0, 0, body.length, 0, 0, ...body];
  }

  final tags = [
    ...frame('TIT2', title),
    ...frame('TPE1', artist),
    ...frame('TALB', album),
  ];
  // MPEG1 layer III, 128 kb/s, 44.1 kHz: 417 bytes a frame.
  final audio = [0xff, 0xfb, 0x90, 0x00, ...List.filled(413, 0)];
  return Uint8List.fromList([
    ...ascii.encode('ID3'),
    4,
    0,
    0,
    0,
    0,
    0,
    tags.length,
    ...tags,
    for (var i = 0; i < 20; i++) ...audio,
  ]);
}

void main() {
  late Directory temp;
  late Library library;
  late AppDatabase database;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('library');
    database = AppDatabase(NativeDatabase.memory());
    library = Library(
      database,
      roots: [temp.path],
      importFolder: Directory('${temp.path}/music'),
    );
  });
  tearDown(() async {
    await database.close();
    temp.deleteSync(recursive: true);
  });

  Future<List<Song>> songs() => library.watchSongs().first;

  test('a scan reads tags, skips hidden folders and other files', () async {
    File('${temp.path}/a.mp3').writeAsBytesSync(mp3('Démon', artist: 'Moi'));
    File('${temp.path}/note.txt').writeAsStringSync('non');
    Directory('${temp.path}/.caché').createSync();
    File('${temp.path}/.caché/b.mp3').writeAsBytesSync(mp3('B'));
    await library.rescan();
    final found = await songs();
    expect(found.map((s) => (s.title, s.artist)), [('Démon', 'Moi')]);
  });

  test('a scan asked during a scan is not lost', () async {
    final first = library.rescan();
    // Appears after the first one has listed the folders, or before.
    File('${temp.path}/late.mp3').writeAsBytesSync(mp3('Late'));
    await library.rescan();
    await first;
    final songs = await library.watchSongs().first;
    expect(songs.map((s) => s.title), contains('Late'));
    expect(library.scanning.value, isFalse);
  });

  test('a changed file keeps its identifier, a removed one leaves', () async {
    final file = File('${temp.path}/a.mp3')..writeAsBytesSync(mp3('Avant'));
    await library.rescan();
    final before = (await songs()).single;
    writeTitle(file, 'Après, bien plus long');
    await library.rescan();
    final after = (await songs()).single;
    expect((after.id, after.title), (before.id, 'Après, bien plus long'));
    file.deleteSync();
    await library.rescan();
    expect(await songs(), isEmpty);
  });

  test('unchanged files are not read again', () {
    final file = File('${temp.path}/a.mp3')..writeAsBytesSync(mp3('A'));
    final first = scan([temp.path], {}).changed.single;
    final again = scan(
      [temp.path],
      {file.path: (size: first.size, modified: first.modified)},
    );
    expect(again.changed, isEmpty);
    expect(again.gone, isEmpty);
  });

  test('importing the same name twice keeps both', () {
    library.place('a.mp3').writeAsBytesSync(mp3('A'));
    expect(library.place('a.mp3').path, endsWith('a (2).mp3'));
  });

  test('a file without tags is a song under its name', () {
    final file = File('${temp.path}/Sans titre.mp3')
      ..writeAsBytesSync([1, 2, 3]);
    expect(read(file, file.statSync()).title, 'Sans titre');
  });
}

/// Changes the title and keeps the other tags.
void writeTitle(File file, String title) {
  final copy = file.copySync('${file.path}.writing${p.extension(file.path)}');
  try {
    updateMetadata(copy, (tags) => tags.setTitle(title));
    copy.renameSync(file.path);
  } finally {
    if (copy.existsSync()) copy.deleteSync();
  }
}
