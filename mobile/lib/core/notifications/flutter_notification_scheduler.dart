import 'package:familymed/core/formatters/quantity_format.dart';
import 'package:familymed/core/notifications/notification_scheduler.dart';
import 'package:familymed/features/today/domain/dose_projection.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

const String doseReminderChannelId = 'familymed_doses';

class FlutterNotificationScheduler
    implements NotificationScheduler, ReminderDiagnostics {
  FlutterNotificationScheduler({
    FlutterLocalNotificationsPlugin? plugin,
    void Function(String doseId)? onDoseTapped,
    String languageCode = 'en',
  })  : _plugin = plugin ?? FlutterLocalNotificationsPlugin(),
        _onDoseTapped = onDoseTapped,
        _languageCode = languageCode;

  final FlutterLocalNotificationsPlugin _plugin;
  final void Function(String doseId)? _onDoseTapped;
  bool _initialized = false;
  String _languageCode;
  String? _channelLanguage;

  /// Language used for the channel name shown in system settings.
  set languageCode(String value) => _languageCode = value;

  AndroidFlutterLocalNotificationsPlugin? get _android => _plugin
      .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();

  /// Initialises the plugin, the channel and cold-start tap handling. Safe to
  /// call early at app start so a notification that launched the app is seen
  /// before any sync runs.
  Future<void> ensureReady() async {
    if (!_initialized) {
      tzdata.initializeTimeZones();
      await _plugin.initialize(
        const InitializationSettings(
          android: AndroidInitializationSettings('@drawable/ic_stat_familymed'),
        ),
        onDidReceiveNotificationResponse: (response) {
          handleNotificationPayload(response.payload);
        },
      );
      _initialized = true;
      handleNotificationAppLaunchDetails(
        await _plugin.getNotificationAppLaunchDetails(),
      );
    }
    if (_channelLanguage != _languageCode) {
      final bn = _languageCode == 'bn';
      await _android?.createNotificationChannel(
        AndroidNotificationChannel(
          doseReminderChannelId,
          bn ? 'ওষুধের রিমাইন্ডার' : 'Medicine reminders',
          description: bn
              ? 'পরিবারের সদস্যদের ওষুধের সময়ের রিমাইন্ডার'
              : 'Family medicine dose reminders',
          importance: Importance.high,
        ),
      );
      _channelLanguage = _languageCode;
    }
  }

  void handleNotificationPayload(String? payload) {
    if (payload == null || !payload.startsWith('dose:')) return;
    final doseId = payload.substring('dose:'.length);
    if (doseId.isEmpty) return;
    _onDoseTapped?.call(doseId);
  }

  void handleNotificationAppLaunchDetails(
    NotificationAppLaunchDetails? details,
  ) {
    if (details?.didNotificationLaunchApp != true) return;
    handleNotificationPayload(details?.notificationResponse?.payload);
  }

  @override
  Future<bool> requestPermission() async {
    await ensureReady();
    final notificationsAllowed =
        await _android?.requestNotificationsPermission() ?? true;
    if (!notificationsAllowed) return false;
    // Exact alarms are optional: without them reminders still arrive, a few
    // minutes late at worst. The UI reports the state honestly.
    await _android?.requestExactAlarmsPermission();
    return true;
  }

  @override
  Future<void> reconcile(List<DoseProjection> doses) async {
    await ensureReady();
    final notificationsEnabled = await _notificationsEnabled();
    final chosen = notificationsEnabled
        ? selectDosesForScheduling(doses, now: DateTime.now())
        : const <DoseProjection>[];
    final wanted = chosen.map((d) => notificationIdForDose(d.id)).toSet();
    final pending = await _plugin.pendingNotificationRequests();
    for (final item in pending) {
      if (!wanted.contains(item.id)) await _plugin.cancel(item.id);
    }
    final exact = await _exactAllowed();
    for (final dose in chosen) {
      await _schedule(dose, exact: exact);
    }
  }

  @override
  Future<void> scheduleDose(DoseProjection dose) async {
    await ensureReady();
    if (isFinalDoseStatus(dose.status)) {
      await cancelDose(dose.id);
      return;
    }
    if (!await _notificationsEnabled()) return;
    await _schedule(dose, exact: await _exactAllowed());
  }

  Future<void> _schedule(DoseProjection dose, {required bool exact}) async {
    final location = tz.getLocation(dose.timezone);
    final at = tz.TZDateTime.from(dose.effectiveReminderAt, location);
    if (at.isBefore(tz.TZDateTime.now(location))) return;
    await _plugin.zonedSchedule(
      notificationIdForDose(dose.id),
      notificationTitleForDose(dose),
      '${compactQuantity(dose.quantityText)} ${dose.unit}',
      at,
      _details,
      androidScheduleMode: exact
          ? AndroidScheduleMode.exactAllowWhileIdle
          : AndroidScheduleMode.inexactAllowWhileIdle,
      payload: 'dose:${dose.id}',
    );
  }

  NotificationDetails get _details => NotificationDetails(
        android: AndroidNotificationDetails(
          doseReminderChannelId,
          _languageCode == 'bn' ? 'ওষুধের রিমাইন্ডার' : 'Medicine reminders',
          channelDescription: _languageCode == 'bn'
              ? 'পরিবারের সদস্যদের ওষুধের সময়ের রিমাইন্ডার'
              : 'Family medicine dose reminders',
          importance: Importance.high,
          priority: Priority.high,
          // Lock-screen content is hidden; the system shows a neutral
          // placeholder instead of the medicine or family member's name.
          visibility: NotificationVisibility.private,
          category: AndroidNotificationCategory.reminder,
          icon: 'ic_stat_familymed',
        ),
      );

  @override
  Future<void> cancelDose(String doseId) async {
    await ensureReady();
    await _plugin.cancel(notificationIdForDose(doseId));
  }

  /// [dose] must carry the snoozed time in `effectiveReminderAt`. Scheduling
  /// with the same id replaces the earlier alarm for this dose.
  @override
  Future<void> snoozeDose(DoseProjection dose) => scheduleDose(dose);

  @override
  Future<ReminderStatus> status() async {
    await ensureReady();
    return ReminderStatus(
      notificationsEnabled: await _notificationsEnabled(),
      exactAlarmsAllowed: await _exactAllowed(),
    );
  }

  @override
  Future<void> openExactAlarmSettings() async {
    await ensureReady();
    await _android?.requestExactAlarmsPermission();
  }

  @override
  Future<bool> sendTestReminder({
    required String title,
    required String body,
  }) async {
    await ensureReady();
    if (!await _notificationsEnabled()) return false;
    await _plugin.show(
      notificationIdForDose('test-reminder'),
      title,
      body,
      _details,
    );
    return true;
  }

  Future<bool> _notificationsEnabled() async =>
      await _android?.areNotificationsEnabled() ?? true;

  Future<bool> _exactAllowed() async =>
      await _android?.canScheduleExactNotifications() ?? false;
}

String notificationTitleForDose(DoseProjection dose) {
  final medicine = dose.strength == null || dose.strength!.trim().isEmpty
      ? dose.medicationName
      : '${dose.medicationName} ${dose.strength}';
  final member = dose.familyMemberName?.trim();
  return member == null || member.isEmpty ? medicine : '$member · $medicine';
}
