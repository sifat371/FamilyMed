import 'package:familymed/core/notifications/notification_scheduler.dart';
import 'package:familymed/core/notifications/reminder_background.dart';
import 'package:familymed/core/notifications/reminder_plan.dart';
import 'package:familymed/core/notifications/reminder_settings.dart';
import 'package:familymed/features/today/domain/dose_projection.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

const String doseReminderChannelId = 'familymed_doses';
const String familyChannelId = 'familymed_family';
const String takenActionId = 'taken';
const String snoozeActionId = 'snooze';

final int _testReminderId = notificationIdForDose('test-reminder');

class FlutterNotificationScheduler
    implements NotificationScheduler, ReminderDiagnostics, CareNotifier {
  FlutterNotificationScheduler({
    FlutterLocalNotificationsPlugin? plugin,
    void Function(String doseId)? onDoseTapped,
    String languageCode = 'en',
    Future<ReminderSettings> Function()? loadSettings,
    bool trustSavedAlarms = false,
  }) : _plugin = plugin ?? FlutterLocalNotificationsPlugin(),
       _onDoseTapped = onDoseTapped,
       _languageCode = languageCode,
       _alarmsSet = trustSavedAlarms,
       _loadSettings = loadSettings ?? (() async => const ReminderSettings());

  final FlutterLocalNotificationsPlugin _plugin;
  final void Function(String doseId)? _onDoseTapped;
  final Future<ReminderSettings> Function() _loadSettings;
  bool _initialized = false;

  /// A force-stopped app loses its alarms while the plugin still lists them,
  /// so the list is only believed after this process has set them once.
  /// Background work never runs after a force stop, so there it is trusted.
  bool _alarmsSet;
  String _languageCode;
  String? _channelLanguage;

  /// Language used for the channel name shown in system settings.
  set languageCode(String value) => _languageCode = value;

  AndroidFlutterLocalNotificationsPlugin? get _android => _plugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();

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
        onDidReceiveBackgroundNotificationResponse: onReminderAction,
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

  /// One dose opens that dose; several at once open Today.
  void handleNotificationPayload(String? payload) {
    if (payload?.split('|').first == todayTapTarget) {
      _onDoseTapped?.call(todayTapTarget);
      return;
    }
    final doseIds = doseIdsFromPayload(payload);
    if (doseIds.isEmpty) return;
    _onDoseTapped?.call(doseIds.length == 1 ? doseIds.single : todayTapTarget);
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
    // Exact alarms are optional: without them Android may hold a reminder back
    // for up to an hour. Home says so and offers this again.
    await _android?.requestExactAlarmsPermission();
    return true;
  }

  @override
  Future<void> reconcile(List<DoseProjection> doses) async {
    await ensureReady();
    final settings = await _loadSettings();
    final plan = await _notificationsEnabled()
        ? planReminders(
            doses,
            now: DateTime.now(),
            languageCode: _languageCode,
            repeatUntilAnswered: settings.repeatUntilAnswered,
            refreshedAt: settings.refreshedAt,
          )
        : ReminderPlan.empty;
    await _reconcileAlarms(plan);
    await _reconcileScreen(plan);
  }

  Future<void> _reconcileAlarms(ReminderPlan plan) async {
    final exact = await _exactAllowed();
    final pending = {
      for (final item in await _plugin.pendingNotificationRequests())
        item.id: item,
    };
    final wanted = {for (final reminder in plan.alarms) reminder.id};
    for (final id in pending.keys) {
      if (!wanted.contains(id)) await _plugin.cancel(id);
    }
    for (final reminder in plan.alarms) {
      final payload = _alarmPayload(reminder, exact: exact);
      final current = pending[reminder.id];
      if (_alarmsSet &&
          current != null &&
          current.payload == payload &&
          current.title == reminder.title &&
          current.body == reminder.body) {
        continue;
      }
      await _schedule(reminder, payload: payload, exact: exact);
    }
    _alarmsSet = true;
  }

  /// Clears reminders that were answered elsewhere, and corrects one that
  /// still lists a medicine already taken. Never makes a sound.
  Future<void> _reconcileScreen(ReminderPlan plan) async {
    final android = _android;
    if (android == null) return;
    for (final shown in await android.getActiveNotifications()) {
      final id = shown.id;
      if (id == null ||
          id == _testReminderId ||
          shown.channelId != doseReminderChannelId) {
        continue;
      }
      final current = plan.onScreen[id];
      if (current == null) {
        await _plugin.cancel(id);
      } else if (shown.title != current.title || shown.body != current.body) {
        await _plugin.show(
          id,
          current.title,
          current.body,
          _details(current, silent: true),
          payload: current.payload,
        );
      }
    }
  }

  Future<void> _schedule(
    PlannedReminder reminder, {
    required String payload,
    required bool exact,
  }) async {
    final at = tz.TZDateTime.from(reminder.at, tz.UTC);
    if (!at.isAfter(DateTime.now())) return;
    await _plugin.zonedSchedule(
      reminder.id,
      reminder.title,
      reminder.body,
      at,
      _details(reminder),
      androidScheduleMode: exact
          ? AndroidScheduleMode.exactAllowWhileIdle
          : AndroidScheduleMode.inexactAllowWhileIdle,
      payload: payload,
    );
  }

  /// Carries the time and mode too, so a moved alarm is noticed as changed.
  String _alarmPayload(PlannedReminder reminder, {required bool exact}) =>
      '${reminder.payload}|${reminder.at.millisecondsSinceEpoch}|${exact ? 1 : 0}'
      '|${reminder.replacedAfter == null ? 0 : 1}';

  NotificationDetails _details(
    PlannedReminder? reminder, {
    bool silent = false,
  }) {
    final bn = _languageCode == 'bn';
    final doses = reminder?.doseIds.length ?? 0;
    return NotificationDetails(
      android: AndroidNotificationDetails(
        doseReminderChannelId,
        bn ? 'ওষুধের রিমাইন্ডার' : 'Medicine reminders',
        channelDescription: bn
            ? 'পরিবারের সদস্যদের ওষুধের সময়ের রিমাইন্ডার'
            : 'Family medicine dose reminders',
        importance: Importance.high,
        priority: Priority.high,
        // Lock-screen content is hidden; the system shows a neutral
        // placeholder instead of the medicine or family member's name.
        visibility: NotificationVisibility.private,
        category: AndroidNotificationCategory.reminder,
        icon: 'ic_stat_familymed',
        onlyAlertOnce: silent,
        silent: silent,
        timeoutAfter: reminder?.replacedAfter?.inMilliseconds,
        styleInformation: reminder == null
            ? null
            : BigTextStyleInformation(reminder.body),
        actions: doses == 0
            ? null
            : [
                AndroidNotificationAction(
                  takenActionId,
                  doses == 1
                      ? (bn ? 'খাওয়া হয়েছে' : 'Taken')
                      : (bn ? 'সব খাওয়া হয়েছে' : 'All taken'),
                ),
                AndroidNotificationAction(
                  snoozeActionId,
                  bn ? '১৫ মিনিট পরে' : 'In 15 minutes',
                ),
              ],
      ),
    );
  }

  @override
  Future<ReminderStatus> status() async {
    await ensureReady();
    return ReminderStatus(
      notificationsEnabled: await _notificationsEnabled(),
      exactAlarmsAllowed: await _exactAllowed(),
    );
  }

  static const _settingsChannel = MethodChannel('familymed/notifications');

  @override
  Future<void> turnOnNotifications() async {
    if (await requestPermission()) return;
    await _settingsChannel.invokeMethod<void>('openSettingsIfRefused');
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
    await _plugin.show(_testReminderId, title, body, _details(null));
    return true;
  }

  @override
  Future<bool> showCareNotice(
    String eventId, {
    required String title,
    required String body,
  }) async {
    await ensureReady();
    if (!await _notificationsEnabled()) return false;
    final bn = _languageCode == 'bn';
    // The same event always has the same number, so a second look replaces the
    // notice silently instead of ringing again.
    await _plugin.show(
      notificationIdForDose('care-$eventId'),
      title,
      body,
      NotificationDetails(
        android: AndroidNotificationDetails(
          familyChannelId,
          bn ? 'পরিবারের খবর' : 'Family news',
          channelDescription: bn
              ? 'কেউ ওষুধ খেয়ে না জানালে, বা পরিবারে কেউ যোগ দিলে'
              : 'When a medicine is not marked, or somebody joins the family',
          importance: Importance.high,
          priority: Priority.high,
          visibility: NotificationVisibility.private,
          icon: 'ic_stat_familymed',
          onlyAlertOnce: true,
          styleInformation: BigTextStyleInformation(body),
        ),
      ),
      payload: todayTapTarget,
    );
    return true;
  }

  Future<bool> _notificationsEnabled() async =>
      await _android?.areNotificationsEnabled() ?? true;

  Future<bool> _exactAllowed() async =>
      await _android?.canScheduleExactNotifications() ?? false;
}
