import 'dart:convert';
import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../../core/network/platform_http.dart';
import '../../models/platform_type.dart';
import 'qq_endpoints.dart';
/// HTTP client for QQ Music (QQ Connect QR login + `musicu.fcg` gateway).
///
/// QQ splits its session across several cookies (`uin`, `qm_keyst` /
/// `qqmusic_key`, `p_skey` / `skey`). The QR login happens on `ptlogin2.qq.com`
/// and then redirects through `graph.qq.com` to `y.qq.com`, setting the music
/// cookies along the way, so the client keeps a small in-memory cookie jar and
/// follows the redirect chain manually.
class QqApi {
  QqApi({Dio? dio})
    : _dio =
          dio ??
          createPlatformDio(
            platform: PlatformType.qq,
            label: PlatformType.qq.displayName,
            headers: {
              'User-Agent':
                  'Mozilla/5.0 (Windows NT 10.0; Win64; x64) '
                  'AppleWebKit/537.36 (KHTML, like Gecko) '
                  'Chrome/120.0 Safari/537.36',
              'Referer': 'https://y.qq.com/',
            },
          );

  static const String _loginReferer = 'https://xui.ptlogin2.qq.com/';

  final Dio _dio;
  final Map<String, String> _cookies = {};
  String? _uin;
  String? _guid;
  String? _nickname;

  String get cookieHeader =>
      _cookies.entries.map((entry) => '${entry.key}=${entry.value}').join('; ');

  Map<String, String> get cookies => Map.unmodifiable(_cookies);

  String get uin {
    final explicit = _uin?.trim();
    if (explicit != null && explicit.isNotEmpty) return explicit;
    for (final key in const ['uin', 'p_uin', 'wxuin']) {
      final value = _cookies[key];
      if (value == null || value.isEmpty) continue;
      final digits = value.replaceFirst(RegExp(r'^[oO]'), '').trim();
      if (digits.isNotEmpty) return digits;
    }
    return '';
  }

  String get musicKey =>
      _cookies['qm_keyst'] ?? _cookies['qqmusic_key'] ?? _cookies['p_skey'] ?? '';

  bool get hasMusicSession => musicKey.isNotEmpty;

  String get nickname => _nickname ?? '';

  bool get hasCookie => _cookies.isNotEmpty;

  String get guid =>
      _guid ??= '${1000000000 + math.Random().nextInt(3000000000)}';

  void setSession({
    required Map<String, String> cookies,
    String? uin,
    String? nickname,
  }) {
    _cookies
      ..clear()
      ..addAll(cookies);
    _uin = (uin == null || uin.trim().isEmpty) ? null : uin.trim();
    _nickname = nickname;
  }

  void clearSession() {
    _cookies.clear();
    _uin = null;
    _nickname = null;
  }

  Map<String, dynamic> exportSession() => {
    'cookies': Map<String, String>.from(_cookies),
    if (_uin != null) 'uin': _uin,
    if (_nickname != null) 'nickname': _nickname,
  };

  // --- Cookie plumbing ---

  void _captureCookies(Response<dynamic> response) {
    final rawList = response.headers['set-cookie'];
    if (rawList == null) return;
    for (final raw in rawList) {
      final first = raw.split(';').first.trim();
      final index = first.indexOf('=');
      if (index <= 0) continue;
      final name = first.substring(0, index).trim();
      final value = first.substring(index + 1).trim();
      if (name.isEmpty) continue;
      if (value.isEmpty || value.toLowerCase() == 'deleted') {
        _cookies.remove(name);
      } else {
        _cookies[name] = value;
      }
    }
  }

  Map<String, String> _headers({String referer = 'https://y.qq.com/'}) => {
    'Referer': referer,
    if (_cookies.isNotEmpty) 'Cookie': cookieHeader,
  };

  Future<Response<dynamic>> _loginGet(
    String url, {
    Map<String, dynamic>? query,
    String referer = _loginReferer,
    ResponseType responseType = ResponseType.json,
  }) async {
    final response = await _dio.get<dynamic>(
      url,
      queryParameters: query,
      options: Options(
        followRedirects: false,
        validateStatus: (_) => true,
        responseType: responseType,
        headers: _headers(referer: referer),
      ),
    );
    _captureCookies(response);
    return response;
  }

  Future<Response<dynamic>> _get(
    String url, {
    Map<String, dynamic>? query,
    String referer = 'https://y.qq.com/',
  }) async {
    try {
      final response = await _dio.get<dynamic>(
        url,
        queryParameters: query,
        options: Options(headers: _headers(referer: referer)),
      );
      return response;
    } on Object catch (error) {
      throw apiExceptionOf(error);
    }
  }

  Future<Map<String, dynamic>> _musicu(
    String module,
    String method,
    Map<String, dynamic> param, {
    String key = 'req',
    int commCt = 24,
    int commCv = 0,
  }) async {
    final body = <String, dynamic>{
      'comm': <String, dynamic>{
        'uin': _uinCommValue,
        'format': 'json',
        'ct': commCt,
        'cv': commCv,
        if (musicKey.isNotEmpty) 'authst': musicKey,
      },
      key: <String, dynamic>{
        'module': module,
        'method': method,
        'param': param,
      },
    };
    try {
      final response = await _dio.post<dynamic>(
        QqEndpoints.musicu,
        data: jsonEncode(body),
        options: Options(
          contentType: Headers.jsonContentType,
          headers: _headers(),
        ),
      );
      final data = _asMap(response.data);
      final section = data[key] ?? data['req'] ?? data['req_0'];
      if (section is Map) return Map<String, dynamic>.from(section);
      return data;
    } on Object catch (error) {
      throw apiExceptionOf(error);
    }
  }

  dynamic get _uinCommValue {
    final value = uin;
    if (value.isEmpty) return 0;
    return int.tryParse(value) ?? value;
  }

  static Map<String, dynamic> _asMap(dynamic data) {
    if (data is Map) return Map<String, dynamic>.from(data);
    if (data is String && data.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(data);
        if (decoded is Map) return Map<String, dynamic>.from(decoded);
      } catch (_) {
        // Non-JSON body.
      }
    }
    return const {};
  }

  // --- QR login ---

  static int hash33(String input) {
    var hash = 0;
    for (final unit in input.codeUnits) {
      hash += (hash << 5) + unit;
    }
    return hash & 2147483647;
  }

  Future<({String qrsig, List<int> bytes})> createQr() async {
    _cookies.clear();
    _uin = null;
    await _loginGet(
      QqEndpoints.xlogin,
      query: {
        'appid': '716027609',
        'daid': '383',
        'style': '33',
        'login_text': 'login',
        'hide_title_bar': '1',
        'hide_border': '1',
        'target': 'self',
        's_url': 'https://graph.qq.com/oauth2.0/login_jump',
        'pt_3rd_aid': '100497308',
        'pt_feedback_link':
            'https://support.qq.com/products/77942?customInfo=.appid100497308',
      },
    );
    final response = await _loginGet(
      QqEndpoints.qrShow,
      query: {
        'appid': '716027609',
        'e': '2',
        'l': 'M',
        's': '3',
        'd': '72',
        'v': '4',
        't': DateTime.now().microsecondsSinceEpoch / 1000000.0,
        'daid': '383',
        'pt_3rd_aid': '100497308',
      },
      responseType: ResponseType.bytes,
    );
    final data = response.data;
    final bytes = data is List<int> ? data : const <int>[];
    final qrsig = _cookies['qrsig'] ?? '';
    debugPrint(
      'QQ createQr qrsigLen=${qrsig.length} bytes=${bytes.length} '
      'cookies=${_cookies.keys.toList()}',
    );
    return (qrsig: qrsig, bytes: bytes);
  }

  Future<
    ({int code, String message, String? redirectUrl, String nickname})
  >
  pollQr(String qrsig) async {
    final token = hash33(qrsig);
    final response = await _loginGet(
      QqEndpoints.qrPoll,
      query: {
        'u1': 'https://graph.qq.com/oauth2.0/login_jump',
        'ptqrtoken': '$token',
        'ptredirect': '0',
        'h': '1',
        't': '1',
        'g': '1',
        'from_ui': '1',
        'ptlang': '2052',
        'action': '0-0-${DateTime.now().millisecondsSinceEpoch}',
        'js_ver': '20102616',
        'js_type': '1',
        'login_sig': _cookies['pt_login_sig'] ?? '',
        'pt_uistyle': '40',
        'aid': '716027609',
        'daid': '383',
        'pt_3rd_aid': '100497308',
        'has_onekey': '1',
      },
    );
    final body = response.data?.toString() ?? '';
    final parsed = _parsePtuiCb(body);
    if (parsed == null) {
      final status = response.statusCode ?? 0;
      final location = response.headers.value('location');
      final snippet = body.length > 200 ? body.substring(0, 200) : body;
      debugPrint(
        'QQ poll no-match status=$status loc=${location?.isNotEmpty ?? false} '
        'body=$snippet',
      );
      if (location != null &&
          location.isNotEmpty &&
          (status == 301 || status == 302 || status == 303 || status == 307)) {
        return (
          code: 0,
          message: 'redirect',
          redirectUrl: _resolveUrl(QqEndpoints.qrPoll, location),
          nickname: '',
        );
      }
      return (
        code: -1,
        message: body,
        redirectUrl: null,
        nickname: '',
      );
    }
    final code = parsed.code;
    final redirect = parsed.redirectUrl ?? '';
    final message = parsed.message;
    final nickname = parsed.nickname;
    if (code != 66) {
      debugPrint('QQ poll code=$code message=$message redirect=${redirect.isNotEmpty}');
    }
    if (code == 0 && nickname.isNotEmpty) _nickname = nickname;
    return (
      code: code,
      message: message,
      redirectUrl: redirect.isEmpty ? null : redirect,
      nickname: nickname,
    );
  }

  ({int code, String message, String? redirectUrl, String nickname})? _parsePtuiCb(
    String body,
  ) {
    final strict = RegExp(
      r"ptuiCB\('(\d+)','(\d+)','([^']*)','(\d+)','([^']*)',\s*'([^']*)'\)",
    ).firstMatch(body);
    if (strict != null) {
      return (
        code: int.tryParse(strict.group(1) ?? '') ?? -1,
        message: strict.group(5) ?? '',
        redirectUrl: strict.group(3),
        nickname: strict.group(6) ?? '',
      );
    }
    final loose = RegExp(r'ptuiCB\((.*)\)', dotAll: true).firstMatch(body);
    if (loose == null) return null;
    final args = RegExp(r'''['"]([^'"]*)['"]''')
        .allMatches(loose.group(1) ?? '')
        .map((m) => m.group(1) ?? '')
        .toList();
    if (args.length < 5) return null;
    return (
      code: int.tryParse(args[0]) ?? -1,
      message: args[4],
      redirectUrl: args[2],
      nickname: args.length > 5 ? args[5] : '',
    );
  }

  /// Follows the post-login redirect chain and collects QQ Music cookies.
  Future<void> completeLogin(String redirectUrl) async {
    final parsed = Uri.tryParse(redirectUrl);
    final uinParam = parsed?.queryParameters['uin'];
    if (uinParam != null && uinParam.isNotEmpty) {
      _uin = uinParam.replaceFirst(RegExp(r'^[oO]'), '');
    }
    var url = redirectUrl;
    for (var hop = 0; hop < 10 && url.isNotEmpty; hop++) {
      final response = await _loginGet(url, referer: 'https://y.qq.com/');
      final location = response.headers.value('location');
      debugPrint(
        'QQ login hop=$hop host=${Uri.tryParse(url)?.host} '
        'status=${response.statusCode} loc=${location != null} '
        'cookies=${_cookies.keys.toList()}',
      );
      if (location == null || location.isEmpty) break;
      url = _resolveUrl(url, location);
    }
    _extractUinFromCookies();
    if (!hasMusicSession) {
      await _loginGet(
        QqEndpoints.qqMusicProfile,
        referer: 'https://y.qq.com/',
      );
      _extractUinFromCookies();
    }
    if (!hasMusicSession) {
      await _loginGet(QqEndpoints.qqMusicHome, referer: 'https://y.qq.com/');
      _extractUinFromCookies();
    }
    debugPrint(
      'QQ completeLogin uin=${uin.isNotEmpty} musicKey=${musicKey.isNotEmpty} '
      'cookies=${_cookies.keys.toList()}',
    );
  }

  void _extractUinFromCookies() {
    if (_uin != null && _uin!.isNotEmpty) return;
    final value = uin;
    if (value.isNotEmpty) _uin = value;
  }

  String _resolveUrl(String base, String location) {
    final baseUri = Uri.tryParse(base);
    final parsed = Uri.tryParse(location);
    if (parsed == null) return location;
    if (parsed.hasScheme) return location;
    if (baseUri == null) return location;
    return baseUri.resolveUri(parsed).toString();
  }

  // --- User ---

  Future<Map<String, dynamic>> userInfo() async {
    final section = await _musicu(
      'music.UserInfo.userInfoServer',
      'GetLoginUserInfo',
      const {},
    );
    final data = section['data'];
    if (section['code'] == 1000 || section['code'] == 10006) {
      final fallback = await _musicu(
        'music.UserInfo.userInfoServer',
        'GetUserInfo',
        const {},
      );
      final fallbackData = fallback['data'];
      if (fallbackData is Map) return Map<String, dynamic>.from(fallbackData);
      return const {};
    }
    return data is Map ? Map<String, dynamic>.from(data) : const {};
  }

  // --- Search ---

  Future<List<dynamic>> searchSongs(
    String keyword, {
    int page = 1,
    int limit = 30,
  }) async {
    final pageSize = limit > 30 ? 30 : limit;
    final mobile = await _musicu(
      'music.search.SearchCgiService',
      'DoSearchForQQMusicMobile',
      {
        'num_per_page': pageSize,
        'page_num': page,
        'query': keyword,
        'search_type': 0,
        'grp': 1,
      },
    );
    final songs = _extractSearchSongs(mobile['data']);
    if (songs.isNotEmpty) return songs;

    final desktop = await _musicu(
      'music.search.SearchCgiService',
      'DoSearchForQQMusicDesktop',
      {
        'num_per_page': pageSize,
        'page_num': page,
        'query': keyword,
        'search_type': 0,
        'grp': 1,
        'remoteplace': 'txt.yqq.song',
      },
    );
    return _extractSearchSongs(desktop['data']);
  }

  List<dynamic> _extractSearchSongs(dynamic data) {
    if (data is! Map) return const [];
    final body = data['body'];
    if (body is! Map) return const [];
    final song = body['song'];
    if (song is Map) {
      final list = song['list'];
      if (list is List) return list;
    }
    final itemSong = body['item_song'];
    if (itemSong is List) return itemSong;
    if (itemSong is Map) {
      final list = itemSong['list'];
      if (list is List) return list;
    }
    return const [];
  }

  Future<List<dynamic>> searchAlbums(String keyword, {int limit = 30}) async {
    final section = await _musicu(
      'music.search.SearchCgiService',
      'DoSearchForQQMusicMobile',
      {
        'num_per_page': limit,
        'page_num': 1,
        'query': keyword,
        'search_type': 2,
        'grp': 1,
      },
    );
    final data = section['data'];
    if (data is! Map) return const [];
    final body = data['body'];
    if (body is! Map) return const [];
    final album = body['item_album'] ?? body['album'];
    if (album is Map) {
      final list = album['list'];
      if (list is List) return list;
    }
    return const [];
  }

  // --- Playback ---

  Future<String?> songUrl(
    String songmid, {
    required List<String> filenames,
  }) async {
    final section = await _musicu(
      'vkey.GetVkeyServer',
      'CgiGetVkey',
      {
        'guid': guid,
        'songmid': [songmid],
        'filename': filenames,
        'songtype': [0],
        'uin': uin.isEmpty ? '0' : uin,
        'loginflag': 1,
        'platform': '20',
      },
    );
    final data = section['data'];
    if (data is! Map) return null;
    final sip = data['sip'];
    final infos = data['midurlinfo'];
    if (infos is! List || infos.isEmpty) return null;
    final info = infos.first;
    if (info is! Map) return null;
    final purl = info['purl']?.toString() ?? '';
    if (purl.isEmpty) return null;
    var host = '';
    if (sip is List && sip.isNotEmpty) {
      host = sip.first.toString();
    }
    if (host.isEmpty) host = 'https://dl.stream.qqmusic.qq.com/';
    if (!host.endsWith('/')) host = '$host/';
    if (purl.startsWith('http')) return purl;
    return '$host$purl';
  }

  // --- Lyrics ---

  Future<Map<String, dynamic>> lyric(String songmid) async {
    final response = await _get(
      QqEndpoints.lyric,
      query: {
        'songmid': songmid,
        'format': 'json',
        'nobase64': '1',
        'g_tk': '5381',
      },
      referer: 'https://y.qq.com/portal/player.html',
    );
    return _asMap(response.data);
  }

  // --- Library ---

  Future<({int code, List<dynamic> playlists})> userPlaylists() async {
    final section = await _musicu(
      'music.musicasset.PlaylistBaseRead',
      'GetPlaylistByUin',
      {'uin': uin.isEmpty ? '0' : uin},
    );
    final code = int.tryParse(section['code']?.toString() ?? '') ?? -1;
    final data = section['data'];
    if (data is Map) {
      final list = data['v_playlist'] ?? data['playlist'] ?? data['list'];
      if (list is List) return (code: code, playlists: list);
    }
    return (code: code, playlists: const []);
  }

  Future<({int code, Map<String, dynamic> data})> playlistDetail(
    String disstid, {
    int songNum = 1000,
  }) async {
    final section = await _musicu(
      'music.srfDissInfo.aiDissInfo',
      'uniform_get_Dissinfo',
      {
        'disstid': disstid,
        'uin': uin.isEmpty ? '0' : uin,
        'encrypt_uin': '',
        'song_num': songNum,
        'page': 1,
        'userinfo': 1,
        'tag': 1,
        'is_pc': 1,
        'guid': guid,
      },
    );
    final code = int.tryParse(section['code']?.toString() ?? '') ?? -1;
    final data = section['data'];
    return (
      code: code,
      data: data is Map
          ? Map<String, dynamic>.from(data)
          : const <String, dynamic>{},
    );
  }

  Future<({int code, List<dynamic> songs})> recommendFeed({int num = 30}) async {
    final section = await _musicu(
      'music.recommend.RecommendFeed',
      'get_recommend_feed',
      {'uin': uin.isEmpty ? '0' : uin, 'num': num},
    );
    final code = int.tryParse(section['code']?.toString() ?? '') ?? -1;
    final data = section['data'];
    if (data is Map) {
      final songs = <dynamic>[];
      _collectSongMaps(data, songs);
      return (code: code, songs: songs);
    }
    return (code: code, songs: const []);
  }

  void _collectSongMaps(dynamic node, List<dynamic> output) {
    if (node is Map) {
      final mid = node['songmid'] ?? node['mid'];
      final name = node['name'] ?? node['title'] ?? node['songname'];
      if (mid != null && mid.toString().isNotEmpty && name != null) {
        output.add(node);
        return;
      }
      for (final value in node.values) {
        _collectSongMaps(value, output);
      }
    } else if (node is List) {
      for (final item in node) {
        _collectSongMaps(item, output);
      }
    }
  }

  // --- Charts / artist / album / new songs ---

  Future<Map<String, dynamic>> toplistAll() async {
    final section = await _musicu(
      'musicToplist.ToplistInfoServer',
      'GetAll',
      const {},
      key: 'req_0',
    );
    return section;
  }

  Future<Map<String, dynamic>> toplistDetail(
    int topId, {
    int offset = 0,
    int num = 100,
  }) async {
    final section = await _musicu(
      'musicToplist.ToplistInfoServer',
      'GetDetail',
      {'topId': topId, 'offset': offset, 'num': num},
    );
    final data = section['data'];
    if (data is Map) {
      final inner = data['data'];
      if (inner is Map) return Map<String, dynamic>.from(inner);
      return Map<String, dynamic>.from(data);
    }
    return const {};
  }

  Future<Map<String, dynamic>> legacyChart(
    int topId, {
    int page = 1,
    int num = 100,
    int songBegin = 0,
  }) async {
    final response = await _get(
      QqEndpoints.legacyChart,
      query: {
        'topid': '$topId',
        'page': '$page',
        'num': '$num',
        'song_begin': '$songBegin',
        'format': 'json',
        'inCharset': 'utf8',
        'outCharset': 'utf-8',
      },
      referer: 'https://y.qq.com/n/ryqq/toplist/$topId',
    );
    return _asMap(response.data);
  }

  Future<Map<String, dynamic>> singerProfile(String singermid) async {
    final section = await _musicu(
      'music.musichallSinger.SingerInfoInter',
      'GetSingerDetail',
      {'singerMid': singermid},
    );
    final data = section['data'];
    if (data is Map) {
      final singer = data['singer'];
      if (singer is Map) {
        final inner = singer['data'];
        if (inner is Map) return Map<String, dynamic>.from(inner);
      }
      return Map<String, dynamic>.from(data);
    }
    return const {};
  }

  Future<Map<String, dynamic>> legacySinger(String singermid) async {
    final response = await _get(
      QqEndpoints.legacySinger,
      query: {
        'singermid': singermid,
        'format': 'json',
        'inCharset': 'utf8',
        'outCharset': 'utf-8',
      },
    );
    return _asMap(response.data);
  }

  Future<Map<String, dynamic>> singerAlbums(
    String singermid, {
    int begin = 0,
    int num = 30,
  }) async {
    final section = await _musicu(
      'music.musichallAlbum.AlbumListServer',
      'GetAlbumList',
      {'singerMid': singermid, 'begin': begin, 'num': num},
      key: 'req_0',
    );
    final data = section['data'];
    if (data is Map) return Map<String, dynamic>.from(data);
    return const {};
  }

  Future<Map<String, dynamic>> legacyAlbum(String albummid) async {
    final response = await _get(
      QqEndpoints.legacyAlbum,
      query: {
        'albummid': albummid,
        'format': 'json',
        'inCharset': 'utf8',
        'outCharset': 'utf-8',
      },
    );
    return _asMap(response.data);
  }

  Future<Map<String, dynamic>> newSongs({
    required int type,
    required int num,
  }) async {
    final section = await _musicu(
      'newsong.NewSongServer',
      'get_new_song_info',
      {'type': type, 'num': num},
    );
    final data = section['data'];
    if (data is Map) {
      final newsong = data['newsong'];
      if (newsong is Map) {
        final inner = newsong['data'];
        if (inner is Map) return Map<String, dynamic>.from(inner);
      }
      final inner = data['data'];
      if (inner is Map) return Map<String, dynamic>.from(inner);
      return Map<String, dynamic>.from(data);
    }
    return const {};
  }

  @visibleForTesting
  static Map<String, dynamic> asMapForTesting(dynamic data) => _asMap(data);
}
