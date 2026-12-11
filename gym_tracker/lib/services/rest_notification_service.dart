import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

class RestNotificationService {
  static final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  static const int _restNotificationId = 4101;
  static const String _channelId = 'gymtracker_rest_timer';
  static const String _channelName = 'Timer de Descanso';
  static const String _channelDescription =
      'Avisa com vibração e som quando o descanso entre séries termina.';

  static bool _initialized = false;

  static Future<void> initialize() async {
    if (kIsWeb || _initialized) return;

    try {
      tzdata.initializeTimeZones();

      const androidSettings =
          AndroidInitializationSettings('@mipmap/launcher_icon');
      const initSettings = InitializationSettings(android: androidSettings);
      await _plugin.initialize(initSettings);

      final androidImpl = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      await androidImpl?.createNotificationChannel(
        const AndroidNotificationChannel(
          _channelId,
          _channelName,
          description: _channelDescription,
          importance: Importance.high,
          playSound: true,
          enableVibration: true,
        ),
      );

      _initialized = true;
    } catch (e) {
      debugPrint('Aviso ao inicializar notificações locais: $e');
    }
  }

  static bool _exactAlarmRequested = false;

  static Future<void> requestPermissionIfNeeded() async {
    if (kIsWeb) return;
    await initialize();
    try {
      final androidImpl = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      await androidImpl?.requestNotificationsPermission();

      if (!_exactAlarmRequested && androidImpl != null) {
        _exactAlarmRequested = true;
        final canExact =
            await androidImpl.canScheduleExactNotifications() ?? false;
        if (!canExact) {
          await androidImpl.requestExactAlarmsPermission();
        }
      }
    } catch (e) {
      debugPrint('Aviso ao solicitar permissões de notificação/alarme: $e');
    }
  }

  /// Agenda notificação para o instante exato de término (funciona com tela apagada)
  static Future<void> scheduleRestFinished({
    required DateTime endTimeUtc,
    String? exerciseName,
  }) async {
    if (kIsWeb) return;
    await initialize();

    final nowUtc = DateTime.now().toUtc();
    if (!endTimeUtc.isAfter(nowUtc)) {
      await cancelRestNotification();
      return;
    }

    final scheduled = tz.TZDateTime.from(endTimeUtc, tz.UTC);
    final String body = (exerciseName != null && exerciseName.trim().isNotEmpty)
        ? 'Hora da próxima série em ${exerciseName.trim()}!'
        : 'Tempo encerrado! Volte para a próxima série.';

    const details = NotificationDetails(
      android: AndroidNotificationDetails(
        _channelId,
        _channelName,
        channelDescription: _channelDescription,
        importance: Importance.high,
        priority: Priority.high,
        playSound: true,
        enableVibration: true,
        category: AndroidNotificationCategory.alarm,
      ),
    );

    try {
      await _plugin.cancel(_restNotificationId);
      await _plugin.zonedSchedule(
        _restNotificationId,
        'Descanso finalizado',
        body,
        scheduled,
        details,
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
        uiLocalNotificationDateInterpretation:
            UILocalNotificationDateInterpretation.absoluteTime,
      );
    } catch (e) {
      // Fallback para aparelhos Android 14+ sem permissão de alarme exato
      try {
        await _plugin.zonedSchedule(
          _restNotificationId,
          'Descanso finalizado',
          body,
          scheduled,
          details,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          uiLocalNotificationDateInterpretation:
              UILocalNotificationDateInterpretation.absoluteTime,
        );
      } catch (e2) {
        debugPrint('Aviso ao agendar notificação de descanso: $e2');
      }
    }
  }

  static Future<void> cancelRestNotification() async {
    if (kIsWeb || !_initialized) return;
    try {
      await _plugin.cancel(_restNotificationId);
    } catch (e) {
      debugPrint('Aviso ao cancelar notificação de descanso: $e');
    }
  }

  /// Calcula segundos restantes a partir de um timestamp alvo (imune a suspensão do timer)
  static int remainingSecondsFrom(DateTime? endTimeUtc, {DateTime? nowUtc}) {
    if (endTimeUtc == null) return 0;
    final ref = (nowUtc ?? DateTime.now()).toUtc();
    final diffMs = endTimeUtc.toUtc().difference(ref).inMilliseconds;
    if (diffMs <= 0) return 0;
    return (diffMs / 1000.0).ceil();
  }
}
