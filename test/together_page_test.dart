import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tingke/features/listen_together/application/room_controller.dart';
import 'package:tingke/features/listen_together/data/identity_store.dart';
import 'package:tingke/features/listen_together/data/session_store.dart';
import 'package:tingke/features/listen_together/data/shared_playback_file_store.dart';
import 'package:tingke/tingke/l10n/tingke_strings.dart';
import 'package:tingke/tingke/together/tingke_together_page.dart';

import 'listen_together_test_support.dart';

void main() {
  testWidgets('一起听大厅展示创建与加入入口，创建后显示房间码与聊天', (tester) async {
    final controller = TogetherController(
      actions: FakePlaybackActions(),
      sessionStore: InMemoryTogetherSessionStore(),
      sharedFiles: SharedPlaybackFileStore(),
      identityStore: InMemoryTogetherIdentityStore(clientId: 'ui-host'),
      codeGenerator: () => '5678',
      discoveryPort: 47941,
      servicePort: 47942,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [togetherControllerProvider.overrideWith((ref) => controller)],
        child: const MaterialApp(
          home: Scaffold(body: TingkeTogetherPage()),
        ),
      ),
    );
    await tester.pump();

    expect(find.text(Tk.togetherTitle), findsWidgets);
    expect(find.byKey(const Key('together-nickname')), findsOneWidget);
    expect(find.byKey(const Key('together-create')), findsOneWidget);
    expect(find.byKey(const Key('together-join')), findsOneWidget);
    await tester.enterText(find.byKey(const Key('together-nickname')), '小明');

    // 加入房间卡片与历史记录之间应有一起听缓存卡片（需向下滚动查看）。
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -320));
    await tester.pump();
    expect(find.byKey(const Key('together-cache-card')), findsOneWidget);
    expect(find.byKey(const Key('together-clear-cache')), findsOneWidget);
    expect(find.text(Tk.togetherHistoryEmpty), findsOneWidget);

    await tester.runAsync(() async {
      await controller.hostRoom('小明');
    });
    await tester.pump();
    await tester.drag(find.byType(Scrollable).first, const Offset(0, 700));
    await tester.pump();

    expect(find.byKey(const Key('together-room-code')), findsOneWidget);
    expect(find.text('5678'), findsOneWidget);
    expect(find.byKey(const Key('together-chat-input')), findsOneWidget);
    expect(find.byKey(const Key('together-chat-send')), findsOneWidget);
    expect(find.byKey(const Key('together-leave')), findsOneWidget);

    await tester.runAsync(() async {
      await controller.leaveRoom();
    });
    await tester.pump();
    expect(find.byKey(const Key('together-create')), findsOneWidget);
  });
}
