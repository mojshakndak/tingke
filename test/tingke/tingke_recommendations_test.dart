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
    expect(notifier.state.songs.map((song) => song.id), [
      'next-0',
      'next-1',
      'next-2',
      'next-3',
    ]);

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
}
