// Phalène Music, a music player.
// Copyright (C) 2026 Lepidopterae1201
// SPDX-License-Identifier: GPL-3.0-only
//
// This program is free software: you can redistribute it and/or modify it
// under the terms of the GNU General Public License version 3 as published by
// the Free Software Foundation. It is distributed WITHOUT ANY WARRANTY; see
// the file LICENSE for the details.

import 'dart:async';

import 'package:retro_phalene/i18n.dart';

/// Tests read French, whatever the language of the machine.
Future<void> testExecutable(FutureOr<void> Function() main) async {
  chosenLanguage = 'fr';
  await main();
}
