import 'dart:async';
import 'dart:ui' show FontFeature;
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

/// Фотография блюда из каталога рецептов с резервным источником + ссылки на поиск.
class DishMedia extends StatefulWidget {
  final String dish;
  final String? dishEn;
  final bool showLinks;
  const DishMedia({super.key, required this.dish, this.dishEn, this.showLinks = true});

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
          if (ph == null) return _frame(c, Column(mainAxisSize: MainAxisSize.min, children: [const Icon(Icons.restaurant_outlined, size: 34), const SizedBox(height: 5), Text('Подходящее фото не найдено', style: TextStyle(color: Theme.of(c).colorScheme.onSurfaceVariant, fontSize: 12))]));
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
                      'Фото: ${ph.source} — ${ph.title}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white, fontSize: 10, height: 1.2),
                    ),
                  ),
                ),
              ]),
            ),
          );
        },
      ),
      if (widget.showLinks) ...[
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 6, children: [
          _link('▶ YouTube', Media.youtube(q)),
          _link('▶ RuTube', Media.rutube(q)),
          _link('🖼 Ещё фото', Media.images(q)),
        ]),
      ],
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
  late int _servings;
  @override
  void initState() {
    super.initState();
    _servings = (r['servings'] is num ? (r['servings'] as num).toInt() : Store.people).clamp(1, 20).toInt();
  }

  String _scaledQty(String raw) {
    final base = (r['servings'] is num ? (r['servings'] as num).toDouble() : 2.0).clamp(1, 100);
    final factor = _servings / base;
    return raw.replaceFirstMapped(RegExp(r'^\s*(\d+(?:[.,]\d+)?)'), (m) {
      final value = double.tryParse(m.group(1)!.replaceAll(',', '.'));
      if (value == null) return m.group(0)!;
      final scaled = value * factor;
      final text = scaled == scaled.roundToDouble() ? scaled.toInt().toString() : scaled.toStringAsFixed(1).replaceAll('.', ',');
      return '${m.group(0)!.startsWith(' ') ? ' ' : ''}$text';
    });
  }

  Future<void> _startTimer(String step) async {
    final match = RegExp(r'(\d+)\s*(?:минут|мин\b)', caseSensitive: false).firstMatch(step);
    final minutes = match == null ? 5 : int.tryParse(match.group(1)!) ?? 5;
    await showDialog<void>(context: context, builder: (c) => _StepTimerDialog(minutes: minutes));
  }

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
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (widget.showMedia) Padding(
          padding: const EdgeInsets.fromLTRB(10, 10, 10, 0),
          child: DishMedia(dish: title, showLinks: false),
        ),
        ExpansionTile(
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
          if (ings.isNotEmpty) ...[
            Builder(builder: (context) {
              final have = ings.where((e) => e is Map && e['have'] == true).length;
              final ratio = have / ings.length;
              return Padding(padding: const EdgeInsets.only(bottom: 10), child: Column(
                crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [Text('Совпадение с холодильником', style: muted.copyWith(fontSize: 12)),
                    const Spacer(), Text('$have из ${ings.length}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12))]),
                  const SizedBox(height: 5), LinearProgressIndicator(value: ratio, minHeight: 5,
                    borderRadius: BorderRadius.circular(8)),
                ]));
            }),
          ],
          Row(children: [
            Expanded(child: Text('Ингредиенты · $_servings порц.',
              style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800))),
            IconButton(visualDensity: VisualDensity.compact, onPressed: _servings > 1 ? () => setState(() => _servings--) : null,
              icon: const Icon(Icons.remove_circle_outline, size: 20)),
            Text('$_servings', style: const TextStyle(fontWeight: FontWeight.w800)),
            IconButton(visualDensity: VisualDensity.compact, onPressed: _servings < 20 ? () => setState(() => _servings++) : null,
              icon: const Icon(Icons.add_circle_outline, size: 20)),
          ]),
          const SizedBox(height: 6),
          for (var i = 0; i < ings.length; i++)
            Builder(builder: (context) {
              final e = ings[i];
              final key = '$i';
              final checks = Store.recipeChecks(title);
              final checked = checks[key] == true;
              final name = e is Map ? _s(e['name']) : _s(e);
              final qty = e is Map ? _scaledQty(_s(e['qty'])) : '';
              return Padding(padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(children: [
                  Checkbox(value: checked, visualDensity: VisualDensity.compact,
                    onChanged: (v) { Store.setRecipeCheck(title, key, v == true); setState(() {}); }),
                  Expanded(child: Text(name, style: TextStyle(
                    decoration: checked ? TextDecoration.lineThrough : null,
                    color: checked ? scheme.onSurfaceVariant : null))),
                  const SizedBox(width: 8), Text(qty, style: muted),
                ]));
            }),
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
                IconButton(tooltip: 'Таймер шага', visualDensity: VisualDensity.compact,
                  onPressed: () => _startTimer(_s(steps[i])), icon: const Icon(Icons.timer_outlined, size: 20)),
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
              if (_s(r['source_url']).startsWith('https://'))
                TextButton.icon(
                  onPressed: () => Media.open(Uri.parse(_s(r['source_url']))),
                  icon: const Icon(Icons.open_in_new, size: 17),
                  label: const Text('Источник'),
                ),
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
              OutlinedButton.icon(
                onPressed: () => Navigator.push(context, MaterialPageRoute(
                  builder: (_) => CookingModePage(recipe: Map<String, dynamic>.from(r)))),
                icon: const Icon(Icons.soup_kitchen_outlined),
                label: const Text('Готовить'),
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
      ]),
    );
  }
}

/// Полноэкранный пошаговый режим готовки.
class CookingModePage extends StatefulWidget {
  final Map<String, dynamic> recipe;
  const CookingModePage({super.key, required this.recipe});
  @override
  State<CookingModePage> createState() => _CookingModePageState();
}

class _CookingModePageState extends State<CookingModePage> {
  int step = 0;
  @override
  Widget build(BuildContext context) {
    final steps = (widget.recipe['steps'] as List? ?? []).map((e) => e.toString()).toList();
    final title = '${widget.recipe['title'] ?? 'Готовка'}';
    if (steps.isEmpty) return Scaffold(appBar: AppBar(title: Text(title)), body: const Center(child: Text('Шаги рецепта не найдены.')));
    return Scaffold(
      appBar: AppBar(title: const Text('Режим готовки'), actions: [
        IconButton(tooltip: 'Таймер', onPressed: () async {
          final m = RegExp(r'(\d+)\s*(?:минут|мин\b)', caseSensitive: false).firstMatch(steps[step]);
          await showDialog<void>(context: context, builder: (_) => _StepTimerDialog(minutes: m == null ? 5 : int.tryParse(m.group(1)!) ?? 5));
        }, icon: const Icon(Icons.timer_outlined)),
      ]),
      body: SafeArea(child: Padding(padding: const EdgeInsets.all(22), child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(title, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
          const SizedBox(height: 18), LinearProgressIndicator(value: (step + 1) / steps.length, minHeight: 6),
          const SizedBox(height: 10), Text('ШАГ ${step + 1} ИЗ ${steps.length}', style: const TextStyle(letterSpacing: 1.1, fontWeight: FontWeight.w800)),
          const Spacer(),
          Center(child: Text('${step + 1}', style: TextStyle(fontSize: 64, fontWeight: FontWeight.w800, color: Theme.of(context).colorScheme.primary))),
          const SizedBox(height: 20), Text(steps[step], textAlign: TextAlign.center, style: Theme.of(context).textTheme.headlineSmall?.copyWith(height: 1.35)),
          const Spacer(),
          Row(children: [
            Expanded(child: OutlinedButton.icon(onPressed: step > 0 ? () => setState(() => step--) : null,
              icon: const Icon(Icons.chevron_left), label: const Text('Назад'))),
            const SizedBox(width: 10),
            Expanded(child: FilledButton.icon(onPressed: step < steps.length - 1
              ? () => setState(() => step++) : () => Navigator.pop(context),
              icon: Icon(step < steps.length - 1 ? Icons.chevron_right : Icons.check),
              label: Text(step < steps.length - 1 ? 'Далее' : 'Готово'))),
          ]),
        ]))),
    );
  }
}

class _StepTimerDialog extends StatefulWidget {
  final int minutes;
  const _StepTimerDialog({required this.minutes});
  @override
  State<_StepTimerDialog> createState() => _StepTimerDialogState();
}

class _StepTimerDialogState extends State<_StepTimerDialog> {
  Timer? timer;
  late int remaining;
  bool running = false;
  @override
  void initState() { super.initState(); remaining = widget.minutes.clamp(1, 180).toInt() * 60; }
  @override
  void dispose() { timer?.cancel(); super.dispose(); }
  void start() {
    timer?.cancel(); setState(() => running = true);
    timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (remaining <= 1) { t.cancel(); if (mounted) setState(() { remaining = 0; running = false; }); }
      else if (mounted) setState(() => remaining--);
    });
  }
  @override
  Widget build(BuildContext context) {
    final mm = (remaining ~/ 60).toString().padLeft(2, '0');
    final ss = (remaining % 60).toString().padLeft(2, '0');
    return AlertDialog(title: const Text('Таймер готовки'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        Text('$mm:$ss', style: const TextStyle(fontSize: 42, fontWeight: FontWeight.w800, fontFeatures: [FontFeature.tabularFigures()])),
        Text(remaining == 0 ? 'Время вышло!' : running ? 'Таймер запущен' : 'Оценочное время шага'),
      ]),
      actions: [
        TextButton(onPressed: () { timer?.cancel(); setState(() { remaining = widget.minutes.clamp(1, 180).toInt() * 60; running = false; }); }, child: const Text('Сбросить')),
        FilledButton(onPressed: remaining == 0 ? () => Navigator.pop(context) : running ? null : start,
          child: Text(remaining == 0 ? 'Закрыть' : 'Старт')),
      ]);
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
