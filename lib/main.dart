import 'package:flutter/material.dart';
import 'chat_screen.dart';
import 'fridge_screen.dart';
import 'nav.dart';
import 'notify.dart';
import 'plan_screen.dart';
import 'recipes_screen.dart';
import 'shopping_screen.dart';
import 'store.dart';
import 'theme.dart';
import 'tools_screen.dart';
import 'supabase_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Store.init();
  AppThemeController.load(Store.themeMode);
  await SupabaseService.init();
  Notify.init(); // не ждём: не блокируем запуск
  runApp(const FridgeChefApp());
}

class FridgeChefApp extends StatelessWidget {
  const FridgeChefApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: AppThemeController.mode,
      builder: (context, mode, _) => MaterialApp(
      title: 'FridgeChef',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      themeMode: mode,
      home: const Home(),
    ));
  }
}

class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  bool _chatOpened = false; // чат создаём при первом заходе, чтобы не грузить фото при старте

  @override
  void initState() {
    super.initState();
    NavBus.tab.addListener(_on);
  }

  void _on() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    NavBus.tab.removeListener(_on);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Экраны внутри сами сдвигаются над клавиатурой, а нижнюю панель на время набора прячем.
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    if (NavBus.tab.value == NavBus.chef) _chatOpened = true;
    final pages = <Widget>[
      const FridgeScreen(),
      const RecipesScreen(),
      _chatOpened ? const ChatScreen() : const SizedBox.shrink(),
      const PlanScreen(),
      const ShoppingScreen(),
      const ToolsScreen(),
    ];
    return Scaffold(
      resizeToAvoidBottomInset: false,
      body: IndexedStack(index: NavBus.tab.value, children: pages),
      bottomNavigationBar: keyboard
          ? null
          : NavigationBar(
              labelBehavior: NavigationDestinationLabelBehavior.onlyShowSelected,
              selectedIndex: NavBus.tab.value,
              onDestinationSelected: (v) => NavBus.tab.value = v,
              destinations: const [
                NavigationDestination(
                  icon: Icon(Icons.kitchen_outlined),
                  selectedIcon: Icon(Icons.kitchen),
                  label: 'Холодильник',
                ),
                NavigationDestination(
                  icon: Icon(Icons.restaurant_menu),
                  label: 'Рецепты',
                ),
                NavigationDestination(
                  icon: Icon(Icons.chat_bubble_outline),
                  selectedIcon: Icon(Icons.chat_bubble),
                  label: 'Шеф',
                ),
                NavigationDestination(
                  icon: Icon(Icons.calendar_month),
                  label: 'Рацион',
                ),
                NavigationDestination(
                  icon: Icon(Icons.shopping_cart_outlined),
                  selectedIcon: Icon(Icons.shopping_cart),
                  label: 'Покупки',
                ),
                NavigationDestination(
                  icon: Icon(Icons.grid_view_rounded),
                  selectedIcon: Icon(Icons.grid_view),
                  label: 'Ещё',
                ),
              ],
            ),
    );
  }
}
