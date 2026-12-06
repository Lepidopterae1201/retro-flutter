// Phalène Music, a music player.
// Copyright (C) 2026 Lepidopterae1201
// SPDX-License-Identifier: GPL-3.0-only
//
// This program is free software: you can redistribute it and/or modify it
// under the terms of the GNU General Public License version 3 as published by
// the Free Software Foundation. It is distributed WITHOUT ANY WARRANTY; see
// the file LICENSE for the details.

/// Cuts the audio of an MP4 (M4A, M4B) by copying whole samples into a new,
/// simple file: nothing is encoded again, tags and cover are kept. Chapters are
/// not: their times would be wrong. Fragmented files become ordinary ones.
library;

import '../i18n.dart';
import 'dart:convert';
import 'dart:typed_data';

import 'plan.dart';

class _Box {
  _Box(this.name, this.data, this.start);

  final String name;

  /// The content, header excluded.
  final Uint8List data;

  /// Where the box starts in what was read.
  final int start;
}

class _Sample {
  const _Sample(this.offset, this.size, this.duration);

  final int offset, size, duration;
}

List<_Box> _boxes(Uint8List b) {
  final view = ByteData.sublistView(b);
  final found = <_Box>[];
  var at = 0;
  while (at + 8 <= b.length) {
    var size = view.getUint32(at), header = 8;
    if (size == 1 && at + 16 <= b.length) {
      size = view.getUint64(at + 8);
      header = 16;
    } else if (size == 0) {
      size = b.length - at;
    }
    if (size < header || at + size > b.length) {
      throw FormatException(tr('Fichier MP4 illisible'));
    }
    found.add(
      _Box(
        latin1.decode(Uint8List.sublistView(b, at + 4, at + 8)),
        Uint8List.sublistView(b, at + header, at + size),
        at,
      ),
    );
    at += size;
  }
  return found;
}

_Box? _find(Uint8List data, List<String> path) {
  _Box? box;
  for (final name in path) {
    box = _boxes(box?.data ?? data).where((b) => b.name == name).firstOrNull;
    if (box == null) return null;
  }
  return box;
}

Uint8List _box(String name, List<Uint8List> content) {
  final length = content.fold(8, (sum, c) => sum + c.length);
  final out = Uint8List(length);
  ByteData.sublistView(out).setUint32(0, length);
  out.setAll(4, latin1.encode(name));
  var at = 8;
  for (final part in content) {
    out.setAll(at, part);
    at += part.length;
  }
  return out;
}

Uint8List _words(List<int> values) {
  final out = Uint8List(values.length * 4);
  final view = ByteData.sublistView(out);
  for (var i = 0; i < values.length; i++) {
    view.setUint32(i * 4, values[i]);
  }
  return out;
}

/// The header box [data] with another duration. [v0] and [v1] say where it is.
Uint8List _lasting(Uint8List data, int duration, int v0, int v1) {
  final copy = Uint8List.fromList(data);
  final view = ByteData.sublistView(copy);
  copy[0] == 1 ? view.setUint64(v1, duration) : view.setUint32(v0, duration);
  return copy;
}

int _scale(Uint8List header) =>
    ByteData.sublistView(header).getUint32(header[0] == 1 ? 20 : 12);

/// Samples listed in the tables of the track.
List<_Sample> _listed(Uint8List stbl) {
  ByteData? table(String name) {
    final box = _find(stbl, [name]);
    return box == null ? null : ByteData.sublistView(box.data);
  }

  final stts = table('stts'), stsz = table('stsz'), stsc = table('stsc');
  final short = table('stco'), chunks = short ?? table('co64');
  if (stts == null || stsz == null || stsc == null || chunks == null) return [];
  final durations = <int>[
    for (var i = 0; i < stts.getUint32(4); i++)
      for (var j = 0; j < stts.getUint32(8 + i * 8); j++)
        stts.getUint32(12 + i * 8),
  ];
  final same = stsz.getUint32(4);
  final samples = <_Sample>[];
  var group = 0;
  for (var chunk = 0; chunk < chunks.getUint32(4); chunk++) {
    while (group + 1 < stsc.getUint32(4) &&
        stsc.getUint32(8 + (group + 1) * 12) <= chunk + 1) {
      group++;
    }
    var offset = short != null
        ? chunks.getUint32(8 + chunk * 4)
        : chunks.getUint64(8 + chunk * 8);
    for (var i = 0; i < stsc.getUint32(12 + group * 12); i++) {
      final n = samples.length;
      if (n >= durations.length) return samples;
      final size = same != 0 ? same : stsz.getUint32(12 + n * 4);
      samples.add(_Sample(offset, size, durations[n]));
      offset += size;
    }
  }
  return samples;
}

/// Samples described by the fragments that follow each other in the file.
List<_Sample> _fragmented(Uint8List file, Uint8List moov, int track) {
  var defaultDuration = 0, defaultSize = 0;
  final mvex = _find(moov, ['mvex']);
  for (final trex in mvex == null ? <_Box>[] : _boxes(mvex.data)) {
    if (trex.name != 'trex') continue;
    final v = ByteData.sublistView(trex.data);
    if (v.getUint32(4) != track) continue;
    defaultDuration = v.getUint32(12);
    defaultSize = v.getUint32(16);
  }
  final samples = <_Sample>[];
  for (final moof in _boxes(file).where((b) => b.name == 'moof')) {
    for (final traf in _boxes(moof.data).where((b) => b.name == 'traf')) {
      final tfhd = ByteData.sublistView(_find(traf.data, ['tfhd'])!.data);
      if (tfhd.getUint32(4) != track) continue;
      final flags = tfhd.getUint32(0) & 0xffffff;
      var at = 8;
      var base = moof.start;
      var duration = defaultDuration, size = defaultSize;
      if (flags & 0x1 != 0) {
        base = tfhd.getUint64(at);
        at += 8;
      }
      if (flags & 0x2 != 0) at += 4;
      if (flags & 0x8 != 0) {
        duration = tfhd.getUint32(at);
        at += 4;
      }
      if (flags & 0x10 != 0) size = tfhd.getUint32(at);
      var offset = base;
      for (final trun in _boxes(traf.data).where((b) => b.name == 'trun')) {
        final v = ByteData.sublistView(trun.data);
        final has = v.getUint32(0) & 0xffffff;
        var p = 8;
        if (has & 0x1 != 0) {
          offset = base + v.getInt32(p);
          p += 4;
        }
        if (has & 0x4 != 0) p += 4;
        for (var i = 0; i < v.getUint32(4); i++) {
          var d = duration, s = size;
          if (has & 0x100 != 0) {
            d = v.getUint32(p);
            p += 4;
          }
          if (has & 0x200 != 0) {
            s = v.getUint32(p);
            p += 4;
          }
          if (has & 0x400 != 0) p += 4;
          if (has & 0x800 != 0) p += 4;
          samples.add(_Sample(offset, s, d));
          offset += s;
        }
      }
    }
  }
  return samples;
}

Uint8List cutMp4(Uint8List file, CutPlan plan) {
  final top = _boxes(file);
  final ftyp = top.where((b) => b.name == 'ftyp').firstOrNull;
  final moov = top.where((b) => b.name == 'moov').firstOrNull?.data;
  if (ftyp == null || moov == null) {
    throw FormatException(tr('Fichier MP4 illisible'));
  }
  final trak = _boxes(moov).where((b) {
    if (b.name != 'trak') return false;
    final hdlr = _find(b.data, ['mdia', 'hdlr']);
    return hdlr != null && latin1.decode(hdlr.data.sublist(8, 12)) == 'soun';
  }).firstOrNull;
  if (trak == null) throw FormatException(tr('Pas de piste audio'));
  final tkhd = _find(trak.data, ['tkhd'])!.data;
  final mdia = _find(trak.data, ['mdia'])!.data;
  final mdhd = _find(mdia, ['mdhd'])!.data;
  final minf = _find(mdia, ['minf'])!.data;
  final stbl = _find(minf, ['stbl'])!.data;
  final stsd = _find(stbl, ['stsd'])!.data;
  if (latin1.decode(stsd.sublist(12, 16)) == 'enca') {
    throw FormatException(tr('Fichier protégé'));
  }
  final id = ByteData.sublistView(tkhd).getUint32(tkhd[0] == 1 ? 20 : 12);
  var samples = _listed(stbl);
  if (samples.isEmpty) samples = _fragmented(file, moov, id);
  if (samples.isEmpty) throw FormatException(tr('Fichier MP4 illisible'));

  final scale = _scale(mdhd);
  final kept = <_Sample>[];
  var time = 0;
  for (final sample in samples) {
    if (plan.keeps(time * 1000 ~/ scale)) kept.add(sample);
    time += sample.duration;
  }
  if (kept.isEmpty) throw FormatException(tr('Il ne resterait rien'));
  final length = kept.fold(0, (sum, s) => sum + s.duration);
  final mvhd = _find(moov, ['mvhd'])!.data;
  final movieLength = length * _scale(mvhd) ~/ scale;

  // Runs of equal durations.
  final runs = <int>[];
  for (final s in kept) {
    if (runs.isNotEmpty && runs.last == s.duration) {
      runs[runs.length - 2]++;
    } else {
      runs.addAll([1, s.duration]);
    }
  }
  final udta = _find(moov, ['udta']);

  /// A box copied as it is.
  Uint8List copy(_Box box) => _box(box.name, [box.data]);
  List<Uint8List> copies(Uint8List data, Set<String> names) => [
    for (final b in _boxes(data))
      if (names.contains(b.name)) copy(b),
  ];

  Uint8List movie(int offset) => _box('moov', [
    _box('mvhd', [_lasting(mvhd, movieLength, 16, 24)]),
    _box('trak', [
      _box('tkhd', [_lasting(tkhd, movieLength, 20, 28)]),
      _box('mdia', [
        _box('mdhd', [_lasting(mdhd, length, 16, 24)]),
        ...copies(mdia, {'hdlr'}),
        _box('minf', [
          ...copies(minf, {'smhd', 'dinf'}),
          _box('stbl', [
            _box('stsd', [stsd]),
            _box('stts', [
              _words([0, runs.length ~/ 2, ...runs]),
            ]),
            // Everything in one chunk.
            _box('stsc', [
              _words([0, 1, 1, kept.length, 1]),
            ]),
            _box('stsz', [
              _words([0, 0, kept.length, for (final s in kept) s.size]),
            ]),
            _box('stco', [
              _words([0, 1, offset]),
            ]),
          ]),
        ]),
      ]),
    ]),
    if (udta != null)
      _box('udta', [
        for (final b in _boxes(udta.data))
          if (b.name != 'chpl') copy(b),
      ]),
  ]);

  final brand = copy(ftyp);
  // The size of moov does not depend on the offset it holds.
  final offset = brand.length + movie(0).length + 8;
  final audio = kept.fold(0, (sum, s) => sum + s.size);
  final header = Uint8List(8);
  ByteData.sublistView(header).setUint32(0, audio + 8);
  header.setAll(4, latin1.encode('mdat'));
  final out = BytesBuilder(copy: false)
    ..add(brand)
    ..add(movie(offset))
    ..add(header);
  for (final s in kept) {
    if (s.offset + s.size > file.length) {
      throw FormatException(tr('Fichier MP4 tronqué'));
    }
    out.add(Uint8List.sublistView(file, s.offset, s.offset + s.size));
  }
  return out.takeBytes();
}
