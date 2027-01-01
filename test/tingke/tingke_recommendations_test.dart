import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:tingke/features/stats/domain/listening_stats.dart';
import 'package:tingke/models/album.dart';
import 'package:tingke/models/artist.dart';
import 'package:tingke/models/platform_type.dart';
import 'package:tingke/models/song.dart';
import 'package:tingke/tingke/discovery/tingke_recommendations.dart';

Song _song(
  String id, {
  String artist = 'Singer',
  PlatformType platform = PlatformType.kugou,
}) => Song(
  id: id,
  platform: platform,
  name: id,
  artists: [Artist(id: 'singer', name: artist)],
  album: const Album(id: 'album', name: 'Album'),
  albumId: 'album',
  artistId: 'singer',
  trackNumber: 1,
  duration: const Duration(minutes: 3),
  coverUrl: 'https://example.test/cover',
  fee: 1,
);

void main() {
  test(
    'takes artist taste from both favorites and plays and mixes in styles',
    () async {
      final queries = <String>[];
      final taste = TingkeRecommendationTaste(
        likes: [
          _song('saved', artist: 'Favorite'),
          _song('other', platform: PlatformType.qq),
        ],
        plays: [
          ListeningStatsSongEntry(
            songId: 'played',
            platform: PlatformType.kugou,
            songName: 'Played',
            artistNames: 'Frequent',
            playCount: 8,
            listenDuration: const Duration(minutes: 15),
            lastListenedAt: DateTime(2026),
          ),
        ],
      );
      final notifier = TingkeRecommendations(
        search: (query, {required page, required limit}) async {
          queries.add(query);
          return [
            if (query == 'Favorite') _song('saved', artist: query),
            if (query == 'Frequent') _song('played', artist: query),
            for (var i = 0; i < limit; i++) _song('$query-$i', artist: query),
          ];
        },
        readTaste: () => taste,
      );
      addTearDown(notifier.dispose);

      await notifier.ensureLoaded();
      expect(queries, hasLength(4));
      expect(queries.take(2), ['Frequent', 'Favorite']);
      expect(queries, isNot(contains('Singer')));
      expect(notifier.state.songs, hasLength(12));
      expect(notifier.state.songs.map((song) => song.artistNames).toSet(), {
        ...queries,
      });
      expect(
        notifier.state.songs.map((song) => song.id),
        isNot(contains('saved')),
      );
      expect(
        notifier.state.songs.map((song) => song.id),
        isNot(contains('played')),
      );
    },
  );

  test('refresh avoids repeats, retains old batch on failure, and cold-starts on lost history', () async {
    var round = 0;
    final notifier = TingkeRecommendations(
      search: (_, {required page, required limit}) async {
        if (round == 3) throw StateError('offline');
        // 第 2 轮只返回上一批（next-*）本身：没有任何“别的歌”可换，
        // 应保留上一批并给出 noNewSongs，而不是清空列表。
        if (round == 2) {
          return [for (var i = 0; i < 4; i++) _song('next-$i')];
        }
        return [
          for (var i = 0; i < 12; i++) _song('first-$i'),
          if (round != 0)
            for (var i = 0; i < 4; i++) _song('next-$i'),
          _song(' ', artist: 'Bad ID'),
        ];
      },
      readTaste: () => throw StateError('cannot read local history'),
    );
    addTearDown(notifier.dispose);

    await notifier.ensureLoaded();
    expect(notifier.state.songs, hasLength(12));
    expect(notifier.state.isLoading, isFalse);
    final before = notifier.state;
    round = 1;
    await notifier.refresh();
    expect(notifier.state.feedback, RecommendationFeedback.updated);
    expect(notifier.state.revision, before.revision + 1);
    // 候选池会随机打乱顺序，这里只要求内容与“去掉上一批后的新歌”一致。
    expect(notifier.state.songs.map((song) => song.id).toSet(), {
      'next-0',
      'next-1',
      'next-2',
      'next-3',
    });
    expect(notifier.state.songs, hasLength(4));

    final after = notifier.state;
    round = 2;
    await notifier.refresh();
    expect(notifier.state.feedback, RecommendationFeedback.noNewSongs);
    expect(notifier.state.songs, same(after.songs));
    expect(notifier.state.revision, after.revision);

    round = 3;
    await notifier.refresh();
    expect(notifier.state.feedback, RecommendationFeedback.keptPrevious);
    expect(notifier.state.songs, same(after.songs));
    expect(notifier.state.revision, after.revision);
    expect(notifier.state.isLoading, isFalse);
  });

  test(
    'reopens the bounded Hive snapshot without another network call',
    () async {
      final dir = await Directory.systemTemp.createTemp('tingke-recs-');
      Hive.init(dir.path);
      addTearDown(() async {
        await Hive.close();
        await dir.delete(recursive: true);
      });
      await Hive.openBox('settings');
      TingkeRecommendations create(RecommendationSearch search) =>
          TingkeRecommendations(
            search: search,
            readTaste: () => const TingkeRecommendationTaste(),
            cache: const HiveRecommendationCache(),
          );

      final first = create(
        (_, {required page, required limit}) async => [
          for (var i = 0; i < limit; i++) _song('song-$i'),
        ],
      );
      await first.ensureLoaded();
      expect(first.state.songs, hasLength(12));
      first.dispose();
      await Hive.close();
      await Hive.openBox('settings');

      var calls = 0;
      final restored = create((_, {required page, required limit}) async {
        calls++;
        return [_song('song-0'), _song('new')];
      });
      addTearDown(restored.dispose);
      await restored.ensureLoaded();
      expect(calls, 0);
      expect(restored.state.songs, hasLength(12));
      final song = restored.state.songs.first;
      expect(song.platform, PlatformType.kugou);
      expect(song.id, 'song-0');
      expect(song.albumId, 'album');
      expect(song.artistId, 'singer');
      expect(song.trackNumber, 1);
      expect(song.fee, 1);
      expect(song.coverUrl, 'https://example.test/cover');
      expect(song.duration, const Duration(minutes: 3));
      await restored.refresh();
      expect(restored.state.songs.map((song) => song.id), ['new']);
    },
  );

  test('历史覆盖足够长：6 批之后重新轮回到同一查询/页码也不会重复', () async {
    // 只有一个偏好艺人：每轮都用同一个艺人词，页码按 1→2→3 轮换。
    // 第 0 轮与第 6 轮都会查同一个词的第 1 页（返回同一批 16 首）。
    // 旧版只记 60 首（5 批），第 0 轮的歌到第 6 轮已被遗忘会重复出现；
    // 现在记 240 首（20 批），第 6 轮必须避开第 0 轮的全部歌曲。
    final taste = TingkeRecommendationTaste(
      likes: [_song('liked', artist: 'Solo')],
    );
    final notifier = TingkeRecommendations(
      search: (query, {required page, required limit}) async => [
        for (var i = 0; i < limit; i++)
          _song('$query-p$page-$i', artist: query),
      ],
      readTaste: () => taste,
    );
    addTearDown(notifier.dispose);

    await notifier.ensureLoaded();
    final round0 = notifier.state.songs.map((song) => song.id).toSet();
    expect(round0, contains('Solo-p1-0'));
    for (var i = 0; i < 6; i++) {
      await notifier.refresh();
    }
    final round6 = notifier.state.songs.map((song) => song.id).toSet();
    expect(round6, isNotEmpty);
    expect(round6.intersection(round0), isEmpty);
  });

  test('候选被历史覆盖时退一步只排除上一批，不会原样留在同一批', () async {
    final notifier = TingkeRecommendations(
      search: (_, {required page, required limit}) async => [
        for (var i = 0; i < 12; i++) _song('a-$i'),
        for (var i = 0; i < 12; i++) _song('b-$i'),
      ],
      readTaste: () => const TingkeRecommendationTaste(),
    );
    addTearDown(notifier.dispose);

    await notifier.ensureLoaded();
    final round0 = notifier.state.songs.map((song) => song.id).toSet();
    expect(round0, hasLength(12));

    await notifier.refresh();
    final round1 = notifier.state.songs.map((song) => song.id).toSet();
    expect(round1, isNotEmpty);
    expect(round1.intersection(round0), isEmpty);

    // 第 2 轮：a-* 与 b-* 都在历史里，但上一批（round1）之外的歌仍可换。
    await notifier.refresh();
    final round2 = notifier.state.songs.map((song) => song.id).toSet();
    expect(round2, isNotEmpty);
    expect(round2.intersection(round1), isEmpty);
  });
}
