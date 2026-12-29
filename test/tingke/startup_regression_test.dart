import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tingke/features/library/data/my_playlists_repository.dart';
import 'package:tingke/features/library/presentation/providers/my_playlists_provider.dart';

void main() {
  test(
    'MyPlaylistsNotifier does not notify synchronously in its constructor',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'tingke_playlists_',
      );
      addTearDown(() async {
        if (await directory.exists()) await directory.delete(recursive: true);
      });
      final notifier = MyPlaylistsNotifier(
        repository: MyPlaylistsRepository(storageDirectory: directory),
      );
      final seenLoading = <bool>[];
      notifier.addListener((state) => seenLoading.add(state.isLoading));

      // ProviderScope must be allowed to finish its build before this provider
      // changes state. Before the fix this was already true synchronously.
      expect(notifier.state.isLoading, isFalse);

      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(seenLoading, contains(true));
      expect(notifier.state.isLoading, isFalse);
      expect(notifier.state.playlists, isEmpty);
      notifier.dispose();
    },
  );
}
