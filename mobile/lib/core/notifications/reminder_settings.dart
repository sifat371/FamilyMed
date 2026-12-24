import 'package:familymed/core/database/app_database.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class ReminderSettings {
  const ReminderSettings({this.repeatUntilAnswered = true, this.refreshedAt});

  /// Remind again a little later when nobody has answered.
  final bool repeatUntilAnswered;

  /// When the server last told this phone which reminders to expect.
  final DateTime? refreshedAt;
}

class ReminderSettingsStore {
  ReminderSettingsStore(this._database);

  static const _repeatKey = 'reminders.repeat_until_answered';
  static const _refreshedKey = 'reminders.refreshed_at';

  final AppDatabase _database;

  Future<ReminderSettings> load() async {
    final rows = await _database.select(_database.localSettings).get();
    final values = {for (final row in rows) row.key: row.value};
    return ReminderSettings(
      repeatUntilAnswered: values[_repeatKey] != 'false',
      refreshedAt: DateTime.tryParse(values[_refreshedKey] ?? ''),
    );
  }

  Future<void> setRepeatUntilAnswered(bool value) =>
      _write(_repeatKey, value.toString());

  Future<void> markRefreshed(DateTime at) =>
      _write(_refreshedKey, at.toUtc().toIso8601String());

  Future<void> _write(String key, String value) => _database
      .into(_database.localSettings)
      .insertOnConflictUpdate(
        LocalSettingsCompanion.insert(key: key, value: value),
      );
}

final reminderSettingsStoreProvider = Provider<ReminderSettingsStore>(
  (ref) => ReminderSettingsStore(ref.watch(appDatabaseProvider)),
);

final reminderSettingsProvider = FutureProvider.autoDispose<ReminderSettings>(
  (ref) => ref.watch(reminderSettingsStoreProvider).load(),
);
