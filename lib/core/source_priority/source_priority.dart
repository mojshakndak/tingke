import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';

import '../../models/platform_type.dart';

/// 与主题 / 自动换源共用同一个设置 box（仓库既有约定）。
const String _settingsBoxName = 'settings';
const String _playbackOrderKey = 'source_priority_playback';
const String _searchOrderKey = 'source_priority_search';
const String _recommendationOrderKey = 'source_priority_recommendation';

enum SourcePriorityScope { playback, search, recommendation }

/// 把任意顺序规整成合法的三平台顺序：只保留音乐服务、去重、缺失的按默认顺序补在末尾。
List<PlatformType> normalizeSourceOrder(Iterable<PlatformType> raw) {
  final result = <PlatformType>[];
  for (final platform in raw) {
    if (!platform.isMusicService) continue;
    if (result.contains(platform)) continue;
    result.add(platform);
  }
  for (final platform in PlatformType.musicServices) {
    if (!result.contains(platform)) result.add(platform);
  }
  return List<PlatformType>.unmodifiable(result);
}

@immutable
class SourcePrioritySettings {
  final List<PlatformType> playbackOrder;
  final List<PlatformType> searchOrder;
  final List<PlatformType> recommendationOrder;

  const SourcePrioritySettings({
    this.playbackOrder = PlatformType.musicServices,
    this.searchOrder = PlatformType.musicServices,
    this.recommendationOrder = PlatformType.musicServices,
  });

  List<PlatformType> orderFor(SourcePriorityScope scope) {
    switch (scope) {
      case SourcePriorityScope.playback:
        return playbackOrder;
      case SourcePriorityScope.search:
        return searchOrder;
      case SourcePriorityScope.recommendation:
        return recommendationOrder;
    }
  }

  SourcePrioritySettings copyWith({
    List<PlatformType>? playbackOrder,
    List<PlatformType>? searchOrder,
    List<PlatformType>? recommendationOrder,
  }) {
    return SourcePrioritySettings(
      playbackOrder: playbackOrder ?? this.playbackOrder,
      searchOrder: searchOrder ?? this.searchOrder,
      recommendationOrder: recommendationOrder ?? this.recommendationOrder,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is SourcePrioritySettings &&
      listEquals(other.playbackOrder, playbackOrder) &&
      listEquals(other.searchOrder, searchOrder) &&
      listEquals(other.recommendationOrder, recommendationOrder);

  @override
  int get hashCode => Object.hash(
    Object.hashAll(playbackOrder),
    Object.hashAll(searchOrder),
    Object.hashAll(recommendationOrder),
  );
}

/// 读/写「播放源顺序 / 搜索源顺序」的存储 seam（生产写 Hive，测试用内存实现）。
abstract class SourcePriorityStore {
  List<String>? read(SourcePriorityScope scope);

  Future<void> write(SourcePriorityScope scope, List<PlatformType> order);
}

class HiveSourcePriorityStore implements SourcePriorityStore {
  const HiveSourcePriorityStore();

  static String _keyFor(SourcePriorityScope scope) {
    switch (scope) {
      case SourcePriorityScope.playback:
        return _playbackOrderKey;
      case SourcePriorityScope.search:
        return _searchOrderKey;
      case SourcePriorityScope.recommendation:
        return _recommendationOrderKey;
    }
  }

  @override
  List<String>? read(SourcePriorityScope scope) {
    try {
      final raw = Hive.box(_settingsBoxName).get(_keyFor(scope));
      if (raw is List) {
        return raw.map((item) => item.toString()).toList();
      }
      return null;
    } catch (e, s) {
      debugPrint('SourcePriorityStore read failed: $e');
      debugPrint('$s');
      return null;
    }
  }

  @override
  Future<void> write(
    SourcePriorityScope scope,
    List<PlatformType> order,
  ) async {
    try {
      await Hive.box(_settingsBoxName).put(
        _keyFor(scope),
        order.map((platform) => platform.name).toList(),
      );
    } catch (e, s) {
      debugPrint('SourcePriorityStore write failed: $e');
      debugPrint('$s');
    }
  }
}

class MemorySourcePriorityStore implements SourcePriorityStore {
  MemorySourcePriorityStore({
    List<PlatformType>? playbackOrder,
    List<PlatformType>? searchOrder,
    List<PlatformType>? recommendationOrder,
  }) : _values = <SourcePriorityScope, List<PlatformType>>{
         SourcePriorityScope.playback: ?playbackOrder,
         SourcePriorityScope.search: ?searchOrder,
         SourcePriorityScope.recommendation: ?recommendationOrder,
       };

  final Map<SourcePriorityScope, List<PlatformType>> _values;
  final List<SourcePriorityScope> writes = <SourcePriorityScope>[];

  @override
  List<String>? read(SourcePriorityScope scope) {
    final order = _values[scope];
    return order?.map((platform) => platform.name).toList();
  }

  @override
  Future<void> write(
    SourcePriorityScope scope,
    List<PlatformType> order,
  ) async {
    _values[scope] = List<PlatformType>.from(order);
    writes.add(scope);
  }
}

final sourcePriorityStoreProvider = Provider<SourcePriorityStore>(
  (ref) => const HiveSourcePriorityStore(),
);

class SourcePriorityNotifier extends StateNotifier<SourcePrioritySettings> {
  SourcePriorityNotifier(this._store) : super(_initial(_store));

  final SourcePriorityStore _store;

  static List<PlatformType> _parse(
    SourcePriorityStore store,
    SourcePriorityScope scope,
  ) {
    final raw = store.read(scope) ?? const <String>[];
    final parsed = <PlatformType>[];
    for (final name in raw) {
      final platform = PlatformType.tryParse(name);
      if (platform != null) parsed.add(platform);
    }
    return normalizeSourceOrder(parsed);
  }

  static SourcePrioritySettings _initial(SourcePriorityStore store) {
    return SourcePrioritySettings(
      playbackOrder: _parse(store, SourcePriorityScope.playback),
      searchOrder: _parse(store, SourcePriorityScope.search),
      recommendationOrder: _parse(store, SourcePriorityScope.recommendation),
    );
  }

  void setOrder(SourcePriorityScope scope, List<PlatformType> order) {
    final normalized = normalizeSourceOrder(order);
    switch (scope) {
      case SourcePriorityScope.playback:
        state = state.copyWith(playbackOrder: normalized);
      case SourcePriorityScope.search:
        state = state.copyWith(searchOrder: normalized);
      case SourcePriorityScope.recommendation:
        state = state.copyWith(recommendationOrder: normalized);
    }
    unawaited(
      _store.write(scope, normalized).catchError((Object error, StackTrace s) {
        debugPrint('SourcePriorityNotifier save failed: $error');
        debugPrint('$s');
      }),
    );
  }

  void moveUp(SourcePriorityScope scope, PlatformType platform) {
    final current = List<PlatformType>.from(state.orderFor(scope));
    final index = current.indexOf(platform);
    if (index <= 0) return;
    final item = current.removeAt(index);
    current.insert(index - 1, item);
    setOrder(scope, current);
  }

  void moveDown(SourcePriorityScope scope, PlatformType platform) {
    final current = List<PlatformType>.from(state.orderFor(scope));
    final index = current.indexOf(platform);
    if (index < 0 || index >= current.length - 1) return;
    final item = current.removeAt(index);
    current.insert(index + 1, item);
    setOrder(scope, current);
  }
}

final sourcePriorityProvider =
    StateNotifierProvider<SourcePriorityNotifier, SourcePrioritySettings>((
      ref,
    ) {
      return SourcePriorityNotifier(ref.read(sourcePriorityStoreProvider));
    });
