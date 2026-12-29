import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tingke/core/widgets/song_row.dart';
import 'package:tingke/models/artist.dart';
import 'package:tingke/models/platform_type.dart';
import 'package:tingke/models/song.dart';

const _artists = [Artist(id: 'artist-1', name: '歌手甲')];

Song _song(String id, String name) =>
    Song(id: id, platform: PlatformType.kugou, name: name, artists: _artists);

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  bool dark = false,
  bool reduceMotion = false,
  double width = 360,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal),
        useMaterial3: true,
      ),
      darkTheme: ThemeData(
        brightness: Brightness.dark,
        colorScheme: ColorScheme.fromSeed(
          seedColor: Colors.teal,
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
      ),
      themeMode: dark ? ThemeMode.dark : ThemeMode.light,
      builder: (context, app) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: reduceMotion),
        child: app!,
      ),
      home: Scaffold(
        body: Center(
          child: SizedBox(width: width, height: 480, child: child),
        ),
      ),
    ),
  );
  await tester.pump();
}

BoxDecoration _outerDecoration(WidgetTester tester, Finder row) {
  final containers = tester.widgetList<Container>(
    find.descendant(of: row, matching: find.byType(Container)),
  );
  return containers.first.decoration! as BoxDecoration;
}

void main() {
  testWidgets('玻璃歌曲行共用视口级别的单次模糊，不逐行挂 BackdropFilter', (tester) async {
    await _pump(
      tester,
      SongListGlassBackdrop(
        blurOverride: true,
        child: ListView.builder(
          itemCount: 12,
          itemBuilder: (context, index) => SongRow(
            key: ValueKey('glass-${index + 1}'),
            song: _song('$index', '玻璃歌曲 $index'),
            index: index + 1,
            glassStyle: true,
          ),
        ),
      ),
    );

    final rows = find.byType(SongRow);
    final builtRows = tester.widgetList<SongRow>(rows).length;
    expect(builtRows, greaterThan(0));
    expect(builtRows, lessThan(12), reason: '列表按视口惰性构建，不会一次挂载全部行');
    expect(find.byType(BackdropFilter), findsOneWidget);
    for (var i = 0; i < builtRows; i++) {
      final row = rows.at(i);
      expect(
        find.descendant(of: row, matching: find.byType(BackdropFilter)),
        findsNothing,
      );
      final decoration = _outerDecoration(tester, row);
      final gradient = decoration.gradient! as LinearGradient;
      expect(gradient.colors, hasLength(2));
      expect(
        gradient.colors.every((color) => color.a >= 0.6),
        isTrue,
        reason: '玻璃卡片应保持足够不透明度',
      );
      expect(decoration.border, isNotNull);
      expect(decoration.boxShadow, isNotEmpty);
      expect(decoration.borderRadius, BorderRadius.circular(16));
    }
  });

  testWidgets('减少动态效果时去掉模糊但保留同一套玻璃底色', (tester) async {
    await _pump(
      tester,
      SongListGlassBackdrop(
        child: ListView(
          children: [
            SongRow(song: _song('one', '静态玻璃'), index: 1, glassStyle: true),
          ],
        ),
      ),
      reduceMotion: true,
    );

    expect(find.text('静态玻璃'), findsOneWidget);
    expect(find.byType(BackdropFilter), findsNothing);
    expect(
      find.descendant(
        of: find.byType(SongListGlassBackdrop),
        matching: find.byType(DecoratedBox),
      ),
      findsWidgets,
    );
    final decoration = _outerDecoration(tester, find.byType(SongRow));
    expect(decoration.gradient, isA<LinearGradient>());
  });

  for (final dark in [false, true]) {
    testWidgets('${dark ? '深色' : '浅色'}主题下当前播放与选中状态清晰可辨', (tester) async {
      await _pump(
        tester,
        ListView(
          children: [
            SongRow(
              key: const ValueKey('current-row'),
              song: _song('current', '正在播放'),
              index: 1,
              glassStyle: true,
              isCurrent: true,
            ),
            SongRow(
              key: const ValueKey('selected-row'),
              song: _song('selected', '多选选中'),
              index: 2,
              glassStyle: true,
              selected: true,
            ),
            SongRow(
              key: const ValueKey('plain-row'),
              song: _song('plain', '普通歌曲'),
              index: 3,
              glassStyle: true,
            ),
          ],
        ),
        dark: dark,
      );

      final scheme = Theme.of(tester.element(find.byType(SongRow).first))
          .colorScheme;
      final current = find.byKey(const ValueKey('current-row'));
      final selected = find.byKey(const ValueKey('selected-row'));
      final plain = find.byKey(const ValueKey('plain-row'));

      expect(
        tester.widget<Text>(find.text('正在播放')).style?.color,
        scheme.primary,
      );
      expect(
        tester.widget<Text>(find.text('多选选中')).style?.color,
        scheme.primary,
      );
      expect(
        tester.widget<Text>(find.text('普通歌曲')).style?.color,
        scheme.onSurface,
      );

      final currentMaterial = tester.widget<Material>(
        find.descendant(of: current, matching: find.byType(Material)).first,
      );
      final selectedMaterial = tester.widget<Material>(
        find.descendant(of: selected, matching: find.byType(Material)).first,
      );
      final plainMaterial = tester.widget<Material>(
        find.descendant(of: plain, matching: find.byType(Material)).first,
      );
      expect(currentMaterial.color, scheme.primary.withValues(alpha: 0.14));
      expect(selectedMaterial.color, scheme.primary.withValues(alpha: 0.2));
      expect(plainMaterial.color, Colors.transparent);

      Finder accentBar(Finder row) => find.descendant(
        of: row,
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is DecoratedBox &&
              widget.decoration is BoxDecoration &&
              (widget.decoration as BoxDecoration).color == scheme.primary,
        ),
      );
      expect(accentBar(current), findsOneWidget);
      expect(accentBar(selected), findsNothing);
      expect(accentBar(plain), findsNothing);

      for (final row in [current, selected, plain]) {
        final gradient =
            _outerDecoration(tester, row).gradient! as LinearGradient;
        expect(gradient.colors.every((color) => color.a >= 0.6), isTrue);
      }
      final currentBorder = _outerDecoration(tester, current).border! as Border;
      final selectedBorder =
          _outerDecoration(tester, selected).border! as Border;
      final plainBorder = _outerDecoration(tester, plain).border! as Border;
      final litRim = scheme.primary.withValues(alpha: dark ? 0.62 : 0.52);
      final normalRim = scheme.outlineVariant.withValues(
        alpha: dark ? 0.34 : 0.62,
      );
      expect(currentBorder.top.color, litRim);
      expect(selectedBorder.top.color, litRim);
      expect(plainBorder.top.color, normalRim);
    });
  }

  testWidgets('长歌名与缺失封面保持单行截断且可点击、可长按', (tester) async {
    var taps = 0;
    var longPresses = 0;
    const longTitle = '这是一首名字非常非常长的歌曲，用来确认在窄屏玻璃卡片里不会挤出操作区域也不会显示到第二行';
    const longArtist = '一位名字同样很长很长的歌手与另一位合作歌手';
    const song = Song(
      id: 'long',
      platform: PlatformType.kugou,
      name: longTitle,
      artists: [Artist(id: 'a', name: longArtist)],
    );

    await _pump(
      tester,
      SongListGlassBackdrop(
        blurOverride: false,
        child: ListView(
          children: [
            SongRow(
              key: const ValueKey('long-row'),
              song: song,
              index: 1,
              glassStyle: true,
              secondaryLabel: '附加信息也不会换行或溢出',
              trailing: const [
                IconButton(
                  tooltip: '更多',
                  onPressed: null,
                  icon: Icon(Icons.more_horiz),
                ),
              ],
              onTap: () => taps++,
              onLongPress: () => longPresses++,
            ),
          ],
        ),
      ),
      width: 300,
    );

    expect(tester.takeException(), isNull);
    final title = tester.widget<Text>(find.text(longTitle));
    expect(title.maxLines, 1);
    expect(title.overflow, TextOverflow.ellipsis);
    final artist = tester.widget<Text>(find.text(longArtist));
    expect(artist.maxLines, 1);
    expect(artist.overflow, TextOverflow.ellipsis);
    expect(find.byIcon(Icons.music_note), findsOneWidget);
    expect(find.byIcon(Icons.more_horiz), findsOneWidget);

    await tester.tap(find.text(longTitle));
    await tester.pump();
    expect(taps, 1);
    await tester.longPress(find.text(longTitle));
    await tester.pump(const Duration(milliseconds: 500));
    expect(longPresses, 1);
  });
}
