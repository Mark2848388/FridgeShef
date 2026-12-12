import 'package:flutter/material.dart';
import 'ai.dart';
import 'nav.dart';
import 'store.dart';
import 'theme.dart';
import 'widgets.dart';

class RecipesScreen extends StatefulWidget {
  const RecipesScreen({super.key});
  @override
  State<RecipesScreen> createState() => _RecipesScreenState();
}

class _RecipesScreenState extends State<RecipesScreen> {
  List<Map<String, dynamic>> list = [];
  bool busy = false;
  String mode = 'any';

  static const modes = {
    'any': '🍽️ Любые',
    'expiring': '⏰ Срочно использовать',
    'quick': '⚡ До 20 минут',
    'budget': '💸 Бюджетно',
    'light': '🥗 Лёгкое',
  };

  @override
  void initState() {
    super.initState();
    NavBus.tab.addListener(_onTab);
  }

  @override
  void dispose() {
    NavBus.tab.removeListener(_onTab);
    super.dispose();
  }

  void _onTab() {
    if (!mounted) return;
    if (NavBus.tab.value == NavBus.recipes && NavBus.pendingMode != null) {
      setState(() => mode = NavBus.pendingMode!);
      NavBus.pendingMode = null;
      _go();
    }
  }

  Future<void> _go() async {
    final items = Store.loadProducts();
    if (items.isEmpty) return snack(context, 'Сначала добавь продукты в холодильник.');
    setState(() => busy = true);
    try {
      list = await Ai.recipes(items, mode: mode, people: Store.people);
    } catch (e) {
      if (mounted) snack(context, '$e');
    }
    if (mounted) setState(() => busy = false);
  }

  Widget _controls() {
    final s = Theme.of(context).colorScheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(children: [
          for (final e in modes.entries)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                label: Text(e.value),
                selected: mode == e.key,
                onSelected: busy ? null : (_) => setState(() => mode = e.key),
              ),
            ),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
        child: Row(children: [
          Container(
            decoration: BoxDecoration(
              color: cardColor(context),
              borderRadius: BorderRadius.circular(30),
              border: Border.all(color: s.outlineVariant.withAlpha(110)),
            ),
            child: Row(children: [
              IconButton(
                  visualDensity: VisualDensity.compact,
                  onPressed: Store.people > 1
                      ? () => setState(() => Store.people = Store.people - 1)
                      : null,
                  icon: const Icon(Icons.remove)),
              Text('🍴 ${Store.people}',
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
              IconButton(
                  visualDensity: VisualDensity.compact,
                  onPressed: () => setState(() => Store.people = Store.people + 1),
                  icon: const Icon(Icons.add)),
            ]),
          ),
          const SizedBox(width: 10),
          Text('порций', style: TextStyle(color: s.onSurfaceVariant)),
        ]),
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: CustomScrollView(slivers: [
        bigBar(context, 'Что приготовить', actions: [
          IconButton(
            tooltip: 'Избранное',
            icon: const Icon(Icons.bookmark),
            onPressed: () => Navigator.push(
                context, MaterialPageRoute(builder: (_) => const FavoritesPage())),
          ),
          const SizedBox(width: 4),
        ]),
        SliverToBoxAdapter(child: _controls()),
        if (busy)
          const SliverFillRemaining(
            hasScrollBody: false,
            child: EmptyState(
              emoji: '👨‍🍳',
              title: 'Подбираю блюда…',
              text: 'Шеф смотрит в холодильник. Это может занять до минуты.',
            ),
          )
        else if (list.isEmpty)
          const SliverFillRemaining(
            hasScrollBody: false,
            child: EmptyState(
              emoji: '🍳',
              title: 'Что на ужин?',
              text: 'Выбери режим и нажми «Подобрать» — предложу блюда из твоих продуктов.',
            ),
          )
        else ...[
          const SliverToBoxAdapter(child: SizedBox(height: 6)),
          SliverList(
            delegate: SliverChildBuilderDelegate(
              (c, i) => RecipeCard(key: ValueKey(list[i]['title']), recipe: list[i]),
              childCount: list.length,
            ),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 96)),
        ],
      ]),
      floatingActionButton: FloatingActionButton.extended(
          onPressed: busy ? null : _go,
          icon: const Icon(Icons.auto_awesome),
          label: const Text('Подобрать')),
    );
  }
}

class FavoritesPage extends StatefulWidget {
  const FavoritesPage({super.key});
  @override
  State<FavoritesPage> createState() => _FavoritesPageState();
}

class _FavoritesPageState extends State<FavoritesPage> {
  @override
  Widget build(BuildContext context) {
    final favs = Store.favorites;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Избранные рецепты', style: TextStyle(fontWeight: FontWeight.w800)),
        backgroundColor: Theme.of(context).colorScheme.surface,
        surfaceTintColor: Colors.transparent,
      ),
      body: favs.isEmpty
          ? const EmptyState(
              emoji: '🔖',
              title: 'Пока пусто',
              text: 'Нажми закладку в рецепте — он появится здесь.',
            )
          : ListView(padding: const EdgeInsets.only(bottom: 24), children: [
              for (final r in favs)
                RecipeCard(key: ValueKey(r['title']), recipe: r, onChanged: () => setState(() {})),
            ]),
    );
  }
}
