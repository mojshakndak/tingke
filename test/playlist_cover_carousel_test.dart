import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tingke/features/player/presentation/widgets/playlist_cover_carousel.dart';
import 'package:tingke/models/artist.dart';
import 'package:tingke/models/platform_type.dart';
import 'package:tingke/models/song.dart';

Song _song(String id, String name) => Song(
  id: id,
  platform: PlatformType.kugou,
  name: name,
  artists: const [Artist(id: 'a', name: '歌手')],
  duration: const Duration(minutes: 3),
);

void main() {
  testWidgets('中间封面轮播只显示五张（两侧各半张），左右拖动切歌并高亮当前', (tester) async {
    final songs = List.generate(7, (i) => _song('$i', '歌曲$i'));
    final selected = <int>[];
    Widget build({required int currentIndex}) => MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 360,
            height: 260,
            child: PlaylistCoverCarousel(
              songs: songs,
              currentIndex: currentIndex,
              onSongSelected: selected.add,
            ),
          ),
        ),
      ),
    );

    await tester.pumpWidget(build(currentIndex: 3));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('player_cover_carousel')), findsOneWidget);
    expect(find.byKey(const ValueKey('player_cover_current')), findsOneWidget);
    // 当前索引 3：可见 1~5 共五张，最外侧 1、5 只露出一半（索引 0、6 不构建）。
    for (final index in [1, 2, 4, 5]) {
      expect(find.byKey(ValueKey('player_cover_$index')), findsOneWidget);
    }
    expect(find.byKey(const ValueKey('player_cover_0')), findsNothing);
    expect(find.byKey(const ValueKey('player_cover_6')), findsNothing);

    // 向左拖动 → 切到下一首（4）。
    await tester.drag(
      find.byKey(const Key('player_cover_carousel')),
      const Offset(-120, 0),
    );
    await tester.pumpAndSettle();
    expect(selected.last, 4);

    // 父级更新 currentIndex 后，新的当前封面高亮。
    await tester.pumpWidget(build(currentIndex: 4));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('player_cover_current')), findsOneWidget);

    // 向右拖动 → 回到上一首（3）。
    await tester.drag(
      find.byKey(const Key('player_cover_carousel')),
      const Offset(120, 0),
    );
    await tester.pumpAndSettle();
    expect(selected.last, 3);
  });
}
