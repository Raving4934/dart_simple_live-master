import 'package:dio/dio.dart';
import 'package:simple_live_core/simple_live_core.dart';
import 'package:simple_live_core/src/common/core_error.dart';
import 'package:simple_live_core/src/common/http_client.dart';
import 'package:test/test.dart';

LiveSubCategory _category({String parentId = '2', String id = '0'}) =>
    LiveSubCategory(id: id, name: '全部网游', parentId: parentId);

class _CategorySite extends BiliBiliSite {
  int accessIdCalls = 0;
  int signCalls = 0;

  @override
  Future<Map<String, String>> getHeader() async => {
        'referer': BiliBiliSite.kDefaultReferer,
        'cookie': 'test-cookie',
      };

  @override
  Future<String> getAccessId() async {
    accessIdCalls++;
    return 'test-access';
  }

  @override
  Future<Map<String, String>> getWbiSign(String url) async {
    signCalls++;
    return Uri.parse(url).queryParameters;
  }
}

Map<String, Object?> _room(Object? id) => {
      'roomid': id,
      'title': '测试直播',
      'uname': '测试主播',
      'cover': 'https://i0.hdslb.com/bfs/live/test.jpg',
      'online': '123',
    };

Map<String, Object?> _response({int length = 30, Object? count = 61}) => {
      'code': 0,
      'message': 'success',
      'data': {
        'count': count,
        'list': List.generate(length, (i) => _room(i + 1)),
        'banner': [],
        'tags': [],
        'new_tags': [],
      },
    };

void main() {
  late Dio originalDio;
  late Dio mockDio;
  late _CategorySite site;
  late List<RequestOptions> requests;
  Object? body;
  DioExceptionType? failure;

  setUp(() {
    originalDio = HttpClient.instance.dio;
    mockDio = Dio();
    requests = [];
    body = _response();
    failure = null;
    mockDio.interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
      requests.add(options);
      if (failure != null) {
        handler.reject(DioException(requestOptions: options, type: failure!));
      } else {
        handler.resolve(Response<Object?>(
            requestOptions: options, statusCode: 200, data: body));
      }
    }));
    HttpClient.instance.dio = mockDio;
    site = _CategorySite();
  });
  tearDown(() {
    HttpClient.instance.dio = originalDio;
    mockDio.close(force: true);
  });

  for (final (parent, area) in [('2', '0'), ('2', '86'), ('3', '0')]) {
    test('分类 $parent/$area 使用真正按分类筛选的接口且保留页码', () async {
      final result = await site
          .getCategoryRooms(_category(parentId: parent, id: area), page: 2);
      expect(requests, hasLength(1));
      final request = requests.single;
      expect(request.uri.scheme, 'https');
      expect(request.uri.host, 'api.live.bilibili.com');
      expect(request.uri.path, '/room/v3/area/getRoomList');
      expect(
          request.uri.queryParameters, containsPair('parent_area_id', parent));
      expect(request.uri.queryParameters, containsPair('area_id', area));
      expect(request.uri.queryParameters, containsPair('page', '2'));
      expect(request.uri.queryParameters, containsPair('page_size', '30'));
      expect(request.uri.queryParameters, containsPair('sort_type', 'online'));
      expect(request.headers['referer'], BiliBiliSite.kDefaultReferer);
      expect(request.headers['cookie'], 'test-cookie');
      expect(site.accessIdCalls, 0);
      expect(site.signCalls, 0);
      expect(result.items, hasLength(30));
      expect(result.hasMore, isTrue);
      expect(result.items.first.roomId, '1');
      expect(result.items.first.title, '测试直播');
      expect(result.items.first.userName, '测试主播');
      expect(result.items.first.cover,
          'https://i0.hdslb.com/bfs/live/test.jpg@400w.jpg');
      expect(result.items.first.online, 123);
    });
  }

  for (final (page, length, count, hasMore) in [
    (1, 30, 30, false),
    (1, 30, 31, true),
    (2, 30, 60, false),
    (2, 30, 61, true),
    (3, 1, 61, false),
    (1, 0, 0, false),
    (3, 0, 100, false),
  ]) {
    test('无has_more的v3响应按count分页：$page/$length/$count', () async {
      body = _response(length: length, count: count);
      final result = await site.getCategoryRooms(_category(), page: page);
      expect(result.items, hasLength(length));
      expect(result.hasMore, hasMore);
    });
  }

  test('可兼容数字字符串count，缺少count时仅满页继续', () async {
    body = _response(count: '31');
    expect((await site.getCategoryRooms(_category())).hasMore, isTrue);
    body = _response(count: null);
    expect((await site.getCategoryRooms(_category())).hasMore, isTrue);
    body = _response(length: 1, count: null);
    expect((await site.getCategoryRooms(_category())).hasMore, isFalse);
  });

  for (final code in [-352, -412, -101]) {
    test('业务错误$code及null data转为可读错误而非空列表或NoSuchMethod', () async {
      body = {'code': code, 'message': '$code', 'data': null};
      await expectLater(
          site.getCategoryRooms(_category()),
          throwsA(isA<CoreError>()
              .having((e) => e.toString(), 'message', contains('哔哩哔哩'))
              .having((e) => e.toString(), 'code', contains('$code'))
              .having((e) => e.toString(), 'retry', contains('重试'))));
      expect(requests, hasLength(1));
    });
  }

  final malformed = <Object?>[
    null,
    [],
    'not json',
    {'data': null},
    {'code': 0, 'data': null},
    {'code': 0, 'data': []},
    {
      'code': 0,
      'data': {'count': 0}
    },
    {
      'code': 0,
      'data': {'list': {}}
    },
    {
      'code': 0,
      'data': {'list': [], 'count': -1}
    },
    {
      'code': 0,
      'data': {'list': [], 'count': 'invalid'}
    },
  ];
  for (var i = 0; i < malformed.length; i++) {
    test('异常响应形状$i不能崩溃或伪装成暂无直播', () async {
      body = malformed[i];
      await expectLater(
          site.getCategoryRooms(_category()),
          throwsA(isA<CoreError>()
              .having((e) => e.toString(), 'message', contains('数据异常'))));
    });
  }

  test('跳过损坏房间但不生成null房间ID或null图片地址', () async {
    body = {
      'code': 0,
      'data': {
        'count': 40,
        'list': [
          null,
          'bad row',
          _room(null),
          _room(-1),
          _room('9')
            ..['title'] = null
            ..['cover'] = null
            ..['uname'] = null
            ..['online'] = 'invalid',
        ]
      }
    };
    final result = await site.getCategoryRooms(_category());
    expect(result.items, hasLength(1));
    expect(result.items.single.roomId, '9');
    expect(result.items.single.title, '');
    expect(result.items.single.userName, '');
    expect(result.items.single.cover, '');
    expect(result.items.single.online, 0);
    expect(result.hasMore, isTrue);
  });

  test('非空响应全部损坏时明确报错，不能误显示空分类', () async {
    body = {
      'code': 0,
      'data': {
        'count': 2,
        'list': [null, _room(null)]
      }
    };
    await expectLater(
        site.getCategoryRooms(_category()),
        throwsA(isA<CoreError>()
            .having((e) => e.toString(), 'message', contains('数据异常'))));
  });

  test('网络失败仍可重试，重试成功后正常返回分类', () async {
    failure = DioExceptionType.connectionTimeout;
    await expectLater(
        site.getCategoryRooms(_category()), throwsA(isA<CoreError>()));
    failure = null;
    expect((await site.getCategoryRooms(_category())).items, hasLength(30));
    expect(requests, hasLength(2));
  });

  test('非法页码在请求前拒绝', () async {
    await expectLater(
        site.getCategoryRooms(_category(), page: 0), throwsArgumentError);
    expect(requests, isEmpty);
  });
}
