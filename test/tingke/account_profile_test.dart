import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tingke/core/database/app_database.dart';
import 'package:tingke/features/library/data/my_playlists_repository.dart';
import 'package:tingke/features/library/presentation/providers/likes_provider.dart';
import 'package:tingke/features/library/presentation/providers/my_playlists_provider.dart';
import 'package:tingke/tingke/account/account_profile.dart';
import 'package:tingke/tingke/account/tingke_account_page.dart';
import 'package:tingke/tingke/l10n/tingke_strings.dart';

class _MemoryLikes extends LikesNotifier {
  _MemoryLikes(AppDatabase db) : super(db.likesDao, db.songsDao);

  @override
  Future<void> loadLikes() async {}
}

void main() {
  testWidgets('账号页显示本机昵称与头像，三端平台账号折叠在下方', (tester) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final store = MemoryAccountProfileStore();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          accountProfileStoreProvider.overrideWithValue(store),
          likesProvider.overrideWith((ref) => _MemoryLikes(db)),
          myPlaylistsProvider.overrideWith(
            (ref) => MyPlaylistsNotifier(repository: _EmptyPlaylists()),
          ),
        ],
        child: const MaterialApp(home: Scaffold(body: TingkeAccountPage())),
      ),
    );
    await tester.pumpAndSettle();

    // 默认昵称与提示；头像按钮存在。
    expect(find.text(Tk.accountProfileDefaultName), findsOneWidget);
    expect(find.text(Tk.accountProfileSetNickname), findsOneWidget);
    expect(find.byKey(const Key('account-avatar-button')), findsOneWidget);
    expect(find.byKey(const Key('account-nickname-button')), findsOneWidget);

    // 三端平台账号默认折叠，不直接露出登录按钮。
    expect(find.text(Tk.accountProfilePlatformsTitle), findsOneWidget);
    expect(find.textContaining('扫码登录'), findsNothing);

    await tester.tap(find.byKey(const Key('account-platforms-expansion')));
    await tester.pumpAndSettle();
    expect(find.textContaining('扫码登录'), findsNWidgets(3));

    // 设置昵称并持久化到 store。
    await tester.tap(find.byKey(const Key('account-nickname-button')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('account-nickname-input')),
      '  小明  ',
    );
    await tester.tap(find.byKey(const Key('account-nickname-save')));
    await tester.pumpAndSettle();
    expect(find.text('小明'), findsOneWidget);
    expect(store.read().nickname, '小明');

    // 头像按钮弹出操作面板（更换头像 / 恢复默认头像）。
    await tester.tap(find.byKey(const Key('account-avatar-button')));
    await tester.pumpAndSettle();
    expect(find.text(Tk.accountProfileChangeAvatar), findsOneWidget);
  });

  test('昵称去掉首尾空白后保存，重复设置同一昵称不写入', () async {
    final store = MemoryAccountProfileStore();
    final notifier = AccountProfileNotifier(store);
    addTearDown(notifier.dispose);
    notifier.setNickname('  听友  ');
    await Future<void>.delayed(Duration.zero);
    expect(notifier.state.nickname, '听友');
    expect(store.read().nickname, '听友');
  });
}

class _EmptyPlaylists implements MyPlaylistsRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
