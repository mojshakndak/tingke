import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/database/app_database.dart';
import '../../../../models/album.dart';
import '../../../../models/artist.dart';
import '../../../../models/platform_type.dart';
import '../../../../models/song.dart';
import '../../../../tingke/l10n/tingke_strings.dart';

enum LikeChange { added, removed, alreadySet, failed, busy }

class LikeChangeResult {
  const LikeChangeResult(this.change, {this.error, this.localOnly = false});

  final LikeChange change;
  final String? error;
  final bool localOnly;
}

String _likeKey(String id, String platform) =>
    '$platform:${platform == PlatformType.kugou.name ? id.trim().toLowerCase() : id}';

class LikesState {
  final List<Song> songs;
  final Set<String>? likedKeys;
  final bool isLoading;
  final bool isToggling;
  final PlatformType? filterPlatform;
  final String? error;

  const LikesState({
    this.songs = const [],
    this.likedKeys,
    this.isLoading = false,
    this.isToggling = false,
    this.filterPlatform,
    this.error,
  });

  LikesState copyWith({
    List<Song>? songs,
    Set<String>? likedKeys,
    bool? isLoading,
    bool? isToggling,
    PlatformType? Function()? filterPlatform,
    String? Function()? error,
  }) {
    return LikesState(
      songs: songs ?? this.songs,
      likedKeys: likedKeys ?? this.likedKeys,
      isLoading: isLoading ?? this.isLoading,
      isToggling: isToggling ?? this.isToggling,
      filterPlatform: filterPlatform != null
          ? filterPlatform()
          : this.filterPlatform,
      error: error != null ? error() : this.error,
    );
  }

  List<Song> get filteredSongs {
    if (filterPlatform == null) return songs;
    return songs.where((s) => s.platform == filterPlatform).toList();
  }

  bool containsSong(Song song) {
    if (song.id.trim().isEmpty) return false;
    final key = _likeKey(song.id, song.platform.name);
    return likedKeys?.contains(key) ??
        songs.any((item) => _likeKey(item.id, item.platform.name) == key);
  }
}

class LikesNotifier extends StateNotifier<LikesState> {
  final LikesDao _likesDao;
  final SongsDao _songsDao;
  final Future<bool> Function(Song song, {required bool like})? remoteLike;
  Future<void>? _loading;

  LikesNotifier(this._likesDao, this._songsDao, {this.remoteLike})
    : super(const LikesState()) {
    // Do not notify listeners while this notifier is being constructed inside
    // a widget build. PlayerProvider reads likesProvider during its own setup,
    // so a synchronous state write here marks ProviderScope dirty mid-build and
    // aborts the first Flutter frame (`!_dirty` assertion). Start the load on
    // the next event-loop turn instead.
    scheduleMicrotask(() {
      if (mounted) unawaited(loadLikes());
    });
  }

  Future<void> loadLikes() => _loading ??= _loadLikes().whenComplete(() {
    _loading = null;
  });

  Future<void> _loadLikes() async {
    state = state.copyWith(isLoading: true);
    try {
      // Track membership across the whole collection, even for songs beyond
      // the display cap or a restored row whose metadata is missing.
      final userLikes = await _likesDao.getAllLikeRows();
      final likedKeys = <String>{};
      final displayRows = userLikes.reversed.where((row) {
        return row.songId.trim().isNotEmpty &&
            likedKeys.add(_likeKey(row.songId, row.platform));
      }).toList();
      final shown = displayRows.take(500);
      final keys = shown
          .map((l) => (id: l.songId, platform: l.platform))
          .toList();
      final songRecords = await _songsDao.getSongsByIds(keys);
      final songMap = {for (final r in songRecords) '${r.platform}_${r.id}': r};
      final songs = <Song>[];
      for (final like in shown) {
        final record = songMap['${like.platform}_${like.songId}'];
        if (record != null) {
          songs.add(_recordToSong(record));
        }
      }
      if (!mounted) return;
      state = state.copyWith(
        songs: songs,
        likedKeys: likedKeys,
        isLoading: false,
        error: () => null,
      );
    } catch (e) {
      if (mounted) {
        state = state.copyWith(isLoading: false, error: () => '加载喜欢列表失败');
      }
    }
  }

  Future<bool> toggleLike(Song song) async {
    final result = await setLike(song);
    return switch (result.change) {
      LikeChange.added => true,
      LikeChange.removed || LikeChange.busy => false,
      LikeChange.failed ||
      LikeChange.alreadySet => mounted && state.containsSong(song),
    };
  }

  /// [liked] is the explicit UI intent, not a toggle of stale screen state.
  /// Without an intent, the caller requests a toggle of the stored value.
  Future<LikeChangeResult> setLike(Song song, {bool? liked}) async {
    if (state.isToggling) {
      return const LikeChangeResult(LikeChange.busy);
    }
    if (song.id.trim().isEmpty) {
      final error = song.platform == PlatformType.kugou
          ? Tk.favoriteMissingSongId
          : Tk.unknownError;
      state = state.copyWith(error: () => error);
      return LikeChangeResult(LikeChange.failed, error: error);
    }
    state = state.copyWith(isToggling: true, error: () => null);
    try {
      await _loading;
      // The old data may contain uppercase hashes. Match them case-insensitively
      // without rewriting IDs used by playback, backups or other features.
      final key = _likeKey(song.id, song.platform.name);
      final existing = song.platform == PlatformType.kugou
          ? (await _likesDao.getAllLikeRows())
                .where(
                  (row) =>
                      row.platform == song.platform.name &&
                      _likeKey(row.songId, row.platform) == key,
                )
                .map((row) => row.songId)
                .toList()
          : (await _likesDao.isLiked(song.id, song.platform.name)
                ? [song.id]
                : <String>[]);
      final nextLiked = liked ?? existing.isEmpty;
      if (nextLiked == existing.isNotEmpty) {
        return const LikeChangeResult(LikeChange.alreadySet);
      }
      // Only a verified secure remote writer may opt in. Tingke currently has
      // none, so the heart deliberately changes only the local collection.
      final writeRemote = remoteLike;
      if (writeRemote != null) {
        final accepted = await writeRemote(song, like: nextLiked);
        if (!accepted) {
          if (mounted) {
            state = state.copyWith(error: () => Tk.favoriteRemoteFailed);
          }
          return const LikeChangeResult(
            LikeChange.failed,
            error: Tk.favoriteRemoteFailed,
          );
        }
      }
      await _likesDao.transaction(() async {
        if (nextLiked) {
          await _songsDao.insertSong(_songToCompanion(song));
          await _likesDao.likeSong(song.id, song.platform.name);
        } else {
          for (final id in existing) {
            await _likesDao.unlikeSong(id, song.platform.name);
          }
        }
      });
      await _loading;
      if (mounted) await loadLikes();
      return LikeChangeResult(
        nextLiked ? LikeChange.added : LikeChange.removed,
        localOnly: song.platform == PlatformType.kugou && writeRemote == null,
      );
    } catch (e) {
      debugPrint('toggleLike error: $e');
      if (mounted) {
        await loadLikes();
        if (mounted) state = state.copyWith(error: () => Tk.unknownError);
      }
      return const LikeChangeResult(LikeChange.failed, error: Tk.unknownError);
    } finally {
      if (mounted) state = state.copyWith(isToggling: false);
    }
  }

  Future<bool> isLiked(String songId, PlatformType platform) async {
    return _likesDao.isLiked(songId, platform.name);
  }

  void setFilter(PlatformType? platform) {
    state = state.copyWith(filterPlatform: () => platform);
  }

  Song _recordToSong(SongRecord record) {
    final platformType = PlatformType.values.firstWhere(
      (p) => p.name == record.platform,
      orElse: () => PlatformType.netease,
    );
    final artistsList = record.artists.isNotEmpty
        ? (record.artists
              .split(',')
              .map((a) => Artist(id: '', name: a.trim()))
              .toList())
        : <Artist>[];
    return Song(
      id: record.id,
      platform: platformType,
      name: record.name,
      artists: artistsList,
      album: record.albumName != null
          ? Album(id: '', name: record.albumName!, coverUrl: record.albumCover)
          : null,
      duration: Duration(milliseconds: record.durationMs),
      coverUrl: record.albumCover,
    );
  }

  SongsCompanion _songToCompanion(Song song) {
    return SongsCompanion.insert(
      id: song.id,
      platform: song.platform.name,
      name: song.name,
      artists: song.artists.map((a) => a.name).join(','),
      albumName: Value(song.album?.name),
      albumCover: Value(song.coverUrl ?? song.album?.coverUrl),
      durationMs: Value(song.duration.inMilliseconds),
      fingerprint: song.fingerprint,
    );
  }
}

final likesProvider = StateNotifierProvider<LikesNotifier, LikesState>((ref) {
  final db = database;
  return LikesNotifier(db.likesDao, db.songsDao);
});
