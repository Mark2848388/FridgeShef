import 'dart:convert';
import 'package:http/http.dart' as http;

/// Imports Recipe schema.org JSON-LD from a public recipe page.
class RecipeImport {
  static Future<Map<String, dynamic>> fromUrl(String rawUrl) async {
    final uri = Uri.tryParse(rawUrl.trim());
    if (uri == null || !uri.hasScheme || !['http', 'https'].contains(uri.scheme)) {
      throw Exception('Введи полную ссылку, начинающуюся с https://');
    }
    final response = await http.get(uri, headers: {
      'User-Agent': 'Mozilla/5.0 (compatible; FridgeChef/5.0; recipe importer)',
      'Accept': 'text/html,application/xhtml+xml',
    }).timeout(const Duration(seconds: 18));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('Сайт вернул HTTP ${response.statusCode}');
    }
    final html = utf8.decode(response.bodyBytes, allowMalformed: true);
    final scripts = RegExp(r"""<script[^>]*type=[\"']application/ld\+json[\"'][^>]*>(.*?)</script>""",
      caseSensitive: false, dotAll: true).allMatches(html);
    for (final script in scripts) {
      final body = _decodeEntities(script.group(1) ?? '').trim();
      try {
        final decoded = jsonDecode(body);
        final recipe = _findRecipe(decoded);
        if (recipe != null) return _convert(recipe, uri.toString());
      } catch (_) {
        // Some sites include multiple JSON-LD blocks or non-JSON script content.
      }
    }
    throw Exception('На этой странице не найден структурированный рецепт. Попробуй другую ссылку.');
  }

  static Map<String, dynamic>? _findRecipe(dynamic value) {
    if (value is List) {
      for (final item in value) { final found = _findRecipe(item); if (found != null) return found; }
    }
    if (value is! Map) return null;
    final type = value['@type'];
    final types = type is List ? type.map((e) => '$e').toList() : ['$type'];
    if (types.any((e) => e.toLowerCase().contains('recipe'))) return Map<String, dynamic>.from(value);
    for (final key in ['@graph', 'mainEntity', 'itemListElement']) {
      final found = _findRecipe(value[key]);
      if (found != null) return found;
    }
    return null;
  }

  static Map<String, dynamic> _convert(Map<String, dynamic> r, String source) {
    final name = '${r['name'] ?? ''}'.trim();
    if (name.isEmpty) throw Exception('В найденном рецепте нет названия.');
    final rawIngredients = r['recipeIngredient'];
    final ingredients = rawIngredients is List ? rawIngredients.map((e) {
      final text = '$e'.trim();
      final match = RegExp(r'^(.+?)\s+((?:\d+[.,]?\d*\s*)?(?:г|гр|кг|мл|л|шт|ст\. л\.|ч\. л\.).*)$', caseSensitive: false).firstMatch(text);
      return {'name': match?.group(1)?.trim() ?? text, 'qty': match?.group(2)?.trim() ?? '', 'have': false};
    }).toList() : <Map<String, dynamic>>[];
    final steps = <String>[];
    void addStep(dynamic v) {
      if (v is String && v.trim().isNotEmpty) steps.add(v.trim());
      else if (v is Map) {
        final text = '${v['text'] ?? v['name'] ?? ''}'.trim();
        if (text.isNotEmpty) steps.add(text);
        final nested = v['itemListElement'];
        if (nested is List) for (final e in nested) { if (e is Map) addStep(e); else if (e is String) addStep(e); }
      } else if (v is List) { for (final e in v) { addStep(e); } }
    }
    addStep(r['recipeInstructions']);
    final duration = '${r['totalTime'] ?? r['cookTime'] ?? ''}';
    final iso = RegExp(r'PT(?:(\d+)H)?(?:(\d+)M)?', caseSensitive: false).firstMatch(duration);
    final minutes = iso == null ? null : (int.tryParse(iso.group(1) ?? '0') ?? 0) * 60 + (int.tryParse(iso.group(2) ?? '0') ?? 0);
    final servings = int.tryParse('${r['recipeYield'] ?? ''}'.replaceAll(RegExp(r'[^0-9]'), ''));
    return {
      'title': name,
      'description': '${r['description'] ?? ''}',
      'time_min': minutes != null && minutes > 0 ? minutes : null,
      'servings': servings != null && servings > 0 ? servings : 2,
      'difficulty': 'Импортированный',
      'ingredients': ingredients,
      'steps': steps,
      'source_url': source,
      'tip': 'Рецепт импортирован с сайта. Проверь количество ингредиентов и шаги перед приготовлением.',
    };
  }

  static String _decodeEntities(String s) => s
      .replaceAll('&quot;', '"').replaceAll('&#39;', "'")
      .replaceAll('&amp;', '&').replaceAll('&lt;', '<').replaceAll('&gt;', '>');
}
