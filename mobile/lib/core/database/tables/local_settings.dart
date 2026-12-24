import 'package:drift/drift.dart';

/// Small settings that belong to this phone, not to an account.
class LocalSettings extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();

  @override
  Set<Column<Object>> get primaryKey => <Column<Object>>{key};
}
