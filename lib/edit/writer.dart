// Phalène Music, a music player.
// Copyright (C) 2026 Lepidopterae1201
// SPDX-License-Identifier: GPL-3.0-only
//
// This program is free software: you can redistribute it and/or modify it
// under the terms of the GNU General Public License version 3 as published by
// the Free Software Foundation. It is distributed WITHOUT ANY WARRANTY; see
// the file LICENSE for the details.

import '../i18n.dart';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:path/path.dart' as p;

import 'id3.dart';
import 'mp4.dart';
import 'tags.dart';

bool _mp4(String path) =>
    const {'.m4a', '.m4b', '.mp4'}.contains(p.extension(path).toLowerCase());

bool canEdit(String path) =>
    p.extension(path).toLowerCase() == '.mp3' || _mp4(path);

/// The editable values of a file, exactly as it holds them.
Map<Field, String> readFields(String path) {
  final bytes = File(path).readAsBytesSync();
  return _mp4(path) ? readMp4(bytes) : readId3(bytes);
}

/// The new file, once its tags have been read back.
Uint8List _edited(String path, Uint8List before, Edit edit) {
  final after = _mp4(path) ? editMp4(before, edit) : editId3(before, edit);
  final read = _mp4(path) ? readMp4(after) : readId3(after);
  for (final MapEntry(:key, :value) in edit.fields.entries) {
    final found = read[key]!;
    // Numbers may be written differently ("03" becomes "3" in MP4).
    if (found != value &&
        int.tryParse(found.split('/').first) != int.tryParse(value)) {
      throw FormatException(tr('Relecture différente : {0}', [key.label]));
    }
  }
  return after;
}

/// Writes a change into a file; a failure leaves it as it was.
void writeFileSync(String path, Edit edit, {String? keep}) {
  if (!canEdit(path)) {
    throw FormatException(
      tr('Format non modifiable : {0}', [p.extension(path)]),
    );
  }
  final before = File(path).readAsBytesSync();
  replaceFile(path, _edited(path, before, edit), keep: keep);
}

/// Gives a file new content; a failure leaves it as it was.
///
/// By default the new file is written aside and takes the place of the old.
/// Android's shared folders only allow writing into the file itself: [keep] is
/// then where the original is held meanwhile.
void replaceFile(String path, Uint8List after, {String? keep}) {
  final file = File(path);
  if (keep == null) {
    // Hidden, so that a scan never sees it.
    final aside = File(p.join(p.dirname(path), '.${p.basename(path)}.writing'));
    try {
      aside.writeAsBytesSync(after, flush: true);
      aside.renameSync(path);
    } finally {
      if (aside.existsSync()) aside.deleteSync();
    }
    return;
  }
  final before = file.readAsBytesSync();
  Directory(keep).createSync(recursive: true);
  final copy = File(p.join(keep, p.basename(path)))
    ..writeAsBytesSync(before, flush: true);
  try {
    file.writeAsBytesSync(after, flush: true);
    if (!listEquals(file.readAsBytesSync(), after)) {
      throw FileSystemException(tr('Écriture incomplète'));
    }
  } catch (_) {
    // If this fails too, the copy stays.
    file.writeAsBytesSync(before, flush: true);
    copy.deleteSync();
    rethrow;
  }
  copy.deleteSync();
}

/// Away from the interface: a file is read and written whole.
Future<void> writeFile(String path, Edit edit, {String? keep}) =>
    Isolate.run(() => writeFileSync(path, edit, keep: keep));
