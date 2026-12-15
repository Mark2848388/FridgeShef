import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'notify.dart';

class Product {
  String name;
  String qty;
  DateTime? expires;
  DateTime? purchasedAt;
  String? barcode;
  String? brand;
  String? imageUrl;
  String? productUrl;
  String? source;
  Product(this.name, {this.qty = '', this.expires, DateTime? purchasedAt,
    this.barcode, this.brand, this.imageUrl, this.productUrl, this.source})
      : purchasedAt = purchasedAt ?? DateTime.now();

  /// Сколько календарных дней осталось (0 — сегодня, отрицательное — просрочено).
  int? get daysLeft {
    final e = expires;
    if (e == null) return null;
    final n = DateTime.now();
    return DateTime.utc(e.year, e.month, e.day).difference(DateTime.utc(n.year, n.month, n.day)).inDays;
  }

  Map<String, dynamic> toJson() =>
      {'name': name, 'qty': qty, 'expires': expires?.toIso8601String(),
       'purchasedAt': purchasedAt?.toIso8601String(),
       'barcode': barcode, 'brand': brand, 'imageUrl': imageUrl,
       'productUrl': productUrl, 'source': source};

  factory Product.fromJson(Map<String, dynamic> j) {
    final product = Product(
      j['name'] as String,
      qty: (j['qty'] ?? '') as String,
      expires: j['expires'] == null ? null : DateTime.tryParse(j['expires']),
      barcode: j['barcode']?.toString(),
      brand: j['brand']?.toString(),
      imageUrl: j['imageUrl']?.toString(),
      productUrl: j['productUrl']?.toString(),
      source: j['source']?.toString(),
    );
    // Old local records have no purchase date; don't fabricate one during migration.
    product.purchasedAt = j['purchasedAt'] == null
        ? null : DateTime.tryParse(j['purchasedAt'].toString());
    return product;
  }
}

class Store {
  static late SharedPreferences _p;
  static Future<void> init() async => _p = await SharedPreferences.getInstance();

  // ── ИИ: настройки зашиты в приложение (прокси на Cloudflare Worker → Groq) ──
  static const defaultProxy = 'https://throbbing-grass-315c.claudebote8.workers.dev/';
  static const endpoint = defaultProxy;
  static const apiKey = '';
  static const model = 'openai/gpt-oss-120b';
  static String get workingUrl => _p.getString('workingUrl') ?? '';
  static set workingUrl(String v) => _p.setString('workingUrl', v);

  // ── пользовательские настройки ──
  static String get city => _p.getString('city') ?? '';
  static set city(String v) => _p.setString('city', v);
  static String get shop => _p.getString('shop') ?? 'Все магазины';
  static set shop(String v) => _p.setString('shop', v);
  static bool get notify => _p.getBool('notify') ?? true;
  static set notify(bool v) => _p.setBool('notify', v);
  static String get dislikes => _p.getString('dislikes') ?? '';
  static set dislikes(String v) => _p.setString('dislikes', v);
  static int get people => _p.getInt('people') ?? 2;
  static set people(int v) => _p.setInt('people', v);
  static String get themeMode => _p.getString('themeMode') ?? 'system';
  static set themeMode(String v) => _p.setString('themeMode', v);

  // ── продукты ──
  static List<Product> loadProducts() {
    final raw = _p.getString('products');
    if (raw == null) return [];
    try {
      return (jsonDecode(raw) as List)
          .map((e) => Product.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    } catch (_) {
      return [];
    }
  }

  static void saveProducts(List<Product> list) {
    list.sort((a, b) => (a.expires ?? DateTime(2100)).compareTo(b.expires ?? DateTime(2100)));
    _p.setString('products', jsonEncode(list.map((e) => e.toJson()).toList()));
    Notify.reschedule(list);
  }

  // ── история приготовленного ──
  static List<String> get history => _p.getStringList('history') ?? [];
  static void addHistory(String dish) {
    final h = history..add(dish);
    _p.setStringList('history', h.length > 40 ? h.sublist(h.length - 40) : h);
  }

  // ── чат с шефом ──
  /// Один вопрос раз в столько секунд.
  static const chatCooldown = 0;
  static int get lastChatAt => _p.getInt('lastChatAt') ?? 0;
  static set lastChatAt(int v) => _p.setInt('lastChatAt', v);

  static List<Map<String, dynamic>> get chat => _list('chat');
  static void saveChat(List<Map<String, dynamic>> v) =>
      _saveList('chat', v.length > 30 ? v.sublist(v.length - 30) : v);

  // ── общие помощники для списков словарей ──
  static List<Map<String, dynamic>> _list(String key) {
    final raw = _p.getString(key);
    if (raw == null) return [];
    try {
      return (jsonDecode(raw) as List).map((e) => Map<String, dynamic>.from(e)).toList();
    } catch (_) {
      return [];
    }
  }

  static void _saveList(String key, List<Map<String, dynamic>> v) =>
      _p.setString(key, jsonEncode(v));

  // ── список покупок ──
  static List<Map<String, dynamic>> get shopping => _list('shopping');
  static void saveShopping(List<Map<String, dynamic>> v) => _saveList('shopping', v);

  /// Добавляет позиции, пропуская уже существующие по названию. Возвращает, сколько добавлено.
  static int addShopping(List<Map<String, dynamic>> add) {
    final cur = shopping;
    String key(Map<String, dynamic> e) {
      final barcode = (e['barcode'] ?? '').toString().trim();
      if (barcode.isNotEmpty) return 'barcode:$barcode';
      return '${(e['item'] ?? '').toString().trim().toLowerCase()}|${(e['brand'] ?? '').toString().trim().toLowerCase()}';
    }
    final names = cur.map(key).toSet();
    var n = 0;
    for (final a in add) {
      final name = a['item'].toString().trim();
      if (name.isEmpty || names.contains(key(a))) continue;
      names.add(key(a));
      cur.add({
        ...a,
        'item': name,
        'qty': a['qty'] ?? '',
        'price': a['price'],
        'done': a['done'] == true,
      });
      n++;
    }
    saveShopping(cur);
    return n;
  }

  // ── избранные рецепты ──
  static List<Map<String, dynamic>> get favorites => _list('favorites');
  static bool isFavorite(String title) => favorites.any((e) => e['title'] == title);
  static void toggleFavorite(Map<String, dynamic> recipe) {
    final cur = favorites;
    final i = cur.indexWhere((e) => e['title'] == recipe['title']);
    if (i >= 0) {
      cur.removeAt(i);
    } else {
      cur.insert(0, recipe);
    }
    _saveList('favorites', cur);
  }

  // ── локальный кеш каталогов и цен ──
  static Map<String, dynamic>? cachedMap(String key) {
    final raw = _p.getString('cache:$key');
    if (raw == null) return null;
    try { return Map<String, dynamic>.from(jsonDecode(raw)); } catch (_) { return null; }
  }
  static void saveCachedMap(String key, Map<String, dynamic> value) =>
      _p.setString('cache:$key', jsonEncode(value));
  static List<Map<String, dynamic>> cachedList(String key) {
    final raw = _p.getString('cache:$key');
    if (raw == null) return [];
    try { return (jsonDecode(raw) as List).map((e) => Map<String, dynamic>.from(e)).toList(); }
    catch (_) { return []; }
  }
  static void saveCachedList(String key, List<Map<String, dynamic>> value) =>
      _p.setString('cache:$key', jsonEncode(value));

  // ── история сканирований ──
  static List<Map<String, dynamic>> get scanHistory => _list('scanHistory');
  static void addScanHistory(Map<String, dynamic> item) {
    final h = scanHistory;
    h.insert(0, {...item, 'scannedAt': DateTime.now().toIso8601String()});
    _saveList('scanHistory', h.take(100).toList());
  }

  // ── последний рацион ──
  static Map<String, dynamic>? get plan {
    final raw = _p.getString('plan');
    if (raw == null) return null;
    try {
      return Map<String, dynamic>.from(jsonDecode(raw));
    } catch (_) {
      return null;
    }
  }

  // ── рецепт дня и отметки ингредиентов ──
  static Map<String, dynamic>? get dailyRecipe {
    final raw = _p.getString('dailyRecipe');
    if (raw == null) return null;
    try { return Map<String, dynamic>.from(jsonDecode(raw)); } catch (_) { return null; }
  }
  static String get dailyRecipeDate => _p.getString('dailyRecipeDate') ?? '';
  static void saveDailyRecipe(Map<String, dynamic> recipe, String date) {
    _p.setString('dailyRecipe', jsonEncode(recipe));
    _p.setString('dailyRecipeDate', date);
  }
  static Map<String, bool> recipeChecks(String title) {
    final all = _list('recipeChecks');
    Map<String, dynamic>? row;
    for (final item in all) { if (item['title'] == title) { row = item; break; } }
    if (row == null || row['checks'] is! Map) return {};
    return (row['checks'] as Map).map((k, v) => MapEntry(k.toString(), v == true));
  }
  static void setRecipeCheck(String title, String key, bool checked) {
    final all = _list('recipeChecks');
    final i = all.indexWhere((e) => e['title'] == title);
    final row = i >= 0 ? all[i] : <String, dynamic>{'title': title, 'checks': <String, bool>{}};
    final checks = row['checks'] is Map
        ? Map<String, dynamic>.from(row['checks'] as Map) : <String, dynamic>{};
    checks[key] = checked;
    row['checks'] = checks;
    if (i >= 0) { all[i] = row; } else { all.insert(0, row); }
    _saveList('recipeChecks', all.take(50).toList());
  }

  static void savePlan(Map<String, dynamic> v) => _p.setString('plan', jsonEncode(v));

  // Дополнительные инструменты FridgeChef 4.0 — сохраняются локально и доступны офлайн.
  static List<Map<String, dynamic>> get nutrition => _list('nutrition');
  static void saveNutrition(List<Map<String, dynamic>> v) => _saveList('nutrition', v);
  static List<Map<String, dynamic>> get expenses => _list('expenses');
  static void saveExpenses(List<Map<String, dynamic>> v) => _saveList('expenses', v);
  static List<String> get collections => _p.getStringList('collections') ?? [];
  static void saveCollections(List<String> v) => _p.setStringList('collections', v);

}
