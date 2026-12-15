import 'package:flutter/material.dart';
import 'ai.dart';
import 'nav.dart';
import 'store.dart';
import 'theme.dart';
import 'widgets.dart';
import 'recipe_import.dart';

class RecipesScreen extends StatefulWidget {
  const RecipesScreen({super.key});
  @override
  State<RecipesScreen> createState() => _RecipesScreenState();
}

class _RecipesScreenState extends State<RecipesScreen> {
  List<Map<String, dynamic>> list = [];
  Map<String, dynamic>? daily;
  bool busy = false;
  bool dailyBusy = false;
  String mode = 'any';
  String query = '';
  final search = TextEditingController();

  static const modes = {
    'any': 'Все',
    'expiring': 'Скоро испортятся',
    'quick': 'До 20 минут',
    'budget': 'Бюджетные',
    'light': 'Полегче',
  };

  String get _today {
    final n = DateTime.now();
    return '${n.year}-${n.month.toString().padLeft(2, '0')}-${n.day.toString().padLeft(2, '0')}';
  }

  @override
  void initState() {
    super.initState();
    NavBus.tab.addListener(_onTab);
    daily = Store.dailyRecipeDate == _today ? Store.dailyRecipe : null;
    if (daily == null) _loadDaily();
  }

  @override
  void dispose() {
    NavBus.tab.removeListener(_onTab);
    search.dispose();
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

  Future<void> _loadDaily({bool force = false}) async {
    if (dailyBusy) return;
    if (!force && Store.dailyRecipeDate == _today && Store.dailyRecipe != null) {
      if (mounted) setState(() => daily = Store.dailyRecipe);
      return;
    }
    final items = Store.loadProducts();
    if (items.isEmpty) return;
    setState(() => dailyBusy = true);
    try {
      final candidates = await Ai.recipes(items, mode: 'any', people: Store.people);
      if (candidates.isNotEmpty) {
        final index = _today.hashCode.abs() % candidates.length;
        final chosen = candidates[index];
        Store.saveDailyRecipe(chosen, _today);
        if (mounted) setState(() => daily = chosen);
      }
    } catch (_) {
      // Recipe of the day remains available offline when it was generated earlier.
    }
    if (mounted) setState(() => dailyBusy = false);
  }

  Future<void> _importRecipe() async {
    final url = TextEditingController();
    final accepted = await showDialog<bool>(context: context, builder: (c) => AlertDialog(
      title: const Text('Импорт рецепта по ссылке'),
      content: TextField(controller: url, keyboardType: TextInputType.url, autofocus: true,
        decoration: const InputDecoration(hintText: 'https:// сайт с рецептом')),
      actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Отмена')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Импортировать'))],
    ));
    if (accepted != true || url.text.trim().isEmpty || !mounted) { url.dispose(); return; }
    setState(() => busy = true);
    try {
      final recipe = await RecipeImport.fromUrl(url.text.trim());
      if (!Store.isFavorite('${recipe['title']}')) Store.toggleFavorite(recipe);
      if (mounted) snack(context, '«${recipe['title']}» добавлен в избранное. Открой закладки, чтобы готовить.');
    } catch (e) {
      if (mounted) snack(context, '$e');
    }
    url.dispose();
    if (mounted) setState(() => busy = false);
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

  Widget _dailyCard() {
    final s = Theme.of(context).colorScheme;
    return AppCard(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(width: 38, height: 38,
            decoration: BoxDecoration(color: s.primaryContainer, borderRadius: BorderRadius.circular(12)),
            child: Icon(Icons.auto_awesome, color: s.onPrimaryContainer)),
          const SizedBox(width: 10),
          const Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('РЕЦЕПТ ДНЯ', style: TextStyle(fontSize: 11, letterSpacing: 1.2, fontWeight: FontWeight.w800)),
            SizedBox(height: 2), Text('Идея на сегодня', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          ])),
          IconButton(onPressed: dailyBusy ? null : () => _loadDaily(force: true),
            tooltip: 'Обновить рецепт дня', icon: const Icon(Icons.refresh)),
        ]),
        const SizedBox(height: 10),
        if (dailyBusy && daily == null)
          const LinearProgressIndicator(minHeight: 3)
        else if (daily != null) ...[
          Text('${daily!['title'] ?? 'Блюдо дня'}', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
          const SizedBox(height: 5),
          Wrap(spacing: 7, runSpacing: 5, children: [
            if (daily!['time_min'] != null) Pill('⏱ ${daily!['time_min']} мин'),
            if (daily!['kcal'] != null) Pill('🔥 ${daily!['kcal']} ккал'),
            if (daily!['difficulty'] != null) Pill('${daily!['difficulty']}'),
          ]),
          const SizedBox(height: 8),
          RecipeCard(recipe: daily!, showMedia: true, margin: EdgeInsets.zero),
        ] else
          Text(Store.loadProducts().isEmpty
              ? 'Добавь продукты в холодильник — подберу блюдо из того, что уже есть.'
              : 'Не удалось получить рецепт. Нажми обновить, чтобы попробовать ещё раз.',
              style: TextStyle(color: s.onSurfaceVariant)),
      ]),
    );
  }

  Widget _controls() {
    final s = Theme.of(context).colorScheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
        child: TextField(controller: search,
          onChanged: (v) => setState(() => query = v.trim().toLowerCase()),
          decoration: InputDecoration(
            hintText: 'Найти рецепт в подборке', prefixIcon: const Icon(Icons.search),
            suffixIcon: query.isEmpty ? null : IconButton(icon: const Icon(Icons.close),
              onPressed: () { search.clear(); setState(() => query = ''); }),
            filled: true, fillColor: cardColor(context),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
          ))),
      SingleChildScrollView(scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(children: [
          for (final e in modes.entries)
            Padding(padding: const EdgeInsets.only(right: 7),
              child: ChoiceChip(label: Text(e.value), selected: mode == e.key,
                onSelected: busy ? null : (_) => setState(() => mode = e.key))),
        ])),
      Padding(padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
        child: Row(children: [
          Container(decoration: BoxDecoration(color: cardColor(context),
            borderRadius: BorderRadius.circular(30), border: Border.all(color: s.outlineVariant.withAlpha(110))),
            child: Row(children: [
              IconButton(visualDensity: VisualDensity.compact,
                onPressed: Store.people > 1 ? () => setState(() => Store.people = Store.people - 1) : null,
                icon: const Icon(Icons.remove)),
              Text('🍴 ${Store.people}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
              IconButton(visualDensity: VisualDensity.compact,
                onPressed: () => setState(() => Store.people = (Store.people + 1).clamp(1, 20).toInt()),
                icon: const Icon(Icons.add)),
            ])),
          const SizedBox(width: 10), Text('порций', style: TextStyle(color: s.onSurfaceVariant)),
          const Spacer(),
          TextButton.icon(onPressed: () => Navigator.push(context,
            MaterialPageRoute(builder: (_) => const FavoritesPage())),
            icon: const Icon(Icons.bookmark_border, size: 18), label: const Text('Избранное')),
        ])),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final filtered = list.where((r) => '${r['title'] ?? ''}'.toLowerCase().contains(query)).toList();
    final history = Store.history.reversed.take(5).toList();
    return Scaffold(
      body: CustomScrollView(slivers: [
        bigBar(context, 'Рецепты', actions: [
          IconButton(tooltip: 'Импорт рецепта по ссылке', icon: const Icon(Icons.link), onPressed: busy ? null : _importRecipe),
          IconButton(tooltip: 'История готовки', icon: const Icon(Icons.history),
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const CookingHistoryPage()))),
          const SizedBox(width: 4),
        ]),
        SliverToBoxAdapter(child: _dailyCard()),
        SliverToBoxAdapter(child: _controls()),
        if (history.isNotEmpty)
          SliverToBoxAdapter(child: Padding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Text('Недавно готовили', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)))),
        if (history.isNotEmpty)
          SliverToBoxAdapter(child: SizedBox(height: 42, child: ListView(scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            children: [for (final h in history) Padding(padding: const EdgeInsets.only(right: 7),
              child: ActionChip(avatar: const Icon(Icons.history, size: 16), label: Text(h),
                onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => DishPage(dish: h, people: Store.people)))))]))),
        if (busy)
          const SliverFillRemaining(hasScrollBody: false, child: EmptyState(emoji: '👨‍🍳', title: 'Подбираю блюда…', text: 'Шеф изучает продукты в холодильнике.'))
        else if (list.isEmpty)
          const SliverToBoxAdapter(child: Padding(padding: EdgeInsets.only(top: 18), child: EmptyState(
            emoji: '🍳', title: 'Подберём что-нибудь вкусное?', text: 'Выбери фильтр и нажми «Подобрать рецепты».')))
        else if (filtered.isEmpty)
          const SliverToBoxAdapter(child: Padding(padding: EdgeInsets.all(24), child: Center(child: Text('Ничего не найдено. Измени запрос.'))))
        else ...[
          SliverToBoxAdapter(child: Padding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Text('Подборка для тебя · ${filtered.length}', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)))),
          SliverList(delegate: SliverChildBuilderDelegate((c, i) =>
            RecipeCard(key: ValueKey(filtered[i]['title']), recipe: filtered[i]), childCount: filtered.length)),
          const SliverToBoxAdapter(child: SizedBox(height: 100)),
        ],
      ]),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: busy ? null : _go,
        icon: const Icon(Icons.restaurant), label: const Text('Подобрать рецепты')),
    );
  }
}

class CookingHistoryPage extends StatelessWidget {
  const CookingHistoryPage({super.key});
  @override
  Widget build(BuildContext context) {
    final items = Store.history.reversed.toList();
    return Scaffold(appBar: AppBar(title: const Text('История готовки')),
      body: items.isEmpty
        ? const EmptyState(emoji: '🍽️', title: 'Пока пусто', text: 'Приготовленные блюда появятся здесь.')
        : ListView.separated(padding: const EdgeInsets.all(16), itemCount: items.length,
          separatorBuilder: (_, __) => const SizedBox(height: 6),
          itemBuilder: (c, i) => ListTile(tileColor: cardColor(context), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            leading: const Icon(Icons.restaurant), title: Text(items[i]),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => DishPage(dish: items[i], people: Store.people))))));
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
    return Scaffold(appBar: AppBar(title: const Text('Избранные рецепты')),
      body: favs.isEmpty
        ? const EmptyState(emoji: '🔖', title: 'Пока пусто', text: 'Нажми закладку в рецепте — он появится здесь.')
        : ListView(padding: const EdgeInsets.only(bottom: 24), children: [
            for (final r in favs) RecipeCard(key: ValueKey(r['title']), recipe: r, onChanged: () => setState(() {})),
          ]));
  }
}
