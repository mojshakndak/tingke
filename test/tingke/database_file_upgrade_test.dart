import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';
import 'package:tingke/core/database/database_file_migration.dart';

void main() {
  test('first launch snapshots committed WAL rows and keeps the original',
      () async {
    final dir = await Directory.systemTemp.createTemp('tingke_db_upgrade_');
    addTearDown(() => dir.delete(recursive: true));
    final old = File(p.join(dir.path, previousDatabaseFileName));
    final writer = sqlite3.open(old.path);
    addTearDown(writer.close);
    writer.execute('PRAGMA journal_mode=WAL');
    writer.execute('PRAGMA wal_autocheckpoint=0');
    writer.execute('CREATE TABLE saved (title TEXT)');
    writer.execute('INSERT INTO saved VALUES (?)', ['收藏']);
    expect(File('${old.path}-wal').existsSync(), isTrue);

    final target = await prepareDatabaseFile(dir);
    expect(p.basename(target.path), databaseFileName);
    expect(old.existsSync(), isTrue);
    final upgraded = sqlite3.open(target.path);
    addTearDown(upgraded.close);
    expect(upgraded.select('SELECT title FROM saved').single['title'], '收藏');
    upgraded.execute('INSERT INTO saved VALUES (?)', ['新歌']);
    expect((await prepareDatabaseFile(dir)).path, target.path);
    expect(upgraded.select('SELECT title FROM saved'), hasLength(2));
  });
}
