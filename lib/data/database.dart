import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

part 'database.g.dart';

/// One row for each audio file found.
class Songs extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get path => text().unique()();
  TextColumn get title => text()();
  TextColumn get artist => text()();
  TextColumn get album => text()();
  TextColumn get albumArtist => text()();
  TextColumn get genre => text()();
  IntColumn get track => integer()();
  IntColumn get disc => integer()();
  IntColumn get durationMs => integer()();

  /// Size and date tell whether the file changed since it was read.
  IntColumn get size => integer()();
  IntColumn get modified => integer()();
  DateTimeColumn get added => dateTime()();
}

@DriftDatabase(tables: [Songs])
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor])
    : super(executor ?? driftDatabase(name: 'retro_phalene'));

  @override
  int get schemaVersion => 1;
}
