// Phalène Music, a music player.
// Copyright (C) 2026 Lepidopterae1201
// SPDX-License-Identifier: GPL-3.0-only
//
// This program is free software: you can redistribute it and/or modify it
// under the terms of the GNU General Public License version 3 as published by
// the Free Software Foundation. It is distributed WITHOUT ANY WARRANTY; see
// the file LICENSE for the details.

import 'dart:math';
import 'dart:typed_data';

/// The loudest sample of each slice, between 0 and 1, from a file written by
/// just_waveform. Read here: its own reader starts at the wrong byte.
List<double> parsePeaks(Uint8List file) {
  const header = 20;
  if (file.length < header) return [];
  final view = ByteData.sublistView(file);
  final bytes = view.getUint32(4, Endian.little) & 1 != 0;
  final width = bytes ? 1 : 2;
  final count = min(
    view.getUint32(16, Endian.little),
    (file.length - header) ~/ (2 * width),
  );
  int sample(int i) => bytes
      ? view.getInt8(header + i)
      : view.getInt16(header + i * 2, Endian.little);
  return [
    for (var i = 0; i < count; i++)
      max(sample(2 * i).abs(), sample(2 * i + 1).abs()) / (bytes ? 128 : 32768),
  ];
}
