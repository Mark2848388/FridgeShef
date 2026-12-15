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

/// Подбор изображения через Openverse: показываем только найденные фотографии с подходящей лицензией
/// и достаточным совпадением названия/тегов; если совпадения нет, виджет показывает заглушку.
class Media {
  static const _headers = {
    'User-Agent': 'FridgeChef/5.0 (recipe image lookup)',
    'Accept': 'application/json',
  };
  static const imageHeaders = {'User-Agent': 'FridgeChef/5.0 (recipe images)'};
  static final Map<String, Future<DishPhoto?>> _cache = {};

  static Future<DishPhoto?> photo(String dish, {String? dishEn}) {
    final key = '${dish.toLowerCase().trim()}|${(dishEn ?? '').toLowerCase().trim()}';
    return _cache.putIfAbsent(key, () => _safe(key, dish, dishEn));
  }

  static Future<DishPhoto?> _safe(String key, String dish, String? en) async {
    try {
      final queries = <String>[dish, if (en != null && en.trim().isNotEmpty) en];
      for (final q in queries) {
        final open = await _openverse(q);
        if (open != null) return open;
      }
      return null;
    } catch (_) {
      _cache.remove(key);
      return null;
    }
  }

  static String _norm(String s) => s.toLowerCase()
      .replaceAll(RegExp(r'[^а-яёa-z0-9 ]', caseSensitive: false), ' ')
      .replaceAll(RegExp(r'\s+'), ' ').trim();

  static Future<DishPhoto?> _openverse(String q) async {
    final uri = Uri.https('api.openverse.org', '/v1/images/', {
      'q': '$q food dish',
      'page_size': '20',
      'license_type': 'commercial',
      'license': 'cc0,by,by-sa,by-nd,pdm',
      'filter_dead': 'true',
      'mature': 'false',
    });
    final res = await http.get(uri, headers: _headers).timeout(const Duration(seconds: 12));
    if (res.statusCode != 200) return null;
    final root = jsonDecode(utf8.decode(res.bodyBytes));
    final results = root is Map ? root['results'] : null;
    if (results is! List) return null;
    final wanted = _norm(q);
    final wantedWords = wanted.split(' ').where((w) => w.length > 2).toSet();
    Map? best;
    double bestScore = 0;
    for (final raw in results.whereType<Map>()) {
      final title = _norm('${raw['title'] ?? ''}');
      final tags = raw['tags'] is List
          ? (raw['tags'] as List).map((t) => t is Map ? '${t['name'] ?? ''}' : '').join(' ')
          : '';
      final searchable = '$title ${_norm(tags)}';
      final words = searchable.split(' ').where((w) => w.length > 2).toSet();
      if (words.isEmpty || wantedWords.isEmpty) continue;
      final overlap = wantedWords.intersection(words).length / wantedWords.length;
      final score = (title == wanted ? 1.0 : 0.0) + overlap;
      if (score > bestScore) { bestScore = score; best = raw; }
    }
    // Avoid showing a generic food photo when it has no meaningful match.
    if (best == null || bestScore < 0.35) return null;
    final image = '${best['url'] ?? best['thumbnail'] ?? ''}';
    if (!image.startsWith('https://')) return null;
    final title = '${best['title'] ?? q}'.trim();
    final creator = '${best['creator'] ?? 'автор не указан'}'.trim();
    final license = '${best['license'] ?? 'лицензия не указана'}'.trim();
    final attribution = '${best['attribution'] ?? 'Openverse · $creator · $license'}'.trim();
    return DishPhoto(image, title.isEmpty ? q : title, attribution.isEmpty ? 'Openverse · $creator · $license' : attribution);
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
