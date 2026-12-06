// Phalène Music, a music player.
// Copyright (C) 2026 Lepidopterae1201
// SPDX-License-Identifier: GPL-3.0-only
//
// This program is free software: you can redistribute it and/or modify it
// under the terms of the GNU General Public License version 3 as published by
// the Free Software Foundation. It is distributed WITHOUT ANY WARRANTY; see
// the file LICENSE for the details.

/// MP4 audio (M4A, M4B): only the edited items of the list of tags change.
library;

import '../i18n.dart';
import 'dart:convert';
import 'dart:typed_data';

import 'tags.dart';

const _names = {
  Field.title: '©nam',
  Field.artist: '©ART',
  Field.album: '©alb',
  Field.albumArtist: 'aART',
  Field.genre: '©gen',
  Field.year: '©day',
  Field.track: 'trkn',
  Field.disc: 'disk',
  Field.composer: '©wrt',
};

/// A box: its name and its content, header excluded.
class _Box {
  _Box(this.name, this.data, [this.start = 0, this.end = 0]);

  final String name;
  Uint8List data;

  /// Where it was in what was read.
  final int start, end;

  Uint8List get bytes {
    final out = Uint8List(8 + data.length);
    ByteData.sublistView(out).setUint32(0, out.length);
    out.setAll(4, latin1.encode(name));
    out.setAll(8, data);
    return out;
  }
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
        latin1.decode(b.sublist(at + 4, at + 8)),
        Uint8List.sublistView(b, at + header, at + size),
        at,
        at + size,
      ),
    );
    at += size;
  }
  if (b.skip(at).any((x) => x != 0)) {
    throw FormatException(tr('Fichier MP4 illisible'));
  }
  return found;
}

Uint8List _join(Iterable<_Box> boxes) {
  final out = BytesBuilder();
  for (final box in boxes) {
    out.add(box.bytes);
  }
  return out.takeBytes();
}

_Box? _child(List<_Box> boxes, String name) =>
    boxes.where((b) => b.name == name).firstOrNull;

/// The list of tags, where there is one.
List<_Box> _items(List<_Box> moov) {
  final udta = _child(moov, 'udta');
  if (udta == null) return [];
  final meta = _child(_boxes(udta.data), 'meta');
  if (meta == null) return [];
  final list = _child(_boxes(meta.data.sublist(4)), 'ilst');
  return list == null ? [] : _boxes(list.data);
}

/// The value of an item, without its type.
Uint8List? _value(_Box item) {
  final data = _child(_boxes(item.data), 'data');
  return data == null || data.data.length < 8 ? null : data.data.sublist(8);
}

String _read(List<_Box> items, Field field) {
  final item = _child(items, _names[field]!);
  final value = item == null ? null : _value(item);
  if (value == null) return '';
  if (field == Field.track || field == Field.disc) {
    if (value.length < 6) return '';
    final n = value[2] << 8 | value[3], total = value[4] << 8 | value[5];
    return n == 0 ? '' : (total == 0 ? '$n' : '$n/$total');
  }
  return utf8.decode(value, allowMalformed: true);
}

Map<Field, String> readMp4(Uint8List file) {
  final moov = _child(_boxes(file), 'moov');
  if (moov == null) throw FormatException(tr('Fichier MP4 illisible'));
  final items = _items(_boxes(moov.data));
  return {for (final f in Field.values) f: _read(items, f)};
}

_Box _item(String name, int type, List<int> value) => _Box(
  name,
  _Box('data', Uint8List.fromList([0, 0, 0, type, 0, 0, 0, 0, ...value])).bytes,
);

_Box? _numbers(Field field, String value) {
  final parts = value.split('/').map((p) => int.tryParse(p.trim()) ?? 0);
  final n = parts.first, total = parts.length > 1 ? parts.elementAt(1) : 0;
  if (n <= 0 || n > 0xffff || total > 0xffff) return null;
  return _item(_names[field]!, 0, [
    0,
    0,
    n >> 8,
    n & 0xff,
    total >> 8,
    total & 0xff,
    if (field == Field.track) ...[0, 0],
  ]);
}

/// Whether a fragment gives positions counted from the start of the file.
bool _absolute(_Box moof) => _boxes(moof.data)
    .where((b) => b.name == 'traf')
    .expand((traf) => _boxes(traf.data))
    .any((b) => b.name == 'tfhd' && b.data.length > 3 && b.data[3] & 1 != 0);

/// Where the audio is, written inside moov, follows what moved.
void _shift(Uint8List moovData, int after, int delta) {
  void walk(Uint8List data) {
    for (final box in _boxes(data)) {
      if (const {'trak', 'mdia', 'minf', 'stbl'}.contains(box.name)) {
        walk(box.data);
      } else if (box.name == 'stco' || box.name == 'co64') {
        final view = ByteData.sublistView(box.data);
        final wide = box.name == 'co64';
        for (var i = 0; i < view.getUint32(4); i++) {
          final at = 8 + i * (wide ? 8 : 4);
          final offset = wide ? view.getUint64(at) : view.getUint32(at);
          if (offset < after) continue;
          wide
              ? view.setUint64(at, offset + delta)
              : view.setUint32(at, offset + delta);
        }
      }
    }
  }

  walk(moovData);
}

Uint8List editMp4(Uint8List file, Edit edit) {
  final top = _boxes(file);
  final moov = _child(top, 'moov');
  // Fragments may move only if they locate their audio from themselves.
  if (moov == null || top.where((b) => b.name == 'moof').any(_absolute)) {
    throw FormatException(tr('Fichier MP4 non pris en charge'));
  }
  final inside = _boxes(Uint8List.fromList(moov.data));
  final items = _items(inside);

  void replace(String name, _Box? next) {
    final first = items.indexWhere((b) => b.name == name);
    items.removeWhere((b) => b.name == name);
    if (next != null) items.insert(first < 0 ? items.length : first, next);
  }

  for (final MapEntry(key: field, :value) in edit.fields.entries) {
    final name = _names[field]!;
    if (field == Field.track || field == Field.disc) {
      final written = withTotal(value, _read(items, field));
      replace(name, _numbers(field, written));
    } else {
      // The numbered genre would contradict the new one.
      if (field == Field.genre) replace('gnre', null);
      replace(name, value.isEmpty ? null : _item(name, 1, utf8.encode(value)));
    }
  }
  final cover = edit.cover;
  if (cover != null) {
    replace(
      'covr',
      _item('covr', mimeOf(cover) == 'image/png' ? 14 : 13, cover),
    );
  } else if (edit.removeCover) {
    replace('covr', null);
  }

  /// [boxes] with [next] in place of the box of the same name.
  List<_Box> put(List<_Box> boxes, _Box next) {
    final at = boxes.indexWhere((b) => b.name == next.name);
    return at < 0 ? [...boxes, next] : ([...boxes]..[at] = next);
  }

  final udta = _child(inside, 'udta');
  final udtaBoxes = udta == null ? <_Box>[] : _boxes(udta.data);
  final meta = _child(udtaBoxes, 'meta');
  final metaBoxes = meta == null
      ? [
          _Box(
            'hdlr',
            Uint8List.fromList([
              ...List.filled(8, 0),
              ...latin1.encode('mdirappl'),
              ...List.filled(9, 0),
            ]),
          ),
        ]
      : _boxes(meta.data.sublist(4));
  final newMeta = _Box(
    'meta',
    Uint8List.fromList([
      0,
      0,
      0,
      0,
      ..._join(put(metaBoxes, _Box('ilst', _join(items)))),
    ]),
  );
  final newMoov = _Box(
    'moov',
    _join(put(inside, _Box('udta', _join(put(udtaBoxes, newMeta))))),
  ).bytes;

  final delta = newMoov.length - (moov.end - moov.start);
  _shift(Uint8List.sublistView(newMoov, 8), moov.end, delta);
  // The optional index at the end of fragmented files holds positions in the
  // whole file: it is dropped rather than left wrong.
  final index = _child(top, 'mfra');
  final end = index != null && index.end == file.length
      ? index.start
      : file.length;
  return (BytesBuilder()
        ..add(Uint8List.sublistView(file, 0, moov.start))
        ..add(newMoov)
        ..add(Uint8List.sublistView(file, moov.end, end)))
      .takeBytes();
}
