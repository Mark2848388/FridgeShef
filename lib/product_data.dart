import 'dart:convert';
import 'package:http/http.dart' as http;
import 'store.dart';

class ProductPrice {
  final String product;
  final String store;
  final String city;
  final double price;
  final String currency;
  final DateTime? observedAt;
  final String source;
  final String? url;
  final double? unitPrice;
  final String? unit;
  ProductPrice({required this.product, required this.store, required this.city,
    required this.price, required this.currency, required this.observedAt,
    required this.source, this.url, this.unitPrice, this.unit});
  bool get isFresh => observedAt != null &&
      DateTime.now().difference(observedAt!).inDays <= 14;
}

class ProductData {
  static const _offAgent = 'FridgeChef/3.0 (barcode product lookup)';
  static final Map<String, Map<String, dynamic>> _productCache = {};
  static final Map<String, List<ProductPrice>> _priceCache = {};

  static Future<Map<String, dynamic>?> byBarcode(String code) async {
    if (_productCache.containsKey(code)) return _productCache[code];
    final cached = Store.cachedMap('off-product-$code');
    final uri = Uri.https('world.openfoodfacts.org', '/api/v3/product/$code.json',
        {'fields': 'code,product_name,brands,quantity,image_front_url,image_url,'
            'product_url,ingredients_text,nutriments'});
    http.Response res;
    try {
      res = await http.get(uri, headers: {'User-Agent': _offAgent})
          .timeout(const Duration(seconds: 18));
    } catch (_) {
      if (cached != null) return cached;
      rethrow;
    }
    if (res.statusCode != 200) {
      if (cached != null) return cached;
      throw Exception('Open Food Facts: HTTP ${res.statusCode}');
    }
    final root = jsonDecode(utf8.decode(res.bodyBytes));
    if (root is! Map || root['status'] != 1 || root['product'] is! Map) return null;
    final p = Map<String, dynamic>.from(root['product']);
    p['barcode'] = code;
    p['source'] = 'Open Food Facts';
    _productCache[code] = p;
    Store.saveCachedMap('off-product-$code', p);
    return p;
  }

  /// Open Prices contains community-submitted observations, not live stock.
  /// Results are retained only when their location explicitly matches [city].
  static Future<List<ProductPrice>> pricesByBarcode(String code, String city, {Map<String, dynamic>? productInfo}) async {
    final normalizedCity = city.trim().toLowerCase();
    if (normalizedCity.isEmpty) return [];
    final info = _productCache[code] ?? (productInfo == null ? null : {
      'product_name': productInfo['item'] ?? productInfo['name'],
      'brands': productInfo['brand'] ?? '',
      'quantity': productInfo['qty'] ?? '',
    });
    if (info != null) {
      final shopKey = 'shopoclick-$code-$normalizedCity-${Store.shop}';
      try {
        final shopPrices = await shopoclickPrices(info, city);
        if (shopPrices.isNotEmpty) {
          Store.saveCachedList(shopKey, shopPrices.map(_priceToJson).toList());
          return shopPrices;
        }
      } catch (_) {
        final saved = Store.cachedList(shopKey).map(_priceFromJson).toList();
        if (saved.isNotEmpty) return saved;
      }
      final saved = Store.cachedList(shopKey).map(_priceFromJson).toList();
      if (saved.isNotEmpty) return saved;
    }
    final key = '$code|$normalizedCity|${Store.shop}';
    if (_priceCache.containsKey(key)) return _priceCache[key]!;
    final cachedRows = Store.cachedList('prices-$key');
    final uri = Uri.https('prices.openfoodfacts.org', '/api/v1/prices',
        {'product_code': code, 'page_size': '100', 'ordering': '-date'});
    http.Response res;
    try {
      res = await http.get(uri, headers: {'User-Agent': _offAgent})
          .timeout(const Duration(seconds: 18));
    } catch (_) {
      final fallback = cachedRows.map(_priceFromJson).toList();
      _priceCache[key] = fallback;
      return fallback;
    }
    if (res.statusCode != 200) {
      final fallback = cachedRows.map(_priceFromJson).toList();
      _priceCache[key] = fallback;
      if (fallback.isNotEmpty) return fallback;
      throw Exception('Open Prices: HTTP ${res.statusCode}');
    }
    final root = jsonDecode(utf8.decode(res.bodyBytes));
    final rows = root is Map ? root['results'] : null;
    final result = <ProductPrice>[];
    if (rows is List) {
      for (final raw in rows) {
        if (raw is! Map) continue;
        final row = Map<String, dynamic>.from(raw);
        final loc = row['location'];
        final locMap = loc is Map ? Map<String, dynamic>.from(loc) : <String, dynamic>{};
        final cityValue = [
          locMap['city'], locMap['name'], locMap['address'], row['location_name'],
          locMap['osm_address_city'], locMap['osm_display_name'],
          locMap['osm_address_country'], locMap['address_city']
        ].whereType<String>().join(' ').toLowerCase();
        if (!cityValue.contains(normalizedCity)) continue;
        final currency = '${row['currency'] ?? ''}'.toUpperCase();
        if (currency != 'RUB') continue;
        final storeName = '${locMap['osm_name'] ?? locMap['name'] ?? locMap['osm_display_name'] ?? ''}';
        if (!_matchesStore(storeName)) continue;
        final price = double.tryParse('${row['price'] ?? ''}');
        if (price == null || price <= 0) continue;
        final pack = _quantityParts((info?['quantity'] ?? '').toString());
        final unitRate = pack == null ? null : price * 1000 / pack['amount']!;
        result.add(ProductPrice(
          product: '${row['product_name'] ?? code}',
          store: storeName.isEmpty ? 'Магазин не указан' : storeName,
          city: city,
          price: price,
          currency: '${row['currency'] ?? 'RUB'}',
          observedAt: DateTime.tryParse('${row['date'] ?? ''}'),
          source: 'Open Prices',
          url: 'https://prices.openfoodfacts.org/prices/${row['id'] ?? ''}',
          unitPrice: unitRate,
          unit: pack == null ? null : (pack['dimension'] == 1 ? 'кг' : 'л'),
        ));
      }
    }
    _priceCache[key] = result;
    Store.saveCachedList('prices-$key', result.map(_priceToJson).toList());
    return result;
  }

  static Map<String, dynamic> _priceToJson(ProductPrice p) => {
    'product': p.product, 'store': p.store, 'city': p.city, 'price': p.price,
    'currency': p.currency, 'observedAt': p.observedAt?.toIso8601String(),
    'source': p.source, 'url': p.url,
    'unitPrice': p.unitPrice, 'unit': p.unit,
  };

  static ProductPrice _priceFromJson(Map<String, dynamic> p) => ProductPrice(
    product: '${p['product']}', store: '${p['store']}', city: '${p['city']}',
    price: double.tryParse('${p['price']}') ?? 0, currency: '${p['currency']}',
    observedAt: DateTime.tryParse('${p['observedAt'] ?? ''}'),
    source: '${p['source']}', url: p['url']?.toString(),
    unitPrice: double.tryParse('${p['unitPrice'] ?? ''}'), unit: p['unit']?.toString(),
  );

  static const _supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const _supabaseKey = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');

  /// Reads only public catalog observations imported by the server-side Shopoclick
  /// function. The mobile app contains a publishable key, never a service-role key.
  static Future<List<ProductPrice>> shopoclickPrices(
      Map<String, dynamic> offProduct, String city) async {
    if (_supabaseUrl.isEmpty || _supabaseKey.isEmpty) return [];
    final name = (offProduct['product_name'] ?? '').toString().trim();
    final brand = (offProduct['brands'] ?? '').toString().split(',').first.trim();
    final quantity = _quantityParts((offProduct['quantity'] ?? '').toString());
    if (name.isEmpty || quantity == null) return [];
    final params = <String, String>{
      'select': 'price,currency,observed_on,source,source_url,unit_price,unit,'
          'stores(name,chain),cities!inner(name),products!inner(name,brand,pack_value,pack_unit)',
      'cities.name': 'eq.$city',
      'products.name': 'eq.$name',
      'order': 'observed_on.desc',
      'limit': '100',
    };
    if (brand.isNotEmpty) params['products.brand'] = 'eq.$brand';
    final uri = Uri.parse('${_supabaseUrl.replaceFirst(RegExp(r'/+$'), '')}/rest/v1/price_observations')
        .replace(queryParameters: params);
    final res = await http.get(uri, headers: {
      'apikey': _supabaseKey,
      'Authorization': 'Bearer $_supabaseKey',
      'Accept': 'application/json',
    }).timeout(const Duration(seconds: 18));
    if (res.statusCode != 200) {
      throw Exception('Shopoclick catalog: HTTP ${res.statusCode}');
    }
    final rows = jsonDecode(utf8.decode(res.bodyBytes));
    if (rows is! List) return [];
    final result = <ProductPrice>[];
    for (final raw in rows) {
      if (raw is! Map) continue;
      final row = Map<String, dynamic>.from(raw);
      final price = double.tryParse('${row['price'] ?? ''}');
      if (price == null || price <= 0 || '${row['currency']}' != 'RUB') continue;
      final cityRow = row['cities'] is Map ? row['cities'] as Map : const {};
      final storeRow = row['stores'] is Map ? row['stores'] as Map : const {};
      final storeName = '${storeRow['chain'] ?? storeRow['name'] ?? ''}';
      if (!_matchesStore(storeName)) continue;
      final productRow = row['products'] is Map ? row['products'] as Map : const {};
      if ('${cityRow['name']}'.toLowerCase() != city.toLowerCase()) continue;
      // Exact name/brand match is deliberately conservative; no fuzzy cross-product
      // image or price assignment is performed.
      if ('${productRow['name']}'.toLowerCase() != name.toLowerCase()) continue;
      if (brand.isNotEmpty &&
          '${productRow['brand'] ?? ''}'.toLowerCase() != brand.toLowerCase()) continue;
      final packValue = double.tryParse('${productRow['pack_value'] ?? ''}');
      final pack = _quantityParts('${productRow['pack_value'] ?? ''} ${productRow['pack_unit'] ?? ''}');
      if (packValue == null || pack == null || pack['dimension'] != quantity['dimension'] ||
          (pack['amount']! - quantity['amount']!).abs() > 0.01) continue;
      final observed = DateTime.tryParse('${row['observed_on'] ?? ''}');
      result.add(ProductPrice(
        product: name,
        store: storeName.isEmpty ? 'Магазин не указан' : storeName,
        city: city, price: price, currency: 'RUB', observedAt: observed,
        source: 'Shopoclick',
        url: row['source_url']?.toString(),
        unitPrice: double.tryParse('${row['unit_price'] ?? ''}'),
        unit: row['unit']?.toString(),
      ));
    }
    return result;
  }

  static bool _matchesStore(String storeName) {
    final s = storeName.toLowerCase();
    final selected = Store.shop.toLowerCase();
    if (selected == 'все магазины' || selected.isEmpty) return true;
    if (selected == 'пятёрочка') return s.contains('пятёрочка') || s.contains('пятерочка');
    if (selected == 'магнит') return s.contains('магнит');
    if (selected == 'перекрёсток') return s.contains('перекрёсток') || s.contains('перекресток');
    if (selected == 'пятёрочка и магнит') {
      return s.contains('пятёрочка') || s.contains('пятерочка') || s.contains('магнит');
    }
    return true;
  }

  static Map<String, double>? _quantityParts(String raw) {
    final match = RegExp(r'(\d+(?:[.,]\d+)?)\s*(kg|кг|g|гр|г|l|л|ml|мл)',
      caseSensitive: false).firstMatch(raw.trim());
    if (match == null) return null;
    final value = double.tryParse(match.group(1)!.replaceAll(',', '.'));
    if (value == null || value <= 0) return null;
    final unit = match.group(2)!.toLowerCase();
    if (['kg', 'кг'].contains(unit)) return {'dimension': 1, 'amount': value * 1000};
    if (['g', 'гр', 'г'].contains(unit)) return {'dimension': 1, 'amount': value};
    if (['l', 'л'].contains(unit)) return {'dimension': 2, 'amount': value * 1000};
    return {'dimension': 2, 'amount': value};
  }

  static Future<List<ProductPrice>> searchPrices(String barcode, String city) =>
      pricesByBarcode(barcode, city);

  static String? imageFor(Map<String, dynamic> p) {
    final value = (p['image_front_url'] ?? p['image_url'])?.toString();
    if (value == null || !value.startsWith('https://')) return null;
    return value;
  }
}
