import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:retro_phalene/i18n.dart';
import 'package:retro_phalene/i18n_en.dart';

void main() {
  test('every text asked for has an English version', () {
    final missing = <String>[];
    // One or several adjacent literals, right after `tr(`.
    final call = RegExp(r"\btr\(\s*((?:'(?:\\.|[^'\\])*'\s*)+)[,)]");
    final literal = RegExp(r"'((?:\\.|[^'\\])*)'");
    for (final file in Directory('lib').listSync(recursive: true)) {
      if (file is! File || !file.path.endsWith('.dart')) continue;
      for (final found in call.allMatches(file.readAsStringSync())) {
        final text = literal
            .allMatches(found[1]!)
            .map((m) => m[1]!)
            .join()
            .replaceAll(r'\n', '\n')
            .replaceAll(r"\'", "'");
        if (!englishTexts.containsKey(text)) missing.add(text);
      }
    }
    expect(missing, isEmpty);
  });

  test('the chosen language wins over the system one', () {
    chooseLanguage('fr');
    expect(tr('{0} titres', [3]), '3 titres');
    chooseLanguage('en');
    expect(tr('{0} titres', [3]), '3 songs');
    chooseLanguage('fr');
  });
}
