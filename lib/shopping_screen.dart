import 'package:flutter/material.dart';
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
    List<Product> added;
    try {
      added = await Ai.parseList(done.map((e) => '${e['item']} ${e['qty'] ?? ''}'.trim()).join(', '));
    } catch (_) {
      added = done
          .map((e) => Product(e['item'].toString(), qty: (e['qty'] ?? '').toString()))
          .toList();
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
              if (qty.isNotEmpty)
                Text(qty, style: TextStyle(fontSize: 13, color: s.onSurfaceVariant)),
            ]),
          ),
          if (price > 0) Pill('≈ ${price.round()} ₽', color: done ? Colors.grey : null),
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
      sum += toNum(e['price']);
    }
    final anyDone = list.any((e) => e['done'] == true);

    return Scaffold(
      body: CustomScrollView(slivers: [
        bigBar(context, 'Покупки', actions: [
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
