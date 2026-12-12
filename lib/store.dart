import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'notify.dart';

class Product {
  String name;
  String qty;
  DateTime? expires;
  Product(this.name, {this.qty = '', this.expires});

  /// Сколько календарных дней осталось (0 — сегодня, отрицательное — просрочено).
  int? get daysLeft {
    final e = expires;
    if (e == null) return null;
    final n = DateTime.now();
    return DateTime.utc(e.year, e.month, e.day).difference(DateTime.utc(n.year, n.month, n.day)).inDays;
  }

  Map<String, dynamic> toJson() =>
      {'name': name, 'qty': qty, 'expires': expires?.toIso8601String()};

  factory Product.fromJson(Map<String, dynamic> j) => Product(
        j['name'] as String,
        qty: (j['qty'] ?? '') as String,
        expires: j['expires'] == null ? null : DateTime.tryParse(j['expires']),
      );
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
  static String get shop => _p.getString('shop') ?? 'Пятёрочка и Магнит';
  static set shop(String v) => _p.setString('shop', v);
  static bool get notify => _p.getBool('notify') ?? true;
  static set notify(bool v) => _p.setBool('notify', v);
  static String get dislikes => _p.getString('dislikes') ?? '';
  static set dislikes(String v) => _p.setString('dislikes', v);
  static int get people => _p.getInt('people') ?? 2;
  static set people(int v) => _p.setInt('people', v);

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
  static const chatCooldown = 60;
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
    final names = cur.map((e) => e['item'].toString().toLowerCase()).toSet();
    var n = 0;
    for (final a in add) {
      final name = a['item'].toString().trim();
      if (name.isEmpty || names.contains(name.toLowerCase())) continue;
      names.add(name.toLowerCase());
      cur.add({
        'item': name,
        'qty': a['qty'] ?? '',
        'price': a['price'],
        'done': false,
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

  static void savePlan(Map<String, dynamic> v) => _p.setString('plan', jsonEncode(v));
}
