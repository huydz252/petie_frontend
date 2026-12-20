import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import 'api_client.dart';
import '../domain/pet_repository.dart';

@pragma('vm:entry-point')
Future<void> backgroundMessage(RemoteMessage message) async {
  await Firebase.initializeApp();
}

class Notifications {
  static final plugin = FlutterLocalNotificationsPlugin();
  static bool ready = false;
  static int _medicalNotificationId(String id) => id.codeUnits.fold<int>(
    0,
    (a, b) => ((a * 31) + b) & 0x7fffffff,
  );

  static Future<void> cancelReminder(String id) async {
    if (ready) await plugin.cancel(id: _medicalNotificationId(id));
  }
  static Future<void> initialize() async {
    if (kIsWeb ||
        (defaultTargetPlatform != TargetPlatform.android &&
            defaultTargetPlatform != TargetPlatform.iOS)) {
      return;
    }
    tzdata.initializeTimeZones();
    await plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: DarwinInitializationSettings(),
      ),
    );
    ready = true;
  }

  static Future<void> enablePush(ApiClient api) async {
    if (!const bool.fromEnvironment('FIREBASE_ENABLED') || kIsWeb) return;
    if (Firebase.apps.isEmpty) await Firebase.initializeApp();
    FirebaseMessaging.onBackgroundMessage(backgroundMessage);
    await FirebaseMessaging.instance.requestPermission();
    final token = await FirebaseMessaging.instance.getToken();
    if (token != null) {
      await api.dio.put('/users/fcm', data: {'fcmToken': token});
    }
    FirebaseMessaging.instance.onTokenRefresh.listen((t) async {
      await api.dio.put('/users/fcm', data: {'fcmToken': t});
    });
    FirebaseMessaging.onMessage.listen((m) {
      if (ready) {
        plugin.show(
          id: m.hashCode & 0x7fffffff,
          title: m.notification?.title,
          body: m.notification?.body,
          notificationDetails: const NotificationDetails(
            android: AndroidNotificationDetails(
              'sos',
              'Cứu hộ SOS',
              importance: Importance.max,
              priority: Priority.high,
            ),
            iOS: DarwinNotificationDetails(),
          ),
        );
      }
    });
  }

  static Future<void> remind(Json medical) async {
    if (!ready) return;
    final id = (medical['id'] ?? medical['title']).toString();
    await cancelReminder(id);
    if (medical['nextDueDate'] == null) return;
    final due = DateTime.tryParse(medical['nextDueDate'].toString());
    if (due == null || !due.isAfter(DateTime.now())) return;
    await plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.requestNotificationsPermission();
    await plugin.zonedSchedule(
      id: _medicalNotificationId(id),
      title: 'Đến lịch chăm sóc bé 🐾',
      body: medical['title'],
      scheduledDate: tz.TZDateTime.from(due, tz.UTC),
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails('health', 'Lịch y tế'),
        iOS: DarwinNotificationDetails(),
      ),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
    );
  }
}
