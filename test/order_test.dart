import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:retro_phalene/player/order.dart';

void main() {
  final queue = ['a', 'b', 'c', 'd', 'e'];

  test('shuffling puts the current song first and keeps all of them', () {
    final mixed = shuffled(queue, 2, Random(1));
    expect(mixed.first, 'c');
    expect(mixed.toSet(), queue.toSet());
    expect(mixed.length, queue.length);
    expect(queue, ['a', 'b', 'c', 'd', 'e']);
  });

  test('unshuffling restores the order, additions at the end', () {
    expect(unshuffled(['c', 'x', 'a', 'b'], queue, (s) => s), [
      'a',
      'b',
      'c',
      'x',
    ]);
  });
}
