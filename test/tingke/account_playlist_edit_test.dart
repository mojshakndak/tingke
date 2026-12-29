import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tingke/core/database/app_database.dart';
import 'package:tingke/core/theme/app_radius.dart';
import 'package:tingke/core/widgets/song_row.dart';
import 'package:tingke/features/library/data/my_playlists_repository.dart';
import 'package:tingke/features/library/presentation/providers/likes_provider.dart';
import 'package:tingke/features/library/presentation/providers/my_playlists_provider.dart';
import 'package:tingke/models/platform_type.dart';
import 'package:tingke/models/playlist.dart';
import 'package:tingke/models/song.dart';
import 'package:tingke/tingke/account/tingke_account_page.dart';
import 'package:tingke/tingke/l10n/playlist_strings.dart';
import 'package:tingke/tingke/l10n/tingke_strings.dart';

void main() {
  testWidgets('本地歌单长按重命名，右滑仅同屏显示操作，按钮分别移除和收藏', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final likes = _MemoryLikes(db);
    final repo = _MemoryPlaylists();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          myPlaylistsProvider.overrideWith(
            (ref) => MyPlaylistsNotifier(repository: repo),
          ),
          likesProvider.overrideWith((ref) => likes),
        ],
        child: const MaterialApp(home: Scaffold(body: TingkeAccountPage())),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('收藏、歌单与听歌排行榜都在这里'), findsNothing);
    expect(find.text('听刻收藏 0 首'), findsOneWidget);
    expect(find.text('读取酷狗收藏'), findsNothing);
    expect(find.textContaining('登录后也可查看酷狗收藏'), findsNothing);
    await tester.tap(find.text(Tk.tabPlaylists));
    await tester.pumpAndSettle();

    await tester.longPress(find.text('原歌单名'));
    await tester.pumpAndSettle();
    expect(find.text(TingkePlaylistStrings.rename), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('playlist-name-input')),
      ' 本地新名称 ',
    );
    await tester.tap(find.byKey(const ValueKey('playlist-name-confirm')));
    await tester.pumpAndSettle();
    expect(repo.name, '本地新名称');

    await tester.tap(find.text('本地新名称'));
    await tester.pumpAndSettle();
    final sheetRows = find.byType(SongRow);
    expect(sheetRows, findsNWidgets(2));
    expect(
      tester.widgetList<SongRow>(sheetRows).every((row) => row.glassStyle),
      isTrue,
    );
    expect(find.byType(SongListGlassBackdrop), findsWidgets);
    for (var i = 0; i < 2; i++) {
      final row = sheetRows.at(i);
      final rowMaterial = tester.widget<Material>(
        find.descendant(of: row, matching: find.byType(Material)).first,
      );
      expect(rowMaterial.color, Colors.transparent);
      final swipeMaterial = tester.widget<Material>(
        find.ancestor(of: row, matching: find.byType(Material)).first,
      );
      expect(swipeMaterial.type, MaterialType.transparency);
      expect(
        find.descendant(of: row, matching: find.byType(BackdropFilter)),
        findsNothing,
      );
    }
    final delete = find.widgetWithText(
      TextButton,
      TingkePlaylistStrings.deleteSong,
    );
    final favorite = find.widgetWithText(
      TextButton,
      TingkePlaylistStrings.favoriteSong,
    );
    expect(delete, findsNothing);
    expect(favorite, findsNothing);
    await tester.drag(find.text('第一首'), const Offset(230, 0));
    await tester.pumpAndSettle();
    expect(delete, findsOneWidget);
    expect(favorite, findsOneWidget);
    final firstRow = find.ancestor(
      of: find.text('第一首'),
      matching: find.byType(SongRow),
    );
    final listViewport = tester.getRect(
      find
          .ancestor(of: firstRow, matching: find.byType(SongListGlassBackdrop))
          .first,
    );
    final revealedRow = tester.getRect(firstRow);
    expect(revealedRow.left, greaterThanOrEqualTo(listViewport.left));
    expect(revealedRow.right, lessThanOrEqualTo(listViewport.right));
    final revealedActions = tester.getRect(delete);
    expect(revealedActions.left, greaterThanOrEqualTo(listViewport.left));
    expect(revealedActions.right, lessThanOrEqualTo(revealedRow.left));
    final actionClip = tester.widget<ClipRRect>(
      find.ancestor(of: delete, matching: find.byType(ClipRRect)).first,
    );
    expect(actionClip.borderRadius, AppRadius.lgAll);
    expect(repo.songs.map((song) => song.id), ['first', 'second']);
    expect(likes.added, isEmpty);

    await tester.tap(delete);
    await tester.pumpAndSettle();
    expect(find.text('第一首'), findsNothing);
    expect(repo.songs.map((song) => song.id), ['second']);
    expect(likes.added, isEmpty);

    await tester.drag(find.text('第二首'), const Offset(230, 0));
    await tester.pumpAndSettle();
    await tester.tap(favorite);
    await tester.pumpAndSettle();
    expect(repo.songs.map((song) => song.id), ['second']);
    expect(likes.added, ['second']);
  });
}

class _MemoryLikes extends LikesNotifier {
  _MemoryLikes(AppDatabase db) : super(db.likesDao, db.songsDao);

  final added = <String>[];

  @override
  Future<void> loadLikes() async {}

  @override
  Future<LikeChangeResult> setLike(Song song, {bool? liked}) async {
    expect(liked, isTrue, reason: '收藏不能当切换导致取消收藏');
    added.add(song.id);
    return const LikeChangeResult(LikeChange.added, localOnly: true);
  }
}

class _MemoryPlaylists extends MyPlaylistsRepository {
  String name = '原歌单名';
  final songs = [
    const Song(
      id: 'first',
      platform: PlatformType.kugou,
      name: '第一首',
      artists: [],
    ),
    const Song(
      id: 'second',
      platform: PlatformType.kugou,
      name: '第二首',
      artists: [],
    ),
  ];

  @override
  Future<List<Playlist>> getPlaylists() async => [
    Playlist(
      id: 'playlist',
      name: name,
      platform: PlatformType.local,
      songCount: songs.length,
    ),
  ];

  @override
  Future<List<Song>> getSongs(String playlistId) async => List.of(songs);

  @override
  Future<bool> renamePlaylist(String playlistId, String newName) async {
    expect(playlistId, 'playlist');
    name = newName;
    return true;
  }

  @override
  Future<bool> removeSong(String playlistId, Song song) async {
    expect(playlistId, 'playlist');
    return songs.remove(song);
  }
}
