import 'dart:convert';
import 'dart:math' as math;

import 'package:hive_flutter/hive_flutter.dart';

/// 某个场景最近一次选歌快照：最近选出的歌曲键 + 已选次数（用于轮换搜索页）。
class ScenePickSnapshot {
  const ScenePickSnapshot({this.recentKeys = const <String>[], this.picks = 0});

  /// 最近选出的歌曲键（按 `Song.dedupeKey` 记录，新的在前）。
  final List<String> recentKeys;

  /// 该场景累计选歌次数，用于轮换搜索页码，避免每次只拿第一页。
  final int picks;
}

/// 场景选歌历史：把每个场景最近选过的歌记在本地 Hive `settings` 盒子里，
/// 下一次再选同一个场景时优先排除这些歌，避免连续两次刷出同一批歌曲。
///
/// 只保存歌曲的去重键（歌名 + 主艺人 + 时长桶）与选歌次数，不保存任何
/// 账号、播放记录或音频信息；盒子未打开（如单测环境）时静默降级为空历史。
class ScenePickHistory {
  const ScenePickHistory();

  static const storageKey = 'tingke_scene_history_v1';
  static const maxPerScene = 240;
  static const maxScenes = 16;

  Map<String, ({List<String> keys, int picks})> _readAll() {
    if (!Hive.isBoxOpen('settings')) return const {};
    final raw = Hive.box('settings').get(storageKey);
    if (raw is! String) return const {};
    try {
      final value = jsonDecode(raw);
      if (value is! Map) return const {};
      final result = <String, ({List<String> keys, int picks})>{};
      for (final entry in value.entries) {
        final sceneId = entry.key;
        final data = entry.value;
        if (sceneId is! String || data is! Map) continue;
        final keys = data['keys'];
        final picks = data['picks'];
        result[sceneId] = (
          keys: keys is List
              ? keys
                    .whereType<String>()
                    .take(maxPerScene)
                    .toList(growable: false)
              : const <String>[],
          picks: picks is int && picks >= 0 ? picks : 0,
        );
      }
      return result;
    } catch (_) {
      return const {};
    }
  }

  ScenePickSnapshot snapshot(String sceneId) {
    final data = _readAll()[sceneId];
    if (data == null) return const ScenePickSnapshot();
    return ScenePickSnapshot(recentKeys: data.keys, picks: data.picks);
  }

  Future<void> record(String sceneId, Iterable<String> keys) async {
    if (!Hive.isBoxOpen('settings')) return;
    final all = <String, ({List<String> keys, int picks})>{..._readAll()};
    final previous = all[sceneId];
    final merged = <String>[];
    final seen = <String>{};
    for (final key in [...keys, ...(previous?.keys ?? const <String>[])]) {
      if (key.isEmpty || !seen.add(key)) continue;
      merged.add(key);
      if (merged.length >= maxPerScene) break;
    }
    all[sceneId] = (keys: merged, picks: (previous?.picks ?? 0) + 1);
    // 只保留最近访问的若干场景，避免历史无限增长。
    while (all.length > maxScenes) {
      all.remove(all.keys.first);
    }
    final encoded = jsonEncode({
      for (final entry in all.entries)
        entry.key: {'keys': entry.value.keys, 'picks': entry.value.picks},
    });
    await Hive.box('settings').put(storageKey, encoded);
  }
}

/// 场景选歌时使用的页码轮换：第 1 页 → 第 2 页 → 第 3 页循环。
int sceneSearchPageFor(int picks) => 1 + (math.max(0, picks) % 3);
