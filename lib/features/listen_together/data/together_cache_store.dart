import 'dart:io';

/// 一起听专属缓存目录（`临时目录/together_relay`）的检测与清理。
///
/// 只统计和删除这个目录里的文件——它们是跨端传歌时收到的临时音频副本，
/// 不会触碰正常听歌产生的离线下载、歌词缓存或其他临时文件。
class TogetherCacheStore {
  TogetherCacheStore({required this.tempDir});

  final Future<String> Function() tempDir;

  static const String dirName = 'together_relay';

  Future<Directory> relayDirectory() async {
    final base = await tempDir();
    return Directory('$base${Platform.pathSeparator}$dirName');
  }

  /// 当前一起听缓存占用的字节数；目录不存在时返回 0。
  Future<int> sizeBytes() async {
    try {
      final dir = await relayDirectory();
      if (!dir.existsSync()) return 0;
      var total = 0;
      for (final entity in dir.listSync(recursive: true, followLinks: false)) {
        if (entity is File) {
          try {
            total += entity.lengthSync();
          } catch (_) {
            // 单个文件被占用或已消失时忽略。
          }
        }
      }
      return total;
    } catch (_) {
      return 0;
    }
  }

  /// 清空一起听缓存目录（保留目录本身，失败时尽量删除其余文件）。
  Future<void> clear() async {
    try {
      final dir = await relayDirectory();
      if (!dir.existsSync()) return;
      // 由深到浅删除：先清文件，再删空子目录，单个失败不阻断其余清理。
      final entities = dir
          .listSync(recursive: true, followLinks: false)
          .toList()
        ..sort((a, b) => b.path.length.compareTo(a.path.length));
      for (final entity in entities) {
        try {
          entity.deleteSync(recursive: entity is Directory);
        } catch (_) {
          // 单个文件删除失败不阻断其余清理。
        }
      }
    } catch (_) {
      // 临时目录不可用时忽略。
    }
  }
}
