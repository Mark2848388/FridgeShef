import 'package:flutter/material.dart';
import 'ai.dart';
import 'media.dart';
import 'store.dart';
import 'theme.dart';

void snack(BuildContext c, String m) {
  final sm = ScaffoldMessenger.of(c);
  sm.clearSnackBars();
  sm.showSnackBar(SnackBar(content: Text(m)));
}

String _s(dynamic v) => v == null ? '' : v.toString();

/// Добавляет в список покупок то, чего нет в холодильнике.
void addMissingToShopping(BuildContext context, Map<String, dynamic> r) {
  final missing = <Map<String, dynamic>>[];
  for (final e in (r['ingredients'] as List? ?? [])) {
    if (e is Map && e['have'] != true) {
      missing.add({'item': _s(e['name']), 'qty': _s(e['qty'])});
    }
  }
  if (missing.isEmpty) return snack(context, 'Всё уже есть дома 🎉');
  final n = Store.addShopping(missing);
  snack(context, n == 0 ? 'Эти продукты уже в списке покупок' : 'В список покупок добавлено: $n');
}

/// «Приготовил»: запоминаем блюдо и предлагаем списать использованные продукты.
Future<void> cooked(BuildContext context, Map<String, dynamic> r) async {
  Store.addHistory(_s(r['title']));
  final ings = (r['ingredients'] as List? ?? [])
      .map((e) => (e is Map ? _s(e['name']) : _s(e)).toLowerCase().trim())
      .where((e) => e.isNotEmpty)
      .toList();
  final items = Store.loadProducts();
  final idx = <int>[];
  for (var i = 0; i < items.length; i++) {
    final n = items[i].name.toLowerCase().trim();
    if (n.length < 3) continue;
    if (ings.any((g) => g.contains(n) || (g.length >= 3 && n.contains(g)))) idx.add(i);
  }
  if (idx.isEmpty) return snack(context, 'Запомнил, что ты это готовишь 👍');

  final selected = idx.toSet();
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, setSt) => AlertDialog(
        title: const Text('Списать из холодильника?'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            for (final i in idx)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: selected.contains(i),
                title: Text('${foodEmoji(items[i].name)}  ${items[i].name} ${items[i].qty}'.trim()),
                onChanged: (v) => setSt(() => v == true ? selected.add(i) : selected.remove(i)),
              ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Оставить')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Списать')),
        ],
      ),
    ),
  );
  if (ok == true) {
    final rest = <Product>[];
    for (var i = 0; i < items.length; i++) {
      if (!selected.contains(i)) rest.add(items[i]);
    }
    Store.saveProducts(rest);
    if (context.mounted) snack(context, 'Списано: ${selected.length}. Приятного аппетита!');
  }
}

/// Фото блюда (из Википедии) + кнопки «Видео» и «Ещё фото».
class DishMedia extends StatefulWidget {
  final String dish;
  final String? dishEn;
  const DishMedia({super.key, required this.dish, this.dishEn});

  @override
  State<DishMedia> createState() => _DishMediaState();
}

class _DishMediaState extends State<DishMedia> {
  late Future<DishPhoto?> _f = Media.photo(widget.dish, dishEn: widget.dishEn);

  @override
  void didUpdateWidget(DishMedia old) {
    super.didUpdateWidget(old);
    if (old.dish != widget.dish || old.dishEn != widget.dishEn) {
      _f = Media.photo(widget.dish, dishEn: widget.dishEn);
    }
  }

  Widget _frame(BuildContext c, Widget child) => ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: AspectRatio(
          aspectRatio: 16 / 10,
          child: Container(
            color: Theme.of(c).colorScheme.surfaceContainerHigh,
            alignment: Alignment.center,
            child: child,
          ),
        ),
      );

  Widget _link(String label, Uri url) => OutlinedButton(
        style: OutlinedButton.styleFrom(
          visualDensity: VisualDensity.compact,
          padding: const EdgeInsets.symmetric(horizontal: 12),
        ),
        onPressed: () async {
          final ok = await Media.open(url);
          if (!ok && mounted) snack(context, 'Не удалось открыть ссылку');
        },
        child: Text(label),
      );

  @override
  Widget build(BuildContext context) {
    final q = widget.dish;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      FutureBuilder<DishPhoto?>(
        future: _f,
        builder: (c, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return _frame(c, const CircularProgressIndicator(strokeWidth: 2));
          }
          final ph = snap.data;
          if (ph == null) return const SizedBox.shrink();
          return ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: AspectRatio(
              aspectRatio: 16 / 10,
              child: Stack(fit: StackFit.expand, children: [
                Image.network(
                  ph.url,
                  fit: BoxFit.cover,
                  headers: Media.imageHeaders,
                  loadingBuilder: (c, child, p) => p == null
                      ? child
                      : Container(
                          color: Theme.of(c).colorScheme.surfaceContainerHigh,
                          alignment: Alignment.center,
                          child: const CircularProgressIndicator(strokeWidth: 2),
                        ),
                  errorBuilder: (c, e, st) => Container(
                    color: Theme.of(c).colorScheme.surfaceContainerHigh,
                    alignment: Alignment.center,
                    child: const Text('🍽️', style: TextStyle(fontSize: 40)),
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(12, 18, 12, 8),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Colors.transparent, Colors.black.withAlpha(150)],
                      ),
                    ),
                    child: Text(
                      'Фото: Википедия — ${ph.title}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white, fontSize: 11),
                    ),
                  ),
                ),
              ]),
            ),
          );
        },
      ),
      const SizedBox(height: 8),
      Wrap(spacing: 8, runSpacing: 6, children: [
        _link('▶ YouTube', Media.youtube(q)),
        _link('▶ RuTube', Media.rutube(q)),
        _link('🖼 Ещё фото', Media.images(q)),
      ]),
    ]);
  }
}

/// Карточка рецепта: фото, КБЖУ, ингредиенты, шаги, избранное, покупки, «приготовил».
class RecipeCard extends StatefulWidget {
  final Map<String, dynamic> recipe;
  final bool expanded;
  final bool showMedia;
  final EdgeInsetsGeometry margin;
  final VoidCallback? onChanged;
  const RecipeCard({
    super.key,
    required this.recipe,
    this.expanded = false,
    this.showMedia = true,
    this.margin = const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
    this.onChanged,
  });

  @override
  State<RecipeCard> createState() => _RecipeCardState();
}

class _RecipeCardState extends State<RecipeCard> {
  Map<String, dynamic> get r => widget.recipe;

  Widget _macro(String label, dynamic v, Color color) => Expanded(
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 3),
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: color.withAlpha(28),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(children: [
            Text('${_s(v)} г', style: const TextStyle(fontWeight: FontWeight.w800)),
            const SizedBox(height: 2),
            Text(label, style: TextStyle(fontSize: 11, color: color, fontWeight: FontWeight.w600)),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final title = _s(r['title']);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final muted = TextStyle(color: scheme.onSurfaceVariant);
    final ings = (r['ingredients'] as List? ?? []);
    final steps = (r['steps'] as List? ?? []);
    final fav = Store.isFavorite(title);

    return AppCard(
      margin: widget.margin,
      padding: EdgeInsets.zero,
      child: ExpansionTile(
        initiallyExpanded: widget.expanded,
        shape: const Border(),
        collapsedShape: const Border(),
        tilePadding: const EdgeInsets.fromLTRB(14, 6, 14, 6),
        childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        leading: EmojiBox(foodEmoji(title)),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Wrap(spacing: 6, runSpacing: 4, children: [
            if (r['time_min'] != null) Pill('⏱ ${r['time_min']} мин'),
            if (_s(r['difficulty']).isNotEmpty) Pill(_s(r['difficulty']), color: scheme.tertiary),
            if (r['kcal'] != null) Pill('🔥 ${r['kcal']} ккал', color: kWarn),
          ]),
        ),
        children: <Widget>[
          if (widget.showMedia) ...[
            DishMedia(dish: title),
            const SizedBox(height: 14),
          ],
          if (r['protein'] != null) ...[
            Text('На одну порцию', style: muted.copyWith(fontSize: 12)),
            const SizedBox(height: 6),
            Row(children: [
              _macro('белки', r['protein'], scheme.primary),
              _macro('жиры', r['fat'], kWarn),
              _macro('углеводы', r['carbs'], scheme.tertiary),
            ]),
            const SizedBox(height: 14),
          ],
          Text(
            r['servings'] != null ? 'Ингредиенты · порций: ${r['servings']}' : 'Ингредиенты',
            style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 6),
          for (final e in ings)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: Icon(
                    (e is Map && e['have'] == true) ? Icons.check_circle : Icons.shopping_cart_outlined,
                    size: 18,
                    color: (e is Map && e['have'] == true) ? scheme.primary : kWarn,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(child: Text(e is Map ? _s(e['name']) : _s(e))),
                const SizedBox(width: 8),
                Text(e is Map ? _s(e['qty']) : '', style: muted),
              ]),
            ),
          const SizedBox(height: 14),
          Text('Приготовление',
              style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          for (var i = 0; i < steps.length; i++)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Container(
                  width: 24,
                  height: 24,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: scheme.primaryContainer, shape: BoxShape.circle),
                  child: Text('${i + 1}',
                      style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: scheme.onPrimaryContainer)),
                ),
                const SizedBox(width: 10),
                Expanded(child: Text(_s(steps[i]), style: const TextStyle(height: 1.4))),
              ]),
            ),
          if (_s(r['tip']).isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: kWarn.withAlpha(34),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Text('💡 ${_s(r['tip'])}', style: const TextStyle(height: 1.35)),
            ),
          ],
          const SizedBox(height: 10),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              IconButton(
                tooltip: 'В избранное',
                icon: Icon(fav ? Icons.bookmark : Icons.bookmark_border),
                onPressed: () {
                  Store.toggleFavorite(Map<String, dynamic>.from(r));
                  setState(() {});
                  widget.onChanged?.call();
                },
              ),
              TextButton.icon(
                onPressed: () => addMissingToShopping(context, r),
                icon: const Icon(Icons.add_shopping_cart),
                label: const Text('В покупки'),
              ),
              FilledButton.icon(
                onPressed: () => cooked(context, r),
                icon: const Icon(Icons.check),
                label: const Text('Приготовил'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Страница рецепта одного блюда из рациона: рецепт запрашивается у ИИ.
class DishPage extends StatefulWidget {
  final String dish;
  final int people;
  const DishPage({super.key, required this.dish, required this.people});

  @override
  State<DishPage> createState() => _DishPageState();
}

class _DishPageState extends State<DishPage> {
  late Future<Map<String, dynamic>> _f;

  @override
  void initState() {
    super.initState();
    _f = Ai.recipeFor(widget.dish, widget.people);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.dish, maxLines: 1, overflow: TextOverflow.ellipsis),
        backgroundColor: Theme.of(context).colorScheme.surface,
        surfaceTintColor: Colors.transparent,
      ),
      body: FutureBuilder<Map<String, dynamic>>(
        future: _f,
        builder: (c, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const EmptyState(
              emoji: '👨‍🍳',
              title: 'Шеф пишет рецепт…',
              text: 'Обычно это занимает 10–20 секунд.',
            );
          }
          if (snap.hasError) {
            return EmptyState(
              emoji: '😕',
              title: 'Не получилось',
              text: '${snap.error}',
              action: FilledButton(
                onPressed: () => setState(() => _f = Ai.recipeFor(widget.dish, widget.people)),
                child: const Text('Повторить'),
              ),
            );
          }
          return ListView(
            padding: const EdgeInsets.only(bottom: 24),
            children: [RecipeCard(recipe: snap.data!, expanded: true)],
          );
        },
      ),
    );
  }
}
