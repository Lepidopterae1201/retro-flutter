/// French is written in the code; English is looked up from it.
library;

import 'package:flutter/foundation.dart';

import 'i18n_en.dart';

const languageKey = 'language';

/// What the user chose: `fr`, `en`, or null to follow the system.
String? chosenLanguage;

/// Tells the interface to show itself again.
final language = ValueNotifier<int>(0);

void chooseLanguage(String? code) {
  chosenLanguage = code;
  language.value++;
}

bool get english =>
    (chosenLanguage ?? PlatformDispatcher.instance.locale.languageCode) != 'fr';

/// [french] in the language shown, with `{0}`, `{1}`… replaced by [values].
String tr(String french, [List<Object?> values = const []]) {
  var text = english ? englishTexts[french] ?? french : french;
  for (var i = 0; i < values.length; i++) {
    text = text.replaceAll('{$i}', '${values[i]}');
  }
  return text;
}
