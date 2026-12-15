import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'ai.dart';
import 'store.dart';
import 'theme.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final city = TextEditingController(text: Store.city);
  final dislikes = TextEditingController(text: Store.dislikes);
  String shop = Store.shop;
  bool notify = Store.notify;
  bool testing = false;
  ThemeMode selectedTheme = AppThemeController.mode.value;

  @override
  void dispose() {
    city.dispose();
    dislikes.dispose();
    super.dispose();
  }

  Future<void> _test() async {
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

  Widget _section(String title, List<Widget> children) {
    return AppCard(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
        const SizedBox(height: 12),
        ...children,
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Настройки', style: TextStyle(fontWeight: FontWeight.w800)),
        backgroundColor: s.surface,
        surfaceTintColor: Colors.transparent,
      ),
      body: ListView(padding: const EdgeInsets.only(bottom: 32), children: [
        _section('🎨 Внешний вид', [
          const Text('Выбери оформление приложения.'),
          const SizedBox(height: 10),
          SegmentedButton<ThemeMode>(
            segments: const [
              ButtonSegment(value: ThemeMode.light, icon: Icon(Icons.light_mode_outlined), label: Text('Светлая')),
              ButtonSegment(value: ThemeMode.dark, icon: Icon(Icons.dark_mode_outlined), label: Text('Тёмная')),
              ButtonSegment(value: ThemeMode.system, icon: Icon(Icons.settings_suggest_outlined), label: Text('Авто')),
            ],
            selected: {selectedTheme},
            onSelectionChanged: (v) {
              final next = v.first;
              setState(() => selectedTheme = next);
              AppThemeController.set(next);
              Store.themeMode = AppThemeController.storedValue;
            },
          ),
        ]),
        _section('🛒 Цены и магазины', [
          TextField(
            controller: city,
            textCapitalization: TextCapitalization.words,
            decoration: inputDec(context, 'Город (для цен)'),
            onChanged: (v) => Store.city = v.trim(),
          ),
          const SizedBox(height: 14),
          Text('Магазины', style: TextStyle(color: s.onSurfaceVariant)),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final name in const ['Все магазины', 'Пятёрочка и Магнит', 'Пятёрочка', 'Перекрёсток', 'Магнит'])
              ChoiceChip(
                label: Text(name),
                selected: shop == name,
                onSelected: (_) {
                  setState(() => shop = name);
                  Store.shop = name;
                },
              ),
          ]),
        ]),
        _section('📊 Источники цен', [
          const Text('Open Prices показывает пользовательские наблюдения с датой и местом, а не гарантированное наличие. Shopoclick предоставляет отдельную JSON/GZIP-выгрузку на город; данные обновляются примерно два раза в неделю.'),
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: s.surfaceContainerHighest.withValues(alpha: .55),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Shopoclick: тестовые выгрузки подключены', style: TextStyle(fontWeight: FontWeight.w800)),
                SizedBox(height: 5),
                Text('В приложении включены реальные тестовые каталоги: Москва — 60 043 товара, Санкт-Петербург — 46 861 товар. Дата выгрузки: 15.12.2026. Каталог можно искать в разделе «Покупки» по кнопке магазина; он работает и без Supabase.'),
                SizedBox(height: 7),
                Text('В этих файлах есть минимальная, медианная и максимальная цена по городу, но нет цен по отдельным сетям, магазинов и штрихкодов. Для цен конкретно в Пятёрочке, Магните и Перекрёстке нужен отдельный партнёрский файл. Оренбург пока не подключён.'),
              ],
            ),
          ),
          const SizedBox(height: 8),
          const Text('Для бесплатного личного проекта условия Shopoclick требуют активную ссылку-атрибуцию «Цены: Шопоклик» на экранах с ценами и запрещают перепродажу/передачу выгрузки третьим лицам.'),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () => launchUrl(Uri.parse('https://shopoclick.ru/dannye'),
              mode: LaunchMode.externalApplication),
            icon: const Icon(Icons.open_in_new),
            label: const Text('Запросить выгрузку Shopoclick'),
          ),
        ]),
        _section('🥦 Питание', [
          TextField(
            controller: dislikes,
            decoration: inputDec(context, 'Не ем / аллергия',
                helper: 'Например: грибы, орехи, свинина. Учту в рецептах, рационе и чате'),
            onChanged: (v) => Store.dislikes = v.trim(),
          ),
        ]),
        _section('⏰ Напоминания', [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Напоминать о сроках годности'),
            subtitle: const Text('Каждое утро в 9:00, если что-то скоро испортится'),
            value: notify,
            onChanged: (v) {
              setState(() => notify = v);
              Store.notify = v;
              Store.saveProducts(Store.loadProducts()); // пересобрать напоминания
            },
          ),
        ]),
        _section('🤖 ИИ-шеф', [
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: testing ? null : _test,
              icon: testing
                  ? const SizedBox(
                      width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.wifi_tethering),
              label: const Text('Проверить соединение'),
            ),
          ),
        ]),
        const SizedBox(height: 8),
        Center(
          child: Text('Настройки сохраняются автоматически',
              style: TextStyle(fontSize: 12, color: s.onSurfaceVariant)),
        ),
      ]),
    );
  }
}
