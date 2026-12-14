import 'package:dio/dio.dart';
import 'package:simple_live_core/simple_live_core.dart';
import 'package:simple_live_core/src/common/core_error.dart';
import 'package:simple_live_core/src/common/http_client.dart';
import 'package:test/test.dart';

void main() {
  late Dio originalDio;
  late Dio mockDio;
  late _PlaySite site;
  late List<RequestOptions> requests;
  Object? body;
  var fail = false;
  final quality = LivePlayQuality(quality: '原画', data: 10000);

  setUp(() {
    originalDio = HttpClient.instance.dio;
    mockDio = Dio();
    site = _PlaySite();
    requests = [];
    body = _response(_playInfo());
    fail = false;
    mockDio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (request, handler) {
          requests.add(request);
          if (fail) {
            handler.reject(
              DioException(
                requestOptions: request,
                type: DioExceptionType.connectionTimeout,
              ),
            );
          } else {
            handler.resolve(
              Response<Object?>(
                requestOptions: request,
                statusCode: 200,
                data: body,
              ),
            );
          }
        },
      ),
    );
    HttpClient.instance.dio = mockDio;
  });

  tearDown(() {
    HttpClient.instance.dio = originalDio;
    mockDio.close(force: true);
  });

  for (final status in [true, false]) {
    test('正常清晰度保留顺序、数据与请求参数，不依赖过期详情状态$status', () async {
      final result = await site.getPlayQualites(
        detail: _detail(status: status),
      );
      expect(result.map((item) => item.quality), ['原画', '蓝光', '未知清晰度']);
      expect(result.map((item) => item.data), [10000, 400, 250]);
      expect(result.map((item) => item.sort), everyElement(0));
      expect(
        requests.single.uri.path,
        '/xlive/web-room/v2/index/getRoomPlayInfo',
      );
      expect(requests.single.queryParameters, {
        'room_id': '123',
        'protocol': '0,1',
        'format': '0,1,2',
        'codec': '0,1',
        'platform': 'web',
      });
      expect(requests.single.headers['cookie'], 'fixture');
    });
  }

  test('正常播放地址保留所有流、格式、codec、线路顺序及播放headers', () async {
    final result = await site.getPlayUrls(detail: _detail(), quality: quality);
    expect(result.urls, [
      'https://cdn-a.example.test/live/a.flv?from=1',
      'https://cdn-b.example.test/live/b.m3u8?from=3',
      'https://mcdn-b.example.test/live/c.flv?from=4',
      'https://mcdn-a.example.test/live/a.flv?from=2',
    ]);
    expect(result.headers, _playHeaders);
    expect(requests.single.queryParameters, {
      'room_id': '123',
      'protocol': '0,1',
      'format': '0,2',
      'codec': '0',
      'platform': 'web',
      'qn': 10000,
    });
    expect(requests.single.headers['cookie'], 'fixture');
  });

  final emptyResponses = <String, Object?>{
    '离线playurl_info': {
      'code': 0,
      'data': {'live_status': 0, 'playurl_info': null},
    },
    '空data': {'code': 0, 'data': null},
    '空playurl': _response(null),
    '缺少stream': _response({'g_qn_desc': []}),
    '空stream': _response({'g_qn_desc': [], 'stream': []}),
    '空format': _response({
      'g_qn_desc': [],
      'stream': [
        {'format': []},
      ],
    }),
    '空codec': _response({
      'g_qn_desc': [],
      'stream': [
        {
          'format': [
            {'codec': []},
          ],
        },
      ],
    }),
    '空清晰度和线路': _response({
      'g_qn_desc': [],
      'stream': [
        {
          'format': [
            {
              'codec': [
                {'accept_qn': [], 'base_url': '', 'url_info': []},
              ],
            },
          ],
        },
      ],
    }),
  };
  for (final entry in emptyResponses.entries) {
    test('${entry.key}返回空清晰度，不发生空解引用或越界', () async {
      body = entry.value;
      expect(await site.getPlayQualites(detail: _detail()), isEmpty);
      expect(requests, hasLength(1));
    });

    test('${entry.key}返回空播放地址，并保留播放headers', () async {
      body = entry.value;
      final result = await site.getPlayUrls(
        detail: _detail(),
        quality: quality,
      );
      expect(result.urls, isEmpty);
      expect(result.headers, _playHeaders);
      expect(requests, hasLength(1));
    });
  }

  test('空的前置stream不遮蔽后续可用codec', () async {
    final playInfo = _playInfo();
    playInfo['stream'] = [
      {'format': []},
      ...(playInfo['stream'] as List),
    ];
    body = _response(playInfo);
    final result = await site.getPlayQualites(detail: _detail());
    expect(result.map((item) => item.data), [10000, 400, 250]);
  });

  for (final code in [-352, -400]) {
    test('业务错误$code继续抛错，不能伪装成空播放结果', () async {
      body = {'code': code, 'message': 'play info unavailable', 'data': null};
      await expectLater(
        site.getPlayQualites(detail: _detail()),
        throwsA(isA<CoreError>()),
      );
      await expectLater(
        site.getPlayUrls(detail: _detail(), quality: quality),
        throwsA(isA<CoreError>()),
      );
    });
  }

  test('网络错误仍可重试，未新增空结果缓存或吞错', () async {
    fail = true;
    await expectLater(
      site.getPlayQualites(detail: _detail()),
      throwsA(isA<CoreError>()),
    );
    await expectLater(
      site.getPlayUrls(detail: _detail(), quality: quality),
      throwsA(isA<CoreError>()),
    );
    fail = false;
    expect(await site.getPlayQualites(detail: _detail()), hasLength(3));
    expect(
      (await site.getPlayUrls(detail: _detail(), quality: quality)).urls,
      hasLength(4),
    );
  });

  test('非空畸形playurl不是成功的空播放结果', () async {
    body = _response('malformed');
    await expectLater(
      site.getPlayQualites(detail: _detail()),
      throwsA(isA<Error>()),
    );
    await expectLater(
      site.getPlayUrls(detail: _detail(), quality: quality),
      throwsA(isA<Error>()),
    );
  });
}

class _PlaySite extends BiliBiliSite {
  @override
  Future<Map<String, String>> getHeader() async => {
    'referer': BiliBiliSite.kDefaultReferer,
    'cookie': 'fixture',
  };
}

LiveRoomDetail _detail({bool status = true}) => LiveRoomDetail(
  roomId: '123',
  title: '直播间',
  cover: '',
  userName: '主播',
  userAvatar: '',
  online: 0,
  status: status,
  url: 'https://live.bilibili.com/123',
);

Map<String, Object?> _response(Object? playInfo) => {
  'code': 0,
  'data': {
    'live_status': 1,
    'playurl_info': {'playurl': playInfo},
  },
};

Map<String, Object?> _playInfo() => {
  'g_qn_desc': [
    {'qn': 10000, 'desc': '原画'},
    {'qn': '400', 'desc': '蓝光'},
  ],
  'stream': [
    {
      'format': [
        {
          'codec': [
            _codec('/live/a.flv', [
              {'host': 'https://cdn-a.example.test', 'extra': '?from=1'},
              {'host': 'https://mcdn-a.example.test', 'extra': '?from=2'},
            ]),
            _codec('/live/b.m3u8', [
              {'host': 'https://cdn-b.example.test', 'extra': '?from=3'},
            ]),
          ],
        },
      ],
    },
    {
      'format': [
        {
          'codec': [
            _codec('/live/c.flv', [
              {'host': 'https://mcdn-b.example.test', 'extra': '?from=4'},
            ]),
          ],
        },
      ],
    },
  ],
};

Map<String, Object?> _codec(String path, List<Map<String, String>> urls) => {
  'accept_qn': [10000, 400, 250],
  'base_url': path,
  'url_info': urls,
};

const _playHeaders = {
  'referer': 'https://live.bilibili.com',
  'user-agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/115.0.0.0 Safari/537.36 Edg/115.0.1901.188',
};
