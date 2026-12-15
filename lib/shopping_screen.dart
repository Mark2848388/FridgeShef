import 'package:flutter/material.dart';
import 'barcode_scanner.dart';
import 'product_data.dart';
import 'media.dart';
import 'ai.dart';
import 'nav.dart';
import 'store.dart';
import 'theme.dart';
import 'widgets.dart';

class ShoppingScreen extends StatefulWidget {
  const ShoppingScreen({super.key});
  @override
  State<ShoppingScreen> createState() => _ShoppingScreenState();
}

class _ShoppingScreenState extends State<ShoppingScreen> {
  List<Map<String, dynamic>> list = Store.shopping;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    NavBus.tab.addListener(_reload);
  }

  @override
  void dispose() {
    NavBus.tab.removeListener(_reload);
    super.dispose();
  }

  void _reload() {
    if (mounted && NavBus.tab.value == NavBus.shopping) setState(() => list = Store.shopping);
  }

  void _save() => Store.saveShopping(list);

  Future<void> _scan() async {
    final p = await Navigator.push<Product>(context,
      MaterialPageRoute(builder: (_) => const BarcodeScannerPage()));
    if (p == null || !mounted) return;
    Store.addShopping([{
      'item': p.name, 'qty': p.qty, 'barcode': p.barcode,
      'brand': p.brand, 'imageUrl': p.imageUrl,
      'productUrl': p.productUrl, 'source': p.source, 'done': false
    }]);
    setState(() => list = Store.shopping);
  }

  Future<void> _showPrices(Map<String, dynamic> item) async {
    final barcode = (item['barcode'] ?? '').toString();
    if (barcode.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Для поиска цен нужен штрихкод товара.')));
      return;
    }
    final city = Store.city.trim();
    if (city.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Сначала укажи город в настройках.')));
      return;
    }
    showDialog<void>(context: context, barrierDismissible: false,
      builder: (_) => const AlertDialog(content: Row(children: [
        CircularProgressIndicator(), SizedBox(width: 16), Expanded(child: Text('Ищу подтверждённые наблюдения цен…'))
      ])));
    try {
      final prices = await ProductData.pricesByBarcode(barcode, city, productInfo: item);
      if (!mounted) return;
      Navigator.of(context, rootNavigator: true).pop();
      showDialog<void>(context: context, builder: (c) => AlertDialog(
        title: Text('Цены · ${item['item']}'),
        content: SizedBox(width: double.maxFinite, child: prices.isEmpty
          ? const Text('В подключённых источниках нет подходящей записи для этого товара в выбранном городе. Это не означает отсутствие товара в магазинах.')
          : ListView(shrinkWrap: true, children: prices.map((p) => ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text('${p.isOlderThan72Hours ? '~' : ''}${p.price.toStringAsFixed(2)} ${p.currency} · ${p.store}'),
              subtitle: Text('${p.city} · ${p.observedAt?.toIso8601String().substring(0, 10) ?? 'дата неизвестна'} · ${p.isFresh ? 'свежее наблюдение' : 'устаревшее наблюдение'} · ${p.source}${p.unitPrice == null ? '' : ' · ${p.unitPrice!.toStringAsFixed(2)} ₽/${p.unit ?? 'кг/л'}'}'),
              trailing: const Icon(Icons.open_in_new),
              onTap: p.url == null ? null : () => launchPriceSource(p.url!),
            )).toList())),
        actions: [
          if (prices.any((p) => p.source.contains('Shopoclick')))
            TextButton(onPressed: () => Media.open(Uri.parse('https://shopoclick.ru')),
              child: const Text('Цены: Shopoclick')),
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Закрыть')),
        ],
      ));
    } catch (e) {
      if (!mounted) return;
      Navigator.of(context, rootNavigator: true).pop();
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Ошибка поиска цен: $e')));
    }
  }

  Future<void> launchPriceSource(String url) async {
    // Source links are displayed for attribution; the browser can open the API record.
    await Media.open(Uri.parse(url));
  }


  String? _unitPriceLabel(dynamic rawPrice, dynamic rawValue, dynamic rawUnit) {
    final price = double.tryParse('$rawPrice');
    final value = double.tryParse('$rawValue');
    final unit = '$rawUnit'.toLowerCase();
    if (price == null || value == null || price <= 0 || value <= 0) return null;
    if (unit == 'g' || unit == 'гр' || unit == 'г' || unit == 'ml' || unit == 'мл') {
      final rate = price * 1000 / value;
      return '${rate.toStringAsFixed(2)} ₽/${unit == 'g' || unit == 'гр' || unit == 'г' ? 'кг' : 'л'}';
    }
    if (unit == 'kg' || unit == 'кг' || unit == 'l' || unit == 'л') {
      return '${(price / value).toStringAsFixed(2)} ₽/${unit == 'kg' || unit == 'кг' ? 'кг' : 'л'}';
    }
    return null;
  }

  Future<void> _searchCatalog() async {
    final city = Store.city.trim();
    if (city.isEmpty) {
      snack(context, 'Укажи город в настройках: пока доступны Москва и Санкт-Петербург.');
      return;
    }
    final query = TextEditingController();
    List<Map<String, dynamic>> results = [];
    bool loading = false;
    await showDialog<void>(context: context, builder: (dialogContext) => StatefulBuilder(
      builder: (c, setDialog) => AlertDialog(
        title: const Text('Каталог Shopoclick'),
        content: SizedBox(width: double.maxFinite, child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: query, autofocus: true, textInputAction: TextInputAction.search,
            decoration: const InputDecoration(hintText: 'Например, молоко Простоквашино', prefixIcon: Icon(Icons.search)),
            onSubmitted: (_) async {
              setDialog(() => loading = true);
              final found = await ProductData.searchShopoclickCatalog(city, query.text);
              if (c.mounted) setDialog(() { results = found; loading = false; });
            }),
          const SizedBox(height: 8),
          Align(alignment: Alignment.centerRight, child: TextButton.icon(
            onPressed: loading ? null : () async {
              setDialog(() => loading = true);
              final found = await ProductData.searchShopoclickCatalog(city, query.text);
              if (c.mounted) setDialog(() { results = found; loading = false; });
            }, icon: const Icon(Icons.search), label: const Text('Найти товары'))),
          if (loading) const LinearProgressIndicator(),
          Flexible(child: results.isEmpty
            ? Padding(padding: const EdgeInsets.all(12), child: Text(loading ? 'Загружаю каталог…' : 'Введи название товара и нажми «Найти товары».', textAlign: TextAlign.center))
            : ListView.separated(shrinkWrap: true, itemCount: results.length, separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (_, i) {
                  final p = results[i];
                  final min = double.tryParse('${p['price_min'] ?? ''}');
                  final med = double.tryParse('${p['price_median'] ?? ''}');
                  final max = double.tryParse('${p['price_max'] ?? ''}');
                  final packValue = p['pack_value'];
                  final packUnit = p['pack_unit'];
                  final qty = '${p['pack_value'] ?? ''} ${p['pack_unit'] ?? ''}'.trim();
                  final unitRate = _unitPriceLabel(med, packValue, packUnit);
                  final priceDate = DateTime.tryParse('${p['price_date'] ?? ''}');
                  final oldPrice = priceDate != null && DateTime.now().difference(priceDate) > const Duration(hours: 72);
                  String fmt(double? v) => v == null ? '—' : '${oldPrice ? '~' : ''}${v.toStringAsFixed(2)} ₽';
                  return ListTile(dense: true, title: Text('${p['name']}', maxLines: 2, overflow: TextOverflow.ellipsis),
                    subtitle: Text('${p['brand'] ?? ''}${qty.isEmpty ? '' : ' · $qty'}\n${min == null ? 'Цена не указана' : 'от ${fmt(min)} · медиана ${fmt(med)} · до ${fmt(max)}'}${unitRate == null ? '' : '\nЦена за единицу: $unitRate'}\nОбновлено: ${p['price_date'] ?? 'дата неизвестна'}', style: const TextStyle(fontSize: 11)),
                    isThreeLine: true, trailing: const Icon(Icons.add_circle_outline),
                    onTap: () {
                      Store.addShopping([{'item': p['name'], 'qty': qty, 'brand': p['brand'],
                        'price': med, 'price_min': min, 'price_max': max,
                        'unit_price_label': _unitPriceLabel(med, packValue, packUnit),
                        'price_status': 'city_estimate', 'price_source': 'Shopoclick',
                        'price_date': p['price_date'], 'productUrl': p['url'], 'done': false}]);
                      Navigator.pop(c);
                    });
                })),
          const SizedBox(height: 6),
          const Text('Городские цены Shopoclick: это диапазон по городу, не цена конкретной сети или магазина.', style: TextStyle(fontSize: 11)),
        ])),
        actions: [TextButton(onPressed: () => Media.open(Uri.parse('https://shopoclick.ru/?utm_source=app_fridgechef')), child: const Text('Источник: Shopoclick')), TextButton(onPressed: () => Navigator.pop(c), child: const Text('Закрыть'))],
      ),
    ));
    query.dispose();
    if (mounted) setState(() => list = Store.shopping);
  }

  Future<void> _add() async {
    final name = TextEditingController(), qty = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Добавить в покупки'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
              controller: name,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Что купить')),
          TextField(controller: qty, decoration: const InputDecoration(labelText: 'Количество')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Отмена')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Добавить')),
        ],
      ),
    );
    if (ok == true && name.text.trim().isNotEmpty) {
      Store.addShopping([
        {'item': name.text.trim(), 'qty': qty.text.trim()}
      ]);
      setState(() => list = Store.shopping);
    }
  }

  Future<void> _clear() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Очистить список покупок?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Нет')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Да')),
        ],
      ),
    );
    if (ok == true) {
      setState(() {
        list.clear();
        _save();
      });
    }
  }

  /// Купленное → в холодильник (сроки годности оценивает ИИ; если не получилось — без срока).
  Future<void> _toFridge() async {
    final done = list.where((e) => e['done'] == true).toList();
    if (done.isEmpty) return;
    setState(() => busy = true);
    final added = <Product>[];
    final scanned = done.where((e) => (e['barcode'] ?? '').toString().isNotEmpty);
    for (final e in scanned) {
      added.add(Product(e['item'].toString(), qty: (e['qty'] ?? '').toString(),
        barcode: e['barcode']?.toString(), brand: e['brand']?.toString(),
        imageUrl: e['imageUrl']?.toString(), productUrl: e['productUrl']?.toString(),
        source: e['source']?.toString()));
    }
    final manual = done.where((e) => (e['barcode'] ?? '').toString().isEmpty).toList();
    if (manual.isNotEmpty) {
      try {
        added.addAll(await Ai.parseList(manual.map((e) =>
          '${e['item']} ${e['qty'] ?? ''}'.trim()).join(', ')));
      } catch (_) {
        added.addAll(manual.map((e) => Product(e['item'].toString(),
          qty: (e['qty'] ?? '').toString())));
      }
    }
    final items = Store.loadProducts()..addAll(added);
    Store.saveProducts(items);
    list.removeWhere((e) => e['done'] == true);
    _save();
    if (mounted) {
      setState(() => busy = false);
      snack(context, 'Перенесено в холодильник: ${added.length}');
    }
  }

  Widget _row(Map<String, dynamic> it) {
    final s = Theme.of(context).colorScheme;
    final done = it['done'] == true;
    final price = toNum(it['price']);
    final priceDate = DateTime.tryParse('${it['price_date'] ?? ''}');
    final oldCityEstimate = priceDate != null && DateTime.now().difference(priceDate) > const Duration(hours: 72);
    final qty = (it['qty'] ?? '').toString();
    void toggle() {
      setState(() => it['done'] = !done);
      _save();
    }

    return Dismissible(
      key: ObjectKey(it),
      direction: DismissDirection.endToStart,
      background: Container(
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
        padding: const EdgeInsets.only(right: 22),
        alignment: Alignment.centerRight,
        decoration: BoxDecoration(color: kDanger, borderRadius: BorderRadius.circular(20)),
        child: const Icon(Icons.delete_outline, color: Colors.white),
      ),
      onDismissed: (_) {
        list.remove(it);
        _save();
        setState(() {});
      },
      child: AppCard(
        onTap: toggle,
        padding: const EdgeInsets.fromLTRB(6, 4, 12, 4),
        child: Row(children: [
          if ((it['imageUrl'] ?? '').toString().startsWith('https://'))
            ClipRRect(borderRadius: BorderRadius.circular(9), child: Image.network(
              it['imageUrl'].toString(), width: 48, height: 48, fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => EmojiBox(foodEmoji('${it['item']}'), size: 48))),
          if (!((it['imageUrl'] ?? '').toString().startsWith('https://')))
            EmojiBox(foodEmoji('${it['item']}'), size: 48),
          Checkbox(
            value: done,
            onChanged: (_) => toggle(),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
          ),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(
                '${it['item']}',
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 15.5,
                  decoration: done ? TextDecoration.lineThrough : null,
                  color: done ? s.onSurfaceVariant : null,
                ),
              ),
              if ((it['brand'] ?? '').toString().trim().isNotEmpty)
                Text('${it['brand']}', style: TextStyle(fontSize: 12, color: s.onSurfaceVariant)),
              if (qty.isNotEmpty)
                Text(qty, style: TextStyle(fontSize: 13, color: s.onSurfaceVariant)),
              if (it['price_status'] == 'city_estimate')
                Text('Shopoclick · ${it['price_date'] ?? 'дата неизвестна'} · городская оценка',
                  style: TextStyle(fontSize: 11, color: s.onSurfaceVariant)),
            ]),
          ),
          if (price > 0 && it['price_status'] == 'verified') Pill('${price.round()} ₽', color: done ? Colors.grey : null),
          if (price > 0 && it['price_status'] == 'city_estimate') Pill('${oldCityEstimate ? '~' : ''}≈${price.round()} ₽', color: Colors.blueGrey),
          if ((it['barcode'] ?? '').toString().isNotEmpty)
            IconButton(tooltip: 'Проверить реальные наблюдения цен',
              onPressed: () => _showPrices(it), icon: const Icon(Icons.price_check)),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    final left = list.where((e) => e['done'] != true).toList();
    num sum = 0;
    for (final e in left) {
      if (e['price_status'] == 'verified') sum += toNum(e['price']);
    }
    final anyDone = list.any((e) => e['done'] == true);

    return Scaffold(
      body: CustomScrollView(slivers: [
        bigBar(context, 'Покупки', actions: [
          IconButton(tooltip: 'Каталог и городские цены Shopoclick', onPressed: _searchCatalog, icon: const Icon(Icons.storefront_outlined)),
          IconButton(tooltip: 'Сканировать штрихкод', onPressed: _scan, icon: const Icon(Icons.qr_code_scanner)),
          if (list.isNotEmpty)
            IconButton(
                tooltip: 'Очистить список',
                onPressed: _clear,
                icon: const Icon(Icons.delete_sweep)),
          const SizedBox(width: 4),
        ]),
        if (busy)
          const SliverFillRemaining(
            hasScrollBody: false,
            child: EmptyState(
              emoji: '🧊',
              title: 'Переношу в холодильник…',
              text: 'ИИ оценивает сроки годности купленного.',
            ),
          )
        else if (list.isEmpty)
          SliverFillRemaining(
            hasScrollBody: false,
            child: EmptyState(
              emoji: '🛒',
              title: 'Список пуст',
              text: 'Добавляй продукты из рецептов и рациона — или вручную.',
              action: FilledButton.icon(
                onPressed: _add,
                icon: const Icon(Icons.add),
                label: const Text('Добавить'),
              ),
            ),
          )
        else ...[
          SliverToBoxAdapter(
            child: AppCard(
              color: s.primaryContainer,
              child: Row(children: [
                const Text('🛒', style: TextStyle(fontSize: 30)),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Осталось купить: ${left.length}',
                        style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            color: s.onPrimaryContainer)),
                    if (sum > 0)
                      Text('≈ ${sum.round()} ₽', style: TextStyle(color: s.onPrimaryContainer)),
                  ]),
                ),
              ]),
            ),
          ),
          SliverList(
            delegate: SliverChildBuilderDelegate(
              (c, i) => _row(list[i]),
              childCount: list.length,
            ),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 96)),
        ],
      ]),
      floatingActionButton: busy || list.isEmpty
          ? null
          : (anyDone
              ? FloatingActionButton.extended(
                  onPressed: _toFridge,
                  icon: const Icon(Icons.kitchen),
                  label: const Text('Купил → в холодильник'),
                )
              : FloatingActionButton(
                  onPressed: _add,
                  child: const Icon(Icons.add),
                )),
    );
  }
}
