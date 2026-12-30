import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tingke/models/platform_type.dart';
import 'package:tingke/models/song.dart';

/// 一起听期间收到的音频文件映射：`platform:id -> 本机临时文件路径`。
///
/// 播放器在取流前会查询这里：命中则直接播放本地文件（逻辑上仍是原平台的歌曲，
/// 歌名/封面/歌词等保持房间里的信息），离开房间时清空并删除文件。
class SharedPlaybackFileStore {
  final Map<String, String> _paths = <String, String>{};

  static String keyFor(String platform, String id) => '$platform\u0000$id';

  String? pathFor(Song song) {
    if (song.platform == PlatformType.local) return null;
    return _paths[keyFor(song.platform.name, song.id)];
  }

  String? pathForRef(String platform, String id) =>
      _paths[keyFor(platform, id)];

  void register({
    required String platform,
    required String id,
    required String path,
  }) {
    _paths[keyFor(platform, id)] = path;
  }

  void remove({required String platform, required String id}) {
    _paths.remove(keyFor(platform, id));
  }

  void clear() {
    _paths.clear();
  }
}

final sharedPlaybackFileStoreProvider = Provider<SharedPlaybackFileStore>(
  (ref) => SharedPlaybackFileStore(),
);
