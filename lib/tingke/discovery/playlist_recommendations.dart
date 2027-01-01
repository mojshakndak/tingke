import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tingke/core/source_priority/source_priority.dart';
import 'package:tingke/models/platform_type.dart';
import 'package:tingke/models/playlist.dart';
import 'package:tingke/platform/base/music_platform.dart';
import 'package:tingke/platform/base/platform_registry.dart';

/// 一次歌单推荐的结果：歌单列表 + 实际来源平台（用于「来自 X」标注）。
@immutable
class PlaylistRecommendationResult {
  const PlaylistRecommendationResult({
    this.platform,
    this.playlists = const <Playlist>[],
  });

  final PlatformType? platform;
  final List<Playlist> playlists;
}

/// 从推荐源顺序里依次找：第一位已登录且能返回歌单的源就是本次推荐来源。
///
/// 只做只读搜索（`searchPlaylists`），不写任何账号数据；第一顺位不可用
/// （未登录/异常/没有结果）时自动顺延下一个源，与「推荐源顺位」设置一致。
Future<PlaylistRecommendationResult> loadRecommendedPlaylists({
  required List<PlatformType> order,
  required String keyword,
  int page = 1,
  int limit = 12,
  List<String> excludeKeys = const <String>[],
  math.Random? random,
  Duration timeout = const Duration(seconds: 8),
}) async {
  final avoid = excludeKeys.toSet();
  final rng = random ?? math.Random();
  PlatformType? lastPlatform;
  for (final type in order) {
    if (!type.isMusicService) continue;
    final MusicPlatform platform;
    try {
      platform = PlatformRegistry.get(type);
    } catch (_) {
      continue;
    }
    if (!platform.isLoggedIn) continue;
    lastPlatform = type;
    try {
      final raw = await platform
          .searchPlaylists(keyword, page: page, limit: limit)
          .timeout(timeout);
      final seen = <String>{};
      final candidates = <Playlist>[];
      for (final playlist in raw) {
        if (playlist.id.trim().isEmpty || playlist.name.trim().isEmpty) {
          continue;
        }
        final key = '${playlist.platform.name}:${playlist.id}';
        if (!seen.add(key) || avoid.contains(key)) continue;
        candidates.add(playlist);
      }
      if (candidates.isEmpty) continue;
      candidates.shuffle(rng);
      return PlaylistRecommendationResult(
        platform: type,
        playlists: candidates.take(limit).toList(growable: false),
      );
    } catch (_) {
      // 这个源这次没拿到歌单：顺延到推荐顺序里的下一个源。
      continue;
    }
  }
  return PlaylistRecommendationResult(platform: lastPlatform);
}

/// 发现页「为你推荐」里的歌单推荐状态。
@immutable
class TingkePlaylistRecommendationState {
  const TingkePlaylistRecommendationState({
    this.playlists = const <Playlist>[],
    this.source,
    this.isLoading = false,
    this.revision = 0,
  });

  final List<Playlist> playlists;
  final PlatformType? source;
  final bool isLoading;
  final int revision;

  TingkePlaylistRecommendationState copyWith({
    List<Playlist>? playlists,
    PlatformType? source,
    bool? isLoading,
    int? revision,
  }) {
    return TingkePlaylistRecommendationState(
      playlists: playlists ?? this.playlists,
      source: source ?? this.source,
      isLoading: isLoading ?? this.isLoading,
      revision: revision ?? this.revision,
    );
  }
}

typedef PlaylistRecommendationLoader =
    Future<PlaylistRecommendationResult> Function({
      required String keyword,
      required int page,
      required int limit,
      required List<String> excludeKeys,
    });

/// 为你推荐的歌单：每次刷新轮换关键词与页码，并避开最近展示过的歌单。
class TingkePlaylistRecommendations
    extends StateNotifier<TingkePlaylistRecommendationState> {
  TingkePlaylistRecommendations({
    required this.load,
    this.limit = 6,
    math.Random? random,
  }) : _random = random ?? math.Random(),
       super(const TingkePlaylistRecommendationState());

  final PlaylistRecommendationLoader load;
  final int limit;
  final math.Random _random;
  int _round = 0;
  List<String> _recent = const <String>[];

  static const List<String> _keywords = <String>[
    '热门歌单',
    '流行',
    '华语',
    '经典',
    '治愈',
    '轻音乐',
    '民谣',
    '摇滚',
  ];

  static const int _recentLimit = 60;

  Future<void> ensureLoaded() async {
    if (state.playlists.isNotEmpty || state.isLoading) return;
    await refresh(manual: false);
  }

  Future<void> refresh({bool manual = true}) async {
    if (!mounted || state.isLoading) return;
    state = state.copyWith(isLoading: true);
    final round = _round++;
    PlaylistRecommendationResult? result;
    // 关键词轮换：每次换一个词（并按轮回翻页），避免永远只拿同一批歌单；
    // 若某次搜索为空/失败，再顺延试下一个关键词（最多 3 次）。
    for (var attempt = 0; attempt < 3 && mounted; attempt++) {
      final index = (round + attempt) % _keywords.length;
      final page = 1 + ((round + attempt) ~/ _keywords.length) % 3;
      final current = await load(
        keyword: _keywords[index],
        page: page,
        limit: 12,
        excludeKeys: _recent,
      );
      if (current.playlists.isNotEmpty) {
        result = current;
        break;
      }
      result ??= current;
    }
    if (!mounted) return;
    final playlists = result?.playlists ?? const <Playlist>[];
    if (playlists.isEmpty) {
      state = state.copyWith(
        isLoading: false,
        source: result?.platform ?? state.source,
      );
      return;
    }
    final keys = [
      for (final playlist in playlists)
        '${playlist.platform.name}:${playlist.id}',
    ];
    _recent = <String>{
      ...keys,
      ..._recent,
    }.take(_recentLimit).toList(growable: false);
    state = state.copyWith(
      playlists: playlists,
      source: result?.platform,
      isLoading: false,
      revision: state.revision + 1,
    );
  }

  /// 供测试或刷新按钮使用：打乱顺序的随机源（保持确定性注入）。
  @visibleForTesting
  math.Random get random => _random;
}

final tingkeRecommendedPlaylistsProvider =
    StateNotifierProvider<
      TingkePlaylistRecommendations,
      TingkePlaylistRecommendationState
    >((ref) {
      return TingkePlaylistRecommendations(
        load:
            ({
              required keyword,
              required page,
              required limit,
              required excludeKeys,
            }) {
              final order = ref
                  .read(sourcePriorityProvider)
                  .recommendationOrder;
              return loadRecommendedPlaylists(
                order: order,
                keyword: keyword,
                page: page,
                limit: limit,
                excludeKeys: excludeKeys,
              );
            },
      );
    });
