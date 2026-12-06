// Phalène Music, a music player.
// Copyright (C) 2026 Lepidopterae1201
// SPDX-License-Identifier: GPL-3.0-only
//
// This program is free software: you can redistribute it and/or modify it
// under the terms of the GNU General Public License version 3 as published by
// the Free Software Foundation. It is distributed WITHOUT ANY WARRANTY; see
// the file LICENSE for the details.

import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import '../edit/writer.dart';
import 'mp3.dart';
import 'mp4.dart';
import 'plan.dart';

/// Replaces the file by its cut self; see [replaceFile] for [keep].
Future<void> cutInPlace(String path, CutPlan plan, {String? keep}) =>
    Isolate.run(() => replaceFile(path, _cut(path, plan), keep: keep));

/// Writes the result beside the original, or in [fallback] if that is refused.
Future<String> cutCopy(String path, CutPlan plan, String fallback) =>
    Isolate.run(() {
      final bytes = _cut(path, plan);
      String write(String folder) {
        final name = p.basenameWithoutExtension(path);
        final extension = p.extension(path);
        var target = File(p.join(folder, '$name-cut$extension'));
        for (var i = 2; target.existsSync(); i++) {
          target = File(p.join(folder, '$name-cut ($i)$extension'));
        }
        target.writeAsBytesSync(bytes, flush: true);
        return target.path;
      }

      try {
        return write(p.dirname(path));
      } on FileSystemException {
        Directory(fallback).createSync(recursive: true);
        return write(fallback);
      }
    });

Uint8List _cut(String path, CutPlan plan) {
  final bytes = File(path).readAsBytesSync();
  return p.extension(path).toLowerCase() == '.mp3'
      ? cutMp3(bytes, plan)
      : cutMp4(bytes, plan);
}
