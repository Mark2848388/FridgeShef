import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'notify.dart';

class Product {
  String name;
  String qty;
  DateTime? expires;
  Product(this.name, {this.qty = '', this.expires});

  int? get daysLeft => expires?.difference(DateTime.now()).inDays;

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

  // --- настройки ---
  static const defaultProxy = 'https://throbbing-grass-315c.claudebote8.workers.dev/';
  static String get provider => _p.getString('provider') ?? 'openai'; // openai | anthropic
  static set provider(String v) => _p.setString('provider', v);
  static String get endpoint => _p.getString('endpoint') ?? defaultProxy;
  static set endpoint(String v) => _p.setString('endpoint', v);
  static String get workingUrl => _p.getString('workingUrl') ?? '';
  static set workingUrl(String v) => _p.setString('workingUrl', v);
  static String get apiKey => _p.getString('apiKey') ?? '';
  static set apiKey(String v) => _p.setString('apiKey', v);
  static String get model => _p.getString('model') ?? 'llama-3.3-70b-versatile';
  static set model(String v) => _p.setString('model', v);
  static String get visionModel =>
      _p.getString('visionModel') ?? 'meta-llama/llama-4-scout-17b-16e-instruct';
  static set visionModel(String v) => _p.setString('visionModel', v);
  static String get city => _p.getString('city') ?? '';
  static set city(String v) => _p.setString('city', v);
  static String get shop => _p.getString('shop') ?? 'Пятёрочка и Магнит';
  static set shop(String v) => _p.setString('shop', v);
  static bool get notify => _p.getBool('notify') ?? true;
  static set notify(bool v) => _p.setBool('notify', v);

  // --- продукты ---
  static List<Product> loadProducts() {
    final raw = _p.getString('products');
    if (raw == null) return [];
    return (jsonDecode(raw) as List)
        .map((e) => Product.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  static void saveProducts(List<Product> list) {
    list.sort((a, b) => (a.expires ?? DateTime(2100)).compareTo(b.expires ?? DateTime(2100)));
    _p.setString('products', jsonEncode(list.map((e) => e.toJson()).toList()));
    Notify.reschedule(list);
  }

  // --- что обычно готовит пользователь ---
  static List<String> get history => _p.getStringList('history') ?? [];
  static void addHistory(String dish) {
    final h = history..add(dish);
    _p.setStringList('history', h.length > 40 ? h.sublist(h.length - 40) : h);
  }
}
