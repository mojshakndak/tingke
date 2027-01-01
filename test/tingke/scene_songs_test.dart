import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tingke/features/discovery/domain/listening_scene.dart';
import 'package:tingke/features/discovery/presentation/pages/scene_songs_page.dart';
import 'package:tingke/models/artist.dart';
import 'package:tingke/models/platform_type.dart';
import 'package:tingke/models/song.dart';
import 'package:tingke/platform/base/music_platform.dart';

class _FakePlatform extends MusicPlatform {
  final pages = <int>[];

  @override
  PlatformType get platformType => PlatformType.kugou;

  @override
  bool get isLoggedIn => true;

  @override
  Future<List<Song>> search(
    String keyword, {
    int page = 1,
    int limit = 30,
  }) async {
    pages.add(page);
    return [
      for (var i = 0; i < limit; i++)
        Song(
          id: '$keyword-p$page-$i',
          platform: PlatformType.kugou,
          name: '$keyword p$page $i',
          artists: [Artist(id: 'a-$i', name: 'Singer $i')],
          duration: const Duration(minutes: 3),
        ),
    ];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _scene = ListeningScene(
  id: 'test',
  l10nKey: 'test',
  icon: Icons.music_note,
  keywords: ['focus', 'calm', 'piano', 'night'],
);

void main() {
  test('场景选歌会随机打乱候选顺序，不再固定取搜索第一页的前几首', () async {
    final platform = _FakePlatform();
    final result = await loadSceneSongs(
      _scene,
      platforms: [PlatformType.kugou],
      platformResolver: (_) => platform,
      random: math.Random(1),
    );
    expect(result.songs, hasLength(sceneSongLimit));
    expect(platform.pages, everyElement(1));
    // 关键词顺序收集时第一首是 focus-p1-0；打乱后不应仍然是它。
    expect(result.songs.first.id, isNot('focus-p1-0'));
    // 去重后同一首歌只出现一次。
    expect(
      result.songs.map((song) => song.dedupeKey).toSet(),
      hasLength(result.songs.length),
    );
  });

  test('传入上一批歌曲后，新一批不包含上一批的任何一首', () async {
    final platform = _FakePlatform();
    final first = await loadSceneSongs(
      _scene,
      platforms: [PlatformType.kugou],
      platformResolver: (_) => platform,
      random: math.Random(2),
    );
    final firstKeys = first.songs.map((song) => song.dedupeKey).toSet();
    final second = await loadSceneSongs(
      _scene,
      platforms: [PlatformType.kugou],
      platformResolver: (_) => platform,
      avoidKeys: firstKeys.toList(),
      page: 2,
      random: math.Random(3),
    );
    expect(second.songs, isNotEmpty);
    expect(
      second.songs
          .map((song) => song.dedupeKey)
          .toSet()
          .intersection(firstKeys),
      isEmpty,
    );
    expect(platform.pages, containsAll(<int>[1, 2]));
  });

  test('历史覆盖全部候选时只避开上一批，仍能给出非空列表', () async {
    final platform = _FakePlatform();
    final first = await loadSceneSongs(
      _scene,
      platforms: [PlatformType.kugou],
      platformResolver: (_) => platform,
      random: math.Random(4),
    );
    final lastBatch = first.songs.map((song) => song.dedupeKey).toList();
    // 构造一个“更早的历史”：全部候选都在历史里（用同一个池子的键）。
    final all = await loadSceneSongs(
      _scene,
      platforms: [PlatformType.kugou],
      platformResolver: (_) => platform,
      random: math.Random(5),
    );
    final avoidKeys = <String>[
      ...lastBatch,
      ...all.songs.map((song) => song.dedupeKey),
    ];
    final next = await loadSceneSongs(
      _scene,
      platforms: [PlatformType.kugou],
      platformResolver: (_) => platform,
      avoidKeys: avoidKeys,
      random: math.Random(6),
    );
    expect(next.songs, isNotEmpty);
    expect(
      next.songs
          .map((song) => song.dedupeKey)
          .toSet()
          .intersection(lastBatch.toSet()),
      isEmpty,
    );
  });
}
