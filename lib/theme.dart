import 'package:flutter/material.dart';

const kSeed = Color(0xFFDE7B32);

class AppThemeController {
  static final ValueNotifier<ThemeMode> mode = ValueNotifier<ThemeMode>(ThemeMode.system);
  static void load(String value) {
    mode.value = value == 'light' ? ThemeMode.light : value == 'dark' ? ThemeMode.dark : ThemeMode.system;
  }
  static void set(ThemeMode value) => mode.value = value;
  static String get storedValue => mode.value == ThemeMode.light ? 'light' : mode.value == ThemeMode.dark ? 'dark' : 'system';
}
const kWarn = Color(0xFFF59E0B);
const kDanger = Color(0xFFE5484D);

bool isDark(BuildContext c) => Theme.of(c).brightness == Brightness.dark;

/// Цвет «поверхности» карточек: белый на светлой теме, тёмно-зелёный на тёмной.
Color cardColor(BuildContext c) => isDark(c) ? const Color(0xFF1B231E) : Colors.white;

ThemeData buildTheme(Brightness b) {
  final dark = b == Brightness.dark;
  final scheme = ColorScheme.fromSeed(seedColor: kSeed, brightness: b).copyWith(
    primary: kSeed,
    secondary: const Color(0xFFAD5C24),
    surface: dark ? const Color(0xFF111512) : const Color(0xFFF6F7F4),
  );
  return ThemeData(
    useMaterial3: true,
    fontFamily: 'sans-serif',
    visualDensity: VisualDensity.standard,
    colorScheme: scheme,
    textTheme: ThemeData(brightness: b).textTheme.copyWith(
      headlineLarge: ThemeData(brightness: b).textTheme.headlineLarge?.copyWith(fontFamily: 'sans-serif', fontWeight: FontWeight.w800, letterSpacing: -0.8),
      headlineMedium: ThemeData(brightness: b).textTheme.headlineMedium?.copyWith(fontFamily: 'sans-serif', fontWeight: FontWeight.w800, letterSpacing: -0.5),
      titleLarge: ThemeData(brightness: b).textTheme.titleLarge?.copyWith(fontFamily: 'sans-serif', fontWeight: FontWeight.w700),
      titleMedium: ThemeData(brightness: b).textTheme.titleMedium?.copyWith(fontFamily: 'sans-serif', fontWeight: FontWeight.w700),
    ),
    scaffoldBackgroundColor: scheme.surface,
    appBarTheme: AppBarTheme(
      backgroundColor: scheme.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(color: scheme.onSurface, fontSize: 22, fontWeight: FontWeight.w800, fontFamily: 'sans-serif'),
      iconTheme: IconThemeData(color: scheme.onSurface),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: dark ? const Color(0xFF202020) : const Color(0xFFFFFFFF),
      contentPadding: const EdgeInsets.symmetric(horizontal: 15, vertical: 13),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(15), borderSide: BorderSide(color: scheme.outlineVariant)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(15), borderSide: BorderSide(color: scheme.outlineVariant.withAlpha(130))),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(15), borderSide: BorderSide(color: scheme.primary, width: 1.5)),
    ),
    dividerTheme: DividerThemeData(color: scheme.outlineVariant.withAlpha(110), thickness: 1, space: 1),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    navigationBarTheme: NavigationBarThemeData(
      height: 72,
      elevation: 0,
      backgroundColor: dark ? const Color(0xFF171D19) : const Color(0xFFFFFFFF),
      surfaceTintColor: Colors.transparent,
      indicatorColor: scheme.primaryContainer,
      labelTextStyle: const WidgetStatePropertyAll(
        TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        side: BorderSide(color: scheme.outlineVariant),
      ),
    ),
    chipTheme: ChipThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      side: BorderSide(color: scheme.outlineVariant),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
    ),
  );
}

/// Карточка с мягкой рамкой и скруглением — основа всех блоков в приложении.
class AppCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry margin;
  final Color? color;
  final VoidCallback? onTap;
  const AppCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(14),
    this.margin = const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
    this.color,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    return Padding(
      padding: margin,
      child: Material(
        color: color ?? cardColor(context),
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: s.outlineVariant.withAlpha(75)),
        ),
        child: InkWell(
          onTap: onTap,
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
  }
}

/// Маленькая «таблетка» с текстом: срок, время, калории и т.п.
class Pill extends StatelessWidget {
  final String text;
  final Color? color;
  const Pill(this.text, {super.key, this.color});

  @override
  Widget build(BuildContext context) {
    final c = color ?? Theme.of(context).colorScheme.primary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
        color: c.withAlpha(32),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(text,
          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: c)),
    );
  }
}

/// Квадратик с эмодзи слева в карточках.
class EmojiBox extends StatelessWidget {
  final String emoji;
  final Color? color;
  final double size;
  const EmojiBox(this.emoji, {super.key, this.color, this.size = 46});

  @override
  Widget build(BuildContext context) {
    final c = color ?? Theme.of(context).colorScheme.primary;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: c.withAlpha(30),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Text(emoji, style: TextStyle(fontSize: size * 0.5)),
    );
  }
}

/// Пустое состояние экрана: большой эмодзи, заголовок, пояснение.
class EmptyState extends StatelessWidget {
  final String emoji;
  final String title;
  final String text;
  final Widget? action;
  const EmptyState({
    super.key,
    required this.emoji,
    required this.title,
    required this.text,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(emoji, style: const TextStyle(fontSize: 56)),
          const SizedBox(height: 12),
          Text(title,
              textAlign: TextAlign.center,
              style: t.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          Text(text,
              textAlign: TextAlign.center,
              style: t.bodyMedium?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant)),
          if (action != null) ...[const SizedBox(height: 18), action!],
        ]),
      ),
    );
  }
}

/// Заголовок экрана: большой, сворачивается при прокрутке.
SliverAppBar bigBar(BuildContext context, String title, {List<Widget> actions = const []}) {
  return SliverAppBar.large(
    title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontFamily: 'sans-serif')), 
    centerTitle: false,
    actions: actions,
    backgroundColor: Theme.of(context).colorScheme.surface,
    surfaceTintColor: Colors.transparent,
    scrolledUnderElevation: 0,
  );
}

/// Оформление полей ввода в едином стиле.
InputDecoration inputDec(BuildContext c, String label,
    {String? hint, String? helper, bool dense = false}) {
  final s = Theme.of(c).colorScheme;
  OutlineInputBorder b(Color col, [double w = 1]) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: col, width: w),
      );
  return InputDecoration(
    labelText: label,
    hintText: hint,
    helperText: helper,
    helperMaxLines: 2,
    isDense: dense,
    filled: true,
    fillColor: cardColor(c),
    border: b(s.outlineVariant),
    enabledBorder: b(s.outlineVariant),
    focusedBorder: b(s.primary, 1.8),
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
  );
}

// ── эмодзи по названию продукта ──
const Map<String, List<String>> _food = {
  '🥚': ['яйц', 'яиц'],
  '🥛': ['молок', 'кефир', 'ряженк', 'сливк', 'йогурт', 'сметан', 'простокваш'],
  '🧀': ['сыр', 'творог', 'брынз', 'моцарел', 'пармезан', 'фета'],
  '🧈': ['масл'],
  '🍪': ['печенье'],
  '🌽': ['кукуруз'], // раньше «кур», иначе кукуруза станет курицей
  '🍗': ['кур', 'цыпл', 'индейк', 'грудк', 'окороч', 'крыл'],
  '🥩': ['говяд', 'свин', 'мяс', 'фарш', 'баранин', 'телят', 'стейк', 'печень'],
  '🌭': ['колбас', 'сосиск', 'сарделк', 'ветчин', 'бекон'],
  '🐟': ['рыб', 'лосос', 'семг', 'форел', 'тунец', 'сельд', 'треск', 'минтай', 'горбуш', 'скумбри'],
  '🦐': ['кревет', 'краб', 'кальмар', 'мидии'],
  '🥔': ['картоф', 'картош'],
  '🥕': ['морков'],
  '🧅': ['лук'],
  '🧄': ['чесн'],
  '🍅': ['помидор', 'томат'],
  '🥒': ['огур', 'огурц', 'кабач'],
  '🌶️': ['перец', 'перц'],
  '🥦': ['брокколи', 'цветная'],
  '🥬': ['капуст', 'салат', 'шпинат', 'зелен', 'укроп', 'петруш', 'базилик'],
  '🍄': ['гриб', 'шампин'],
  '🍆': ['баклажан'],
  '🎃': ['тыкв'],
  '🍎': ['яблок'],
  '🍐': ['груш'],
  '🍌': ['банан'],
  '🍊': ['апельсин', 'мандарин'],
  '🍋': ['лимон'],
  '🍇': ['виноград'],
  '🍓': ['клубник', 'земляник', 'малин'],
  '🍉': ['арбуз'],
  '🍑': ['персик', 'абрикос'],
  '🍒': ['вишн', 'черешн'],
  '🍞': ['хлеб', 'батон', 'булк', 'лаваш'],
  '🍝': ['макарон', 'спагетти', 'паста', 'лапш'],
  '🍚': ['рис'],
  '🌾': ['греч', 'круп', 'овсян', 'пшен', 'перловк', 'мука', 'мук'],
  '🥫': ['консерв', 'горошек', 'фасоль', 'тушенк'],
  '🍯': ['мёд', 'мед'],
  '🍫': ['шоколад', 'конфет'],
  '🥜': ['орех', 'арахис', 'миндал'],
  '🧂': ['соль', 'сахар', 'специ'],
  '🥤': ['сок', 'лимонад', 'вода'],
  '☕': ['кофе'],
  '🍵': ['чай'],
  '🍕': ['пицц'],
};

String foodEmoji(String name) {
  final n = name.toLowerCase();
  for (final e in _food.entries) {
    for (final k in e.value) {
      if (n.contains(k)) return e.key;
    }
  }
  return '🍽️';
}

/// Эмодзи приёма пищи для рациона.
String mealEmoji(String type) {
  final t = type.toLowerCase();
  if (t.contains('завтрак')) return '🍳';
  if (t.contains('обед')) return '🍲';
  if (t.contains('ужин')) return '🍝';
  return '🍎';
}
