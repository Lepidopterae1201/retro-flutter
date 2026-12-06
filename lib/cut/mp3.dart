// Phalène Music, a music player.
// Copyright (C) 2026 Lepidopterae1201
// SPDX-License-Identifier: GPL-3.0-only
//
// This program is free software: you can redistribute it and/or modify it
// under the terms of the GNU General Public License version 3 as published by
// the Free Software Foundation. It is distributed WITHOUT ANY WARRANTY; see
// the file LICENSE for the details.

/// Cuts an MP3 by copying whole frames: nothing is encoded again. The ID3 tags
/// are copied as they are, and a new Xing header gives players the length.
library;

import '../i18n.dart';
import 'dart:convert';
import 'dart:typed_data';

import 'plan.dart';

typedef _Frame = ({int offset, int length, double millis});

const _bitrates1 = [
  0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320, //
];
const _bitrates2 = [
  0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160, //
];
const _rates = [44100, 48000, 32000];

/// The layer III frame starting at [at], if there is a whole one.
_Frame? _frameAt(Uint8List data, int at) {
  if (at + 4 > data.length || data[at] != 0xff || data[at + 1] & 0xe0 != 0xe0) {
    return null;
  }
  final version = data[at + 1] >> 3 & 3; // 3: MPEG 1, 2: MPEG 2, 0: MPEG 2.5
  final layer = data[at + 1] >> 1 & 3;
  final bitrateIndex = data[at + 2] >> 4;
  final rateIndex = data[at + 2] >> 2 & 3;
  if (version == 1 ||
      layer != 1 ||
      bitrateIndex == 0 ||
      bitrateIndex == 15 ||
      rateIndex == 3) {
    return null;
  }
  final bitrate = (version == 3 ? _bitrates1 : _bitrates2)[bitrateIndex] * 1000;
  final rate = _rates[rateIndex] ~/ (version == 3 ? 1 : (version == 2 ? 2 : 4));
  final samples = version == 3 ? 1152 : 576;
  final length = samples ~/ 8 * bitrate ~/ rate + (data[at + 2] >> 1 & 1);
  if (at + length > data.length) return null;
  return (offset: at, length: length, millis: samples * 1000 / rate);
}

/// Where "Xing" or "Info" is within a frame: after header and side information.
int _sideInfoEnd(Uint8List data, _Frame frame) {
  final mpeg1 = data[frame.offset + 1] >> 3 & 3 == 3;
  final mono = data[frame.offset + 3] >> 6 == 3;
  return 4 + (mpeg1 ? (mono ? 17 : 32) : (mono ? 9 : 17));
}

bool _isInfoFrame(Uint8List data, _Frame frame) {
  String at(int position) => position + 4 <= frame.length
      ? latin1.decode(
          Uint8List.sublistView(
            data,
            frame.offset + position,
            frame.offset + position + 4,
          ),
        )
      : '';
  final mark = at(_sideInfoEnd(data, frame));
  return mark == 'Xing' || mark == 'Info' || at(36) == 'VBRI';
}

int _id3Length(Uint8List data) {
  if (data.length < 10 || latin1.decode(data.sublist(0, 3)) != 'ID3') return 0;
  var size = 0;
  for (var i = 6; i < 10; i++) {
    size = size << 7 | data[i] & 0x7f;
  }
  final footer = data[5] & 0x10 != 0 ? 10 : 0;
  return (10 + size + footer).clamp(0, data.length);
}

List<_Frame> _frames(Uint8List data, int from) {
  final found = <_Frame>[];
  var at = from;
  while (at < data.length - 4) {
    final frame = _frameAt(data, at);
    // Away from the previous frame, a lone look-alike is not trusted.
    final trusted =
        frame != null &&
        ((found.isNotEmpty && found.last.offset + found.last.length == at) ||
            at + frame.length > data.length - 4 ||
            _frameAt(data, at + frame.length) != null);
    if (trusted) {
      found.add(frame);
      at += frame.length;
    } else {
      at++;
    }
  }
  return found;
}

/// A silent frame carrying the number of frames, of bytes, and a seek table.
Uint8List _xingFrame(Uint8List data, List<_Frame> frames) {
  final first = frames.first.offset;
  final header = data.sublist(first, first + 4);
  header[1] |= 1; // no checksum
  // 128 kb/s (MPEG 1) or 80 kb/s: always large enough, without padding.
  header[2] = 0x90 | header[2] & 0x0c;
  final length = _frameAt(Uint8List(4100)..setAll(0, header), 0)!.length;
  final frame = Uint8List(length)..setAll(0, header);
  var at = _sideInfoEnd(data, frames.first);
  void put(int value) {
    ByteData.sublistView(frame).setUint32(at, value);
    at += 4;
  }

  frame.setAll(at, ascii.encode('Xing'));
  at += 4;
  put(7); // frames, bytes and seek table follow
  put(frames.length);
  final total = frames.fold(length, (sum, f) => sum + f.length);
  put(total);
  var before = length;
  var next = 0;
  for (var percent = 0; percent < 100; percent++) {
    while (next < percent * frames.length ~/ 100) {
      before += frames[next++].length;
    }
    frame[at++] = (before * 256 ~/ total).clamp(0, 255);
  }
  return frame;
}

/// Throws [FormatException] when [data] is not an MP3 or nothing would remain.
Uint8List cutMp3(Uint8List data, CutPlan plan) {
  final start = _id3Length(data);
  var frames = _frames(data, start);
  if (frames.isNotEmpty && _isInfoFrame(data, frames.first)) {
    frames = frames.sublist(1);
  }
  if (frames.isEmpty) throw FormatException(tr('Fichier MP3 illisible'));

  var time = 0.0;
  final kept = <_Frame>[];
  for (final frame in frames) {
    if (plan.keeps(time.toInt())) kept.add(frame);
    time += frame.millis;
  }
  if (kept.isEmpty) throw FormatException(tr('Il ne resterait rien'));

  final out = BytesBuilder(copy: false)
    ..add(Uint8List.sublistView(data, 0, start))
    ..add(_xingFrame(data, kept));
  for (final f in kept) {
    out.add(Uint8List.sublistView(data, f.offset, f.offset + f.length));
  }
  final end = data.length - 128;
  if (end >= 0 && latin1.decode(data.sublist(end, end + 3)) == 'TAG') {
    out.add(Uint8List.sublistView(data, end));
  }
  return out.takeBytes();
}
