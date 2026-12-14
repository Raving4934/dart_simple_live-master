import 'package:dio/dio.dart';
import 'package:simple_live_core/simple_live_core.dart';
import 'package:simple_live_core/src/common/core_error.dart';
import 'package:simple_live_core/src/common/http_client.dart';
import 'package:test/test.dart';

void main() {
  late Dio originalDio;
  late Dio mockDio;
  late DouyinSite site;
  late List<RequestOptions> requests;
  late Map<String, Object?> body;
  var fail = false;

  setUp(() {
    originalDio = HttpClient.instance.dio;
    mockDio = Dio();
    site = DouyinSite()..headers['cookie'] = 'ttwid=fixture';
    requests = [];
    body = _sample('first');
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

  test('推荐保留整批二十个房间、字段及服务端继续采样标记', () async {
    final result = await site.getRecommendRooms();

    expect(result.items, hasLength(20));
    expect(result.hasMore, isTrue);
    final room = result.items.first;
    expect(room.roomId, 'first-0');
    expect(room.title, '直播间 first-0');
    expect(room.userName, '主播 first-0');
    expect(room.cover, 'https://example.test/first-0.jpg');
    expect(room.online, 123);
    expect(requests.single.uri.path, '/webcast/feed/');
    expect(requests.single.queryParameters, {
      'aid': '6383',
      'app_name': 'douyin_web',
      'need_map': '1',
      'is_draw': '1',
      'inner_from_drawer': '0',
      'enter_source': 'web_homepage_hot_web_live_card',
      'source_key': 'web_homepage_hot_web_live_card',
    });
  });

  test('加载更多继续采样，不伪造数值页码或游标', () async {
    await site.getRecommendRooms();
    body = _sample('next');
    final result = await site.getRecommendRooms(page: 2);

    expect(result.items, hasLength(20));
    expect(result.items.first.roomId, 'next-0');
    expect(result.hasMore, isTrue);
    expect(requests, hasLength(2));
    expect(requests[1].queryParameters, requests[0].queryParameters);
  });

  test('显式刷新重新采样，不缓存或累加上一批房间', () async {
    final first = await site.getRecommendRooms();
    body = _sample('refreshed');
    final refreshed = await site.getRecommendRooms();

    expect(requests, hasLength(2));
    expect(first.items.first.roomId, 'first-0');
    expect(refreshed.items.first.roomId, 'refreshed-0');
    expect(refreshed.items, hasLength(20));
    expect(refreshed.hasMore, isTrue);
  });

  test('非空采样的 has_more=false 原样保留', () async {
    body = _sample('last', hasMore: false);
    final last = await site.getRecommendRooms();
    expect(last.items, hasLength(20));
    expect(last.hasMore, isFalse);
  });

  test('空采样结束，网络失败仍抛错并允许刷新重试', () async {
    body = _sample('empty', count: 0, hasMore: false);
    final empty = await site.getRecommendRooms();
    expect(empty.items, isEmpty);
    expect(empty.hasMore, isFalse);

    fail = true;
    await expectLater(site.getRecommendRooms(), throwsA(isA<CoreError>()));
    fail = false;
    body = _sample('retry');
    expect((await site.getRecommendRooms()).items.first.roomId, 'retry-0');
    expect(requests, hasLength(3));
  });
}

Map<String, Object?> _sample(
  String prefix, {
  int count = 20,
  bool hasMore = true,
}) => {
  'status_code': 0,
  // 官方此入口按批采样，不传数值页码或消费 max_time。
  'extra': {'has_more': hasMore, 'offset': 0, 'max_time': 1797242269321},
  'data': List.generate(count, (index) {
    final id = '$prefix-$index';
    return {
      'data': {
        'title': '直播间 $id',
        'owner': {'web_rid': id, 'nickname': '主播 $id'},
        'cover': {
          'url_list': ['https://example.test/$id.jpg'],
        },
        'room_view_stats': {'display_value': '123'},
      },
    };
  }),
};
