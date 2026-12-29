import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tingke/models/platform_type.dart';
import 'package:tingke/platform/qq/qq_api.dart';
import 'package:tingke/platform/qq/qq_platform.dart';

Dio _dio(
  Future<Response<dynamic>> Function(RequestOptions options) handler,
) {
  final dio = Dio();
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
  test('hash33 matches the ptqrtoken algorithm', () {
    expect(QqApi.hash33(''), 0);
    expect(QqApi.hash33('a'), 97);
    expect(QqApi.hash33('ab'), 97 * 33 + 98);
  });

  test('QR creation captures qrsig and poll parses waiting status', () async {
    final dio = _dio((options) async {
      if (options.uri.host == 'xui.ptlogin2.qq.com') {
        return Response(
          requestOptions: options,
          statusCode: 200,
          headers: Headers.fromMap({
            'set-cookie': ['pt_login_sig=sig-1; Path=/'],
          }),
          data: '',
        );
      }
      if (options.uri.host == 'ssl.ptlogin2.qq.com' &&
          options.path.contains('ptqrshow')) {
        return Response(
          requestOptions: options,
          statusCode: 200,
          headers: Headers.fromMap({
            'set-cookie': ['qrsig=qr-sig-1; Path=/'],
          }),
          data: <int>[1, 2, 3],
        );
      }
      if (options.path.contains('ptqrlogin')) {
        return Response(
          requestOptions: options,
          statusCode: 200,
          data: "ptuiCB('66','0','','0','waiting', '')",
        );
      }
      return Response(requestOptions: options, statusCode: 404);
    });

    final api = QqApi(dio: dio);
    final qr = await api.createQr();
    expect(qr.qrsig, 'qr-sig-1');
    expect(qr.bytes, [1, 2, 3]);

    final poll = await api.pollQr(qr.qrsig);
    expect(poll.code, 66);
  });

  test('completeLogin follows redirects and collects music cookies', () async {
    final dio = _dio((options) async {
      if (options.uri.host == 'ptlogin2.qq.com') {
        return Response(
          requestOptions: options,
          statusCode: 302,
          headers: Headers.fromMap({
            'location': ['https://y.qq.com/portal/profile.html'],
            'set-cookie': ['p_skey=p-1; Path=/'],
          }),
          data: '',
        );
      }
      if (options.uri.host == 'y.qq.com') {
        return Response(
          requestOptions: options,
          statusCode: 200,
          headers: Headers.fromMap({
            'set-cookie': [
              'uin=o123456; Path=/',
              'qm_keyst=music-key-1; Path=/',
            ],
          }),
          data: '',
        );
      }
      return Response(requestOptions: options, statusCode: 404);
    });

    final api = QqApi(dio: dio);
    await api.completeLogin('https://ptlogin2.qq.com/check_sig?x=1');
    expect(api.uin, '123456');
    expect(api.musicKey, 'music-key-1');
    expect(api.hasMusicSession, isTrue);
  });

  test('search parses mobile item_song entries', () async {
    final dio = _dio((options) async {
      return Response(
        requestOptions: options,
        statusCode: 200,
        data: {
          'code': 0,
          'req': {
            'code': 0,
            'data': {
              'body': {
                'item_song': [
                  {
                    'mid': '001fsNdn1zuZnA',
                    'id': 8136,
                    'name': 'Song Q',
                    'interval': 320,
                    'singer': [
                      {'id': 109, 'mid': 'singer-mid', 'name': 'Singer Q'},
                    ],
                    'album': {
                      'id': 9001,
                      'mid': '004VSvF52mQoQp',
                      'name': 'Album Q',
                    },
                    'pay': {'pay_play': 1},
                  },
                ],
              },
            },
          },
        },
      );
    });

    final platform = QqPlatform(api: QqApi(dio: dio));
    final songs = await platform.search('q');
    expect(songs, hasLength(1));
    final song = songs.first;
    expect(song.id, '001fsNdn1zuZnA');
    expect(song.platform, PlatformType.qq);
    expect(song.name, 'Song Q');
    expect(song.artists.single.name, 'Singer Q');
    expect(song.album?.id, '004VSvF52mQoQp');
    expect(song.album?.name, 'Album Q');
    expect(song.duration, const Duration(seconds: 320));
    expect(song.coverUrl, contains('004VSvF52mQoQp'));
    expect(song.fee, 1);
  });

  test('song URL joins sip host and purl', () async {
    final dio = _dio((options) async {
      return Response(
        requestOptions: options,
        statusCode: 200,
        data: {
          'code': 0,
          'req': {
            'code': 0,
            'data': {
              'sip': ['https://cdn.example.test/'],
              'midurlinfo': [
                {'purl': 'vkey/song.mp3'},
              ],
            },
          },
        },
      );
    });

    final platform = QqPlatform(api: QqApi(dio: dio));
    final url = await platform.getSongUrl('001fsNdn1zuZnA');
    expect(url, 'https://cdn.example.test/vkey/song.mp3');
  });

  test('legacy chart maps rank movement and score charts', () async {
    final dio = _dio((options) async {
      if (options.path.contains('fcg_v8_toplist_cp.fcg')) {
        return Response(
          requestOptions: options,
          statusCode: 200,
          data: {
            'code': 0,
            'songlist': [
              {
                'Franking_value': '1',
                'cur_count': '2',
                'old_count': '5',
                'data': {
                  'songmid': 'mid-1',
                  'songname': 'Up Song',
                  'singer': [
                    {'mid': 's1', 'name': 'Singer 1'},
                  ],
                  'albummid': 'album-1',
                  'albumname': 'Album 1',
                  'interval': 200,
                },
              },
              {
                'Franking_value': '2',
                'cur_count': '3',
                'old_count': '0',
                'data': {
                  'songmid': 'mid-2',
                  'songname': 'New Song',
                  'singer': [
                    {'mid': 's2', 'name': 'Singer 2'},
                  ],
                  'albummid': 'album-2',
                  'albumname': 'Album 2',
                  'interval': 180,
                },
              },
            ],
          },
        );
      }
      return Response(requestOptions: options, statusCode: 404);
    });

    final platform = QqPlatform(api: QqApi(dio: dio));
    final ranked = await platform.getRankedSongs('26', num: 2);
    expect(ranked, hasLength(2));
    expect(ranked[0].rank, 2);
    expect(ranked[0].rankChange, 3);
    expect(ranked[0].isNew, isNull);
    expect(ranked[0].song.id, 'mid-1');
    expect(ranked[1].isNew, isTrue);
    expect(ranked[1].song.name, 'New Song');
  });

  test('toplist catalogue parses groups and entries', () async {
    final dio = _dio((options) async {
      return Response(
        requestOptions: options,
        statusCode: 200,
        data: {
          'code': 0,
          'req_0': {
            'code': 0,
            'data': {
              'group': [
                {
                  'groupName': 'Peak',
                  'toplist': [
                    {
                      'topId': 26,
                      'title': 'Hot',
                      'frontPicUrl': 'https://example.test/hot.jpg',
                      'updateTips': 'daily',
                      'totalNum': 300,
                      'period': '2026-10-06',
                    },
                  ],
                },
              ],
            },
          },
        },
      );
    });

    final platform = QqPlatform(api: QqApi(dio: dio));
    final lists = await platform.getToplists();
    expect(lists, hasLength(1));
    expect(lists.first.id, '26');
    expect(lists.first.name, 'Hot');
    expect(lists.first.groupName, 'Peak');
    expect(lists.first.songCount, 300);
    expect(lists.first.period, '2026-10-06');
  });

  test('lyrics bundle maps lyric, translation and romaji', () async {
    final dio = _dio((options) async {
      return Response(
        requestOptions: options,
        statusCode: 200,
        data: {
          'retcode': 0,
          'lyric': '[00:01.00]line',
          'trans': '[00:01.00]translation',
          'roma': '[00:01.00]romaji',
        },
      );
    });

    final platform = QqPlatform(api: QqApi(dio: dio));
    final bundle = await platform.getLyricsBundle('mid-1');
    expect(bundle, isNotNull);
    expect(bundle!.lrc, '[00:01.00]line');
    expect(bundle.translation, '[00:01.00]translation');
    expect(bundle.romaji, '[00:01.00]romaji');
  });
}
