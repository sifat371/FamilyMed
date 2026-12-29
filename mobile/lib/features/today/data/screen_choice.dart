import 'package:familymed/core/database/app_database.dart';
import 'package:familymed/features/today/data/today_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The simple screen or the full one, as chosen on this phone.
class ScreenChoiceStore {
  ScreenChoiceStore(this._database);

  static const _key = 'screen.simple';

  final AppDatabase _database;

  /// Null until somebody chose.
  Future<bool?> load() async {
    final row = await (_database.select(
      _database.localSettings,
    )..where((row) => row.key.equals(_key))).getSingleOrNull();
    return row == null ? null : row.value == 'true';
  }

  Future<void> save(bool simple) => _database
      .into(_database.localSettings)
      .insertOnConflictUpdate(
        LocalSettingsCompanion.insert(key: _key, value: '$simple'),
      );
}

final screenChoiceStoreProvider = Provider<ScreenChoiceStore>(
  (ref) => ScreenChoiceStore(ref.watch(appDatabaseProvider)),
);

final _choiceProvider = FutureProvider<bool?>((ref) async {
  try {
    return await ref.watch(screenChoiceStoreProvider).load();
  } on Object {
    return null;
  }
});

/// The phone of a person who takes medicine shows only that, unless they chose
/// otherwise.
final simpleScreenProvider = Provider<bool>((ref) {
  final chosen = ref.watch(_choiceProvider).valueOrNull;
  return chosen ?? ref.watch(ownPhoneProvider);
});

/// True when this account was invited to use its own records only.
final ownPhoneProvider = Provider<bool>((ref) {
  final groups = ref.watch(todayProvider).valueOrNull?.groups ?? const [];
  return groups.isNotEmpty && groups.every((group) => group.myRole == 'self');
});

/// False only when it is known that this account may just look.
final canChangeProvider = Provider.family<bool, String>((ref, memberId) {
  final groups = ref.watch(todayProvider).valueOrNull?.groups ?? const [];
  return groups
      .where((group) => group.memberId == memberId)
      .every((group) => group.canChange);
});

Future<void> chooseScreen(WidgetRef ref, {required bool simple}) async {
  await ref.read(screenChoiceStoreProvider).save(simple);
  ref.invalidate(_choiceProvider);
}
