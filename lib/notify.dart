import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import 'store.dart';

/// Ежедневные напоминания в 9:00 о продуктах, срок которых истекает в ближайшие 2 дня.
/// Расписание на 14 дней вперёд пересобирается при каждом изменении холодильника
/// и при запуске приложения.
class Notify {
  static final _p = FlutterLocalNotificationsPlugin();
  static bool _ready = false;

  static Future<void> init() async {
    try {
      tzdata.initializeTimeZones();
      await _p.initialize(const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      ));
      await _p
          .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
          ?.requestNotificationsPermission();
      _ready = true;
      await reschedule(Store.loadProducts());
    } catch (_) {
      _ready = false; // уведомления — не критично, приложение работает и без них
    }
  }

  static Future<void> reschedule(List<Product> items) async {
    if (!_ready) return;
    try {
      await _p.cancelAll();
      if (!Store.notify) return;
      final now = DateTime.now();
      const details = NotificationDetails(
        android: AndroidNotificationDetails(
          'expiry',
          'Сроки годности',
          channelDescription: 'Напоминания о продуктах, которые скоро испортятся',
          importance: Importance.high,
          priority: Priority.high,
        ),
      );
      for (var d = 0; d < 14; d++) {
        final day = DateTime(now.year, now.month, now.day + d);
        final fire = DateTime(day.year, day.month, day.day, 9);
        if (!fire.isAfter(now)) continue;
        final soon = <String>[];
        for (final p in items) {
          final e = p.expires;
          if (e == null) continue;
          final diff = DateTime(e.year, e.month, e.day).difference(day).inDays;
          if (diff <= 2 && (diff >= 0 || d == 0)) soon.add(p.name);
        }
        if (soon.isEmpty) continue;
        await _p.zonedSchedule(
          d,
          'Скоро испортится 🍽️',
          '${soon.take(6).join(', ')} — самое время что-нибудь приготовить!',
          tz.TZDateTime.from(fire, tz.UTC), // абсолютный момент времени, часовой пояс не важен
          details,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        );
      }
    } catch (_) {}
  }
}
