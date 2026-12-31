import 'dart:async';
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

/// 专辑封面色提取：从封面图里取一个主色调，用于推荐卡片的背景联动。
///
/// 只读取缓存中的图片并缩到很小尺寸后取平均/主色，结果按 URL 缓存在内存里；
/// 提取失败或没有封面时退回到由歌曲信息生成的稳定色，保证每张卡片都有色彩。
class AlbumPalette {
  AlbumPalette._();

  static final Map<String, Color> _cache = <String, Color>{};
  static final Map<String, Future<Color?>> _pending =
      <String, Future<Color?>>{};

  /// 根据封面地址返回主色；没有封面或失败时返回 `null`。
  static Future<Color?> colorFor(String? url) {
    final trimmed = url?.trim() ?? '';
    if (trimmed.isEmpty) return Future<Color?>.value(null);
    final cached = _cache[trimmed];
    if (cached != null) return Future<Color?>.value(cached);
    final existing = _pending[trimmed];
    if (existing != null) return existing;
    final future = _extract(trimmed)
        .then((color) {
          if (color != null) _cache[trimmed] = color;
          _pending.remove(trimmed);
          return color;
        })
        .catchError((_) {
          _pending.remove(trimmed);
          return null;
        });
    _pending[trimmed] = future;
    return future;
  }

  /// 无封面/提取失败时的稳定回退色（由歌曲标识哈希到固定色相）。
  static Color fallbackColor(String seed) {
    var hash = 0;
    for (final code in seed.codeUnits) {
      hash = (hash * 31 + code) & 0x7fffffff;
    }
    final hue = (hash % 360).toDouble();
    return HSVColor.fromAHSV(1, hue, 0.42, 0.78).toColor();
  }

  /// 同时最多做几次取色：`_dominantColor` 里的 `toImage`/`toByteData` 会触发
  /// GPU→CPU 回读，推荐卡 12 张 + 场景 8 行同时回读会在页面首次出现或横向
  /// 滑动时造成卡顿，这里串行排队限流。
  static const int _maxConcurrentExtracts = 2;
  static int _runningExtracts = 0;
  static final List<Completer<void>> _extractWaiters = <Completer<void>>[];

  static Future<void> _acquireExtractSlot() {
    if (_runningExtracts < _maxConcurrentExtracts) {
      _runningExtracts++;
      return Future<void>.value();
    }
    final waiter = Completer<void>();
    _extractWaiters.add(waiter);
    return waiter.future;
  }

  static void _releaseExtractSlot() {
    if (_extractWaiters.isNotEmpty) {
      // 名额直接转交给下一个等待者，_runningExtracts 保持不变。
      _extractWaiters.removeAt(0).complete();
      return;
    }
    _runningExtracts--;
  }

  static Future<Color?> _extract(String url) async {
    await _acquireExtractSlot();
    try {
      final completer = Completer<Color?>();
      final provider = CachedNetworkImageProvider(
        url,
        maxWidth: 64,
        maxHeight: 64,
      );
      final stream = provider.resolve(const ImageConfiguration());
      late final ImageStreamListener listener;
      listener = ImageStreamListener(
        (info, _) {
          stream.removeListener(listener);
          unawaited(
            _dominantColor(info.image).then(
              (color) {
                if (!completer.isCompleted) completer.complete(color);
              },
              onError: (_) {
                if (!completer.isCompleted) completer.complete(null);
              },
            ),
          );
        },
        onError: (_, _) {
          stream.removeListener(listener);
          if (!completer.isCompleted) completer.complete(null);
        },
      );
      stream.addListener(listener);
      return await completer.future.timeout(
        const Duration(seconds: 4),
        onTimeout: () => null,
      );
    } finally {
      _releaseExtractSlot();
    }
  }

  static Future<Color?> _dominantColor(ui.Image image) async {
    const sampleSize = 12;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      const Rect.fromLTWH(0, 0, sampleSize * 1.0, sampleSize * 1.0),
      Paint()..filterQuality = FilterQuality.low,
    );
    final picture = recorder.endRecording();
    final small = await picture.toImage(sampleSize, sampleSize);
    picture.dispose();
    final data = await small.toByteData(format: ui.ImageByteFormat.rawRgba);
    small.dispose();
    if (data == null) return null;
    final bytes = data.buffer.asUint8List();
    var weightSum = 0.0;
    var rSum = 0.0;
    var gSum = 0.0;
    var bSum = 0.0;
    for (var i = 0; i + 3 < bytes.length; i += 4) {
      final r = bytes[i];
      final g = bytes[i + 1];
      final b = bytes[i + 2];
      final a = bytes[i + 3];
      if (a < 128) continue;
      final maxC = r > g ? (r > b ? r : b) : (g > b ? g : b);
      final minC = r < g ? (r < b ? r : b) : (g < b ? g : b);
      // 跳过接近纯黑/纯白的像素，避免整张图被背景色带偏。
      if (maxC < 32 || minC > 236) continue;
      final saturation = (maxC - minC) / 255.0;
      final weight = 0.25 + saturation;
      rSum += r * weight;
      gSum += g * weight;
      bSum += b * weight;
      weightSum += weight;
    }
    if (weightSum <= 0) return null;
    final avg = Color.fromARGB(
      255,
      (rSum / weightSum).round().clamp(0, 255),
      (gSum / weightSum).round().clamp(0, 255),
      (bSum / weightSum).round().clamp(0, 255),
    );
    final hsv = HSVColor.fromColor(avg);
    // 统一收敛到适合做卡片底色的饱和度/明度，深浅色模式下都清晰可读。
    final normalized = HSVColor.fromAHSV(
      1,
      hsv.hue,
      hsv.saturation.clamp(0.38, 0.72),
      hsv.value.clamp(0.58, 0.86),
    );
    return normalized.toColor();
  }
}
