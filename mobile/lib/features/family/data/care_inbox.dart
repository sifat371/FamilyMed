import 'package:familymed/core/api/api_client.dart';
import 'package:familymed/core/api/api_error.dart';
import 'package:familymed/core/auth/auth_controller.dart';
import 'package:familymed/core/database/app_database.dart';
import 'package:familymed/core/notifications/notification_providers.dart';
import 'package:familymed/core/notifications/notification_scheduler.dart';
import 'package:familymed/core/notifications/reminder_coordinator.dart';
import 'package:familymed/features/family/domain/care_event.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Looks for what happened on other phones: tells this person what they should
/// hear, and refreshes the reminders when a medicine or answer changed.
///
/// It runs while the app is open and in the background, so both may meet the
/// same event. The phone therefore remembers what it has shown.
class CareInbox {
  CareInbox({
    required ApiClient client,
    required AppDatabase database,
    required CareNotifier? notifier,
    required this.userId,
    required Future<void> Function() refreshReminders,
    required String Function() languageCode,
  }) : _client = client,
       _database = database,
       _notifier = notifier,
       _refreshReminders = refreshReminders,
       _languageCode = languageCode;

  final ApiClient _client;
  final AppDatabase _database;
  final CareNotifier? _notifier;
  final String userId;
  final Future<void> Function() _refreshReminders;
  final String Function() _languageCode;

  String get _stampKey => 'care.stamp.$userId';
  static const _shownPrefix = 'care.shown.';

  /// True when something changed on another phone.
  Future<bool> check() async {
    try {
      await _tell();
      return await _followChanges();
    } on ApiError {
      return false; // No connection. The next look finds the same events.
    }
  }

  Future<void> _tell() async {
    final response = await _client.get<List<dynamic>>('/care-events');
    final events = [
      for (final item in response.data ?? const <dynamic>[])
        CareEvent.fromJson(Map<String, dynamic>.from(item as Map)),
    ];
    final heard = <String>[];
    for (final event in events) {
      final notice = event.notice(_languageCode());
      if (notice == null || await _read(_shownPrefix + event.id) != null) {
        heard.add(event.id); // Settled meanwhile, or shown before.
        continue;
      }
      // While the phone blocks notifications nobody has heard it: keep it.
      final shown =
          await _notifier?.showCareNotice(
            event.id,
            title: notice.title,
            body: notice.body,
          ) ??
          false;
      if (!shown) continue;
      await _write(_shownPrefix + event.id, event.createdAt.toIso8601String());
      heard.add(event.id);
    }
    if (heard.isEmpty) return;
    await _client.post<void>('/care-events/received', data: {'ids': heard});
    // The server never repeats these, so they need not be remembered.
    await (_database.delete(_database.localSettings)..where(
          (row) => row.key.isIn([for (final id in heard) _shownPrefix + id]),
        ))
        .go();
  }

  Future<bool> _followChanges() async {
    final response = await _client.get<Map<String, dynamic>>(
      '/care-events/plan-stamp',
    );
    final stamp = response.data?['stamp']?.toString();
    if (stamp == null || stamp == await _read(_stampKey)) return false;
    await _refreshReminders();
    await _write(_stampKey, stamp);
    return true;
  }

  Future<String?> _read(String key) async {
    final row = await (_database.select(
      _database.localSettings,
    )..where((row) => row.key.equals(key))).getSingleOrNull();
    return row?.value;
  }

  Future<void> _write(String key, String value) => _database
      .into(_database.localSettings)
      .insertOnConflictUpdate(
        LocalSettingsCompanion.insert(key: key, value: value),
      );
}

final careInboxProvider = Provider<CareInbox?>((ref) {
  final userId = ref.watch(
    authControllerProvider.select((auth) => auth.user?.id),
  );
  if (userId == null) return null;
  final scheduler = ref.watch(notificationSchedulerProvider);
  return CareInbox(
    client: ref.watch(apiClientProvider),
    database: ref.watch(appDatabaseProvider),
    notifier: scheduler is CareNotifier ? scheduler as CareNotifier : null,
    userId: userId,
    refreshReminders: () => ref.read(reminderCoordinatorProvider).refresh(),
    languageCode: () =>
        ref.read(authControllerProvider).user?.preferredLanguage ?? 'bn',
  );
});
