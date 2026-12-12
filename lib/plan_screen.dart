import 'package:flutter/material.dart';
import 'ai.dart';
import 'store.dart';
import 'theme.dart';
import 'widgets.dart';

class PlanScreen extends StatefulWidget {
  const PlanScreen({super.key});
  @override
  State<PlanScreen> createState() => _PlanScreenState();
}

class _PlanScreenState extends State<PlanScreen> {
  int days = 7;
  final budget = TextEditingController();
  Map<String, dynamic>? plan;
  int shownPeople = 2;
  int shownDays = 7;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    final saved = Store.plan;
    if (saved != null && saved['data'] is Map) {
      plan = Map<String, dynamic>.from(saved['data']);
      days = (saved['days'] as num?)?.toInt() ?? 7;
      shownDays = days;
      shownPeople = (saved['people'] as num?)?.toInt() ?? Store.people;
      if (saved['budget'] != null) budget.text = saved['budget'].toString();
    }
  }

  @override
  void dispose() {
    budget.dispose();
    super.dispose();
  }

  Future<void> _go() async {
    FocusScope.of(context).unfocus();
    setState(() => busy = true);
    try {
      final b = int.tryParse(budget.text.trim());
      final res = await Ai.plan(days: days, people: Store.people, budget: b);
      plan = res;
      shownPeople = Store.people;
      shownDays = days;
      Store.savePlan({'days': days, 'people': Store.people, 'budget': b, 'data': res});
    } catch (e) {
      if (mounted) snack(context, '$e');
    }
    if (mounted) setState(() => busy = false);
  }

  void _toShopping() {
    final list = <Map<String, dynamic>>[];
    for (final s in (plan?['shopping'] as List? ?? [])) {
      if (s is Map) {
        list.add({'item': s['item'], 'qty': s['qty'], 'price': toNum(s['price'])});
      }
    }
    final n = Store.addShopping(list);
    snack(context, n == 0 ? 'Всё уже в списке покупок' : 'В список покупок добавлено: $n');
  }

  Widget _controls() {
    final s = Theme.of(context).colorScheme;
    return AppCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(
          width: double.infinity,
          child: SegmentedButton<int>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: 1, label: Text('День')),
              ButtonSegment(value: 3, label: Text('3 дня')),
              ButtonSegment(value: 7, label: Text('Неделя')),
            ],
            selected: {days},
            onSelectionChanged: (v) => setState(() => days = v.first),
          ),
        ),
        const SizedBox(height: 12),
        Row(children: [
          Container(
            decoration: BoxDecoration(
              color: s.surface,
              borderRadius: BorderRadius.circular(30),
            ),
            child: Row(children: [
              IconButton(
                  visualDensity: VisualDensity.compact,
                  onPressed: Store.people > 1
                      ? () => setState(() => Store.people = Store.people - 1)
                      : null,
                  icon: const Icon(Icons.remove)),
              Text('👤 ${Store.people}',
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
              IconButton(
                  visualDensity: VisualDensity.compact,
                  onPressed: () => setState(() => Store.people = Store.people + 1),
                  icon: const Icon(Icons.add)),
            ]),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: TextField(
              controller: budget,
              keyboardType: TextInputType.number,
              decoration: inputDec(context, 'Бюджет, ₽', dense: true),
            ),
          ),
        ]),
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
              onPressed: busy ? null : _go,
              icon: const Icon(Icons.auto_awesome),
              label: Text(plan == null ? 'Составить рацион' : 'Составить заново')),
        ),
      ]),
    );
  }

  Widget _summary(Map<String, dynamic> p) {
    final s = Theme.of(context).colorScheme;
    final total = toNum(p['total']);
    final b = p['budget'] == null ? null : toNum(p['budget']);
    final over = b != null && total > b;
    final fg = over ? kDanger : s.onPrimaryContainer;
    return AppCard(
      color: over ? kDanger.withAlpha(28) : s.primaryContainer,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(
          b == null ? '💰 Покупки ≈ ${total.round()} ₽' : '💰 ≈ ${total.round()} ₽ из ${b.round()} ₽',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: fg),
        ),
        const SizedBox(height: 2),
        Text('≈ ${(total / shownDays / shownPeople).round()} ₽ на человека в день',
            style: TextStyle(color: fg)),
        if (b != null && b > 0) ...[
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: (total / b).clamp(0.0, 1.0).toDouble(),
              minHeight: 8,
              color: over ? kDanger : s.primary,
              backgroundColor: s.surface.withAlpha(150),
            ),
          ),
        ],
        if (over) ...[
          const SizedBox(height: 8),
          Text('Чуть выше бюджета — попробуй «Составить заново» или увеличь бюджет.',
              style: TextStyle(color: fg)),
        ],
      ]),
    );
  }

  Widget _dayCard(Map d) {
    final s = Theme.of(context).colorScheme;
    return AppCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('${d['day']}',
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
        const SizedBox(height: 4),
        for (final m in (d['meals'] as List? ?? []))
          InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                    builder: (_) => DishPage(dish: '${m['dish']}', people: shownPeople))),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(children: [
                EmojiBox(mealEmoji('${m['type']}'), size: 40),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${m['type']}',
                        style: TextStyle(fontSize: 12, color: s.onSurfaceVariant)),
                    Text('${m['dish']}', style: const TextStyle(fontWeight: FontWeight.w600)),
                  ]),
                ),
                if (m['kcal'] != null)
                  Text('${m['kcal']} ккал',
                      style: TextStyle(fontSize: 12, color: s.onSurfaceVariant)),
                const Icon(Icons.chevron_right, size: 20),
              ]),
            ),
          ),
      ]),
    );
  }

  Widget _shoppingCard(Map<String, dynamic> p) {
    final s = Theme.of(context).colorScheme;
    return AppCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('🛒 Список покупок',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
        const SizedBox(height: 6),
        for (final it in (p['shopping'] as List? ?? []))
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${it['item']} ${it['qty'] ?? ''}'.trim()),
                  if ((it['store'] ?? '').toString().isNotEmpty)
                    Text('${it['store']}',
                        style: TextStyle(fontSize: 12, color: s.onSurfaceVariant)),
                ]),
              ),
              const SizedBox(width: 8),
              Text('${toNum(it['price']).round()} ₽',
                  style: const TextStyle(fontWeight: FontWeight.w700)),
            ]),
          ),
        const SizedBox(height: 8),
        Text('Цены ориентировочные: ИИ оценивает их по городу и магазину, реальные могут отличаться.',
            style: TextStyle(fontSize: 12, color: s.onSurfaceVariant)),
        const SizedBox(height: 10),
        SizedBox(
          width: double.infinity,
          child: FilledButton.tonalIcon(
            onPressed: _toShopping,
            icon: const Icon(Icons.add_shopping_cart),
            label: const Text('Добавить всё в «Покупки»'),
          ),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = plan;
    return Scaffold(
      body: CustomScrollView(slivers: [
        bigBar(context, 'Рацион и покупки'),
        SliverToBoxAdapter(child: _controls()),
        if (busy)
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: EmptyState(
                emoji: '📅',
                title: 'Составляю меню…',
                text: 'Подбираю блюда под бюджет — это может занять до минуты.',
              ),
            ),
          )
        else if (p != null) ...[
          SliverToBoxAdapter(child: _summary(p)),
          SliverList(
            delegate: SliverChildBuilderDelegate(
              (c, i) => _dayCard((p['days'] as List)[i] as Map),
              childCount: (p['days'] as List? ?? []).length,
            ),
          ),
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 20, vertical: 2),
              child: Text('Нажми на блюдо — покажу подробный рецепт.',
                  style: TextStyle(fontSize: 12)),
            ),
          ),
          SliverToBoxAdapter(child: _shoppingCard(p)),
          const SliverToBoxAdapter(child: SizedBox(height: 24)),
        ] else
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: EmptyState(
                emoji: '📅',
                title: 'Меню на неделю',
                text: 'Выбери срок, число человек и бюджет — составлю рацион и список покупок с ценами.',
              ),
            ),
          ),
      ]),
    );
  }
}
