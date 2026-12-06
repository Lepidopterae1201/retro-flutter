// Phalène Music, a music player.
// Copyright (C) 2026 Lepidopterae1201
// SPDX-License-Identifier: GPL-3.0-only
//
// This program is free software: you can redistribute it and/or modify it
// under the terms of the GNU General Public License version 3 as published by
// the Free Software Foundation. It is distributed WITHOUT ANY WARRANTY; see
// the file LICENSE for the details.

import 'dart:io';

import 'package:flutter/services.dart';

const _channel = MethodChannel('retro_phalene/files');

/// Android asks the user before files of other applications are changed.
/// False when refused.
Future<bool> allowWrite(List<String> paths) async {
  if (!Platform.isAndroid || paths.isEmpty) return true;
  return await _channel.invokeMethod<bool>('allowWrite', paths) ?? false;
}
