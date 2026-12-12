import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';
import 'ai.dart';

class DishPhoto {
  final String url;
  final String title;
  final String source;
  DishPhoto(this.url, this.title, this.source);
}

/// Фото блюда из Википедии (без ключей и регистрации) и ссылки на поиск видео/фото.
class Media {
  static const _headers = {
    'User-Agent': 'FridgeChef/1.4 (Flutter app; recipes)',
    'Accept': 'application/json',
  };
  static const imageHeaders = {'User-Agent': 'FridgeChef/1.4 (Flutter app; recipes)'};

  static final Map<String, Future<DishPhoto?>> _cache = {};

  /// Ищет фото блюда: сначала в русской Википедии, потом в английской.
  static Future<DishPhoto?> photo(String dish, {String? dishEn}) {
    final key = '${dish.toLowerCase().trim()}|${(dishEn ?? '').toLowerCase().trim()}';
    return _cache.putIfAbsent(key, () => _safe(key, dish, dishEn));
  }

  static Future<DishPhoto?> _safe(String key, String dish, String? en) async {
    try {
      var r = await _wiki('ru', dish);
      if (r == null && en != null && en.trim().isNotEmpty) r = await _wiki('en', en);
      return r;
    } catch (_) {
      _cache.remove(key); // сеть мигнула — в следующий раз попробуем снова
      return null;
    }
  }

  static Future<DishPhoto?> _wiki(String lang, String q) async {
    final uri = Uri.https('$lang.wikipedia.org', '/w/api.php', {
      'action': 'query',
      'format': 'json',
      'generator': 'search',
      'gsrsearch': q,
      'gsrlimit': '5',
      'prop': 'pageimages',
      'piprop': 'thumbnail',
      'pithumbsize': '800',
      'pilimit': '5',
    });
    final res = await http.get(uri, headers: _headers).timeout(const Duration(seconds: 12));
    if (res.statusCode != 200) return null;
    final data = jsonDecode(utf8.decode(res.bodyBytes));
    final query = data is Map ? data['query'] : null;
    final pages = query is Map ? query['pages'] : null;
    if (pages is! Map) return null;

    final list = pages.values.whereType<Map>().toList()
      ..sort((a, b) => toNum(a['index']).compareTo(toNum(b['index'])));
    for (final p in list) {
      final t = p['thumbnail'];
      if (t is Map && t['source'] != null) {
        return DishPhoto(t['source'].toString(), (p['title'] ?? q).toString(), '$lang.wikipedia.org');
      }
    }
    return null;
  }

  // ── ссылки: открываются в браузере или приложении ──
  static Uri youtube(String q) =>
      Uri.https('www.youtube.com', '/results', {'search_query': '$q рецепт'});
  static Uri rutube(String q) =>
      Uri.https('rutube.ru', '/search/', {'query': '$q рецепт'});
  static Uri images(String q) =>
      Uri.https('yandex.ru', '/images/search', {'text': '$q блюдо'});

  static Future<bool> open(Uri u) async {
    try {
      return await launchUrl(u, mode: LaunchMode.externalApplication);
    } catch (_) {
      return false;
    }
  }
}
