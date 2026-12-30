import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tingke/features/listen_together/application/room_controller.dart';
import 'package:tingke/features/listen_together/data/identity_store.dart';
import 'package:tingke/features/listen_together/data/session_store.dart';
import 'package:tingke/features/listen_together/data/shared_playback_file_store.dart';

import 'listen_together_test_support.dart';

void main() {
  test('只统计并清除一起听缓存，不影响其他缓存文件', () async {
    final root = Directory.systemTemp.createTempSync('tingke_cache_test_');
    final relayDir = Directory('${root.path}/together_relay')
      ..createSync(recursive: true);
    final nested = Directory('${relayDir.path}/nested')..createSync();
    final songFile = File('${relayDir.path}/song.audio')
      ..writeAsBytesSync(List<int>.filled(100, 1));
    File('${nested.path}/partial.part').writeAsBytesSync(List<int>.filled(30, 2));
    final otherDir = Directory('${root.path}/other_cache')..createSync();
    final otherFile = File('${otherDir.path}/keep.bin')
      ..writeAsBytesSync(List<int>.filled(50, 3));

    final shared = SharedPlaybackFileStore();
    shared.register(platform: 'kugou', id: 'old', path: songFile.path);
    final controller = TogetherController(
      actions: FakePlaybackActions(),
      sessionStore: InMemoryTogetherSessionStore(),
      identityStore: InMemoryTogetherIdentityStore(clientId: 'cache-host'),
      sharedFiles: shared,
      relayTempDir: () async => root.path,
      discoveryPort: 47981,
      servicePort: 47982,
    );
    addTearDown(controller.dispose);

    await controller.refreshTogetherCache();
    expect(controller.state.togetherCacheBytes, 130);

    await controller.clearTogetherCache();
    expect(controller.state.togetherCacheBytes, 0);
    expect(shared.pathForRef('kugou', 'old'), isNull);

    expect(relayDir.existsSync(), isTrue);
    // 目录内所有音频/半成品文件都应被清掉（空子目录由系统或真实环境一并移除）。
    expect(
      relayDir
          .listSync(recursive: true)
          .whereType<File>()
          .toList(),
      isEmpty,
    );

    // 正常听歌/其他缓存目录必须保持原样。
    expect(otherFile.existsSync(), isTrue);
    expect(otherFile.lengthSync(), 50);
  });
}
