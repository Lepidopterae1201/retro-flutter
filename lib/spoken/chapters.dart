// Phalène Music, a music player.
// Copyright (C) 2026 Lepidopterae1201
// SPDX-License-Identifier: GPL-3.0-only
//
// This program is free software: you can redistribute it and/or modify it
// under the terms of the GNU General Public License version 3 as published by
// the Free Software Foundation. It is distributed WITHOUT ANY WARRANTY; see
// the file LICENSE for the details.

/// Chapters written inside a file: ID3 CHAP frames (MP3), Nero or QuickTime
/// chapters (M4A, M4B).
library;

import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

class Chapter {
  const Chapter(this.start, this.title);

  final Duration start;
  final String title;
}

const _limit = 16 * 1024 * 1024;

Future<List<Chapter>> chaptersOf(String path) =>
    Isolate.run(() => readChapters(path));

List<Chapter> readChapters(String path) {
  RandomAccessFile? file;
  try {
    file = File(path).openSync();
    final head = file.readSync(10);
    final found =
        head.length == 10 && latin1.decode(head.sublist(0, 3)) == 'ID3'
        ? _id3(file, head)
        : _mp4(file);
    return found..sort((a, b) => a.start.compareTo(b.start));
  } catch (_) {
    // A damaged file has no chapters.
    return [];
  } finally {
    file?.closeSync();
  }
}

int _number(Uint8List b, int at, [int length = 4, int bits = 8]) {
  var value = 0;
  for (var i = at; i < at + length; i++) {
    value = value << bits | b[i];
  }
  return value;
}

String _utf16(Uint8List b, bool big) {
  var order = big;
  var start = 0;
  if (b.length >= 2 && b[0] == 0xff && b[1] == 0xfe) {
    (order, start) = (false, 2);
  } else if (b.length >= 2 && b[0] == 0xfe && b[1] == 0xff) {
    (order, start) = (true, 2);
  }
  return String.fromCharCodes([
    for (var i = start; i + 1 < b.length; i += 2)
      order ? b[i] << 8 | b[i + 1] : b[i + 1] << 8 | b[i],
  ]);
}

/// A text frame: its encoding, then the text.
String _text(Uint8List body) {
  if (body.isEmpty) return '';
  final rest = body.sublist(1);
  final text = switch (body[0]) {
    1 => _utf16(rest, false),
    2 => _utf16(rest, true),
    3 => utf8.decode(rest, allowMalformed: true),
    _ => latin1.decode(rest),
  };
  return text.replaceAll('\u0000', '').trim();
}

void _frames(
  Uint8List tag,
  int from,
  int version,
  void Function(String id, Uint8List body) use,
) {
  var at = from;
  while (at + 10 <= tag.length && tag[at] != 0) {
    final size = _number(tag, at + 4, 4, version == 4 ? 7 : 8);
    if (at + 10 + size > tag.length) return;
    use(
      latin1.decode(tag.sublist(at, at + 4)),
      tag.sublist(at + 10, at + 10 + size),
    );
    at += 10 + size;
  }
}

List<Chapter> _id3(RandomAccessFile file, Uint8List head) {
  final version = head[3];
  final size = _number(head, 6, 4, 7);
  if (version < 3 || size < 1 || size > _limit) return [];
  final tag = file.readSync(size);
  // An extended header comes before the frames.
  final first = head[5] & 0x40 == 0
      ? 0
      : (version == 4 ? _number(tag, 0, 4, 7) : _number(tag, 0) + 4);
  final chapters = <Chapter>[];
  _frames(tag, first, version, (id, body) {
    if (id != 'CHAP') return;
    final end = body.indexOf(0) + 1;
    if (end < 1 || end + 16 > body.length) return;
    var title = '';
    _frames(body, end + 16, version, (sub, text) {
      if (sub == 'TIT2') title = _text(text);
    });
    chapters.add(Chapter(Duration(milliseconds: _number(body, end)), title));
  });
  return chapters;
}

/// An MP4 box: where its content starts and ends.
typedef _Box = ({String type, int from, int to});

List<_Box> _boxes(RandomAccessFile file, int from, int to) {
  final found = <_Box>[];
  var at = from;
  while (at + 8 <= to) {
    file.setPositionSync(at);
    final header = file.readSync(8);
    var size = _number(header, 0), start = at + 8;
    if (size == 1) {
      size = _number(file.readSync(8), 0, 8);
      start += 8;
    } else if (size == 0) {
      size = to - at;
    }
    if (size < start - at || at + size > to) break;
    found.add((
      type: latin1.decode(header.sublist(4)),
      from: start,
      to: at + size,
    ));
    at += size;
  }
  return found;
}

_Box? _find(RandomAccessFile file, _Box parent, List<String> path) {
  _Box? box = parent;
  for (final type in path) {
    box = _boxes(
      file,
      box!.from,
      box.to,
    ).where((b) => b.type == type).firstOrNull;
    if (box == null) return null;
  }
  return box;
}

Uint8List _content(RandomAccessFile file, _Box box) {
  if (box.to - box.from > _limit) throw const FormatException('Too large');
  file.setPositionSync(box.from);
  return file.readSync(box.to - box.from);
}

List<Chapter> _mp4(RandomAccessFile file) {
  final all = (type: '', from: 0, to: file.lengthSync());
  final movie = _find(file, all, ['moov']);
  if (movie == null) return [];
  final nero = _find(file, movie, ['udta', 'chpl']);
  return nero != null ? _nero(_content(file, nero)) : _quickTime(file, movie);
}

List<Chapter> _nero(Uint8List data) {
  // Version and flags, four more bytes in version 1, then how many.
  var at = data[0] == 1 ? 8 : 4;
  final count = data[at++];
  final chapters = <Chapter>[];
  for (var i = 0; i < count; i++) {
    // In units of 100 nanoseconds.
    final start = _number(data, at, 8) ~/ 10;
    final length = data[at + 8];
    chapters.add(
      Chapter(
        Duration(microseconds: start),
        utf8.decode(
          data.sublist(at + 9, at + 9 + length),
          allowMalformed: true,
        ),
      ),
    );
    at += 9 + length;
  }
  return chapters;
}

/// A text track that another track points to: one sample for each chapter.
List<Chapter> _quickTime(RandomAccessFile file, _Box movie) {
  final tracks = _boxes(
    file,
    movie.from,
    movie.to,
  ).where((b) => b.type == 'trak').toList();
  int? wanted;
  for (final track in tracks) {
    final chap = _find(file, track, ['tref', 'chap']);
    if (chap != null) wanted ??= _number(_content(file, chap), 0);
  }
  int idOf(_Box track) {
    final header = _content(file, _find(file, track, ['tkhd'])!);
    return _number(header, header[0] == 1 ? 20 : 12);
  }

  final track = tracks.where((t) => idOf(t) == wanted).firstOrNull;
  if (track == null) return [];
  final header = _content(file, _find(file, track, ['mdia', 'mdhd'])!);
  final scale = _number(header, header[0] == 1 ? 20 : 12);
  final table = _find(file, track, ['mdia', 'minf', 'stbl'])!;
  Uint8List? part(String type) {
    final box = _find(file, table, [type]);
    return box == null ? null : _content(file, box);
  }

  final times = part('stts')!;
  final starts = <int>[];
  var time = 0;
  for (var run = 0; run < _number(times, 4); run++) {
    final count = _number(times, 8 + run * 8).clamp(0, 10000);
    for (var i = 0; i < count; i++) {
      starts.add(time * 1000 ~/ scale);
      time += _number(times, 12 + run * 8);
    }
  }
  final sizes = part('stsz')!;
  final sameSize = _number(sizes, 4);
  final short = part('stco');
  final chunks = short ?? part('co64')!;
  final width = short != null ? 4 : 8;
  final grouping = part('stsc')!;
  final chapters = <Chapter>[];
  var sample = 0;
  for (var chunk = 0; chunk < _number(chunks, 4); chunk++) {
    var inChunk = 0;
    for (var g = 0; g < _number(grouping, 4); g++) {
      if (_number(grouping, 8 + g * 12) <= chunk + 1) {
        inChunk = _number(grouping, 12 + g * 12);
      }
    }
    var at = _number(chunks, 8 + chunk * width, width);
    for (var i = 0; i < inChunk && sample < starts.length; i++) {
      final size = sameSize != 0 ? sameSize : _number(sizes, 12 + sample * 4);
      file.setPositionSync(at);
      // Two bytes of length, then the title in UTF-8 or marked UTF-16.
      final length = _number(file.readSync(2), 0, 2).clamp(0, size - 2);
      final title = file.readSync(length);
      final marked = title.length >= 2 && title[0] & 0xfe == 0xfe;
      chapters.add(
        Chapter(
          Duration(milliseconds: starts[sample]),
          marked
              ? _utf16(title, true)
              : utf8.decode(title, allowMalformed: true),
        ),
      );
      at += size;
      sample++;
    }
  }
  return chapters;
}
