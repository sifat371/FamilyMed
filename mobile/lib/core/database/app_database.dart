import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:familymed/core/database/tables/cached_doses.dart';
import 'package:familymed/core/database/tables/cached_today_members.dart';
import 'package:familymed/core/database/tables/local_settings.dart';
import 'package:familymed/core/database/tables/sync_operations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

part 'app_database.g.dart';

@DriftDatabase(
  tables: <Type>[
    CachedTodayMembers,
    CachedDoses,
    SyncOperations,
    LocalSettings,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase() : super(_openConnection());

  AppDatabase.forTesting(super.executor);

  @override
  int get schemaVersion => 7;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (Migrator migrator) => migrator.createAll(),
    onUpgrade: (Migrator migrator, int from, int to) async {
      if (from < 2) {
        await migrator.createTable(cachedTodayMembers);
        await migrator.createTable(cachedDoses);
        await migrator.createTable(syncOperations);
      }
      if (from == 2) {
        await migrator.addColumn(cachedTodayMembers, cachedTodayMembers.userId);
        await migrator.addColumn(cachedDoses, cachedDoses.userId);
        await migrator.addColumn(syncOperations, syncOperations.userId);

        // V2 rows have no trustworthy account owner. Discarding them is
        // safer than retaining medication data that could surface after
        // an account switch.
        await customStatement('DELETE FROM sync_operations');
        await customStatement('DELETE FROM cached_doses');
        await customStatement('DELETE FROM cached_today_members');
      }
      if (from >= 2 && from < 4) {
        await migrator.addColumn(cachedDoses, cachedDoses.reminderEligible);
      }
      if (from >= 2 && from < 5) {
        await migrator.addColumn(cachedDoses, cachedDoses.memberName);
      }
      if (from < 6) {
        await migrator.createTable(localSettings);
      }
      if (from >= 2 && from < 7) {
        await migrator.addColumn(cachedDoses, cachedDoses.answeredByUserId);
        await migrator.addColumn(cachedDoses, cachedDoses.answeredByName);
        await migrator.addColumn(cachedTodayMembers, cachedTodayMembers.myRole);
        await migrator.addColumn(
          cachedTodayMembers,
          cachedTodayMembers.hasOwnPhone,
        );
      }
    },
  );
}

final appDatabaseProvider = Provider<AppDatabase>((ref) {
  final database = AppDatabase();
  ref.onDispose(database.close);
  return database;
});

LazyDatabase _openConnection() {
  return LazyDatabase(() async {
    final directory = await getApplicationDocumentsDirectory();
    return NativeDatabase(
      File(p.join(directory.path, 'familymed.sqlite')),
      // A notification button is handled in the background, beside the open
      // app. Both may write, so wait for each other instead of failing.
      setup: (database) {
        database.execute('PRAGMA busy_timeout = 5000');
        database.execute('PRAGMA journal_mode = WAL');
      },
    );
  });
}
