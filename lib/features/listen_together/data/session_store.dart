import 'package:hive_flutter/hive_flutter.dart';

import '../domain/room_models.dart';

/// 一起听场次记录的本地存储抽象，便于测试注入内存实现。
abstract class TogetherSessionStore {
  Future<List<TogetherSessionRecord>> loadSessions();

  Future<void> saveSession(TogetherSessionRecord record);
}

/// 基于 Hive 的存储，与专注记录一样只落在本机。
class HiveTogetherSessionStore implements TogetherSessionStore {
  static const String boxName = 'tingke_together_sessions';
  static const String _key = 'sessions';
  static const int _maxRecords = 50;

  @override
  Future<List<TogetherSessionRecord>> loadSessions() async {
    final box = await Hive.openBox<dynamic>(boxName);
    final raw = box.get(_key);
    final records = <TogetherSessionRecord>[];
    if (raw is List) {
      for (final item in raw) {
        final parsed = TogetherSessionRecord.fromJson(item);
        if (parsed != null) records.add(parsed);
      }
    }
    records.sort((a, b) => b.startedAtMs.compareTo(a.startedAtMs));
    return records;
  }

  @override
  Future<void> saveSession(TogetherSessionRecord record) async {
    final box = await Hive.openBox<dynamic>(boxName);
    final existing = await loadSessions();
    final merged = <TogetherSessionRecord>[
      record,
      ...existing.where((item) => item.id != record.id),
    ];
    if (merged.length > _maxRecords) {
      merged.removeRange(_maxRecords, merged.length);
    }
    await box.put(_key, merged.map((item) => item.toJson()).toList());
  }
}

/// 测试与降级场景使用的内存实现。
class InMemoryTogetherSessionStore implements TogetherSessionStore {
  final List<TogetherSessionRecord> records = <TogetherSessionRecord>[];

  @override
  Future<List<TogetherSessionRecord>> loadSessions() async {
    final copy = List<TogetherSessionRecord>.from(records);
    copy.sort((a, b) => b.startedAtMs.compareTo(a.startedAtMs));
    return copy;
  }

  @override
  Future<void> saveSession(TogetherSessionRecord record) async {
    records.removeWhere((item) => item.id == record.id);
    records.insert(0, record);
  }
}
