import 'dart:async';

import 'package:retro_phalene/i18n.dart';

/// Tests read French, whatever the language of the machine.
Future<void> testExecutable(FutureOr<void> Function() main) async {
  chosenLanguage = 'fr';
  await main();
}
