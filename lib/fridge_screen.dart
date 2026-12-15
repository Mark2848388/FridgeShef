import 'package:flutter/material.dart';
import 'barcode_scanner.dart';
import 'ai.dart';
import 'nav.dart';
import 'settings_screen.dart';
import 'store.dart';
import 'theme.dart';
import 'widgets.dart';

class FridgeScreen extends StatefulWidget {
  const FridgeScreen({super.key});
  @override
  State<FridgeScreen> createState() => _FridgeScreenState();
}

class _FridgeScreenState extends State<FridgeScreen> {
  List<Product> items = Store.loadProducts();
  bool busy = false;
  String query = '';
  String filter = 'all';
  final search = TextEditingController();

  @override
  void initState() {
    super.initState();
    NavBus.tab.addListener(_reload);
  }

  @override
  void dispose() {
    NavBus.tab.removeListener(_reload);
    search.dispose();
    super.dispose();
  }

  void _reload() {
    if (mounted && NavBus.tab.value == NavBus.fridge) {
      setState(() => items = Store.loadProducts());
    }
  }

  Future<void> _scan() async {
    final product = await Navigator.push<Product>(context,
      MaterialPageRoute(builder: (_) => const BarcodeScannerPage()));
    if (product == null || !mounted) return;
    setState(() {
      items.add(product);
      Store.saveProducts(items);
    });
    snack(context, 'Добавлено: ${product.name}');
  }

  Future<void> _bulk() async {
    final t = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Что в холодильнике?'),
        content: TextField(
          controller: t,
          maxLines: 6,
          decoration: const InputDecoration(
              hintText: 'молоко 1 л, яйца 10 шт, курица 800 г, сыр, огурцы...'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Отмена')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Добавить')),
        ],
      ),
    );
    if (ok != true || t.text.trim().isEmpty) return;
    setState(() => busy = true);
    try {
      final found = await Ai.parseList(t.text.trim());
      items.addAll(found);
      Store.saveProducts(items);
      if (mounted) snack(context, 'Добавлено продуктов: ${found.length}');
    } catch (e) {
      if (mounted) snack(context, '$e');
    }
    if (mounted) setState(() => busy = false);
  }

  /// Добавление нового продукта или правка существующего.
  Future<void> _form([Product? p]) async {
    final name = TextEditingController(text: p?.name ?? '');
    final qty = TextEditingController(text: p?.qty ?? '');
    final days = TextEditingController(text: p?.daysLeft?.toString() ?? '');
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(p == null ? 'Добавить продукт' : 'Изменить продукт'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
              controller: name,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Название')),
          TextField(controller: qty, decoration: const InputDecoration(labelText: 'Количество')),
          TextField(
              controller: days,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Годен ещё дней')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Отмена')),
          FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: Text(p == null ? 'Добавить' : 'Сохранить')),
        ],
      ),
    );
    if (ok != true || name.text.trim().isEmpty) return;
    final d = int.tryParse(days.text.trim());
    final exp = d == null ? null : DateTime.now().add(Duration(days: d));
    setState(() {
      if (p == null) {
        items.add(Product(name.text.trim(), qty: qty.text.trim(), expires: exp));
      } else {
        p.name = name.text.trim();
        p.qty = qty.text.trim();
        // срок меняем, только если его правили, — иначе остаётся прежним
        if (days.text.trim() != (p.daysLeft?.toString() ?? '')) p.expires = exp;
      }
      Store.saveProducts(items);
    });
  }

  void _menu() {
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: const Text('✨', style: TextStyle(fontSize: 24)),
            title: const Text('Списком — ИИ определит сроки'),
            subtitle: const Text('Напиши всё одним сообщением'),
            onTap: () {
              Navigator.pop(c);
              _bulk();
            },
          ),
          ListTile(
            leading: const Text('✏️', style: TextStyle(fontSize: 24)),
            title: const Text('Один продукт вручную'),
            onTap: () {
              Navigator.pop(c);
              _form();
            },
          ),
          const SizedBox(height: 8),
        ]),
      ),
    );
  }

  Future<void> _clearAll() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Очистить холодильник?'),
        content: const Text('Все продукты будут удалены.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Нет')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Да')),
        ],
      ),
    );
    if (ok == true) {
      setState(() {
        items.clear();
        Store.saveProducts(items);
      });
    }
  }

  void _remove(Product p) {
    items.remove(p);
    Store.saveProducts(items);
    setState(() {});
    final sm = ScaffoldMessenger.of(context);
    sm.clearSnackBars();
    sm.showSnackBar(SnackBar(
      content: Text('«${p.name}» удалён'),
      action: SnackBarAction(
        label: 'Вернуть',
        onPressed: () {
          items.add(p);
          Store.saveProducts(items);
          if (mounted) setState(() {});
        },
      ),
    ));
  }

  Color _color(int? d) {
    if (d == null) return Colors.grey;
    if (d <= 1) return kDanger;
    if (d <= 3) return kWarn;
    return Theme.of(context).colorScheme.primary;
  }

  String _daysText(int? d) {
    if (d == null) return 'без срока';
    if (d < 0) return 'просрочено';
    if (d == 0) return 'сегодня';
    if (d == 1) return 'завтра';
    return 'ещё $d дн.';
  }

  Widget _summary() {
    final s = Theme.of(context).colorScheme;
    final urgent = items.where((p) => (p.daysLeft ?? 99) <= 2).toList();
    return Column(children: [
      AppCard(
        color: s.primaryContainer,
        child: Row(children: [
          const Text('🧊', style: TextStyle(fontSize: 34)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${items.length} ${_plural(items.length)}',
                  style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: s.onPrimaryContainer)),
              Text(
                urgent.isEmpty ? 'Всё свежее — можно не спешить' : 'Скоро испортится: ${urgent.length}',
                style: TextStyle(color: s.onPrimaryContainer),
              ),
            ]),
          ),
        ]),
      ),
      if (urgent.isNotEmpty)
        AppCard(
          color: kDanger.withAlpha(28),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('⏰ ${urgent.map((e) => e.name).take(6).join(", ")}',
                style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 10),
            FilledButton.icon(
              onPressed: () {
                NavBus.pendingMode = 'expiring';
                NavBus.tab.value = NavBus.recipes;
              },
              icon: const Icon(Icons.restaurant_menu),
              label: const Text('Что из них приготовить?'),
            ),
          ]),
        ),
    ]);
  }

  String _plural(int n) {
    final m10 = n % 10, m100 = n % 100;
    if (m10 == 1 && m100 != 11) return 'продукт';
    if (m10 >= 2 && m10 <= 4 && (m100 < 12 || m100 > 14)) return 'продукта';
    return 'продуктов';
  }

  List<Product> get _visibleItems {
    final q = query.toLowerCase();
    return items.where((p) {
      final matchesText = q.isEmpty || '${p.name} ${p.brand ?? ''} ${p.qty}'.toLowerCase().contains(q);
      final matchesFilter = filter == 'all' ||
          (filter == 'urgent' && (p.daysLeft ?? 99) <= 2) ||
          (filter == 'no_date' && p.expires == null);
      return matchesText && matchesFilter;
    }).toList();
  }

  Widget _toolbar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        TextField(
          controller: search,
          onChanged: (v) => setState(() => query = v.trim()),
          decoration: InputDecoration(
            hintText: 'Найти продукт или бренд',
            prefixIcon: const Icon(Icons.search),
            suffixIcon: query.isEmpty ? null : IconButton(
              icon: const Icon(Icons.close), onPressed: () { search.clear(); setState(() => query = ''); }),
            filled: true, fillColor: cardColor(context),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(15), borderSide: BorderSide.none),
          ),
        ),
        const SizedBox(height: 9),
        SingleChildScrollView(scrollDirection: Axis.horizontal, child: Row(children: [
          for (final item in const [('all', 'Все продукты'), ('urgent', 'Скоро испортятся'), ('no_date', 'Без срока')])
            Padding(padding: const EdgeInsets.only(right: 7), child: ChoiceChip(
              label: Text(item.$2), selected: filter == item.$1,
              onSelected: (_) => setState(() => filter = item.$1))),
        ])),
      ]),
    );
  }

  Widget _tile(Product p) {
    final d = p.daysLeft;
    final c = _color(d);
    return Dismissible(
      key: ObjectKey(p),
      direction: DismissDirection.endToStart,
      onDismissed: (_) => _remove(p),
      background: Container(
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
        padding: const EdgeInsets.only(right: 22),
        alignment: Alignment.centerRight,
        decoration: BoxDecoration(color: kDanger, borderRadius: BorderRadius.circular(20)),
        child: const Icon(Icons.delete_outline, color: Colors.white),
      ),
      child: AppCard(
        onTap: () => _form(p),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(children: [
          if (p.imageUrl != null && p.imageUrl!.startsWith('https://'))
            ClipRRect(borderRadius: BorderRadius.circular(12), child: Image.network(
              p.imageUrl!, width: 48, height: 48, fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => EmojiBox(foodEmoji(p.name), color: c)))
          else EmojiBox(foodEmoji(p.name), color: c),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(p.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
              if (p.brand?.isNotEmpty == true)
                Text(p.brand!, style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 12)),
              if (p.qty.isNotEmpty)
                Text(p.qty,
                    style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 13)),
              if (p.purchasedAt != null)
                Text('Куплен: ${p.purchasedAt!.day.toString().padLeft(2, '0')}.${p.purchasedAt!.month.toString().padLeft(2, '0')}.${p.purchasedAt!.year}',
                    style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 11)),
            ]),
          ),
          Pill(_daysText(d), color: c),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final visible = _visibleItems;
    return Scaffold(
      body: CustomScrollView(slivers: [
        bigBar(context, 'Мой холодильник', actions: [
          IconButton(tooltip: 'Сканировать штрихкод', onPressed: _scan, icon: const Icon(Icons.qr_code_scanner)),
          if (items.isNotEmpty)
            IconButton(
                tooltip: 'Очистить всё',
                onPressed: _clearAll,
                icon: const Icon(Icons.delete_sweep)),
          IconButton(
            tooltip: 'Настройки',
            icon: const Icon(Icons.settings),
            onPressed: () => Navigator.push(
                context, MaterialPageRoute(builder: (_) => const SettingsScreen())),
          ),
          const SizedBox(width: 4),
        ]),
        if (busy)
          const SliverFillRemaining(
            hasScrollBody: false,
            child: EmptyState(
              emoji: '🤖',
              title: 'Разбираю список…',
              text: 'ИИ определяет продукты, количество и сроки годности.',
            ),
          )
        else if (items.isEmpty)
          SliverFillRemaining(
            hasScrollBody: false,
            child: EmptyState(
              emoji: '🧊',
              title: 'Холодильник пуст',
              text: 'Впиши продукты списком — ИИ разберёт их и оценит сроки годности.',
              action: FilledButton.icon(
                onPressed: _menu,
                icon: const Icon(Icons.add),
                label: const Text('Добавить продукты'),
              ),
            ),
          )
        else ...[
          SliverToBoxAdapter(child: _summary()),
          SliverToBoxAdapter(child: _toolbar()),
          if (visible.isEmpty)
            const SliverToBoxAdapter(child: Padding(padding: EdgeInsets.all(28), child: Center(child: Text('Ничего не найдено. Измени поиск или фильтр.'))))
          else SliverList(
            delegate: SliverChildBuilderDelegate(
              (c, i) => _tile(visible[i]),
              childCount: visible.length,
            ),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 96)),
        ],
      ]),
      floatingActionButton: items.isEmpty || busy
          ? null
          : FloatingActionButton.extended(
              onPressed: _menu,
              icon: const Icon(Icons.add),
              label: const Text('Добавить'),
            ),
    );
  }
}
