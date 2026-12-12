import 'dart:convert';
import 'package:http/http.dart' as http;
import 'store.dart';

class AiException implements Exception {
  final String message;
  AiException(this.message);
  @override
  String toString() => message;
}

/// Превращает "1 250 ₽", 120, "99,5" в число.
num toNum(dynamic v) {
  if (v is num) return v;
  if (v == null) return 0;
  return num.tryParse(v.toString().replaceAll(',', '.').replaceAll(RegExp(r'[^0-9.]'), '')) ?? 0;
}

class Ai {
  /// Кандидаты URL: пробуем типичные пути OpenAI-совместимого прокси.
  static List<String> _urls() {
    var ep = Store.endpoint.trim();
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

  static Future<http.Response> _post(String url, String body) => http
      .post(Uri.parse(url), headers: {'content-type': 'application/json'}, body: body)
      .timeout(const Duration(seconds: 120));

  static Future<String> _call(String prompt, String system,
      {int maxTokens = 4000, List<Map<String, String>> history = const []}) async {
    final body = jsonEncode({
      'model': Store.model,
      'max_tokens': maxTokens,
      'temperature': 0.4,
      'reasoning_effort': 'low',
      'messages': [
        {'role': 'system', 'content': system},
        ...history,
        {'role': 'user', 'content': prompt},
      ],
    });

    http.Response? res;
    String? usedUrl;
    for (final u in _urls()) {
      usedUrl = u;
      res = await _post(u, body);
      if (res.statusCode == 429) {
        // лимит запросов в минуту — ждём и пробуем ещё раз
        await Future.delayed(const Duration(seconds: 5));
        res = await _post(u, body);
      }
      if (res.statusCode != 404 && res.statusCode != 405) break;
    }
    final r = res!;
    final text = utf8.decode(r.bodyBytes);
    if (r.statusCode == 429) {
      throw AiException('Слишком много запросов. Подожди минуту и попробуй снова.');
    }
    if (r.statusCode != 200) {
      throw AiException('Ошибка ${r.statusCode} ($usedUrl): $text');
    }
    Store.workingUrl = usedUrl!;
    try {
      final data = jsonDecode(text);
      return data['choices'][0]['message']['content'].toString();
    } catch (_) {
      throw AiException('Неожиданный формат ответа: $text');
    }
  }

  static dynamic _json(String t) {
    final s = t.replaceAll(RegExp(r'```json|```'), '').trim();
    final a = s.indexOf(RegExp(r'[\[{]'));
    final b = s.lastIndexOf(RegExp(r'[\]}]'));
    if (a < 0 || b < a) throw AiException('Не удалось разобрать ответ ИИ. Попробуй ещё раз.');
    try {
      return jsonDecode(s.substring(a, b + 1));
    } catch (_) {
      throw AiException('Ответ ИИ получился неполным. Попробуй ещё раз.');
    }
  }

  static const _sys = 'Ты — опытный шеф-повар и диетолог в приложении FridgeChef. '
      'Отвечай по-русски. Верни ТОЛЬКО валидный JSON без пояснений и без markdown.';

  static const _recipeSchema =
      '{"title":"","time_min":20,"difficulty":"легко|средне|сложно","servings":2,'
      '"kcal":450,"protein":25,"fat":15,"carbs":40,'
      '"ingredients":[{"name":"молоко","qty":"200 мл","have":true}],'
      '"steps":["..."],"tip":"совет шефа"}';

  static const _recipeRules =
      'kcal, protein, fat, carbs — на ОДНУ порцию (белки, жиры, углеводы в граммах). '
      'ingredients — ВСЕ ингредиенты с точными количествами для указанного числа порций '
      '(граммы, мл, штуки, ложки); have=true, если продукт есть в холодильнике. '
      'steps — 6–10 подробных шагов: что именно резать и как, температура плиты/духовки, '
      'время, по каким признакам понять, что готово. tip — один полезный совет.';

  static String get _dislikes =>
      Store.dislikes.trim().isEmpty ? '' : 'НЕ используй и не предлагай: ${Store.dislikes.trim()}. ';

  /// Проверка соединения из Настроек
  static Future<String> ping() =>
      _call('Ответь одним словом: ок', 'Ты — тест соединения.', maxTokens: 300);

  /// Список продуктов текстом -> продукты со сроками годности
  static Future<List<Product>> parseList(String raw) async {
    final text = await _call(
        'Вот список продуктов: $raw\n'
        'Разбери его: для каждого продукта выдели название (name), количество (qty) и '
        'оцени, сколько дней он ещё продержится в холодильнике или дома (days_left). '
        'Формат: [{"name":"молоко","qty":"1 л","days_left":4}]',
        _sys);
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

  static const _modes = {
    'any': '',
    'expiring': 'Используй в первую очередь продукты, у которых срок годности заканчивается раньше всего. ',
    'quick': 'Каждое блюдо — не дольше 20 минут. ',
    'budget': 'Блюда должны быть максимально дешёвыми, из простых недорогих продуктов. ',
    'light': 'Лёгкие и полезные блюда: меньше жира и сахара, больше овощей и белка. ',
  };

  /// Подбор рецептов из продуктов
  static Future<List<Map<String, dynamic>>> recipes(List<Product> items,
      {String mode = 'any', int people = 2}) async {
    final inv = items
        .map((p) => '${p.name} ${p.qty} (осталось дней: ${p.daysLeft ?? "?"})')
        .join('; ');
    final text = await _call(
        'Продукты в холодильнике: $inv.\n'
        'Что я обычно готовил: ${Store.history.isEmpty ? "нет данных" : Store.history.join(", ")}.\n'
        '$_dislikes${_modes[mode] ?? ''}'
        'Предложи 5 разных блюд на $people порции, которые можно приготовить в основном из этих '
        'продуктов (допустимо докупить немного). Учитывай мои вкусы по истории.\n'
        '$_recipeRules\n'
        'Формат: массив из 5 объектов вида $_recipeSchema',
        _sys,
        maxTokens: 9000);
    return List<Map<String, dynamic>>.from(
        (_json(text) as List).map((e) => Map<String, dynamic>.from(e)));
  }

  /// Подробный рецепт одного блюда (из рациона)
  static Future<Map<String, dynamic>> recipeFor(String dish, int people) async {
    final inv = Store.loadProducts().map((p) => p.name).join(', ');
    final text = await _call(
        'Дай подробный рецепт блюда «$dish» на $people порции. $_dislikes'
        'Продукты, которые уже есть дома: ${inv.isEmpty ? "нет" : inv}.\n'
        '$_recipeRules\n'
        'Формат: один объект вида $_recipeSchema',
        _sys,
        maxTokens: 4000);
    return Map<String, dynamic>.from(_json(text) as Map);
  }

  static num _sum(Map<String, dynamic> plan) {
    num t = 0;
    for (final s in (plan['shopping'] as List? ?? [])) {
      if (s is Map) t += toNum(s['price']);
    }
    return t;
  }

  static Future<Map<String, dynamic>> _planOnce(String prompt) async {
    final text = await _call(prompt, _sys, maxTokens: 9000);
    return Map<String, dynamic>.from(_json(text) as Map);
  }

  /// Рацион + список покупок. Если указан бюджет — подгоняем стоимость под него.
  static Future<Map<String, dynamic>> plan(
      {required int days, required int people, required int? budget}) async {
    final inv = Store.loadProducts().map((p) => '${p.name} ${p.qty}').join('; ');
    final city = Store.city.isEmpty ? 'не указан' : Store.city;

    var budgetText = 'Бюджет не ограничен, но не расточительствуй.';
    if (budget != null && budget > 0) {
      final perDay = (budget / days / people).round();
      budgetText = 'БЮДЖЕТ НА ВЕСЬ СПИСОК ПОКУПОК: $budget ₽ (это около $perDay ₽ на человека в день). '
          'Это жёсткий лимит: сумма price по всем позициям shopping НЕ должна его превышать. '
          'Цель — потратить 85–100% бюджета: при щедром бюджете делай меню разнообразным и вкусным '
          '(рыба, мясо, сыры, фрукты, свежие овощи), при скромном — опирайся на крупы, макароны, '
          'яйца, курицу, сезонные овощи, повторяй блюда и готовь с запасом.';
    }

    final base = 'Составь рацион на $days дн. для $people чел. (завтрак, обед, ужин). '
        'Город: $city. Магазины: ${Store.shop}.\n$budgetText\n'
        '$_dislikes'
        'Уже есть дома (НЕ покупай это): ${inv.isEmpty ? "ничего" : inv}.\n'
        'Любимые блюда: ${Store.history.isEmpty ? "нет данных" : Store.history.join(", ")}.\n'
        'Список покупок — только то, чего нет дома, на ВСЕ дни, с реалистичными ценами в рублях '
        'для города $city в указанных магазинах. price — стоимость всей позиции целиком '
        '(за указанное qty), а не цена за кг. store — где выгоднее взять. kcal — калорийность '
        'блюда на одну порцию.\n'
        'Формат: {"days":[{"day":"День 1","meals":[{"type":"Завтрак","dish":"","kcal":400}]}],'
        '"shopping":[{"item":"","qty":"1 кг","price":0,"store":""}]}';

    final tries = <Map<String, dynamic>>[];
    var result = await _planOnce(base);
    tries.add(result);

    if (budget != null && budget > 0) {
      for (var i = 0; i < 2; i++) {
        final total = _sum(result);
        String? fix;
        if (total > budget) {
          fix = 'ПРЕДЫДУЩИЙ ВАРИАНТ стоил $total ₽ — это БОЛЬШЕ бюджета $budget ₽. '
              'Составь рацион ЗАНОВО строго дешевле: замени дорогие продукты на недорогие, '
              'сократи объёмы, используй крупы, макароны, яйца, курицу, сезонные овощи. '
              'Итог должен быть не больше $budget ₽.';
        } else if (total < budget * 0.6) {
          fix = 'ПРЕДЫДУЩИЙ ВАРИАНТ стоил всего $total ₽ при бюджете $budget ₽. '
              'Составь рацион ЗАНОВО разнообразнее и сытнее: добавь рыбу, мясо, сыры, фрукты. '
              'Итог должен быть в пределах $budget ₽, но не меньше ${(budget * 0.8).round()} ₽.';
        }
        if (fix == null) break;
        result = await _planOnce('$base\n$fix');
        tries.add(result);
      }
    }

    // выбираем лучший вариант: из укладывающихся в бюджет — самый близкий к нему, иначе самый дешёвый
    Map<String, dynamic> best = tries.first;
    if (budget != null && budget > 0) {
      final ok = tries.where((t) => _sum(t) <= budget).toList();
      if (ok.isNotEmpty) {
        ok.sort((a, b) => _sum(b).compareTo(_sum(a)));
        best = ok.first;
      } else {
        tries.sort((a, b) => _sum(a).compareTo(_sum(b)));
        best = tries.first;
      }
    }
    best['total'] = _sum(best);
    best['budget'] = budget;
    return best;
  }

  // ── чат с шефом ──

  static String? _str(dynamic v) {
    final s = v?.toString().trim() ?? '';
    return (s.isEmpty || s.toLowerCase() == 'null') ? null : s;
  }

  /// Если модель оборвала JSON, пробуем хотя бы вытащить текст ответа.
  static String? _salvageReply(String t) {
    final m = RegExp(r'"reply"\s*:\s*("(?:[^"\\]|\\.)*")').firstMatch(t);
    if (m == null) return null;
    try {
      return jsonDecode(m.group(1)!) as String;
    } catch (_) {
      return null;
    }
  }

  /// Вопрос шефу. history — последние реплики [{role: user|assistant, content: ...}].
  /// Возвращает {reply, dish, dish_en, recipe}.
  static Future<Map<String, dynamic>> chat(
      String question, List<Map<String, String>> history) async {
    final inv = Store.loadProducts().map((p) => p.name).take(40).join(', ');
    final sys = 'Ты — шеф-повар в приложении FridgeChef: дружелюбный, точный, без воды. '
        'Отвечай по-русски. Помогаешь только с едой, готовкой, продуктами, их хранением, '
        'кухонной техникой и питанием; на всё остальное вежливо ответь одной фразой, что '
        'помогаешь только с кухней, и предложи кулинарную тему.\n'
        '${inv.isEmpty ? "" : "Продукты у пользователя дома: $inv.\n"}'
        '$_dislikes'
        'Верни ТОЛЬКО валидный JSON без markdown-обёртки такого вида:\n'
        '{"reply":"...","dish":null,"dish_en":null,"recipe":null}\n'
        'reply — ответ простым текстом БЕЗ markdown (без **, #, таблиц), короткими абзацами. '
        'Совет или объяснение — 2–6 предложений. Если просят рецепт, в reply дай 1–2 вступительные '
        'фразы, а сам рецепт целиком положи в recipe.\n'
        'dish — общеизвестное название блюда для поиска фото и видео (например «Борщ», '
        '«Паста карбонара»), если разговор про конкретное блюдо, иначе null. dish_en — то же по-английски или null.\n'
        'recipe — объект вида $_recipeSchema, если пользователь просит рецепт или спрашивает, '
        'как приготовить блюдо; иначе null. $_recipeRules Порций 2, если пользователь не назвал другое число.';

    final text = await _call(question, sys, maxTokens: 5000, history: history);

    var reply = text.trim();
    String? dish, dishEn;
    Map<String, dynamic>? recipe;
    try {
      final m = _json(text);
      if (m is Map) {
        reply = (m['reply']?.toString() ?? '').trim();
        dish = _str(m['dish']);
        dishEn = _str(m['dish_en']);
        final rc = m['recipe'];
        if (rc is Map && rc['title'] != null && (rc['steps'] is List || rc['ingredients'] is List)) {
          recipe = Map<String, dynamic>.from(rc);
        }
      }
    } catch (_) {
      reply = _salvageReply(text) ?? reply; // не JSON — показываем ответ как есть
    }
    if (reply.isEmpty && recipe == null) {
      throw AiException('Шеф промолчал. Попробуй переформулировать вопрос.');
    }
    return {'reply': reply, 'dish': dish, 'dish_en': dishEn, 'recipe': recipe};
  }
}
