import 'dart:math';

/// The queue rearranged for shuffle: the current song first, the others mixed.
List<T> shuffled<T>(List<T> items, int current, [Random? random]) => [
  items[current],
  ...[...items]
    ..removeAt(current)
    ..shuffle(random),
];

/// Back to the [original] order. Songs added since stay at the end.
List<T> unshuffled<T>(
  List<T> items,
  List<String> original,
  String Function(T) id,
) {
  final rank = {for (final (i, name) in original.indexed) name: i};
  final known = items.where((i) => rank.containsKey(id(i))).toList()
    ..sort((a, b) => rank[id(a)]!.compareTo(rank[id(b)]!));
  return [...known, ...items.where((i) => !rank.containsKey(id(i)))];
}
