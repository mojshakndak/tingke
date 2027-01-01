import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tingke/core/database/app_database.dart';
import 'package:tingke/features/auth/presentation/providers/auth_provider.dart';
import 'package:tingke/features/library/presentation/providers/likes_provider.dart';
import 'package:tingke/l10n/app_localizations.dart';
import 'package:tingke/models/artist.dart';
import 'package:tingke/models/platform_type.dart';
import 'package:tingke/models/playlist.dart';
import 'package:tingke/models/song.dart';
import 'package:tingke/models/user.dart';
import 'package:tingke/platform/base/music_platform.dart';
import 'package:tingke/platform/base/platform_registry.dart';
import 'package:tingke/tingke/discovery/tingke_discover_page.dart';
import 'package:tingke/tingke/discovery/tingke_recommendations.dart';
import 'package:tingke/tingke/l10n/tingke_strings.dart';

class _PlaylistPlatform extends MusicPlatform {
  final searchCalls = <(String, int)>[];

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
    searchCalls.add((keyword, page));
    return const [
      Song(
        id: 'hit-1',
        platform: PlatformType.kugou,
        name: '搜索结果歌曲',
        artists: [Artist(id: 'ar', name: '歌手甲')],
      ),
    ];
  }

  @override
  Future<List<Playlist>> searchPlaylists(
    String keyword, {
    int page = 1,
    int limit = 30,
  }) async {
    return const [
      Playlist(
        id: 'pl-1',
        name: '精选华语歌单',
        platform: PlatformType.kugou,
        songCount: 2,
        coverUrl: 'https://example.test/pl-1.jpg',
        creatorName: '听刻小编',
      ),
    ];
  }

  @override
  Future<List<Song>> getPlaylistDetail(String playlistId) async {
    if (playlistId != 'pl-1') return const [];
    return const [
      Song(
        id: 'ps-1',
        platform: PlatformType.kugou,
        name: '歌单第一首',
        artists: [Artist(id: 'ar', name: '歌手甲')],
      ),
      Song(
        id: 'ps-2',
        platform: PlatformType.kugou,
        name: '歌单第二首',
        artists: [Artist(id: 'ar2', name: '歌手乙')],
      ),
    ];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _TestAuth extends AuthNotifier {
  _TestAuth() {
    state = const AuthState(
      loggedUsers: {
        PlatformType.kugou: User(
          id: '1',
          nickname: 'Test',
          platform: PlatformType.kugou,
        ),
      },
    );
  }
}

class _TestLikes extends LikesNotifier {
  _TestLikes(AppDatabase database)
    : super(database.likesDao, database.songsDao);

  @override
  Future<void> loadLikes() async {}
}

Song _song(String id, String name) => Song(
  id: id,
  platform: PlatformType.kugou,
  name: name,
  artists: const [Artist(id: 'artist', name: '歌手')],
);

void main() {
  late AppDatabase db;

  setUp(() {
    PlatformRegistry.register(_PlaylistPlatform());
    db = AppDatabase.forTesting(NativeDatabase.memory());
  });

  tearDown(() async {
    await db.close();
  });

  testWidgets('发现页为你推荐显示第一位源歌单，点击后弹出歌单歌曲列表', (tester) async {
    await tester.binding.setSurfaceSize(const Size(420, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith((ref) => _TestAuth()),
          likesProvider.overrideWith((ref) => _TestLikes(db)),
          tingkeRecommendationsProvider.overrideWith(
            (ref) => TingkeRecommendations(
              search: (_, {required page, required limit}) async => [
                _song('rec-1', '推荐歌曲一'),
              ],
              readTaste: () => const TingkeRecommendationTaste(),
            ),
          ),
        ],
        child: const MaterialApp(
          locale: Locale('zh'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Scaffold(body: TingkeDiscoverPage()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text(Tk.discoverRecommendedPlaylistsTitle), findsOneWidget);
    expect(find.text('精选华语歌单'), findsOneWidget);
    // 精简文案：推荐歌单不再显示「来自 X」这类说明。
    expect(
      find.text(Tk.discoverPlaylistFromSource(PlatformType.kugou.displayName)),
      findsNothing,
    );

    await tester.tap(find.byKey(const ValueKey('playlist-rec-kugou-pl-1')));
    await tester.pumpAndSettle();

    // 与账号页歌单同一套弹层：播放全部/随机播放 + 歌曲列表。
    expect(find.text(Tk.playAll), findsOneWidget);
    expect(find.text(Tk.shufflePlay), findsOneWidget);
    expect(find.text('歌单第一首'), findsOneWidget);
    expect(find.text('歌单第二首'), findsOneWidget);
  });

  testWidgets('搜索结果同时展示相关歌单，点击打开歌单歌曲', (tester) async {
    await tester.binding.setSurfaceSize(const Size(420, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith((ref) => _TestAuth()),
          likesProvider.overrideWith((ref) => _TestLikes(db)),
          tingkeRecommendationsProvider.overrideWith(
            (ref) => TingkeRecommendations(
              search: (_, {required page, required limit}) async => [
                _song('rec-1', '推荐歌曲一'),
              ],
              readTaste: () => const TingkeRecommendationTaste(),
            ),
          ),
        ],
        child: const MaterialApp(
          locale: Locale('zh'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Scaffold(body: TingkeDiscoverPage()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('tingke-search-field')), '热门');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();

    expect(find.text(Tk.searchPlaylistsTitle), findsOneWidget);
    expect(find.text('精选华语歌单'), findsOneWidget);
    expect(find.text('搜索结果歌曲'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('playlist-rec-kugou-pl-1')));
    await tester.pumpAndSettle();
    expect(find.text('歌单第一首'), findsOneWidget);
    expect(find.text('歌单第二首'), findsOneWidget);
  });
}
