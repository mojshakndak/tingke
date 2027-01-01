import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:tingke/features/library/presentation/providers/likes_provider.dart';
import 'package:tingke/features/search/presentation/providers/aggregated_search_provider.dart';
import 'package:tingke/features/stats/presentation/providers/listening_stats_provider.dart';
import 'package:tingke/core/source_priority/source_priority.dart';
import 'package:tingke/models/album.dart';
import 'package:tingke/models/artist.dart';
import 'package:tingke/models/platform_type.dart';
import 'package:tingke/models/song.dart';
import 'package:tingke/platform/base/platform_registry.dart';

import 'tingke_scenes.dart';

const _batchSize = 12;
// 记住最近约 20 批（每批 12 首）的歌，确保换一批时不会很快转回同一批。
const _recentLimit = 240;
const _perQueryLimit = 16;

enum RecommendationFeedback { updated, unavailable, keptPrevious, noNewSongs }

class TingkeRecommendationState {
  const TingkeRecommendationState({
    this.songs = const [],
    this.isLoading = false,
    this.revision = 0,
    this.feedback,
  });

  final List<Song> songs;
  final bool isLoading;
  // Used by the carousel to scroll to the beginning after a real change, not
  // when a request fails and its previous batch stays visible.
  final int revision;
  final RecommendationFeedback? feedback;
}

typedef RecommendationSearch = Future<List<Song>> Function(
  String query, {
  required int page,
  required int limit,
});

class TingkeRecommendationTaste {
  const TingkeRecommendationTaste({
    this.likes = const [],
    this.plays = const [],
  });

  final List<Song> likes;
  final List<ListeningStatsSongEntry> plays;

  List<String> preferredArtists() {
    final scores = <String, ({String name, int score})>{};
    void add(Iterable<String> names, int weight) {
      final seen = <String>{};
      for (final raw in names) {
        final name = raw.trim();
        final key = name.toLowerCase();
        if (name.isEmpty || name.length > 60 || !seen.add(key)) continue;
        scores[key] = (name: name, score: weight + (scores[key]?.score ?? 0));
      }
    }

    for (final song in likes.take(60)) {
      add(song.artists.map((artist) => artist.name), 5);
    }
    for (final play in plays.take(60)) {
      if (play.playCount <= 0) continue;
      add(
        play.artistNames.split(RegExp(r'[,，、]')),
        math.min(play.playCount, 10),
      );
    }
    final ranked = scores.values.toList()
      ..sort((a, b) {
        final weight = b.score.compareTo(a.score);
        return weight != 0 ? weight : a.name.compareTo(b.name);
      });
    return ranked.take(6).map((artist) => artist.name).toList();
  }
}

class TingkeRecommendations extends StateNotifier<TingkeRecommendationState> {
  TingkeRecommendations({
    required this.search,
    required this.readTaste,
    this.cache = const NoRecommendationCache(),
    this.searchTimeout = const Duration(seconds: 10),
  }) : super(const TingkeRecommendationState());

  final RecommendationSearch search;
  final TingkeRecommendationTaste Function() readTaste;
  final RecommendationCache cache;
  final Duration searchTimeout;
  Future<void>? _restoring;
  int _round = 0;
  List<String> _recent = const [];

  static final _sceneSeeds = [
    for (var i = 0; i < 4; i++)
      for (final scene in tingkeScenes) scene.keywords[i],
  ];

  Future<void> _restore() async {
    try {
      final cached = await cache.read();
      if (!mounted || cached == null) return;
      _round = cached.round;
      _recent = cached.recent;
      state = TingkeRecommendationState(
        isLoading: state.isLoading,
        songs: cached.songs,
      );
    } catch (_) {
      // Missing or damaged cache must not prevent network refresh.
    }
  }

  /// First entry loads one batch only when there isn't a cached one. Returning
  /// to the tab never generates an unsolicited batch or resets scroll position.
  Future<void> ensureLoaded() async {
    await (_restoring ??= _restore());
    if (mounted && state.songs.isEmpty && state.feedback == null) {
      await refresh(manual: false);
    }
  }

  Future<void> refresh({bool manual = true}) async {
    if (!mounted || state.isLoading) return;
    state = TingkeRecommendationState(
      songs: state.songs,
      revision: state.revision,
      isLoading: true,
    );
    await (_restoring ??= _restore());
    if (!mounted) return;

    // round 必须在恢复缓存之后再取：否则先点刷新、后恢复时会把旧轮次算错。
    final round = _round++;
    var taste = const TingkeRecommendationTaste();
    try {
      taste = readTaste();
    } catch (_) {
      // Recommendations still work using general search when the local
      // library/statistics are not readable yet.
    }
    final artists = taste.preferredArtists();
    final artistCount = math.min(2, artists.length);
    final styleCount = 4 - artistCount;
    final artistOffset = round * artistCount;
    final styleOffset = round * styleCount;
    final queries = <String, ({int page, String? artist})>{
      for (var i = 0; i < artistCount; i++)
        artists[(artistOffset + i) % artists.length]: (
          page: 1 + ((artistOffset + i) ~/ artists.length) % 3,
          artist: artists[(artistOffset + i) % artists.length],
        ),
      for (var i = 0; i < styleCount; i++)
        _sceneSeeds[(styleOffset + i) % _sceneSeeds.length]: (
          page: 1 + ((styleOffset + i) ~/ _sceneSeeds.length) % 3,
          artist: null,
        ),
    };
    final pools = await Future.wait([
      for (final request in queries.entries)
        _findSongs(
          request.key,
          request.value.page,
          artist: request.value.artist,
        ),
    ]);
    if (!mounted) return;

    final known = <String>{
      for (final song in taste.likes.take(60)) ...{
        _key(song.id),
        _recentKey(song),
      },
      for (final play in taste.plays.take(60)) _key(play.songId),
    };
    final alreadySeen = <String>{
      ..._recent,
      for (final song in state.songs) ...{_key(song.id), _recentKey(song)},
    };
    final unique = <String>{};
    final matching = <String>{};
    final fresh = <Song>[];
    final familiar = <Song>[];
    var hasCandidates = false;
    // Round-robin the independent sources: no single artist/genre can fill
    // the whole row even if it appears first in the preference ranking.
    for (var offset = 0; offset < _perQueryLimit; offset++) {
      for (final pool in pools) {
        if (offset >= pool.length) continue;
        final song = pool[offset];
        hasCandidates = true;
        final key = _key(song.id);
        final recentKey = _recentKey(song);
        if (alreadySeen.contains(key) ||
            alreadySeen.contains(recentKey) ||
            !unique.add(key) ||
            !matching.add(song.dedupeKey)) {
          continue;
        }
        (known.contains(key) || known.contains(recentKey) ? familiar : fresh)
            .add(song);
      }
    }
    var songs = List<Song>.unmodifiable([
      ...fresh.take(_batchSize),
      ...familiar.take(math.max(0, _batchSize - fresh.length)),
    ]);
    if (songs.isEmpty && hasCandidates) {
      // 候选几乎都被历史覆盖时退一步：只排除“上一批”，从更早的歌里再凑一批。
      // 这样换一批后看到的仍然是另一批歌，而不是把上一批原样留在页面上。
      final previousKeys = <String>{
        for (final song in state.songs) ...{_key(song.id), _recentKey(song)},
      };
      final relaxed = <Song>[];
      final relaxedUnique = <String>{};
      final relaxedMatching = <String>{};
      for (var offset = 0; offset < _perQueryLimit; offset++) {
        for (final pool in pools) {
          if (offset >= pool.length) continue;
          final song = pool[offset];
          final key = _key(song.id);
          if (previousKeys.contains(key) ||
              previousKeys.contains(_recentKey(song)) ||
              !relaxedUnique.add(key) ||
              !relaxedMatching.add(song.dedupeKey)) {
            continue;
          }
          relaxed.add(song);
        }
      }
      if (relaxed.isNotEmpty) {
        songs = List<Song>.unmodifiable(relaxed.take(_batchSize));
      }
    }
    if (songs.isEmpty) {
      state = TingkeRecommendationState(
        songs: state.songs,
        revision: state.revision,
        feedback: state.songs.isEmpty
            ? RecommendationFeedback.unavailable
            : hasCandidates
            ? RecommendationFeedback.noNewSongs
            : RecommendationFeedback.keptPrevious,
      );
      return;
    }
    _recent = <String>{
      // 用 dedupeKey 记录：同一首歌换平台/换版本再出现也算重复，直接过滤。
      ...songs.map(_recentKey),
      ..._recent,
    }.take(_recentLimit).toList(growable: false);
    final saved = RecommendationCacheEntry(
      round: _round,
      recent: _recent,
      songs: songs,
    );
    state = TingkeRecommendationState(
      songs: songs,
      revision: state.revision + 1,
      feedback: manual ? RecommendationFeedback.updated : null,
    );
    try {
      await cache.write(saved);
    } catch (_) {
      // Keep the new list usable in memory when local storage is unavailable.
    }
  }

  Future<List<Song>> _findSongs(
    String query,
    int page, {
    String? artist,
  }) async {
    try {
      final songs = await search(
        query,
        page: page,
        limit: _perQueryLimit,
      ).timeout(searchTimeout);
      return songs
          .where((song) {
            return song.platform.isMusicService &&
                song.id.trim().isNotEmpty &&
                song.name.trim().isNotEmpty &&
                (artist == null ||
                    song.artists.any(
                      (item) =>
                          item.name.trim().toLowerCase() ==
                          artist.toLowerCase(),
                    ));
          })
          .take(_perQueryLimit)
          .toList(growable: false);
    } catch (_) {
      return const [];
    }
  }
}

String _key(String id) => id.trim().toLowerCase();

String _recentKey(Song song) => 'd:${song.dedupeKey}';

class RecommendationCacheEntry {
  const RecommendationCacheEntry({
    required this.round,
    required this.recent,
    required this.songs,
  });

  final int round;
  final List<String> recent;
  final List<Song> songs;
}

abstract class RecommendationCache {
  Future<RecommendationCacheEntry?> read();
  Future<void> write(RecommendationCacheEntry entry);
}

class NoRecommendationCache implements RecommendationCache {
  const NoRecommendationCache();

  @override
  Future<RecommendationCacheEntry?> read() async => null;

  @override
  Future<void> write(RecommendationCacheEntry entry) async {}
}

/// A single, bounded local snapshot. It never stores listened/liked history,
/// account IDs, credentials, audio streams or downloads.
class HiveRecommendationCache implements RecommendationCache {
  const HiveRecommendationCache();

  static const storageKey = 'tingke_recommendations_v1';
  static const _maxJsonLength = 48 * 1024;

  @override
  Future<RecommendationCacheEntry?> read() async {
    if (!Hive.isBoxOpen('settings')) return null;
    final raw = Hive.box('settings').get(storageKey);
    if (raw is! String || raw.length > _maxJsonLength) return null;
    final value = jsonDecode(raw);
    if (value is! Map || value['songs'] is! List) return null;
    final songs = (value['songs'] as List)
        .map(_songFromJson)
        .whereType<Song>()
        .take(_batchSize)
        .toList(growable: false);
    if (songs.isEmpty) return null;
    final recent = value['recent'];
    final round = value['round'];
    return RecommendationCacheEntry(
      round: round is int && round >= 0 ? round : 0,
      recent: recent is List
          ? recent
                .whereType<String>()
                .take(_recentLimit)
                .toList(growable: false)
          : const [],
      songs: List.unmodifiable(songs),
    );
  }

  @override
  Future<void> write(RecommendationCacheEntry entry) async {
    if (!Hive.isBoxOpen('settings')) return;
    final raw = jsonEncode({
      'round': entry.round,
      'recent': entry.recent.take(_recentLimit).toList(),
      'songs': [
        for (final song in entry.songs.take(_batchSize))
          {
            'id': song.id,
            'platform': song.platform.name,
            'name': song.name,
            'artists': [
              for (final artist in song.artists)
                {'id': artist.id, 'name': artist.name},
            ],
            'albumId': song.albumId ?? song.album?.id,
            'albumName': song.album?.name,
            'artistId': song.artistId,
            'trackNumber': song.trackNumber,
            'durationMs': song.duration.inMilliseconds,
            'cover': song.coverUrl,
            'fee': song.fee,
          },
      ],
    });
    if (raw.length > _maxJsonLength) return;
    await Hive.box('settings').put(storageKey, raw);
  }

  static Song? _songFromJson(dynamic value) {
    if (value is! Map) return null;
    final id = value['id'];
    final name = value['name'];
    if (id is! String ||
        id.trim().isEmpty ||
        name is! String ||
        name.trim().isEmpty) {
      return null;
    }
    final artists = value['artists'];
    final cover = value['cover'];
    final albumName = value['albumName'];
    final albumId = value['albumId'];
    final duration = value['durationMs'];
    final fee = value['fee'];
    final artistId = value['artistId'];
    final trackNumber = value['trackNumber'];
    final platform =
        PlatformType.tryParse(value['platform']?.toString()) ??
        PlatformType.kugou;
    return Song(
      id: id,
      platform: platform,
      name: name,
      artists: [
        if (artists is List)
          for (final artist in artists.whereType<Map>())
            if (artist['name'] is String)
              Artist(
                id: artist['id']?.toString() ?? '',
                name: artist['name'] as String,
              ),
      ],
      album: albumName is String
          ? Album(
              id: albumId is String ? albumId : '',
              name: albumName,
              coverUrl: cover is String ? cover : null,
            )
          : null,
      duration: Duration(milliseconds: duration is int ? duration : 0),
      coverUrl: cover is String ? cover : null,
      albumId: albumId is String ? albumId : null,
      artistId: artistId is String ? artistId : null,
      trackNumber: trackNumber is int ? trackNumber : null,
      fee: fee is int ? fee : null,
    );
  }
}

final tingkeRecommendationsProvider =
    StateNotifierProvider<TingkeRecommendations, TingkeRecommendationState>((
      ref,
    ) {
      return TingkeRecommendations(
        search: (query, {required page, required limit}) async {
          final order = ref.read(sourcePriorityProvider).recommendationOrder;
          final platforms = PlatformRegistry.all
              .where((platform) => platform.platformType.isMusicService)
              .toList();
          if (platforms.isEmpty) return const [];
          int rank(PlatformType type) {
            final index = order.indexOf(type);
            return index < 0 ? order.length : index;
          }

          final indexed = platforms.asMap().entries.toList()
            ..sort((a, b) {
              final diff = rank(a.value.platformType)
                  .compareTo(rank(b.value.platformType));
              return diff != 0 ? diff : a.key.compareTo(b.key);
            });
          final orderedPlatforms = [for (final entry in indexed) entry.value];
          final results = await Future.wait(
            orderedPlatforms.map((platform) async {
              try {
                return await platform.search(query, page: page, limit: limit);
              } catch (_) {
                return const <Song>[];
              }
            }),
          );
          // 按推荐源顺序合并：同一首歌优先取第一顺位平台的版本；
          // 第一顺位搜索失败时其余平台的结果照常返回。
          final merged = mergeSearchSongs(
            results.expand((songs) => songs),
            priority: order,
          );
          return merged
              .map((item) => item.primary)
              .take(limit)
              .toList(growable: false);
        },
        readTaste: () => TingkeRecommendationTaste(
          likes: ref.read(likesProvider).songs,
          plays: ref.read(listeningStatsProvider).topSongs,
        ),
        cache: const HiveRecommendationCache(),
      );
    });
