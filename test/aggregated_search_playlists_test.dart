import 'package:flutter_test/flutter_test.dart';
import 'package:tingke/features/search/presentation/providers/aggregated_search_provider.dart';
import 'package:tingke/models/artist.dart';
import 'package:tingke/models/platform_type.dart';
import 'package:tingke/models/playlist.dart';
import 'package:tingke/models/song.dart';
import 'package:tingke/platform/base/music_platform.dart';

class _PlaylistSearchPlatform extends MusicPlatform {
  _PlaylistSearchPlatform(
    this.type, {
    this.playlists = const [],
    this.fail = false,
  });

  final PlatformType type;
  final List<Playlist> playlists;
  final bool fail;

  @override
  PlatformType get platformType => type;

  @override
  String get platformName => type.displayName;

  @override
  bool get isLoggedIn => true;

  @override
  Future<List<Song>> search(
    String keyword, {
    int page = 1,
    int limit = 30,
  }) async {
    return [
      Song(
        id: '${type.name}-song',
        platform: type,
        name: '$keyword 歌曲',
        artists: const [Artist(id: 'a', name: '歌手')],
      ),
    ];
  }

  @override
  Future<List<Playlist>> searchPlaylists(
    String keyword, {
    int page = 1,
    int limit = 30,
  }) async {
    if (fail) throw StateError('playlist search failed');
    return playlists;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Playlist _playlist(String id, PlatformType platform) => Playlist(
  id: id,
  name: '歌单 $id',
  platform: platform,
  songCount: 8,
  creatorName: '小编',
);

void main() {
  test('搜索同时返回歌单，按搜索源顺序合并并去重', () async {
    final kugou = _PlaylistSearchPlatform(
      PlatformType.kugou,
      playlists: [
        _playlist('k1', PlatformType.kugou),
        _playlist('k1', PlatformType.kugou),
        _playlist('k2', PlatformType.kugou),
      ],
    );
    final netease = _PlaylistSearchPlatform(
      PlatformType.netease,
      playlists: [_playlist('n1', PlatformType.netease)],
    );
    final notifier = AggregatedSearchNotifier(
      supportedTypes: const [PlatformType.netease, PlatformType.kugou],
      platformResolver: (type) => type == PlatformType.kugou ? kugou : netease,
      searchOrder: () => const [PlatformType.kugou, PlatformType.netease],
    );
    addTearDown(notifier.dispose);

    await notifier.search('夜曲');

    expect(notifier.state.songs, hasLength(1));
    expect(notifier.state.playlists.map((p) => '${p.platform.name}:${p.id}'), [
      'kugou:k1',
      'kugou:k2',
      'netease:n1',
    ], reason: '第一顺位源（酷狗）的歌单在前，同 id 只保留一张');
  });

  test('某个平台歌单搜索失败时静默跳过，不影响歌曲与其它平台歌单', () async {
    final kugou = _PlaylistSearchPlatform(
      PlatformType.kugou,
      playlists: [_playlist('k1', PlatformType.kugou)],
    );
    final netease = _PlaylistSearchPlatform(PlatformType.netease, fail: true);
    final notifier = AggregatedSearchNotifier(
      supportedTypes: const [PlatformType.kugou, PlatformType.netease],
      platformResolver: (type) => type == PlatformType.kugou ? kugou : netease,
      searchOrder: () => const [PlatformType.kugou, PlatformType.netease],
    );
    addTearDown(notifier.dispose);

    await notifier.search('夜曲');

    // 两个平台返回同名歌曲会被合并成一条（2 个来源），歌单区仍只有酷狗那张。
    expect(notifier.state.songs, hasLength(1));
    expect(notifier.state.songs.single.sources, hasLength(2));
    expect(notifier.state.playlists.map((p) => p.id), ['k1']);
    expect(notifier.state.error, isNull);
  });
}
