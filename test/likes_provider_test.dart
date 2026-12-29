import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tingke/core/database/app_database.dart';
import 'package:tingke/features/library/presentation/providers/likes_provider.dart';
import 'package:tingke/models/artist.dart';
import 'package:tingke/models/platform_type.dart';
import 'package:tingke/models/song.dart';

void main() {
  late AppDatabase db;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
  });

  tearDown(() async {
    await db.close();
  });

  test('toggleLike adds and removes only the local like record', () async {
    final notifier = LikesNotifier(db.likesDao, db.songsDao);
    final song = _song('toggle-me');

    final added = await notifier.toggleLike(song);

    expect(added, isTrue);
    expect(await db.likesDao.isLiked(song.id, song.platform.name), isTrue);
    expect(await db.songsDao.getSong(song.id, song.platform.name), isNotNull);

    final removed = await notifier.toggleLike(song);

    expect(removed, isFalse);
    expect(await db.likesDao.isLiked(song.id, song.platform.name), isFalse);
    expect(await db.songsDao.getSong(song.id, song.platform.name), isNotNull);
  });

  test('酷狗第一次收藏写入本机，大小写混用也不会反向取消', () async {
    final notifier = LikesNotifier(db.likesDao, db.songsDao);
    addTearDown(notifier.dispose);
    final upper = _song('HASH', platform: PlatformType.kugou);
    final lower = _song('hash', platform: PlatformType.kugou);

    final added = await notifier.setLike(upper, liked: true);
    expect(added.change, LikeChange.added);
    expect(added.localOnly, isTrue);
    expect(notifier.state.containsSong(lower), isTrue);
    expect(
      (await notifier.setLike(lower, liked: true)).change,
      LikeChange.alreadySet,
    );
    expect(await db.likesDao.countLikes(), 1);
    expect(
      (await notifier.setLike(lower, liked: false)).change,
      LikeChange.removed,
    );
    expect(await db.likesDao.countLikes(), 0);
  });

  test('失败和重复操作不报告已取消，也不改本机收藏', () async {
    final response = Completer<bool>();
    final intents = <bool>[];
    final notifier = LikesNotifier(
      db.likesDao,
      db.songsDao,
      remoteLike: (song, {required like}) {
        intents.add(like);
        return response.future;
      },
    );
    addTearDown(notifier.dispose);
    final song = _song('hash', platform: PlatformType.kugou);
    final first = notifier.setLike(song, liked: true);
    expect((await notifier.setLike(song, liked: true)).change, LikeChange.busy);
    response.complete(false);
    final failure = await first;
    expect(failure.change, LikeChange.failed);
    expect(failure.error, isNotEmpty);
    expect(intents, [true]);
    expect(await db.likesDao.countLikes(), 0);

    final missing = await notifier.setLike(
      _song('', platform: PlatformType.kugou),
      liked: true,
    );
    expect(missing.change, LikeChange.failed);
    expect(intents, [true]);
  });

  test('新建收藏状态时仍能读取之前保存的本机酷狗歌曲', () async {
    final local = _song('local', platform: PlatformType.kugou);
    final first = LikesNotifier(db.likesDao, db.songsDao);
    expect((await first.setLike(local, liked: true)).change, LikeChange.added);
    first.dispose();

    final reopened = LikesNotifier(db.likesDao, db.songsDao);
    addTearDown(reopened.dispose);
    await reopened.loadLikes();
    expect(reopened.state.songs.map((song) => song.id), [local.id]);
    expect(reopened.state.containsSong(local), isTrue);
  });

  test(
    'constructor defers the initial load until after construction',
    () async {
      final notifier = LikesNotifier(db.likesDao, db.songsDao);
      final seenLoading = <bool>[];
      notifier.addListener((state) => seenLoading.add(state.isLoading));

      // Old behaviour synchronously set isLoading=true inside the constructor,
      // which could dirty ProviderScope during the first widget build.
      expect(notifier.state.isLoading, isFalse);

      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(seenLoading, contains(true));
      expect(notifier.state.isLoading, isFalse);
    },
  );
}

Song _song(String id, {PlatformType platform = PlatformType.netease}) {
  return Song(
    id: id,
    platform: platform,
    name: 'song $id',
    artists: const [Artist(id: 'artist', name: 'artist')],
  );
}
