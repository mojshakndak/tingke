import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../../core/network/api_exception.dart';
import '../../core/network/platform_http.dart';
import '../../models/platform_type.dart';
import 'netease_endpoints.dart';

/// HTTP client for the NetEase Cloud Music web endpoints.
///
/// All requests go through [createPlatformDio] so retry, timeout and error
/// translation behave like every other platform adapter. Session state is a
/// single `Cookie` header (`MUSIC_U` + `__csrf`), persisted as-is by
/// `NeteasePlatform`.
class NeteaseApi {
  NeteaseApi({Dio? dio})
    : _dio =
          dio ??
          createPlatformDio(
            platform: PlatformType.netease,
            label: PlatformType.netease.displayName,
            baseUrl: NeteaseEndpoints.host,
            headers: {
              'User-Agent':
                  'Mozilla/5.0 (Windows NT 10.0; Win64; x64) '
                  'AppleWebKit/537.36 (KHTML, like Gecko) '
                  'Chrome/120.0 Safari/537.36',
              'Referer': 'https://music.163.com/',
            },
          ) {
    _dio.interceptors.add(
      InterceptorsWrapper(
        onResponse: (response, handler) {
          _captureAnonCookies(response);
          handler.next(response);
        },
      ),
    );
  }

  final Dio _dio;
  final Map<String, String> _anonCookies = {};
  String? _cookie;

  String? get cookie => _cookie;

  bool get hasCookie => _cookie?.trim().isNotEmpty ?? false;

  void setCookie(String? cookie) {
    final trimmed = cookie?.trim();
    _cookie = (trimmed == null || trimmed.isEmpty) ? null : trimmed;
    _applyCookieHeader();
  }

  void clearSession() {
    _cookie = null;
    _applyCookieHeader();
  }

  void _captureAnonCookies(Response<dynamic> response) {
    final rawList = response.headers['set-cookie'];
    if (rawList == null) return;
    for (final raw in rawList) {
      final first = raw.split(';').first.trim();
      final index = first.indexOf('=');
      if (index <= 0) continue;
      final name = first.substring(0, index).trim();
      final value = first.substring(index + 1).trim();
      if (name.isEmpty || value.isEmpty) continue;
      if (const {'MUSIC_U', '__csrf', 'MUSIC_A', 'MUSIC_R_U'}.contains(name)) {
        continue;
      }
      _anonCookies[name] = value;
    }
    _applyCookieHeader();
  }

  void _applyCookieHeader() {
    final merged = <String, String>{..._anonCookies};
    for (final part in (_cookie ?? '').split(';')) {
      final index = part.indexOf('=');
      if (index <= 0) continue;
      merged[part.substring(0, index).trim()] = part
          .substring(index + 1)
          .trim();
    }
    if (merged.isEmpty) {
      _dio.options.headers.remove('Cookie');
    } else {
      _dio.options.headers['Cookie'] = merged.entries
          .map((entry) => '${entry.key}=${entry.value}')
          .join('; ');
    }
  }

  String get csrf {
    for (final part in (_cookie ?? '').split(';')) {
      final index = part.indexOf('=');
      if (index <= 0) continue;
      if (part.substring(0, index).trim() == '__csrf') {
        return part.substring(index + 1).trim();
      }
    }
    return '';
  }

  Future<Map<String, dynamic>> _get(
    String path, {
    Map<String, dynamic>? query,
  }) async {
    try {
      final response = await _dio.get(path, queryParameters: query);
      return _asMap(response.data);
    } on Object catch (error) {
      throw apiExceptionOf(error);
    }
  }

  Future<Map<String, dynamic>> _post(
    String path, {
    Map<String, dynamic>? query,
    Map<String, dynamic>? data,
  }) async {
    try {
      final response = await _dio.post(
        path,
        queryParameters: query,
        data: data,
        // Dio 5 会把 Map 默认按 application/json 发送，而网易云 /api/cloudsearch/pc
        // 对 JSON 请求体直接回 400「参数错误」（歌单搜索 type=1000 尤其明显）。
        // 网页端与 curl 都是表单编码，这里显式指定 form-urlencoded。
        options: Options(contentType: Headers.formUrlEncodedContentType),
      );
      return _asMap(response.data);
    } on Object catch (error) {
      throw apiExceptionOf(error);
    }
  }

  static Map<String, dynamic> _asMap(dynamic data) {
    if (data is Map) return Map<String, dynamic>.from(data);
    if (data is String && data.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(data);
        if (decoded is Map) return Map<String, dynamic>.from(decoded);
      } catch (_) {
        // Non-JSON body: fall through to an empty map.
      }
    }
    return const {};
  }

  static int? _codeOf(Map<String, dynamic> response) {
    final raw = response['code'];
    if (raw is num) return raw.toInt();
    return int.tryParse(raw?.toString() ?? '');
  }

  void _ensureOk(Map<String, dynamic> response) {
    final code = _codeOf(response);
    if (code == 301 || code == 302) {
      throw LoginExpiredException();
    }
    if (code == null || code == 200 || code == 0) return;
    final message =
        response['message'] ?? response['msg'] ?? 'request failed (code $code)';
    throw ApiException(
      statusCode: code,
      message: message.toString(),
      code: ApiErrorCode.requestFailed,
    );
  }

  // --- Auth ---

  Future<String> qrUnikey() async {
    await _warmUp();
    final response = await _post(
      NeteaseEndpoints.qrKey,
      query: {'type': '3', 'timestamp': _timestamp()},
    );
    _ensureOk(response);
    final key = response['unikey']?.toString() ?? '';
    if (key.isEmpty) {
      throw ApiException(message: 'QR key unavailable');
    }
    return key;
  }

  String _timestamp() => '${DateTime.now().millisecondsSinceEpoch}';

  Future<void> _warmUp() async {
    if (_anonCookies.isNotEmpty) return;
    try {
      await _dio.get<dynamic>(
        '/',
        options: Options(
          responseType: ResponseType.plain,
          validateStatus: (_) => true,
        ),
      );
    } catch (error) {
      debugPrint('Netease warmUp skipped: $error');
    }
  }

  Future<({int code, String? cookie, String? message})> qrCheck(
    String key,
  ) async {
    try {
      final response = await _dio.post(
        NeteaseEndpoints.qrCheck,
        queryParameters: {'key': key, 'type': '3', 'timestamp': _timestamp()},
      );
      final data = _asMap(response.data);
      final code = _codeOf(data) ?? -1;
      final cookie = _extractCookie(response, data);
      return (code: code, cookie: cookie, message: data['message']?.toString());
    } on Object catch (error) {
      throw apiExceptionOf(error);
    }
  }

  String? _extractCookie(
    Response<dynamic> response,
    Map<String, dynamic> data,
  ) {
    final pairs = <String, String>{};
    final headerCookie = response.headers['set-cookie'];
    if (headerCookie != null) {
      for (final raw in headerCookie) {
        final first = raw.split(';').first.trim();
        final index = first.indexOf('=');
        if (index <= 0) continue;
        pairs[first.substring(0, index).trim()] = first
            .substring(index + 1)
            .trim();
      }
    }
    final bodyCookie = data['cookie']?.toString();
    if (bodyCookie != null && bodyCookie.isNotEmpty) {
      for (final part in bodyCookie.split(';')) {
        final trimmed = part.trim();
        final index = trimmed.indexOf('=');
        if (index <= 0) continue;
        final name = trimmed.substring(0, index).trim();
        if (const {
          'Max-Age',
          'Expires',
          'Path',
          'Domain',
          'Version',
          'HttpOnly',
          'Secure',
          'SameSite',
        }.contains(name)) {
          continue;
        }
        pairs[name] = trimmed.substring(index + 1).trim();
      }
    }
    if (pairs.isEmpty) return null;
    return pairs.entries
        .map((entry) => '${entry.key}=${entry.value}')
        .join('; ');
  }

  Future<Map<String, dynamic>> account() async {
    var response = await _get(NeteaseEndpoints.account);
    final code = _codeOf(response);
    if (code == 301 || code == 302) throw LoginExpiredException();
    if (response['profile'] is! Map) {
      // Some web builds answer the legacy path with an empty profile even
      // when MUSIC_U is valid; try the current `/api/w/...` alias once.
      try {
        final fallback = await _get(
          '${NeteaseEndpoints.host}/api/w/nuser/account/get',
        );
        if (fallback['profile'] is Map) response = fallback;
      } catch (error) {
        debugPrint('Netease account fallback error: $error');
      }
    }
    return response;
  }

  Future<String?> resolveShortUrl(String url) async {
    try {
      final response = await _dio.get<dynamic>(
        url,
        options: Options(followRedirects: true, validateStatus: (_) => true),
      );
      return response.realUri.toString();
    } catch (_) {
      return null;
    }
  }

  // --- Search ---

  Future<List<dynamic>> searchSongs(
    String keyword, {
    int limit = 30,
    int offset = 0,
  }) async {
    final response = await _post(
      NeteaseEndpoints.search,
      data: {'s': keyword, 'type': '1', 'limit': '$limit', 'offset': '$offset'},
    );
    _ensureOk(response);
    final result = response['result'];
    final songs = result is Map ? result['songs'] : null;
    return songs is List ? songs : const [];
  }

  Future<List<dynamic>> searchPlaylists(
    String keyword, {
    int limit = 30,
    int offset = 0,
  }) async {
    final response = await _post(
      NeteaseEndpoints.search,
      data: {
        's': keyword,
        'type': '1000',
        'limit': '$limit',
        'offset': '$offset',
      },
    );
    _ensureOk(response);
    final result = response['result'];
    final playlists = result is Map ? result['playlists'] : null;
    return playlists is List ? playlists : const [];
  }

  // --- Playback ---

  Future<String?> songUrl(
    String songId, {
    required String level,
    int bitrate = 320000,
  }) async {
    final v1 = await _get(
      NeteaseEndpoints.songUrlV1,
      query: {'ids': '[$songId]', 'level': level, 'encodeType': 'mp3'},
    );
    final v1Url = _firstUrl(v1);
    if (v1Url != null) return v1Url;

    final legacy = await _get(
      NeteaseEndpoints.songUrl,
      query: {'ids': '[$songId]', 'br': '$bitrate'},
    );
    return _firstUrl(legacy);
  }

  String? _firstUrl(Map<String, dynamic> response) {
    final data = response['data'];
    if (data is! List || data.isEmpty) return null;
    final first = data.first;
    if (first is! Map) return null;
    final url = first['url']?.toString();
    if (url == null || url.isEmpty || url == 'null') return null;
    return url;
  }

  Future<Map<String, dynamic>> lyrics(String songId) async {
    return _get(
      NeteaseEndpoints.lyric,
      query: {
        'id': songId,
        'lv': '-1',
        'kv': '-1',
        'tv': '-1',
        'yv': '-1',
        'ytv': '-1',
        'rv': '-1',
        'yrv': '-1',
      },
    );
  }

  // --- Library ---

  Future<List<dynamic>> userPlaylists(String uid) async {
    final response = await _get(
      NeteaseEndpoints.userPlaylist,
      query: {'uid': uid, 'limit': '1000', 'offset': '0'},
    );
    final code = _codeOf(response);
    if (code == 301 || code == 302) throw LoginExpiredException();
    final playlists = response['playlist'];
    return playlists is List ? playlists : const [];
  }

  Future<Map<String, dynamic>> playlistDetail(
    String id, {
    int limit = 1000,
  }) async {
    final response = await _get(
      NeteaseEndpoints.playlistDetail,
      query: {'id': id, 'n': '$limit'},
    );
    final code = _codeOf(response);
    if (code == 301 || code == 302) throw LoginExpiredException();
    return response;
  }

  Future<List<dynamic>> likeIds(String uid) async {
    final response = await _get(NeteaseEndpoints.likeGet, query: {'uid': uid});
    final code = _codeOf(response);
    if (code == 301 || code == 302) throw LoginExpiredException();
    final ids = response['ids'];
    return ids is List ? ids : const [];
  }

  Future<List<dynamic>> songDetail(List<String> ids) async {
    final response = await _get(
      NeteaseEndpoints.songDetail,
      query: {'ids': '[${ids.join(',')}]'},
    );
    final songs = response['songs'];
    return songs is List ? songs : const [];
  }

  Future<bool> like(String songId, {required bool like}) async {
    final response = await _post(
      NeteaseEndpoints.like,
      query: {
        'id': songId,
        'like': like ? 'true' : 'false',
        'csrf_token': csrf,
      },
    );
    return _codeOf(response) == 200;
  }

  Future<bool> addTrack(String playlistId, String songId) async {
    final response = await _post(
      NeteaseEndpoints.playlistTracks,
      query: {
        'op': 'add',
        'pid': playlistId,
        'tracks': songId,
        'csrf_token': csrf,
      },
    );
    return _codeOf(response) == 200;
  }

  Future<bool> removeTrack(String playlistId, String songId) async {
    final response = await _post(
      NeteaseEndpoints.playlistTracks,
      query: {
        'op': 'del',
        'pid': playlistId,
        'tracks': songId,
        'csrf_token': csrf,
      },
    );
    return _codeOf(response) == 200;
  }

  Future<Map<String, dynamic>> createPlaylist(String name) async {
    return _post(
      NeteaseEndpoints.playlistCreate,
      query: {'name': name, 'csrf_token': csrf},
    );
  }

  Future<bool> renamePlaylist(String playlistId, String name) async {
    final response = await _post(
      NeteaseEndpoints.playlistRename,
      query: {'id': playlistId, 'name': name, 'csrf_token': csrf},
    );
    return _codeOf(response) == 200;
  }

  Future<bool> deletePlaylist(String playlistId) async {
    final response = await _post(
      NeteaseEndpoints.playlistRemove,
      query: {'id': playlistId, 'csrf_token': csrf},
    );
    return _codeOf(response) == 200;
  }

  Future<bool> subscribePlaylist(
    String playlistId, {
    required bool collect,
  }) async {
    final response = await _post(
      NeteaseEndpoints.playlistSubscribe,
      query: {'id': playlistId, 't': collect ? '1' : '2', 'csrf_token': csrf},
    );
    return _codeOf(response) == 200;
  }

  // --- Recommendations / charts ---

  Future<List<dynamic>> recommendSongs() async {
    final response = await _post(NeteaseEndpoints.recommendSongs);
    final code = _codeOf(response);
    if (code == 301 || code == 302) throw LoginExpiredException();
    final data = response['data'];
    final songs = data is Map ? data['dailySongs'] : null;
    return songs is List ? songs : const [];
  }

  Future<List<dynamic>> toplists() async {
    final response = await _get(NeteaseEndpoints.toplist);
    final list = response['list'];
    return list is List ? list : const [];
  }

  // --- Artist / album / new songs ---

  Future<Map<String, dynamic>> artistDetail(String artistId) async {
    return _get('${NeteaseEndpoints.artistDetail}/$artistId');
  }

  Future<List<dynamic>> artistTopSongs(String artistId) async {
    final response = await _get(
      NeteaseEndpoints.artistTopSongs,
      query: {'id': artistId},
    );
    final songs = response['songs'];
    return songs is List ? songs : const [];
  }

  Future<List<dynamic>> artistAlbums(
    String artistId, {
    int limit = 30,
    int offset = 0,
  }) async {
    final response = await _get(
      '${NeteaseEndpoints.artistAlbums}/$artistId',
      query: {'limit': '$limit', 'offset': '$offset'},
    );
    _ensureOk(response);
    final albums = response['hotAlbums'];
    return albums is List ? albums : const [];
  }

  Future<Map<String, dynamic>> albumDetail(String albumId) async {
    return _get('${NeteaseEndpoints.albumDetail}/$albumId');
  }

  Future<List<dynamic>> newSongs({
    required int areaId,
    required int limit,
  }) async {
    final response = await _post(
      NeteaseEndpoints.newSongs,
      query: {'areaId': '$areaId', 'limit': '$limit'},
    );
    _ensureOk(response);
    final data = response['data'];
    return data is List ? data : const [];
  }

  @visibleForTesting
  static int? parseCode(Map<String, dynamic> response) => _codeOf(response);
}
