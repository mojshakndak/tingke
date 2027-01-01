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
import 'package:tingke/models/song.dart';
import 'package:tingke/models/user.dart';
import 'package:tingke/platform/base/music_platform.dart';
import 'package:tingke/platform/base/platform_registry.dart';
import 'package:tingke/tingke/discovery/l10n/recommendation_strings.dart';
import 'package:tingke/tingke/discovery/tingke_discover_page.dart';
import 'package:tingke/tingke/discovery/tingke_recommendations.dart';
import 'package:tingke/tingke/l10n/tingke_strings.dart';

class _TestKugou extends MusicPlatform {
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
    if (keyword == '空') return [];
    return List.generate(limit, (i) {
      final key = '$page-$i';
      return _song('hit-$key', '搜索结果 $key');
    });
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _TestAuth extends AuthNotifier {
  _TestAuth(bool loggedIn) {
    if (loggedIn) {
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
  late _TestKugou kugou;
  late AppDatabase db;

  setUp(() {
    kugou = _TestKugou();
    PlatformRegistry.register(kugou);
    db = AppDatabase.forTesting(NativeDatabase.memory());
  });

  tearDown(() async {
    await db.close();
  });

  Future<void> mount(
    WidgetTester tester, {
    required bool loggedIn,
    RecommendationSearch? searchRecommendations,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith((ref) => _TestAuth(loggedIn)),
          likesProvider.overrideWith((ref) => _TestLikes(db)),
          tingkeRecommendationsProvider.overrideWith(
            (ref) => TingkeRecommendations(
              search:
                  searchRecommendations ??
                  (_, {required page, required limit}) async => [],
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
  }

  testWidgets('recommendations slide horizontally and refresh without login', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    var round = 0;
    await mount(
      tester,
      loggedIn: false,
      searchRecommendations: (_, {required page, required limit}) async {
        if (round == 2) throw StateError('offline');
        return List.generate(12, (i) => _song('rec-$round-$i', '推荐 $round-$i'));
      },
    );

    final carousel = find.byKey(const Key('tingke-recommendation-carousel'));
    final list = find.descendant(of: carousel, matching: find.byType(ListView));
    expect(tester.widget<ListView>(list).scrollDirection, Axis.horizontal);
    expect(find.text(RecommendationStrings.title), findsOneWidget);
    expect(find.textContaining('为你推荐与场景随机'), findsNothing);
    expect(find.textContaining('参考本机收藏'), findsNothing);
    expect(find.textContaining('左右滑动查看更多'), findsNothing);
    expect(find.text('场景'), findsOneWidget);
    expect(find.textContaining('点一个场景'), findsNothing);
    expect(find.text('推荐 0-9'), findsNothing);
    final scrollable = find.descendant(
      of: carousel,
      matching: find.byType(Scrollable),
    );
    await tester.scrollUntilVisible(
      find.text('推荐 0-9'),
      250,
      scrollable: scrollable,
    );
    expect(find.text('推荐 0-9').hitTestable(), findsOneWidget);

    round = 1;
    final refresh = find.text(RecommendationStrings.refresh);
    await tester.tap(refresh);
    await tester.pumpAndSettle();
    // 换一批成功后不再显示「已换一批」这类冗余提示。
    expect(find.text(RecommendationStrings.updated), findsNothing);
    expect(find.text('推荐 1-0').hitTestable(), findsOneWidget);
    expect(find.text('推荐 0-9'), findsNothing);

    await tester.scrollUntilVisible(
      find.text('推荐 1-9'),
      250,
      scrollable: scrollable,
    );
    round = 2;
    await tester.tap(refresh);
    await tester.pumpAndSettle();
    expect(find.text(RecommendationStrings.keptPrevious), findsOneWidget);
    expect(find.text('推荐 1-9').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'search submits through the keyboard and clearing restores home',
    (tester) async {
      await mount(tester, loggedIn: false);

      final search = find.byKey(const Key('tingke-search-field'));
      expect(find.text(Tk.sceneTitle), findsOneWidget);
      await tester.enterText(search, '  晴天  ');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(kugou.searchCalls, [('晴天', 1)]);
      expect(find.text('搜索结果 1-0'), findsOneWidget);
      expect(find.text(Tk.sceneTitle), findsNothing);

      final more = find.widgetWithText(OutlinedButton, Tk.searchLoadMore);
      final resultsScroll = tester.state<ScrollableState>(
        find.byType(Scrollable).first,
      );
      resultsScroll.position.jumpTo(resultsScroll.position.maxScrollExtent);
      await tester.pumpAndSettle();
      await tester.tap(more);
      await tester.pumpAndSettle();
      expect(kugou.searchCalls, [('晴天', 1), ('晴天', 2)]);
      expect(find.text('搜索结果 2-0'), findsOneWidget);

      resultsScroll.position.jumpTo(0);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(Tk.searchClear));
      await tester.pumpAndSettle();
      expect(find.text('搜索结果 1-0'), findsNothing);
      expect(find.text(Tk.sceneTitle), findsOneWidget);

      await tester.enterText(search, '空');
      await tester.tap(find.byTooltip(Tk.searchAction));
      await tester.pumpAndSettle();
      expect(find.text(Tk.searchEmpty), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
