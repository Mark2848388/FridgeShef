import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'ai.dart';
import 'store.dart';

void _snack(BuildContext c, String m) =>
    ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(m)));

// ───────────────────────── Холодильник ─────────────────────────
class FridgeScreen extends StatefulWidget {
  const FridgeScreen({super.key});
  @override
  State<FridgeScreen> createState() => _FridgeScreenState();
}

class _FridgeScreenState extends State<FridgeScreen> {
  List<Product> items = Store.loadProducts();
  bool busy = false;

  Future<void> _scan(ImageSource src, {bool receipt = false}) async {
    final x = await ImagePicker().pickImage(source: src, imageQuality: 75, maxWidth: 1400);
    if (x == null) return;
    setState(() => busy = true);
    try {
      final found = receipt
          ? await Ai.scanReceipt(File(x.path))
          : await Ai.scanFridge(File(x.path));
      items.addAll(found);
      Store.saveProducts(items);
      if (mounted) _snack(context, 'Найдено продуктов: ${found.length}');
    } catch (e) {
      if (mounted) _snack(context, '$e');
    }
    if (mounted) setState(() => busy = false);
  }

  Future<void> _add() async {
    final name = TextEditingController(), qty = TextEditingController(), days = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Добавить продукт'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: name, decoration: const InputDecoration(labelText: 'Название')),
          TextField(controller: qty, decoration: const InputDecoration(labelText: 'Количество')),
          TextField(
              controller: days,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Годен ещё дней')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Отмена')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Добавить')),
        ],
      ),
    );
    if (ok == true && name.text.trim().isNotEmpty) {
      final d = int.tryParse(days.text);
      setState(() {
        items.add(Product(name.text.trim(),
            qty: qty.text.trim(),
            expires: d == null ? null : DateTime.now().add(Duration(days: d))));
        Store.saveProducts(items);
      });
    }
  }

  Color _color(int? d) {
    if (d == null) return Colors.grey;
    if (d <= 1) return Colors.red;
    if (d <= 3) return Colors.orange;
    return Colors.green;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Мой холодильник'), actions: [
        IconButton(onPressed: _add, icon: const Icon(Icons.add)),
        if (items.isNotEmpty)
          IconButton(
              onPressed: () => setState(() {
                    items.clear();
                    Store.saveProducts(items);
                  }),
              icon: const Icon(Icons.delete_sweep)),
      ]),
      body: busy
          ? const Center(child: CircularProgressIndicator())
          : items.isEmpty
              ? const Center(
                  child: Padding(
                  padding: EdgeInsets.all(32),
                  child: Text('Сфотографируй холодильник — я найду продукты и оценю сроки годности.',
                      textAlign: TextAlign.center),
                ))
              : ListView.builder(
                  itemCount: items.length,
                  itemBuilder: (c, i) {
                    final p = items[i];
                    final d = p.daysLeft;
                    return Dismissible(
                      key: ObjectKey(p),
                      onDismissed: (_) {
                        items.removeAt(i);
                        Store.saveProducts(items);
                        setState(() {});
                      },
                      background: Container(color: Colors.red),
                      child: ListTile(
                        leading: CircleAvatar(backgroundColor: _color(d), child: Text(d == null ? '?' : '$d')),
                        title: Text(p.name),
                        subtitle: Text([p.qty, d == null ? '' : (d < 0 ? 'просрочено' : 'ещё $d дн.')]
                            .where((s) => s.isNotEmpty)
                            .join(' • ')),
                      ),
                    );
                  }),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: busy ? null : _menu,
        icon: const Icon(Icons.add_a_photo),
        label: const Text('Добавить'),
      ),
    );
  }

  void _menu() {
    showModalBottomSheet(
      context: context,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: const Icon(Icons.camera_alt),
            title: const Text('Сфотографировать холодильник'),
            onTap: () { Navigator.pop(c); _scan(ImageSource.camera); },
          ),
          ListTile(
            leading: const Icon(Icons.photo),
            title: const Text('Фото холодильника из галереи'),
            onTap: () { Navigator.pop(c); _scan(ImageSource.gallery); },
          ),
          ListTile(
            leading: const Icon(Icons.receipt_long),
            title: const Text('Сфотографировать чек'),
            onTap: () { Navigator.pop(c); _scan(ImageSource.camera, receipt: true); },
          ),
          ListTile(
            leading: const Icon(Icons.receipt),
            title: const Text('Чек из галереи'),
            onTap: () { Navigator.pop(c); _scan(ImageSource.gallery, receipt: true); },
          ),
        ]),
      ),
    );
  }
}

// ───────────────────────── Рецепты ─────────────────────────
class RecipesScreen extends StatefulWidget {
  const RecipesScreen({super.key});
  @override
  State<RecipesScreen> createState() => _RecipesScreenState();
}

class _RecipesScreenState extends State<RecipesScreen> {
  List<Map<String, dynamic>> list = [];
  bool busy = false;

  Future<void> _go() async {
    final items = Store.loadProducts();
    if (items.isEmpty) return _snack(context, 'Сначала добавь продукты в холодильник.');
    setState(() => busy = true);
    try {
      list = await Ai.recipes(items);
    } catch (e) {
      if (mounted) _snack(context, '$e');
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Что приготовить')),
      body: busy
          ? const Center(child: CircularProgressIndicator())
          : list.isEmpty
              ? const Center(child: Text('Нажми кнопку — подберу блюда из твоих продуктов'))
              : ListView(
                  children: list.map((r) {
                    final buy = (r['buy'] as List? ?? []).join(', ');
                    return Card(
                      margin: const EdgeInsets.all(8),
                      child: ExpansionTile(
                        title: Text(r['title'].toString()),
                        subtitle: Text('${r['time_min'] ?? '?'} мин'
                            '${buy.isEmpty ? '' : ' • докупить: $buy'}'),
                        childrenPadding: const EdgeInsets.all(16),
                        expandedCrossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Используем: ${(r['uses'] as List? ?? []).join(', ')}'),
                          const SizedBox(height: 8),
                          ...(r['steps'] as List? ?? [])
                              .asMap()
                              .entries
                              .map((e) => Padding(
                                    padding: const EdgeInsets.symmetric(vertical: 2),
                                    child: Text('${e.key + 1}. ${e.value}'),
                                  )),
                          Align(
                            alignment: Alignment.centerRight,
                            child: TextButton.icon(
                              onPressed: () {
                                Store.addHistory(r['title'].toString());
                                _snack(context, 'Запомнил, что ты это готовишь');
                              },
                              icon: const Icon(Icons.check),
                              label: const Text('Приготовил'),
                            ),
                          ),
                        ],
                      ),
                    );
                  }).toList()),
      floatingActionButton: FloatingActionButton.extended(
          onPressed: busy ? null : _go, icon: const Icon(Icons.auto_awesome), label: const Text('Подобрать')),
    );
  }
}

// ───────────────────────── Рацион ─────────────────────────
class PlanScreen extends StatefulWidget {
  const PlanScreen({super.key});
  @override
  State<PlanScreen> createState() => _PlanScreenState();
}

class _PlanScreenState extends State<PlanScreen> {
  int days = 7, people = 2;
  final budget = TextEditingController();
  Map<String, dynamic>? plan;
  bool busy = false;

  Future<void> _go() async {
    setState(() => busy = true);
    try {
      plan = await Ai.plan(days: days, people: people, budget: budget.text.trim());
    } catch (e) {
      if (mounted) _snack(context, '$e');
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final p = plan;
    return Scaffold(
      appBar: AppBar(title: const Text('Рацион и покупки')),
      body: ListView(padding: const EdgeInsets.all(12), children: [
        Row(children: [
          Expanded(
            child: SegmentedButton<int>(
              segments: const [
                ButtonSegment(value: 1, label: Text('День')),
                ButtonSegment(value: 3, label: Text('3 дня')),
                ButtonSegment(value: 7, label: Text('Неделя')),
              ],
              selected: {days},
              onSelectionChanged: (s) => setState(() => days = s.first),
            ),
          ),
        ]),
        const SizedBox(height: 8),
        Row(children: [
          const Text('Человек:'),
          IconButton(onPressed: people > 1 ? () => setState(() => people--) : null, icon: const Icon(Icons.remove)),
          Text('$people', style: Theme.of(context).textTheme.titleMedium),
          IconButton(onPressed: () => setState(() => people++), icon: const Icon(Icons.add)),
          const SizedBox(width: 12),
          Expanded(
            child: TextField(
              controller: budget,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Бюджет, ₽', isDense: true),
            ),
          ),
        ]),
        const SizedBox(height: 8),
        FilledButton.icon(
            onPressed: busy ? null : _go, icon: const Icon(Icons.auto_awesome), label: const Text('Составить рацион')),
        if (busy) const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
        if (p != null && !busy) ...[
          const SizedBox(height: 12),
          for (final d in (p['days'] as List? ?? []))
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(d['day'].toString(), style: Theme.of(context).textTheme.titleMedium),
                  for (final m in (d['meals'] as List? ?? [])) Text('${m['type']}: ${m['dish']}'),
                ]),
              ),
            ),
          Card(
            color: Theme.of(context).colorScheme.primaryContainer,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Список покупок', style: Theme.of(context).textTheme.titleMedium),
                for (final s in (p['shopping'] as List? ?? []))
                  Text('• ${s['item']} ${s['qty'] ?? ''} — ${s['price']} ₽ (${s['store'] ?? ''})'),
                const Divider(),
                Text('Итого ≈ ${p['total']} ₽', style: const TextStyle(fontWeight: FontWeight.bold)),
                const Text('Цены ориентировочные: ИИ оценивает их по городу и магазину, '
                    'реальные могут отличаться.',
                    style: TextStyle(fontSize: 12)),
              ]),
            ),
          ),
        ],
      ]),
    );
  }
}

// ───────────────────────── Настройки ─────────────────────────
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final key = TextEditingController(text: Store.apiKey);
  final city = TextEditingController(text: Store.city);
  final model = TextEditingController(text: Store.model);
  final vision = TextEditingController(text: Store.visionModel);
  final endpoint = TextEditingController(text: Store.endpoint);
  String shop = Store.shop;
  String provider = Store.provider;
  bool notify = Store.notify;
  bool testing = false;

  void _save() {
    if (endpoint.text.trim() != Store.endpoint) Store.workingUrl = '';
    Store.provider = provider;
    Store.endpoint = endpoint.text.trim();
    Store.apiKey = key.text.trim();
    Store.model = model.text.trim();
    Store.visionModel = vision.text.trim();
    Store.city = city.text.trim();
    Store.shop = shop;
    Store.notify = notify;
    Store.saveProducts(Store.loadProducts()); // пересобрать напоминания
  }

  Future<void> _test() async {
    _save();
    setState(() => testing = true);
    String msg;
    try {
      msg = 'Работает ✅\nОтвет модели: ${await Ai.ping()}';
    } catch (e) {
      msg = 'Не получилось ❌\n$e';
    }
    if (!mounted) return;
    setState(() => testing = false);
    showDialog(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Проверка соединения'),
        content: SingleChildScrollView(child: SelectableText(msg)),
        actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('OK'))],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Настройки')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        DropdownButtonFormField<String>(
          value: provider,
          decoration: const InputDecoration(labelText: 'Провайдер ИИ'),
          items: const [
            DropdownMenuItem(value: 'openai', child: Text('OpenAI-совместимый (Groq / прокси)')),
            DropdownMenuItem(value: 'anthropic', child: Text('Anthropic (Claude)')),
          ],
          onChanged: (v) => setState(() {
            provider = v!;
            if (v == 'anthropic') {
              endpoint.text = 'https://api.anthropic.com/v1/messages';
              model.text = 'claude-sonnet-4-6';
              vision.text = 'claude-sonnet-4-6';
            } else {
              endpoint.text = Store.defaultProxy;
              model.text = 'llama-3.3-70b-versatile';
              vision.text = 'meta-llama/llama-4-scout-17b-16e-instruct';
            }
          }),
        ),
        const SizedBox(height: 12),
        TextField(controller: endpoint, decoration: const InputDecoration(labelText: 'Адрес API (URL)')),
        const SizedBox(height: 12),
        TextField(
            controller: key,
            obscureText: true,
            decoration: const InputDecoration(
                labelText: 'API-ключ (необязательно для прокси)',
                helperText: 'Хранится только на телефоне')),
        const SizedBox(height: 12),
        TextField(controller: model, decoration: const InputDecoration(labelText: 'Модель для текста')),
        const SizedBox(height: 12),
        TextField(controller: vision, decoration: const InputDecoration(labelText: 'Модель для фото (vision)')),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: testing ? null : _test,
          icon: testing
              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.wifi_tethering),
          label: const Text('Проверить соединение'),
        ),
        const Divider(height: 32),
        TextField(controller: city, decoration: const InputDecoration(labelText: 'Город')),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          value: shop,
          decoration: const InputDecoration(labelText: 'Магазины'),
          items: const ['Пятёрочка и Магнит', 'Пятёрочка', 'Магнит']
              .map((s) => DropdownMenuItem(value: s, child: Text(s)))
              .toList(),
          onChanged: (v) => setState(() => shop = v!),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Напоминать о сроках годности'),
          subtitle: const Text('Каждое утро в 9:00, если что-то скоро испортится'),
          value: notify,
          onChanged: (v) => setState(() => notify = v),
        ),
        const SizedBox(height: 12),
        FilledButton(
          onPressed: () {
            _save();
            _snack(context, 'Сохранено');
          },
          child: const Text('Сохранить'),
        ),
      ]),
    );
  }
}
