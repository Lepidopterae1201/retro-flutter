// Phalène Music, a music player.
// Copyright (C) 2026 Lepidopterae1201
// SPDX-License-Identifier: GPL-3.0-only
//
// This program is free software: you can redistribute it and/or modify it
// under the terms of the GNU General Public License version 3 as published by
// the Free Software Foundation. It is distributed WITHOUT ANY WARRANTY; see
// the file LICENSE for the details.

/// ID3v2.3 and 2.4: frames that are not edited are copied byte for byte.
library;

import '../i18n.dart';
import 'dart:convert';
import 'dart:typed_data';

import 'tags.dart';

const _ids = {
  Field.title: 'TIT2',
  Field.artist: 'TPE1',
  Field.album: 'TALB',
  Field.albumArtist: 'TPE2',
  Field.genre: 'TCON',
  Field.track: 'TRCK',
  Field.disc: 'TPOS',
  Field.composer: 'TCOM',
};

class _Frame {
  _Frame(this.id, this.flags, this.body);

  final String id;
  final int flags;
  final Uint8List body;
}

class _Tag {
  _Tag(this.version, this.frames, this.length);

  final int version;
  final List<_Frame> frames;

  /// Bytes taken at the start of the file.
  final int length;
}

int _synchsafe(Uint8List b, int at) {
  var value = 0;
  for (var i = at; i < at + 4; i++) {
    if (b[i] > 0x7f) throw FormatException(tr('Taille de tag invalide'));
    value = value << 7 | b[i];
  }
  return value;
}

int _plain(Uint8List b, int at) =>
    b[at] << 24 | b[at + 1] << 16 | b[at + 2] << 8 | b[at + 3];

Uint8List _resynchronise(Uint8List b) {
  final out = BytesBuilder();
  for (var i = 0; i < b.length; i++) {
    out.addByte(b[i]);
    if (b[i] == 0xff && i + 1 < b.length && b[i + 1] == 0) i++;
  }
  return out.toBytes();
}

/// Refuses whatever it does not fully understand, rather than losing it.
_Tag _parse(Uint8List file) {
  if (file.length < 10 || latin1.decode(file.sublist(0, 3)) != 'ID3') {
    return _Tag(3, [], 0);
  }
  final version = file[3], flags = file[5];
  if (version != 3 && version != 4) {
    throw FormatException(tr('ID3v2.{0} non pris en charge', [version]));
  }
  final size = _synchsafe(file, 6);
  final length = 10 + size + (version == 4 && flags & 0x10 != 0 ? 10 : 0);
  if (length > file.length) throw FormatException(tr('Tag tronqué'));
  var data = Uint8List.sublistView(file, 10, 10 + size);
  if (flags & 0x80 != 0) {
    // In 2.4 each frame says it itself.
    if (version == 3) data = _resynchronise(data);
  }
  var at = 0;
  if (flags & 0x40 != 0) {
    at = version == 3 ? 4 + _plain(data, 0) : _synchsafe(data, 0);
  }
  final frames = <_Frame>[];
  while (at + 10 <= data.length && data[at] != 0) {
    final id = latin1.decode(data.sublist(at, at + 4));
    final count = version == 3
        ? _plain(data, at + 4)
        : _synchsafe(data, at + 4);
    if (!RegExp(r'^[A-Z0-9]{4}$').hasMatch(id) ||
        at + 10 + count > data.length) {
      throw FormatException(tr('Tag illisible'));
    }
    var frameFlags = data[at + 8] << 8 | data[at + 9];
    if (version == 4 && flags & 0x80 != 0) frameFlags |= 0x02;
    frames.add(_Frame(id, frameFlags, data.sublist(at + 10, at + 10 + count)));
    at += 10 + count;
  }
  // Only padding may follow the last frame.
  if (data.skip(at).any((b) => b != 0)) {
    throw FormatException(tr('Tag illisible'));
  }
  return _Tag(version, frames, length);
}

String _utf16(Uint8List b, {required bool big}) {
  var order = big;
  var start = 0;
  if (b.length >= 2 && (b[0] == 0xff && b[1] == 0xfe)) {
    (order, start) = (false, 2);
  } else if (b.length >= 2 && (b[0] == 0xfe && b[1] == 0xff)) {
    (order, start) = (true, 2);
  }
  return String.fromCharCodes([
    for (var i = start; i + 1 < b.length; i += 2)
      order ? b[i] << 8 | b[i + 1] : b[i + 1] << 8 | b[i],
  ]);
}

String _text(Uint8List body) {
  if (body.isEmpty) return '';
  final rest = body.sublist(1);
  final text = switch (body[0]) {
    1 => _utf16(rest, big: false),
    2 => _utf16(rest, big: true),
    3 => utf8.decode(rest, allowMalformed: true),
    _ => latin1.decode(rest),
  };
  // Several values are separated by a null character.
  return text.split('\u0000').where((v) => v.isNotEmpty).join('/');
}

Map<Field, String> readId3(Uint8List file) {
  final tag = _parse(file);
  String of(String id) {
    for (final f in tag.frames) {
      if (f.id == id) return _text(f.body);
    }
    return '';
  }

  final year = of('TDRC').isEmpty ? of('TYER') : of('TDRC');
  return {
    for (final field in Field.values)
      field: field == Field.year ? year : of(_ids[field]!),
  };
}

_Frame _textFrame(int version, String id, String value) {
  final body = BytesBuilder();
  if (version == 4) {
    body
      ..addByte(3)
      ..add(utf8.encode(value));
  } else {
    // UTF-16 with its byte order mark: 2.3 has no UTF-8.
    body.add([1, 0xff, 0xfe]);
    for (final unit in value.codeUnits) {
      body.add([unit & 0xff, unit >> 8]);
    }
  }
  return _Frame(id, 0, body.toBytes());
}

/// The whole file with the change applied; the audio is not touched.
Uint8List editId3(Uint8List file, Edit edit) {
  final tag = _parse(file);
  final frames = [...tag.frames];
  final version = tag.version;

  /// Puts [next] where the first frame of [ids] was, or at the end.
  void replace(Set<String> ids, _Frame? next) {
    final first = frames.indexWhere((f) => ids.contains(f.id));
    frames.removeWhere((f) => ids.contains(f.id));
    if (next != null) {
      frames.insert(first < 0 ? frames.length : first, next);
    }
  }

  for (final MapEntry(key: field, :value) in edit.fields.entries) {
    if (field == Field.year) {
      final id = version == 4 ? 'TDRC' : 'TYER';
      replace({
        'TDRC',
        'TYER',
      }, value.isEmpty ? null : _textFrame(version, id, value));
      continue;
    }
    final id = _ids[field]!;
    var written = value;
    if (field == Field.track || field == Field.disc) {
      final old = frames.where((f) => f.id == id).firstOrNull;
      written = withTotal(value, old == null ? null : _text(old.body));
    }
    replace({id}, written.isEmpty ? null : _textFrame(version, id, written));
  }
  final cover = edit.cover;
  if (cover != null) {
    // Encoding, type, front cover, empty description, picture.
    replace(
      {'APIC'},
      _Frame(
        'APIC',
        0,
        Uint8List.fromList(
          [0, ...latin1.encode(mimeOf(cover)), 0, 3, 0] + cover,
        ),
      ),
    );
  } else if (edit.removeCover) {
    replace({'APIC'}, null);
  }

  final body = BytesBuilder();
  for (final frame in frames) {
    final n = frame.body.length;
    body.add(latin1.encode(frame.id));
    body.add(
      version == 3
          ? [n >> 24 & 0xff, n >> 16 & 0xff, n >> 8 & 0xff, n & 0xff]
          : [n >> 21 & 0x7f, n >> 14 & 0x7f, n >> 7 & 0x7f, n & 0x7f],
    );
    body.add([frame.flags >> 8, frame.flags & 0xff]);
    body.add(frame.body);
  }
  body.add(Uint8List(1024));
  final n = body.length;
  return (BytesBuilder()
        ..add(latin1.encode('ID3'))
        ..add([version, 0, 0])
        ..add([n >> 21 & 0x7f, n >> 14 & 0x7f, n >> 7 & 0x7f, n & 0x7f])
        ..add(body.takeBytes())
        ..add(Uint8List.sublistView(file, tag.length)))
      .takeBytes();
}
