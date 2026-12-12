import 'dart:convert';
import 'package:http/http.dart' as http;
import 'store.dart';

class AiException implements Exception {
  final String message;
  AiException(this.message);
  @override
  String toString() => message;
}

class Ai {
  /// Кандидаты URL. Для OpenAI-совместимого прокси (Groq и т.п.) пробуем типичные пути.
  static List<String> _urls() {
    var ep = Store.endpoint.trim();
    if (Store.provider == 'anthropic') {
      return [ep.isEmpty ? 'https://api.anthropic.com/v1/messages' : ep];
    }
    while (ep.endsWith('/')) {
      ep = ep.substring(0, ep.length - 1);
    }
    if (ep.contains('/chat/completions')) return [ep];
    final list = [
      '$ep/openai/v1/chat/completions',
      '$ep/v1/chat/completions',
      '$ep/chat/completions',
      ep,
    ];
    final w = Store.workingUrl;
    if (w.isNotEmpty && list.contains(w)) {
      list.remove(w);
      list.insert(0, w);
    }
    return list;
  }

  static Future<String> _call(String prompt, String system,
      {String? imageB64, int maxTokens = 4000}) async {
    final anthropic = Store.provider == 'anthropic';
    final key = Store.apiKey.trim();
    if (anthropic && key.isEmpty) {
      throw AiException('Укажи API-ключ Anthropic в Настройках.');
    }
    final model = imageB64 != null ? Store.visionModel : Store.model;
    final headers = <String, String>{'content-type': 'application/json'};
    late final Map<String, dynamic> body;

    if (anthropic) {
      headers['x-api-key'] = key;
      headers['anthropic-version'] = '2023-06-01';
      body = {
        'model': model,
        'max_tokens': maxTokens,
        'system': system,
        'messages': [
          {
            'role': 'user',
            'content': [
              if (imageB64 != null)
                {
                  'type': 'image',
                  'source': {'type': 'base64', 'media_type': 'image/jpeg', 'data': imageB64}
                },
              {'type': 'text', 'text': prompt},
            ]
          }
        ],
      };
    } else {
      if (key.isNotEmpty) headers['authorization'] = 'Bearer $key';
      body = {
        'model': model,
        'max_tokens': maxTokens,
        'temperature': 0.4,
        if (model.contains('gpt-oss')) 'reasoning_effort': 'low',
        'messages': [
          {'role': 'system', 'content': system},
          {
            'role': 'user',
            'content': imageB64 == null
                ? prompt
                : [
                    {'type': 'text', 'text': prompt},
                    {
                      'type': 'image_url',
                      'image_url': {'url': 'data:image/jpeg;base64,$imageB64'}
                    },
                  ]
          }
        ],
      };
    }

    http.Response? res;
    String? usedUrl;
    for (final u in _urls()) {
      usedUrl = u;
      res = await http
          .post(Uri.parse(u), headers: headers, body: jsonEncode(body))
          .timeout(const Duration(seconds: 90));
      if (res.statusCode != 404 && res.statusCode != 405) break;
    }
    final r = res!;
    final text = utf8.decode(r.bodyBytes);
    if (r.statusCode != 200) {
      throw AiException('Ошибка ${r.statusCode} ($usedUrl): $text');
    }
    if (!anthropic) Store.workingUrl = usedUrl!;
    final data = jsonDecode(text);
    if (anthropic) {
      return (data['content'] as List)
          .where((b) => b['type'] == 'text')
          .map((b) => b['text'])
          .join('\n');
    }
    try {
      return data['choices'][0]['message']['content'].toString();
    } catch (_) {
      throw AiException('Неожиданный формат ответа: $text');
    }
  }

  /// Проверка соединения из Настроек
  static Future<String> ping() =>
      _call('Ответь одним словом: ок', 'Ты — тест соединения.', maxTokens: 300);

  static dynamic _json(String t) {
    var s = t.replaceAll(RegExp(r'```json|```'), '').trim();
    final a = s.indexOf(RegExp(r'[\[{]'));
    final b = s.lastIndexOf(RegExp(r'[\]}]'));
    if (a < 0 || b < a) throw AiException('Не удалось разобрать ответ ИИ.');
    return jsonDecode(s.substring(a, b + 1));
  }

  static const _sys = 'Ты — шеф-повар и диетолог в приложении FridgeChef. '
      'Отвечай по-русски. Верни ТОЛЬКО валидный JSON без пояснений и markdown.';

  static List<Product> _parseProducts(String text) {
    final list = _json(text) as List;
    return list.map((e) {
      final d = (e['days_left'] is num) ? (e['days_left'] as num).toInt() : null;
      return Product(
        e['name'].toString(),
        qty: (e['qty'] ?? '').toString(),
        expires: d == null ? null : DateTime.now().add(Duration(days: d)),
      );
    }).toList();
  }

  /// Список продуктов текстом -> продукты со сроками годности
  static Future<List<Product>> parseList(String raw) async {
    final text = await _call(
        'Вот список продуктов в холодильнике: $raw\n'
        'Разбери его: для каждого продукта выдели название, количество (qty) и '
        'оцени, сколько дней он ещё продержится в холодильнике (days_left). '
        'Формат: [{"name":"молоко","qty":"1 л","days_left":4}]',
        _sys);
    return _parseProducts(text);
  }

  /// Что приготовить
  static Future<List<Map<String, dynamic>>> recipes(List<Product> items) async {
    final inv = items
        .map((p) => '${p.name} ${p.qty} (осталось дней: ${p.daysLeft ?? "?"})')
        .join('; ');
    final text = await _call(
        'Продукты: $inv.\n'
            'Что я обычно готовил: ${Store.history.isEmpty ? "нет данных" : Store.history.join(", ")}.\n'
            'Предложи 5 блюд. В первую очередь используй продукты, у которых '
            'заканчивается срок. Учитывай мои вкусы по истории. '
            'Формат: [{"title":"","time_min":20,"uses":["..."],"buy":["чего не хватает"],"steps":["..."]}]',
        _sys);
    return List<Map<String, dynamic>>.from(_json(text) as List);
  }

  /// Рацион + список покупок с ценами
  static Future<Map<String, dynamic>> plan(
      {required int days, required int people, required String budget}) async {
    final inv = Store.loadProducts().map((p) => '${p.name} ${p.qty}').join('; ');
    final text = await _call(
        'Составь рацион на $days дн. для $people чел. '
        '(завтрак, обед, ужин). Город: ${Store.city.isEmpty ? "не указан" : Store.city}. '
        'Магазины: ${Store.shop}. Бюджет: ${budget.isEmpty ? "не ограничен" : "$budget руб."}.\n'
        'Уже есть дома: ${inv.isEmpty ? "ничего" : inv}.\n'
        'Любимые блюда: ${Store.history.join(", ")}.\n'
        'Список покупок — только то, чего нет дома, с ПРИМЕРНЫМИ ценами в рублях '
        'для указанного города и магазина (store: где выгоднее взять). '
        'Формат: {"days":[{"day":"День 1","meals":[{"type":"Завтрак","dish":""}]}],'
        '"shopping":[{"item":"","qty":"","price":0,"store":""}],"total":0}',
        _sys,
        maxTokens: 6000);
    return Map<String, dynamic>.from(_json(text) as Map);
  }
}
