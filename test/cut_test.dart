// Phalène Music, a music player.
// Copyright (C) 2026 Lepidopterae1201
// SPDX-License-Identifier: GPL-3.0-only
//
// This program is free software: you can redistribute it and/or modify it
// under the terms of the GNU General Public License version 3 as published by
// the Free Software Foundation. It is distributed WITHOUT ANY WARRANTY; see
// the file LICENSE for the details.

import 'dart:io';
import 'dart:typed_data';

import 'package:audio_metadata_reader/audio_metadata_reader.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:retro_phalene/cut/mp3.dart';
import 'package:retro_phalene/cut/mp4.dart';
import 'package:retro_phalene/cut/plan.dart';
import 'package:retro_phalene/cut/wave.dart';

// MPEG 1 layer III, 128 kb/s, 44100 Hz: 417 bytes and 26.1 ms a frame.
List<int> frame(int mark) => Uint8List(417)
  ..setAll(0, [0xff, 0xfb, 0x90])
  ..[100] = mark;

final id3 = [...'ID3'.codeUnits, 3, 0, 0, 0, 0, 0, 5, 7, 7, 7, 7, 7];
final song = Uint8List.fromList([
  ...id3,
  for (var i = 0; i < 100; i++) ...frame(i),
]);

List<int> marks(Uint8List result) => [
  for (var at = id3.length + 417; at < result.length; at += 417)
    result[at + 100],
];

List<int> range(int from, int to) => [for (var i = from; i < to; i++) i];

void main() {
  test('MP3: keeps the selection and the tag, writes the new length', () {
    final once = cutMp3(song, const CutPlan(261, 522, 2612, remove: false));
    expect(once.sublist(0, id3.length), id3);
    expect(marks(once), range(10, 20));
    final removed = cutMp3(song, const CutPlan(261, 2360, 2612, remove: true));
    expect(marks(removed), [...range(0, 10), ...range(91, 100)]);
    // The header written the first time is replaced.
    final twice = cutMp3(once, const CutPlan(0, 130, 261, remove: false));
    expect(
      String.fromCharCodes(twice, id3.length + 36, id3.length + 40),
      'Xing',
    );
    expect(marks(twice), range(10, 15));
    expect(
      () => cutMp3(Uint8List(5000), const CutPlan(0, 10, 100, remove: false)),
      throwsFormatException,
    );
  });

  test('the shape is read after the header', () {
    final file = Uint8List(28);
    final view = ByteData.sublistView(file);
    view.setUint32(0, 1, Endian.little);
    view.setUint32(16, 2, Endian.little);
    for (final (i, v) in [-16384, 100, -5, 8192].indexed) {
      view.setInt16(20 + i * 2, v, Endian.little);
    }
    expect(parsePeaks(file), [0.5, 0.25]);
  });

  test('moments follow the cut', () {
    const removed = CutPlan(10, 20, 100, remove: true);
    expect(
      (removed.move(5), removed.move(15), removed.move(30), removed.length),
      (5, null, 20, 90),
    );
    expect(removed.original(10), 20);
    expect(const CutPlan(10, 20, 100, remove: false).move(15), 5);
  });

  test('MP4: half remains, with its tags', () {
    // Two seconds written by ffmpeg.
    final before = File('test/data/chapters.m4b').readAsBytesSync();
    final after = cutMp4(before, const CutPlan(0, 1000, 2000, remove: false));
    final folder = Directory.systemTemp.createTempSync('cut');
    addTearDown(() => folder.deleteSync(recursive: true));
    final file = File('${folder.path}/a.m4a')..writeAsBytesSync(after);
    final read = readMetadata(file);
    expect(read.duration!.inMilliseconds, closeTo(1000, 200));
  });
}
