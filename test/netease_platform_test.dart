import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tingke/models/platform_type.dart';
import 'package:tingke/platform/netease/netease_api.dart';
import 'package:tingke/platform/netease/netease_platform.dart';

Dio _dio(
  Future<Response<dynamic>> Function(RequestOptions options) handler,
) {
  final dio = Dio(BaseOptions(baseUrl: 'https://music.163.com'));
  dio.interceptors.add(
    InterceptorsWrapper(
      onRequest: (options, interceptorHandler) async {
        interceptorHandler.resolve(await handler(options));
      },
    ),
  );
  return dio;
}

void main() {
  test('QR login stores the cookie and returns the NetEase user', () async {
    final dio = _dio((options) async {
      if (options.path.contains('/api/login/qrcode/unikey')) {
        return Response(
          requestOptions: options,
          statusCode: 200,
          data: {'code': 200, 'unikey': 'key-1'},
        );
      }
      if (options.path.contains('/api/login/qrcode/client/login')) {
        return Response(
          requestOptions: options,
          statusCode: 200,
          headers: Headers.fromMap({
            'set-cookie': ['MUSIC_U=token-1; Path=/', '__csrf=csrf-1; Path=/'],
          }),
          data: {'code': 803, 'message': 'ok'},
        );
      }
      if (options.path.contains('/api/nuser/account/get')) {
        return Response(
          requestOptions: options,
          statusCode: 200,
          data: {
            'code': 200,
            'profile': {
              'userId': 42,
              'nickname': 'NetEase User',
              'avatarUrl': 'https://example.test/a.jpg',
              'vipType': 11,
            },
          },
        );
      }
      return Response(requestOptions: options, statusCode: 404);
    });

    final api = NeteaseApi(dio: dio);
    final platform = NeteasePlatform(api: api);

    final qr = await platform.getQrCode();
    expect(qr.key, 'key-1');
    expect(qr.qrUrl, contains('codekey=key-1'));

    final status = await platform.pollQrStatus('key-1').first;
    expect(status.name, 'success');
    expect(platform.isLoggedIn, isTrue);
    expect(api.cookie, contains('MUSIC_U=token-1'));
    expect(api.csrf, 'csrf-1');

    final user = await platform.getUserInfo();
    expect(user?.id, '42');
    expect(user?.nickname, 'NetEase User');
    expect(user?.platform, PlatformType.netease);
    expect(user?.isVip, isTrue);
  });

  test('search parses songs with artists, album, duration and cover', () async {
    final dio = _dio((options) async {
      return Response(
        requestOptions: options,
        statusCode: 200,
        data: {
          'code': 200,
          'result': {
            'songs': [
              {
                'id': 186016,
                'name': 'Song A',
                'dt': 240000,
                'fee': 1,
                'ar': [
                  {'id': 6452, 'name': 'Artist A'},
                ],
                'al': {
                  'id': 18880,
                  'name': 'Album A',
                  'picUrl': 'https://example.test/cover.jpg',
                },
              },
            ],
          },
        },
      );
    });

    final platform = NeteasePlatform(api: NeteaseApi(dio: dio));
    final songs = await platform.search('query', limit: 10);

    expect(songs, hasLength(1));
    final song = songs.first;
    expect(song.id, '186016');
    expect(song.platform, PlatformType.netease);
    expect(song.name, 'Song A');
    expect(song.artists.single.name, 'Artist A');
    expect(song.artists.single.id, '6452');
    expect(song.album?.id, '18880');
    expect(song.album?.name, 'Album A');
    expect(song.coverUrl, 'https://example.test/cover.jpg');
    expect(song.duration, const Duration(milliseconds: 240000));
    expect(song.fee, 1);
  });

  test('song URL falls back to the legacy endpoint when v1 is empty', () async {
    final requestedLevels = <String>[];
    final dio = _dio((options) async {
      if (options.path.contains('/api/song/enhance/player/url/v1')) {
        requestedLevels.add('${options.queryParameters['level']}');
        return Response(
          requestOptions: options,
          statusCode: 200,
          data: {
            'code': 200,
            'data': [
              {'url': null, 'code': 404},
            ],
          },
        );
      }
      if (options.path.contains('/api/song/enhance/player/url')) {
        return Response(
          requestOptions: options,
          statusCode: 200,
          data: {
            'code': 200,
            'data': [
              {'url': 'https://cdn.example.test/song.mp3', 'code': 200},
            ],
          },
        );
      }
      return Response(requestOptions: options, statusCode: 404);
    });

    final platform = NeteasePlatform(api: NeteaseApi(dio: dio));
    final url = await platform.getSongUrl('186016');
    expect(url, 'https://cdn.example.test/song.mp3');
    expect(requestedLevels.first, 'standard');
  });

  test('lyrics bundle keeps yrc, translation and romaji tracks separate',
      () async {
    final dio = _dio((options) async {
      return Response(
        requestOptions: options,
        statusCode: 200,
        data: {
          'code': 200,
          'lrc': {'lyric': '[00:01.00]line'},
          'tlyric': {'lyric': '[00:01.00]translation'},
          'yrc': {'lyric': '[1000,500](1000,500,0)word'},
          'ytlrc': {'lyric': '[00:01.00]yrc translation'},
          'romalrc': {'lyric': '[00:01.00]romaji'},
        },
      );
    });

    final platform = NeteasePlatform(api: NeteaseApi(dio: dio));
    final bundle = await platform.getLyricsBundle('186016');
    expect(bundle, isNotNull);
    expect(bundle!.lrc, '[00:01.00]line');
    expect(bundle.translation, '[00:01.00]translation');
    expect(bundle.yrc, '[1000,500](1000,500,0)word');
    expect(bundle.yrcTranslation, '[00:01.00]yrc translation');
    expect(bundle.romaji, '[00:01.00]romaji');
  });

  test('toplists and ranked songs map the NetEase playlist shape', () async {
    final dio = _dio((options) async {
      if (options.path.contains('/api/toplist')) {
        return Response(
          requestOptions: options,
          statusCode: 200,
          data: {
            'code': 200,
            'list': [
              {
                'id': 19723756,
                'name': 'Rising',
                'coverImgUrl': 'https://example.test/top.jpg',
                'updateFrequency': 'daily',
                'trackCount': 2,
              },
            ],
          },
        );
      }
      if (options.path.contains('/api/v6/playlist/detail')) {
        return Response(
          requestOptions: options,
          statusCode: 200,
          data: {
            'code': 200,
            'playlist': {
              'id': 19723756,
              'name': 'Rising',
              'trackCount': 2,
              'tracks': [
                {
                  'id': 1,
                  'name': 'First',
                  'dt': 1000,
                  'ar': [
                    {'id': 1, 'name': 'A'},
                  ],
                  'al': {'id': 1, 'name': 'AL'},
                },
                {
                  'id': 2,
                  'name': 'Second',
                  'dt': 2000,
                  'ar': [
                    {'id': 2, 'name': 'B'},
                  ],
                  'al': {'id': 2, 'name': 'BL'},
                },
              ],
            },
          },
        );
      }
      return Response(requestOptions: options, statusCode: 404);
    });

    final platform = NeteasePlatform(api: NeteaseApi(dio: dio));
    final lists = await platform.getToplists();
    expect(lists, hasLength(1));
    expect(lists.first.id, '19723756');
    expect(lists.first.name, 'Rising');
    expect(lists.first.songCount, 2);

    final ranked = await platform.getRankedSongs('19723756', num: 2);
    expect(ranked.map((item) => item.rank), [1, 2]);
    expect(ranked.map((item) => item.song.name), ['First', 'Second']);
  });
}
