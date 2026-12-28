import 'dart:async';
import 'dart:isolate';
import 'dart:ui';

import 'package:familymed/core/api/api_client.dart';
import 'package:familymed/core/auth/session_events.dart';
import 'package:familymed/core/database/app_database.dart';
import 'package:familymed/core/notifications/flutter_notification_scheduler.dart';
import 'package:familymed/core/notifications/reminder_coordinator.dart';
import 'package:familymed/core/notifications/reminder_plan.dart';
import 'package:familymed/core/notifications/reminder_settings.dart';
import 'package:familymed/core/storage/secure_token_store.dart';
import 'package:familymed/core/sync/sync_coordinator.dart';
import 'package:familymed/features/doses/data/dose_repository.dart';
import 'package:familymed/features/family/data/care_inbox.dart';
import 'package:familymed/features/today/data/today_repository.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:workmanager/workmanager.dart';

const String _uiPortName = 'familymed.reminders.ui';
const String _topUpTask = 'familymed.reminders.top_up';
const String _careTask = 'familymed.care.look';
const String _sendTask = 'familymed.doses.send';

/// Runs when a button on a reminder is pressed, whether or not the app is open.
@pragma('vm:entry-point')
Future<void> onReminderAction(NotificationResponse response) async {
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();
  final session = await _BackgroundSession.open();
  if (session == null) return;
  try {
    // Without a connection the answer is saved, and this sends it later even
    // if nobody opens the app.
    unawaited(_sendWhenConnected());
    await applyReminderAction(
      session.doses,
      actionId: response.actionId,
      doseIds: doseIdsFromPayload(response.payload),
      now: DateTime.now(),
    );
  } finally {
    IsolateNameServer.lookupPortByName(_uiPortName)?.send(null);
    await session.close();
  }
}

/// Answers the doses of one reminder. Doses that were already answered, or
/// that belong to another account, are left alone.
Future<void> applyReminderAction(
  DoseRepository doses, {
  required String? actionId,
  required List<String> doseIds,
  required DateTime now,
}) async {
  final open = await doses.openDoseIds(doseIds);
  if (open.isEmpty) return;
  switch (actionId) {
    case takenActionId:
      await doses.markAllTaken(open, occurredAt: now);
    case snoozeActionId:
      await doses.snoozeAll(
        open,
        occurredAt: now,
        snoozedUntil: now.add(notificationSnooze),
      );
  }
}

@pragma('vm:entry-point')
void reminderWorker() {
  Workmanager().executeTask((task, _) async {
    final session = await _BackgroundSession.open();
    if (session == null) return true;
    try {
      await session.sync.drain();
      if (task == _topUpTask) await session.reminders.refresh();
      if (task == _careTask) await session.inbox.check();
      return true;
    } on Object {
      return false; // Android tries again later.
    } finally {
      await session.close();
    }
  });
}

/// Keeps reminders planned ahead on a phone where nobody opens the app.
Future<void> startReminderTopUp() async {
  await Workmanager().initialize(reminderWorker);
  await Workmanager().registerPeriodicTask(
    _topUpTask,
    _topUpTask,
    frequency: const Duration(hours: 12),
    constraints: Constraints(networkType: NetworkType.connected),
    existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
  );
}

/// Looks for news from the family while the app is closed. Android allows this
/// every 15 minutes at most. Only for families on more than one phone.
Future<void> watchFamily({required bool on}) async {
  try {
    if (!on) return await Workmanager().cancelByUniqueName(_careTask);
    await Workmanager().registerPeriodicTask(
      _careTask,
      _careTask,
      frequency: const Duration(minutes: 15),
      constraints: Constraints(networkType: NetworkType.connected),
      existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
    );
  } on Object {
    // The app looks by itself while it is open.
  }
}

final watchFamilyProvider = Provider<Future<void> Function({required bool on})>(
  (_) => watchFamily,
);

Future<void> _sendWhenConnected() async {
  try {
    await Workmanager().registerOneOffTask(
      _sendTask,
      _sendTask,
      initialDelay: const Duration(seconds: 30),
      constraints: Constraints(networkType: NetworkType.connected),
      existingWorkPolicy: ExistingWorkPolicy.replace,
    );
  } on Object {
    // The next app start or top-up sends it instead.
  }
}

/// Tells the open app that a reminder was answered in the background.
class ReminderAnswerListener {
  ReminderAnswerListener(void Function() onAnswered) {
    IsolateNameServer.removePortNameMapping(_uiPortName);
    IsolateNameServer.registerPortWithName(_port.sendPort, _uiPortName);
    _port.listen((_) => onAnswered());
  }

  final ReceivePort _port = ReceivePort();

  void dispose() {
    IsolateNameServer.removePortNameMapping(_uiPortName);
    _port.close();
  }
}

/// The signed-in person's data without any screens.
class _BackgroundSession {
  _BackgroundSession._(
    this._database,
    this.sync,
    this.reminders,
    this.doses,
    this.inbox,
  );

  final AppDatabase _database;
  final SyncCoordinator sync;
  final ReminderCoordinator reminders;
  final DoseRepository doses;
  final CareInbox inbox;

  static Future<_BackgroundSession?> open() async {
    final tokens = SecureTokenStore();
    final user = await tokens.readProfile();
    if (user == null || await tokens.read() == null) return null;
    final database = AppDatabase();
    final client = ApiClient(
      tokenStore: tokens,
      sessionEvents: SessionEvents(),
    );
    final sync = SyncCoordinator(
      database: database,
      transport: ApiSyncTransport(client),
      userId: user.id,
    );
    final today = ApiTodayRepository(client, database, userId: user.id);
    final scheduler = FlutterNotificationScheduler(
      languageCode: user.preferredLanguage,
      loadSettings: ReminderSettingsStore(database).load,
      trustSavedAlarms: true,
    );
    final reminders = ReminderCoordinator(
      todayRepository: () => today,
      scheduler: scheduler,
    );
    return _BackgroundSession._(
      database,
      sync,
      reminders,
      DoseRepository(
        database: database,
        syncCoordinator: sync,
        refreshReminders: reminders.refreshFromCache,
        userId: user.id,
      ),
      CareInbox(
        client: client,
        database: database,
        notifier: scheduler,
        userId: user.id,
        refreshReminders: reminders.refresh,
        languageCode: () => user.preferredLanguage,
      ),
    );
  }

  Future<void> close() async {
    await sync.dispose();
    await _database.close();
  }
}
