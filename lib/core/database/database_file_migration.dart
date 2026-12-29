import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

const databaseFileName = 'tingke.sqlite';

// Compatibility with the file already on an upgraded phone. This is never
// used as the writable database name by the current app.
const previousDatabaseFileName = 'mconnect.sqlite';

/// Snapshot the previous database (including committed WAL transactions)
/// before publishing the new path. Leave the original intact for rollback.
Future<File> prepareDatabaseFile(Directory folder) async {
  final current = File(p.join(folder.path, databaseFileName));
  final previous = File(p.join(folder.path, previousDatabaseFileName));
  if (await current.exists() || !await previous.exists()) return current;

  final staging = await folder.createTemp('.db-migration-');
  try {
    final snapshot = File(p.join(staging.path, databaseFileName));
    final oldDb = sqlite3.open(previous.path, mode: OpenMode.readOnly);
    try {
      oldDb.execute('PRAGMA busy_timeout=5000');
      oldDb.execute('VACUUM INTO ?', [snapshot.path]);
    } finally {
      oldDb.close();
    }
    return await snapshot.rename(current.path);
  } finally {
    await staging.delete(recursive: true);
  }
}
