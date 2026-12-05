import 'package:shared_preferences/shared_preferences.dart';

const _size = 10;

/// [history] with [query] in front, without duplicates.
List<String> remember(List<String> history, String query) {
  final added = query.trim();
  if (added.length < 2) return history;
  return [
    added,
    ...history.where((past) => past.toLowerCase() != added.toLowerCase()),
  ].take(_size).toList();
}

/// Recent searches, newest first.
class SearchHistory {
  SearchHistory(this._preferences);

  static const _key = 'search_history';
  final SharedPreferences _preferences;

  List<String> get all => _preferences.getStringList(_key) ?? [];

  void add(String query) =>
      _preferences.setStringList(_key, remember(all, query));

  void remove(String query) => _preferences.setStringList(
    _key,
    all.where((past) => past != query).toList(),
  );

  void clear() => _preferences.remove(_key);
}
