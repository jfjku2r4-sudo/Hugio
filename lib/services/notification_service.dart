import 'dart:async';
import 'dart:ui';
import 'package:flutter/widgets.dart';
import 'package:flutter_background_service/flutter_background_service.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'local_db.dart';
import 'sync_service.dart';

const String _svcChannelId = 'studyspark_service';
const String _msgChannelId = 'studyspark_messages';

final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();

/// إشعارات حقيقية تصل حتى والتطبيق مقفول:
/// خدمة أمامية (Foreground Service) تسحب رسائل الأصدقاء كل 5 ثوانٍ وتظهرها كإشعار.
/// (لا تحتاج سيرفر إضافي ولا Firebase Cloud Messaging.)
class NotificationService {
  static bool _pluginReady = false;

  static Future<void> _initPlugin() async {
    if (_pluginReady) return;
    const init = InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
    );
    await _plugin.initialize(init);
    final android = _plugin
        .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    await android?.createNotificationChannel(const AndroidNotificationChannel(
      _msgChannelId,
      'رسائل الأصدقاء',
      description: 'رسائل وتحديات الأصدقاء',
      importance: Importance.high,
    ));
    await android?.createNotificationChannel(const AndroidNotificationChannel(
      _svcChannelId,
      'خدمة الإشعارات',
      description: 'تبقي التطبيق متصلاً لاستقبال الرسائل',
      importance: Importance.low,
    ));
    _pluginReady = true;
  }

  /// يُستدعى مرة عند تشغيل التطبيق
  static Future<void> configure() async {
    try {
      await _initPlugin();
      await FlutterBackgroundService().configure(
        androidConfiguration: AndroidConfiguration(
          onStart: onServiceStart,
          autoStart: false,
          autoStartOnBoot: true,
          isForegroundMode: true,
          notificationChannelId: _svcChannelId,
          initialNotificationTitle: 'StudySpark',
          initialNotificationContent: 'الإشعارات مفعّلة',
          foregroundServiceNotificationId: 7421,
          foregroundServiceTypes: [AndroidForegroundType.specialUse],
        ),
        iosConfiguration: IosConfiguration(autoStart: false),
      );
    } catch (_) {}
  }

  static Future<bool> isEnabled() async {
    try {
      final p = await SharedPreferences.getInstance();
      return p.getBool('notif_enabled') ?? true;
    } catch (_) {
      return true;
    }
  }

  static Future<bool> requestPermission() async {
    try {
      await _initPlugin();
      final android = _plugin
          .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      return await android?.requestNotificationsPermission() ?? true;
    } catch (_) {
      return false;
    }
  }

  /// يشغّل خدمة الإشعارات (لو مفعّلة في الإعدادات)
  static Future<void> enable() async {
    try {
      if (!await isEnabled() || !OnlineSyncService.isConfigured) return;
      await requestPermission();
      final service = FlutterBackgroundService();
      if (!await service.isRunning()) {
        await service.startService();
      }
      // الخدمة تبدأ بافتراض أن التطبيق في الخلفية؛ نبلغها بحالته الحالية
      await Future<void>.delayed(const Duration(seconds: 2));
      setForeground(WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed);
    } catch (_) {}
  }

  static Future<void> setEnabled(bool on) async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setBool('notif_enabled', on);
    } catch (_) {}
    if (on) {
      await enable();
    } else {
      await disable();
    }
  }

  static Future<void> disable() async {
    try {
      final service = FlutterBackgroundService();
      if (await service.isRunning()) service.invoke('stopService');
    } catch (_) {}
  }

  /// التطبيق ظاهر أمام المستخدم؟ (وقتها لا تسحب الخدمة ولا تُظهر إشعارات)
  static void setForeground(bool fg) {
    try {
      FlutterBackgroundService().invoke('fg', {'v': fg});
    } catch (_) {}
  }

  static Future<void> _showNotes(List<IncomingNote> notes) async {
    for (final n in notes) {
      await _plugin.show(
        n.id,
        n.fromName,
        n.body,
        const NotificationDetails(
          android: AndroidNotificationDetails(
            _msgChannelId,
            'رسائل الأصدقاء',
            channelDescription: 'رسائل وتحديات الأصدقاء',
            importance: Importance.high,
            priority: Priority.high,
          ),
        ),
      );
    }
  }
}

/// نقطة دخول الخدمة (تعمل في isolate منفصل حتى لو التطبيق مغلق)
@pragma('vm:entry-point')
Future<void> onServiceStart(ServiceInstance service) async {
  DartPluginRegistrant.ensureInitialized();
  await NotificationService._initPlugin();
  await LocalDB.instance.init();

  var appForeground = false;
  service.on('fg').listen((event) {
    appForeground = (event?['v'] ?? false) == true;
  });
  service.on('stopService').listen((_) {
    service.stopSelf();
  });

  OnlineSyncService.onIncoming = NotificationService._showNotes;

  Timer.periodic(const Duration(seconds: 5), (t) async {
    if (appForeground) return;
    try {
      final p = await SharedPreferences.getInstance();
      await p.reload();
      final enabled = p.getBool('notif_enabled') ?? true;
      final code = p.getString('my_code') ?? '';
      if (!enabled || code.isEmpty) {
        t.cancel();
        service.stopSelf();
        return;
      }
      OnlineSyncService.attach(code);
      await OnlineSyncService.pollOnce();
    } catch (_) {}
  });
}
