import 'package:flutter/foundation.dart';

/// Простая «шина» для переключения вкладок и передачи режима подбора рецептов.
class NavBus {
  // Индексы вкладок в нижней панели
  static const fridge = 0;
  static const recipes = 1;
  static const chef = 2;
  static const plan = 3;
  static const shopping = 4;
  static const tools = 5;

  static final ValueNotifier<int> tab = ValueNotifier<int>(fridge);
  static String? pendingMode;
}
