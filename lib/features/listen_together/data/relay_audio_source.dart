import 'dart:async';
import 'package:dio/dio.dart';
import 'package:tingke/models/audio_quality.dart';
import 'package:tingke/models/platform_type.dart';
import 'package:tingke/platform/base/platform_registry.dart';

import '../domain/room_models.dart';

/// 一段可读取的音频字节流（发送端打开后按分片转发给房间对端）。
class RelayAudioStream {
  final Stream<List<int>> bytes;
  final int? totalBytes;

  const RelayAudioStream({required this.bytes, this.totalBytes});
}

/// 获取歌曲原始音频字节的能力抽象；测试可注入内存实现。
abstract class RelayAudioSource {
  Future<RelayAudioStream?> open(SongRef song);
}

/// 生产实现：用本机平台的取流接口拿到播放地址后直接下载字节流。
///
/// 优先使用标准音质（体积小、成功率高）；本机取不到流（未登录/版权/VIP）时
/// 返回 `null`，由房间控制器告诉对方“无法提供”。
class PlatformRelayAudioSource implements RelayAudioSource {
  PlatformRelayAudioSource({Dio? dio})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 20),
              receiveTimeout: const Duration(minutes: 5),
            ),
          );

  final Dio _dio;

  @override
  Future<RelayAudioStream?> open(SongRef song) async {
    final platform = PlatformType.tryParse(song.platform);
    if (platform == null || platform == PlatformType.local) return null;
    try {
      final url = await PlatformRegistry.get(platform)
          .getSongUrl(song.id, quality: AudioLevel.low)
          .timeout(const Duration(seconds: 15));
      if (url.trim().isEmpty) return null;
      final response = await _dio.get<ResponseBody>(
        url,
        options: Options(responseType: ResponseType.stream),
      );
      if (response.statusCode != 200 && response.statusCode != 206) {
        return null;
      }
      final body = response.data;
      if (body == null) return null;
      final declared = response.headers.value(Headers.contentLengthHeader);
      final total = declared == null ? null : int.tryParse(declared);
      final stream = body.stream.map<List<int>>((chunk) => chunk);
      return RelayAudioStream(bytes: stream, totalBytes: total);
    } catch (_) {
      return null;
    }
  }
}
