import 'package:drift/native.dart';
import 'package:familymed/core/database/app_database.dart';
import 'package:familymed/core/notifications/reminder_settings.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('repeats are on until turned off, and the choice is kept', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final store = ReminderSettingsStore(db);
    expect((await store.load()).repeatUntilAnswered, isTrue);
    expect((await store.load()).refreshedAt, isNull);

    final at = DateTime.utc(2026, 12, 24, 9);
    await store.setRepeatUntilAnswered(false);
    await store.markRefreshed(at);
    await store.markRefreshed(at.add(const Duration(hours: 1)));
    final saved = await ReminderSettingsStore(db).load();
    expect(saved.repeatUntilAnswered, isFalse);
    expect(saved.refreshedAt, at.add(const Duration(hours: 1)));
  });

  test('an update from version 5 keeps waiting answers and doses', () async {
    final db = AppDatabase.forTesting(
      NativeDatabase.memory(
        setup: (raw) {
          // The installed app: version 5 tables with an unsent answer.
          raw
            ..execute(
              'CREATE TABLE sync_operations (operation_id TEXT PRIMARY KEY)',
            )
            ..execute("INSERT INTO sync_operations VALUES ('waiting')")
            ..execute('PRAGMA user_version = 5');
        },
      ),
    );
    addTearDown(db.close);
    final rows = await db
        .customSelect('SELECT operation_id FROM sync_operations')
        .get();
    expect(rows.single.read<String>('operation_id'), 'waiting');
    await ReminderSettingsStore(db).setRepeatUntilAnswered(false);
    expect(
      (await ReminderSettingsStore(db).load()).repeatUntilAnswered,
      isFalse,
    );
  });
}
