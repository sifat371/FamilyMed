import 'package:drift/drift.dart';

class CachedTodayMembers extends Table {
  TextColumn get memberId => text()();
  TextColumn get userId => text().withDefault(const Constant(''))();
  TextColumn get name => text()();
  TextColumn get relationship => text()();
  TextColumn get localDate => text()();
  TextColumn get timezone => text()();
  TextColumn get myRole => text().withDefault(const Constant('owner'))();
  BoolColumn get hasOwnPhone =>
      boolean().withDefault(const Constant<bool>(false))();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => <Column<Object>>{memberId};
}
