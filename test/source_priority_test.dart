import 'package:flutter_test/flutter_test.dart';
import 'package:tingke/core/source_matching/source_match_cache.dart';
import 'package:tingke/core/source_matching/source_match_service.dart';
import 'package:tingke/core/source_priority/source_priority.dart';
import 'package:tingke/features/search/presentation/providers/aggregated_search_provider.dart';
import 'package:tingke/models/artist.dart';
import 'package:tingke/models/audio_quality.dart';
import 'package:tingke/models/platform_type.dart';
import 'package:tingke/models/song.dart';
import 'package:tingke/platform/base/music_platform.dart';

class _FakePlatform extends MusicPlatform {
  _FakePlatform(
    this.platformType, {
    this.results = const <Song>[],
    this.failSearch = false,
  });

  @override
  final PlatformType platformType;
  final List<Song> results;
  final bool failSearch;

  @override
  String get platformName => platformType.displayName;

  @override
  bool get isLoggedIn => true;

  @override
  Future<List<Song>> search(String keyword, {int page = 1, int limit = 30}) async {
    if (failSearch) throw StateError('search failed');
    return results;
  }

  @override
  Future<String> getSongUrl(
    String songId, {
    AudioLevel quality = AudioLevel.low,
  }) async {
    return 'https://${platformType.name}.test/$songId.mp3';
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _MemoryCache implements SourceMatchCacheStore {
  final Map<String, SourceMatchEntry> _entries = <String, SourceMatchEntry>{};

  @override
  Future<SourceMatchEntry?> get(
    String songKey,
    String targetPlatform, {
    required DateTime now,
  }) async {
    final entry = _entries['$songKey|$targetPlatform'];
    return entry != null && entry.isUsableAt(now) ? entry : null;
  }

  @override
  Future<void> invalidate(String songKey, String targetPlatform) async {
    _entries.remove('$songKey|$targetPlatform');
  }

  @override
  Future<void> put(SourceMatchEntry entry) async {
    _entries['${entry.songKey}|${entry.targetPlatform}'] = entry;
  }

  @override
  Future<int> purgeExpired({required DateTime now}) async {
    final before = _entries.length;
    _entries.removeWhere((_, entry) => !entry.isUsableAt(now));
    return before - _entries.length;
  }
}

Song _song(String id, PlatformType platform, {String name = '夜曲'}) {
  return Song(
    id: id,
    platform: platform,
    name: name,
    artists: const <Artist>[Artist(id: 'ar', name: '歌手')],
    duration: const Duration(seconds: 200),
  );
}

void main() {
  test('源顺序规整：只保留音乐服务、去重、缺失项补在末尾', () {
    expect(
      normalizeSourceOrder(const [PlatformType.kugou, PlatformType.local]),
      const [PlatformType.kugou, PlatformType.netease, PlatformType.qq],
    );
    expect(
      normalizeSourceOrder(const [
        PlatformType.qq,
        PlatformType.qq,
        PlatformType.kugou,
      ]),
      const [PlatformType.qq, PlatformType.kugou, PlatformType.netease],
    );
  });

  test('默认顺序与旧行为一致，修改播放/搜索顺序互不影响并写入存储', () {
    final store = MemorySourcePriorityStore();
    final notifier = SourcePriorityNotifier(store);
    addTearDown(notifier.dispose);

    expect(notifier.state.playbackOrder, PlatformType.musicServices);
    expect(notifier.state.searchOrder, PlatformType.musicServices);
    expect(notifier.state.recommendationOrder, PlatformType.musicServices);

    notifier.setOrder(SourcePriorityScope.playback, const [
      PlatformType.kugou,
      PlatformType.qq,
    ]);
    expect(notifier.state.playbackOrder, const [
      PlatformType.kugou,
      PlatformType.qq,
      PlatformType.netease,
    ]);
    expect(notifier.state.searchOrder, PlatformType.musicServices);
    expect(store.writes, [SourcePriorityScope.playback]);

    notifier.moveUp(SourcePriorityScope.search, PlatformType.kugou);
    expect(notifier.state.searchOrder, const [
      PlatformType.netease,
      PlatformType.kugou,
      PlatformType.qq,
    ]);
    notifier.moveDown(SourcePriorityScope.search, PlatformType.netease);
    expect(notifier.state.searchOrder, const [
      PlatformType.kugou,
      PlatformType.netease,
      PlatformType.qq,
    ]);
    expect(store.writes.last, SourcePriorityScope.search);

    // 推荐源顺序独立于播放/搜索，互不影响。
    notifier.setOrder(SourcePriorityScope.recommendation, const [
      PlatformType.qq,
      PlatformType.kugou,
    ]);
    expect(notifier.state.recommendationOrder, const [
      PlatformType.qq,
      PlatformType.kugou,
      PlatformType.netease,
    ]);
    expect(notifier.state.playbackOrder, const [
      PlatformType.kugou,
      PlatformType.qq,
      PlatformType.netease,
    ]);
    expect(notifier.state.searchOrder, const [
      PlatformType.kugou,
      PlatformType.netease,
      PlatformType.qq,
    ]);
    expect(store.writes.last, SourcePriorityScope.recommendation);
  });

  test('从存储恢复顺序并容错未知/本地平台', () {
    final store = MemorySourcePriorityStore(
      playbackOrder: const [PlatformType.kugou],
      searchOrder: const [PlatformType.qq, PlatformType.local, PlatformType.qq],
      recommendationOrder: const [PlatformType.kugou, PlatformType.qq],
    );
    final notifier = SourcePriorityNotifier(store);
    addTearDown(notifier.dispose);

    expect(notifier.state.playbackOrder, const [
      PlatformType.kugou,
      PlatformType.netease,
      PlatformType.qq,
    ]);
    expect(notifier.state.searchOrder, const [
      PlatformType.qq,
      PlatformType.netease,
      PlatformType.kugou,
    ]);
    expect(notifier.state.recommendationOrder, const [
      PlatformType.kugou,
      PlatformType.qq,
      PlatformType.netease,
    ]);
  });

  test('聚合搜索按搜索源顺序决定主来源，第一顺位失败时仍回退到后续源', () async {
    final netease = _FakePlatform(
      PlatformType.netease,
      results: [_song('n1', PlatformType.netease)],
    );
    final kugou = _FakePlatform(
      PlatformType.kugou,
      results: [_song('k1', PlatformType.kugou)],
    );
    final qq = _FakePlatform(PlatformType.qq, failSearch: true);
    final resolver = <PlatformType, MusicPlatform>{
      PlatformType.netease: netease,
      PlatformType.kugou: kugou,
      PlatformType.qq: qq,
    };

    var order = const [PlatformType.kugou, PlatformType.netease, PlatformType.qq];
    final notifier = AggregatedSearchNotifier(
      supportedTypes: const [PlatformType.netease, PlatformType.qq, PlatformType.kugou],
      platformResolver: (type) => resolver[type]!,
      searchOrder: () => order,
    );
    addTearDown(notifier.dispose);

    await notifier.search('夜曲');
    expect(notifier.state.songs, hasLength(1));
    expect(notifier.state.songs.single.primary.platform, PlatformType.kugou);
    expect(
      notifier.state.songs.single.sources.map((song) => song.platform).toList(),
      [PlatformType.kugou, PlatformType.netease],
    );
    expect(notifier.state.errorsByPlatform.containsKey(PlatformType.qq), isTrue);

    // 第一顺位搜索源失败时，后续源结果正常返回。
    order = const [PlatformType.qq, PlatformType.netease, PlatformType.kugou];
    await notifier.search('夜曲');
    expect(notifier.state.songs, hasLength(1));
    expect(notifier.state.songs.single.primary.platform, PlatformType.netease);
    expect(notifier.state.error, isNull);
  });

  test('播放换源按播放源顺序依次尝试，未配置时保持原注册顺序', () async {
    final original = _song('n1', PlatformType.netease);
    final qq = _FakePlatform(
      PlatformType.qq,
      results: [_song('q1', PlatformType.qq)],
    );
    final kugou = _FakePlatform(
      PlatformType.kugou,
      results: [_song('k1', PlatformType.kugou)],
    );
    final netease = _FakePlatform(PlatformType.netease);

    var priority = const [PlatformType.kugou, PlatformType.qq, PlatformType.netease];
    SourceMatchService buildService() => SourceMatchService(
      cache: _MemoryCache(),
      platforms: () => [netease, qq, kugou],
      now: () => DateTime(2026),
      sleep: (_) async {},
      platformPriority: () => priority,
    );

    final ordered = await buildService().resolveDetailed(
      original,
      AudioLevel.low,
    );
    expect(ordered.platform, PlatformType.kugou);
    expect(ordered.url, contains('kugou.test'));

    // 第一顺位（酷狗）取不到流 → 自动落到下一个源 QQ。
    kugou.results.clear();
    final fallback = await buildService().resolveDetailed(
      original,
      AudioLevel.low,
    );
    expect(fallback.platform, PlatformType.qq);
    expect(fallback.url, contains('qq.test'));

    // 未设置优先级时沿用平台注册顺序（qq 在 kugou 前）。
    final legacy = SourceMatchService(
      cache: _MemoryCache(),
      platforms: () => [netease, qq, kugou],
      now: () => DateTime(2026),
      sleep: (_) async {},
    );
    final legacyResolution = await legacy.resolveDetailed(
      original,
      AudioLevel.low,
    );
    expect(legacyResolution.platform, PlatformType.qq);
  });
}
