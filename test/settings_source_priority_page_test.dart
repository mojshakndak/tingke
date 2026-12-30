import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tingke/core/source_priority/source_priority.dart';
import 'package:tingke/models/platform_type.dart';
import 'package:tingke/tingke/l10n/tingke_strings.dart';
import 'package:tingke/tingke/settings/tingke_settings_page.dart';

void main() {
  testWidgets('设置页可分别调整播放源与搜索源顺序', (tester) async {
    final store = MemorySourcePriorityStore();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [sourcePriorityStoreProvider.overrideWithValue(store)],
        child: const MaterialApp(home: TingkeSettingsPage()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text(Tk.settingsTitle), findsOneWidget);
    expect(find.text(Tk.settingsPlaybackOrderTitle), findsOneWidget);
    expect(find.text(Tk.settingsSearchOrderTitle), findsOneWidget);
    expect(find.byKey(const Key('settings-playback-up-netease')), findsOneWidget);
    expect(find.byKey(const Key('settings-search-up-netease')), findsOneWidget);

    // 把酷狗上移两次成为第一顺位播放源；搜索顺序不受影响。
    final kugouUp = find.byKey(const Key('settings-playback-up-kugou'));
    await tester.ensureVisible(kugouUp);
    await tester.pumpAndSettle();
    await tester.tap(kugouUp);
    await tester.pumpAndSettle();
    await tester.ensureVisible(kugouUp);
    await tester.pumpAndSettle();
    await tester.tap(kugouUp);
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(TingkeSettingsPage)),
    );
    var settings = container.read(sourcePriorityProvider);
    expect(settings.playbackOrder.first, PlatformType.kugou);
    expect(settings.searchOrder.first, PlatformType.netease);

    // 把 QQ 上移为第一顺位搜索源；播放顺序不受影响。
    final qqUp = find.byKey(const Key('settings-search-up-qq'));
    await tester.ensureVisible(qqUp);
    await tester.pumpAndSettle();
    await tester.tap(qqUp);
    await tester.pumpAndSettle();
    settings = container.read(sourcePriorityProvider);
    expect(settings.searchOrder.first, PlatformType.qq);
    expect(settings.playbackOrder.first, PlatformType.kugou);

    // 推荐源顺序同样可独立调整，不影响播放/搜索顺序。
    final recQqUp = find.byKey(const Key('settings-recommendation-up-qq'));
    await tester.scrollUntilVisible(
      recQqUp,
      260,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.text(Tk.settingsRecommendationOrderTitle), findsOneWidget);
    await tester.tap(recQqUp);
    await tester.pumpAndSettle();
    settings = container.read(sourcePriorityProvider);
    expect(settings.recommendationOrder.first, PlatformType.qq);
    expect(settings.playbackOrder.first, PlatformType.kugou);
    expect(settings.searchOrder.first, PlatformType.qq);
  });
}
