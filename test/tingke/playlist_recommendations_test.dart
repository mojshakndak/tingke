import 'package:flutter_test/flutter_test.dart';
import 'package:tingke/models/platform_type.dart';
import 'package:tingke/models/playlist.dart';
import 'package:tingke/platform/base/music_platform.dart';
import 'package:tingke/platform/base/platform_registry.dart';
import 'package:tingke/tingke/discovery/playlist_recommendations.dart';

class _PlaylistFake extends MusicPlatform {
  _PlaylistFake({
    required this.type,
    this.loggedIn = true,
    this.playlists = const <Playlist>[],
    this.fail = false,
  });

  final PlatformType type;
  final bool loggedIn;
  final List<Playlist> playlists;
  final bool fail;
  int searchCalls = 0;
  final keywords = <String>[];

  @override
  PlatformType get platformType => type;

  @override
  bool get isLoggedIn => loggedIn;

  @override
  Future<List<Playlist>> searchPlaylists(
    String keyword, {
    int page = 1,
    int limit = 30,
  }) async {
    searchCalls++;
    keywords.add(keyword);
    if (fail) throw StateError('offline');
    return playlists;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Playlist _playlist(String id, {PlatformType platform = PlatformType.qq}) =>
    Playlist(
      id: id,
      name: '歌单 $id',
      platform: platform,
      songCount: 10,
      coverUrl: 'https://example.test/$id.jpg',
      creatorName: '小编',
    );

void main() {
  test('只从第一顺位已登录源取歌单，并过滤最近展示过的歌单', () async {
    final qq = _PlaylistFake(
      type: PlatformType.qq,
      playlists: [_playlist('p1'), _playlist('p2'), _playlist('p3')],
    );
    final kugou = _PlaylistFake(
      type: PlatformType.kugou,
      playlists: [_playlist('k1', platform: PlatformType.kugou)],
    );
    PlatformRegistry.register(qq);
    PlatformRegistry.register(kugou);

    final result = await loadRecommendedPlaylists(
      order: const [PlatformType.qq, PlatformType.kugou],
      keyword: '热门歌单',
      excludeKeys: const ['qq:p1'],
    );

    expect(result.platform, PlatformType.qq);
    expect(result.playlists.map((p) => p.id).toSet(), {'p2', 'p3'});
    expect(qq.searchCalls, 1);
    expect(kugou.searchCalls, 0, reason: '第一顺位可用时不再问下一个源');
  });

  test('第一顺位未登录或搜索失败时自动顺延到下一个源', () async {
    final qqLoggedOut = _PlaylistFake(
      type: PlatformType.qq,
      loggedIn: false,
      playlists: [_playlist('p1')],
    );
    final kugou = _PlaylistFake(
      type: PlatformType.kugou,
      playlists: [_playlist('k1', platform: PlatformType.kugou)],
    );
    PlatformRegistry.register(qqLoggedOut);
    PlatformRegistry.register(kugou);

    final first = await loadRecommendedPlaylists(
      order: const [PlatformType.qq, PlatformType.kugou],
      keyword: '热门歌单',
    );
    expect(first.platform, PlatformType.kugou);
    expect(first.playlists.single.id, 'k1');
    expect(qqLoggedOut.searchCalls, 0);

    final qqFailing = _PlaylistFake(
      type: PlatformType.qq,
      fail: true,
      playlists: [_playlist('p1')],
    );
    PlatformRegistry.register(qqFailing);
    final second = await loadRecommendedPlaylists(
      order: const [PlatformType.qq, PlatformType.kugou],
      keyword: '热门歌单',
    );
    expect(second.platform, PlatformType.kugou);
    expect(second.playlists.single.id, 'k1');
    expect(qqFailing.searchCalls, 1);
  });

  test('刷新会轮换关键词并排除上一批歌单', () async {
    final calls = <({String keyword, List<String> exclude})>[];
    final notifier = TingkePlaylistRecommendations(
      load:
          ({
            required keyword,
            required page,
            required limit,
            required excludeKeys,
          }) async {
            calls.add((keyword: keyword, exclude: List.of(excludeKeys)));
            final all = [_playlist('a'), _playlist('b'), _playlist('c')];
            final avoid = excludeKeys.toSet();
            return PlaylistRecommendationResult(
              platform: PlatformType.qq,
              playlists: all
                  .where((p) => !avoid.contains('qq:${p.id}'))
                  .take(2)
                  .toList(growable: false),
            );
          },
    );
    addTearDown(notifier.dispose);

    await notifier.ensureLoaded();
    expect(notifier.state.playlists.map((p) => p.id), ['a', 'b']);
    expect(notifier.state.revision, 1);

    await notifier.refresh();
    expect(notifier.state.playlists.map((p) => p.id), ['c']);
    expect(notifier.state.revision, 2);
    expect(calls, hasLength(2));
    expect(calls[1].keyword, isNot(calls[0].keyword));
    expect(calls[1].exclude, containsAll(['qq:a', 'qq:b']));
  });
}
