import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:retro_phalene/lyrics/store.dart';

void main() {
  test(
    'the offset is kept per song, follows renames and ends with the lyrics',
    () {
      final dir = Directory.systemTemp.createTempSync('lyrics');
      addTearDown(() => dir.deleteSync(recursive: true));
      final store = LyricsStore(dir);
      expect(store.offset('A', 'B'), 0);
      store.setOffset('A', 'B', -1500);
      expect(store.offset('A', 'B'), -1500);
      store.renamed('A', 'B', 'C', 'D');
      expect(store.offset('C', 'D'), -1500);
      expect(store.offset('A', 'B'), 0);
      // New lyrics come with their own timing.
      store.save('C', 'D', '[00:01.00] x');
      expect(store.offset('C', 'D'), 0);
      store.setOffset('C', 'D', 300);
      store.setOffset('C', 'D', 0);
      expect(store.offset('C', 'D'), 0);
    },
  );
}
