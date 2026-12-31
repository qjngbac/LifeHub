import 'package:shared_preferences/shared_preferences.dart';

class SearchHistoryPreferences {
  SearchHistoryPreferences(this._preferences);

  static const storageKey = 'lifehub.search.history';
  static const maxItems = 12;

  final SharedPreferences _preferences;

  List<String> load() {
    final stored = _preferences.getStringList(storageKey) ?? const <String>[];
    final result = <String>[];
    for (final raw in stored) {
      final term = raw.trim();
      if (term.isNotEmpty && !result.contains(term)) {
        result.add(term);
      }
      if (result.length >= maxItems) break;
    }
    return result;
  }

  Future<List<String>> add(String query) async {
    final term = query.trim();
    if (term.isEmpty) return load();
    final next = <String>[
      term,
      ...load().where((item) => item.toLowerCase() != term.toLowerCase()),
    ].take(maxItems).toList();
    await _preferences.setStringList(storageKey, next);
    return next;
  }

  Future<List<String>> remove(String query) async {
    final next = load().where((item) => item != query).toList();
    if (next.isEmpty) {
      await _preferences.remove(storageKey);
    } else {
      await _preferences.setStringList(storageKey, next);
    }
    return next;
  }

  Future<List<String>> clear() async {
    await _preferences.remove(storageKey);
    return const <String>[];
  }
}
