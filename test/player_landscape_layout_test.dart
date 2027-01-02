import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tingke/features/player/data/playback_keep_alive_service.dart';
import 'package:tingke/features/player/data/playback_notification_service.dart';
import 'package:tingke/features/player/presentation/providers/lyrics_provider.dart';
import 'package:tingke/features/player/presentation/providers/player_provider.dart';
import 'package:tingke/features/player/presentation/widgets/lyrics_display.dart';
import 'package:tingke/features/player/presentation/widgets/player_landscape_layout.dart';
import 'package:tingke/features/player/presentation/widgets/player_progress_bar.dart';
import 'package:tingke/models/artist.dart';
import 'package:tingke/models/platform_type.dart';
import 'package:tingke/models/song.dart';

import 'support/content_page_fakes.dart';

Song _song(int index) => Song(
  id: 'landscape-$index',
  platform: PlatformType.netease,
  name: '横屏歌 $index',
  artists: const [Artist(id: 'a', name: '歌手')],
);

class _LandscapePlayer extends PlayerNotifier {
  _LandscapePlayer(List<Song> songs)
    : super(
        audioController: IdleAudioController(),
        audioControllerFactory: IdleAudioController.new,
        keepAliveController: const NoopPlaybackKeepAliveController(),
        notificationController: const NoopPlaybackNotificationController(),
        stuckWatchdogInterval: Duration.zero,
      ) {
    state = state.copyWith(
      currentSong: songs.first,
      playlist: songs,
      currentIndex: 0,
      isPlaying: true,
    );
  }

  final List<int> played = <int>[];
  int toggles = 0;

  @override
  Future<void> togglePlay() async {
    toggles++;
    state = state.copyWith(isPlaying: !state.isPlaying);
  }

  @override
  Future<void> playAtIndex(int index) async {
    played.add(index);
    state = state.copyWith(
      currentIndex: index,
      currentSong: state.playlist[index],
    );
  }
}

Future<void> _pumpLandscape(
  WidgetTester tester,
  PlayerNotifier player, {
  Size size = const Size(900, 420),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        playerProvider.overrideWith((ref) => player),
        lyricsProvider.overrideWith((ref) async => null),
      ],
      child: const MaterialApp(home: Scaffold(body: PlayerLandscapeLayout())),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
}

void main() {
  testWidgets('横屏布局：左侧封面条 + 唱盘，右侧歌词 + 进度条', (tester) async {
    final player = _LandscapePlayer([_song(0), _song(1), _song(2)]);
    addTearDown(player.dispose);

    await _pumpLandscape(tester, player);

    expect(find.byKey(const Key('landscape-cover-strip')), findsOneWidget);
    expect(find.byKey(const ValueKey('landscape-cover-0')), findsOneWidget);
    expect(find.byKey(const ValueKey('landscape-cover-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('landscape-cover-2')), findsOneWidget);
    expect(find.byKey(const Key('landscape-disc-drop-zone')), findsOneWidget);
    expect(find.byType(LyricsDisplay), findsOneWidget);
    expect(find.byType(PlayerProgressBar), findsOneWidget);

    // 封面必须是正方形（横向 ListView 的交叉轴是撑满的，之前被拉成了竖长条）
    final cover = tester.getSize(
      find.byKey(const ValueKey('landscape-cover-0')),
    );
    expect(cover.width, cover.height);
  });

  testWidgets('平板横屏：封面仍为正方形，唱盘随屏幕放大', (tester) async {
    final player = _LandscapePlayer([_song(0), _song(1), _song(2)]);
    addTearDown(player.dispose);

    await _pumpLandscape(tester, player, size: const Size(1280, 800));

    final cover = tester.getSize(
      find.byKey(const ValueKey('landscape-cover-0')),
    );
    expect(cover.width, cover.height);
    expect(cover.width, greaterThanOrEqualTo(88));

    final disc = tester.getSize(find.byKey(const Key('landscape-disc')));
    expect(disc.width, disc.height);
    expect(disc.width, greaterThanOrEqualTo(240));
    expect(disc.width, lessThanOrEqualTo(280));
  });

  testWidgets('点唱片切换播放/暂停，唱针跟着落下和抬起', (tester) async {
    final player = _LandscapePlayer([_song(0), _song(1), _song(2)]);
    addTearDown(player.dispose);

    await _pumpLandscape(tester, player);
    expect(player.state.isPlaying, isTrue);

    await tester.tap(find.byKey(const Key('landscape-disc')));
    await tester.pump();
    expect(player.toggles, 1);
    expect(player.state.isPlaying, isFalse);

    await tester.tap(find.byKey(const Key('landscape-disc')));
    await tester.pump();
    expect(player.toggles, 2);
    expect(player.state.isPlaying, isTrue);
  });

  testWidgets('点封面直接播放这首歌', (tester) async {
    final player = _LandscapePlayer([_song(0), _song(1), _song(2)]);
    addTearDown(player.dispose);

    await _pumpLandscape(tester, player);

    await tester.tap(find.byKey(const ValueKey('landscape-cover-1')));
    await tester.pump();

    expect(player.played, [1]);
    expect(player.state.currentIndex, 1);
  });

  testWidgets('长按封面拖到唱盘上松手即播放这首歌', (tester) async {
    final player = _LandscapePlayer([_song(0), _song(1), _song(2)]);
    addTearDown(player.dispose);

    await _pumpLandscape(tester, player);

    final cover = find.byKey(const ValueKey('landscape-cover-2'));
    final target = find.byKey(const Key('landscape-disc-drop-zone'));

    final gesture = await tester.startGesture(tester.getCenter(cover));
    // 超过 LongPressDraggable 的 delay（200ms）后拿起
    await tester.pump(const Duration(milliseconds: 320));
    await gesture.moveTo(tester.getCenter(target));
    await tester.pump();
    await gesture.up();
    await tester.pump();

    expect(player.played, [2]);
    expect(player.state.currentIndex, 2);
  });
}
