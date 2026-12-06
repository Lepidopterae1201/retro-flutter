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

import 'package:archive/archive.dart';

Uint8List _record(List<(int, int)> fields) {
  final out = BytesBuilder();
  for (final (value, size) in fields) {
    for (var i = 0; i < size; i++) {
      out.addByte((value >> (8 * i)) & 0xFF);
    }
  }
  return out.takeBytes();
}

/// A zip sent while it is made: audio does not compress, so it is only stored,
/// and nothing is written on the phone.
Stream<List<int>> storedZip(List<(String, File)> files) async* {
  final index = BytesBuilder();
  var offset = 0;
  for (final (name, file) in files) {
    final bytes = await file.readAsBytes();
    final encoded = utf8.encode(name);
    // Version, UTF-8 names, stored, no date (1980-01-01).
    final common = [
      (20, 2), (0x800, 2), (0, 2), (0, 2), (0x21, 2), //
      (getCrc32(bytes), 4), (bytes.length, 4), (bytes.length, 4),
      (encoded.length, 2), (0, 2),
    ];
    final header = _record([(0x04034b50, 4), ...common]);
    index
      ..add(_record([(0x02014b50, 4), (20, 2), ...common]))
      ..add(_record([(0, 2), (0, 2), (0, 2), (0, 4), (offset, 4)]))
      ..add(encoded);
    yield header;
    yield encoded;
    yield bytes;
    offset += header.length + encoded.length + bytes.length;
  }
  final central = index.takeBytes();
  yield central;
  yield _record([
    (0x06054b50, 4), (0, 2), (0, 2), (files.length, 2), (files.length, 2), //
    (central.length, 4), (offset, 4), (0, 2),
  ]);
}
