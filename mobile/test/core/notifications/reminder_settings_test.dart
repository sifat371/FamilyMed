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
            ..execute('CREATE TABLE cached_doses (id TEXT PRIMARY KEY)')
            ..execute("INSERT INTO cached_doses VALUES ('dose')")
            ..execute('CREATE TABLE cached_today_members (id TEXT PRIMARY KEY)')
            ..execute("INSERT INTO cached_today_members VALUES ('amma')")
            ..execute('PRAGMA user_version = 5');
        },
      ),
    );
    addTearDown(db.close);
    final rows = await db
        .customSelect('SELECT operation_id FROM sync_operations')
        .get();
    expect(rows.single.read<String>('operation_id'), 'waiting');
    final member = await db
        .customSelect('SELECT my_role, has_own_phone FROM cached_today_members')
        .getSingle();
    expect(member.read<String>('my_role'), 'owner');
    expect(member.read<bool>('has_own_phone'), isFalse);
    final dose = await db
        .customSelect('SELECT id, answered_by_name FROM cached_doses')
        .getSingle();
    expect(dose.read<String?>('answered_by_name'), isNull);
    await ReminderSettingsStore(db).setRepeatUntilAnswered(false);
    expect(
      (await ReminderSettingsStore(db).load()).repeatUntilAnswered,
      isFalse,
    );
  });
}
