import 'dart:async';

import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:simple_live_core/simple_live_core.dart';
import 'package:simple_live_core/src/common/http_client.dart';
import 'package:test/test.dart';

void main() {
  late Dio originalDio;
  late bool originalLogging;
  late Dio mockDio;
  late DouyinSite site;
  late List<_HeadRequest> requests;

  setUp(() {
    originalDio = HttpClient.instance.dio;
    originalLogging = CoreLog.enableLog;
    CoreLog.enableLog = false;
    requests = [];
    mockDio = _HeadDio(requests);
    site = DouyinSite();
    HttpClient.instance.dio = mockDio;
  });

  tearDown(() {
    for (final request in requests.where((request) => !request.completed)) {
      request.reply();
    }
    HttpClient.instance.dio = originalDio;
    CoreLog.enableLog = originalLogging;
    mockDio.close(force: true);
  });

  test('四个并发首次请求复用一个HEAD并保留原cookie和默认headers', () async {
    site.cookie = 'session=kept';
    final pending = List.generate(4, (_) => site.getRequestHeaders());
    await _flush();
    for (final request in requests) {
      request.reply(['other=ignored; Path=/', 'ttwid=shared; Path=/']);
    }
    final headers = await Future.wait(pending);

    expect(requests, hasLength(1));
    expect(requests.single.options.method, 'HEAD');
    expect(requests.single.options.headers['cookie'], 'session=kept');
    for (final result in headers) {
      expect(result['cookie'], 'ttwid=shared; session=kept');
      expect(result['Authority'], DouyinSite.kDefaultAuthority);
      expect(result['Referer'], DouyinSite.kDefaultReferer);
      expect(result['User-Agent'], isNotEmpty);
    }
  });

  test('已有ttwid不再HEAD，返回headers快照不能修改站点凭据', () async {
    site.cookie = 'session=A; ttwid=existing';
    final first = await site.getRequestHeaders();
    first['cookie'] = 'ttwid=changed';
    first['Referer'] = 'changed';
    final second = await site.getRequestHeaders();

    expect(requests, isEmpty);
    expect(second['cookie'], 'session=A; ttwid=existing');
    expect(second['Referer'], DouyinSite.kDefaultReferer);
    expect(second, isNot(same(first)));
  });

  test('cookie值里的ttwid字样不能冒充有效ttwid cookie', () async {
    site.cookie = 'note=ttwid; session=A';
    final pending = site.getRequestHeaders();
    await _flush();
    for (final request in requests) {
      request.reply(['ttwid=real; Path=/']);
    }
    final result = await pending;

    expect(requests, hasLength(1));
    expect(result['cookie'], 'ttwid=real; note=ttwid; session=A');
  });

  test('共享HEAD失败保留回退headers，下一轮并发可重新初始化', () async {
    site.cookie = 'session=A';
    final failed = List.generate(3, (_) => site.getRequestHeaders());
    await _flush();
    for (final request in requests) {
      request.fail();
    }
    final fallback = await Future.wait(failed);
    expect(
      fallback.map((headers) => headers['cookie']),
      everyElement('session=A'),
    );

    final retry = List.generate(3, (_) => site.getRequestHeaders());
    await _flush();
    for (final request in requests.where((request) => !request.completed)) {
      request.reply(['ttwid=retry; Path=/']);
    }
    final results = await Future.wait(retry);

    expect(requests, hasLength(2));
    expect(
      results.map((headers) => headers['cookie']),
      everyElement('ttwid=retry; session=A'),
    );
  });

  test('HEAD未返回ttwid时不缓存成功，不能把其它cookie当作ttwid', () async {
    site.cookie = 'session=A';
    final first = site.getRequestHeaders();
    await _flush();
    requests.single.reply(['not_ttwid=other; Path=/']);
    final incomplete = await first;
    final incompleteCookie = incomplete['cookie'];

    final retry = site.getRequestHeaders();
    await _flush();
    for (final request in requests.where((request) => !request.completed)) {
      request.reply(['ttwid=retry; Path=/']);
    }
    final result = await retry;

    expect(incompleteCookie, 'session=A');
    expect(requests, hasLength(2));
    expect(result['cookie'], 'ttwid=retry; session=A');
  });

  for (final failOld in [false, true]) {
    test('换cookie后旧HEAD结束不覆盖凭据或清掉新在途任务（fail=$failOld）', () async {
      site.cookie = 'session=A';
      final old = site.getRequestHeaders();
      await _flush();
      site.cookie = 'session=B';
      final current = site.getRequestHeaders();
      await _flush();
      if (failOld) {
        requests.first.fail();
      } else {
        requests.first.reply(['ttwid=old; Path=/']);
      }
      final oldResultCookie = (await old)['cookie'];
      final joined = site.getRequestHeaders();
      await _flush();
      for (final request in requests.where((request) => !request.completed)) {
        request.reply(['ttwid=current; Path=/']);
      }
      final results = await Future.wait([current, joined]);

      expect(oldResultCookie, 'session=B');
      expect(requests, hasLength(2));
      expect(
        results.map((headers) => headers['cookie']),
        everyElement('ttwid=current; session=B'),
      );
      expect(site.cookie, 'ttwid=current; session=B');
    });
  }

  test('登出后迟到HEAD不能恢复旧凭据，匿名请求可重新初始化', () async {
    site.cookie = 'session=A';
    final old = site.getRequestHeaders();
    await _flush();
    site.cookie = '';
    requests.single.reply(['ttwid=old; Path=/']);
    final oldResultCookie = (await old)['cookie'];
    final anonymous = site.getRequestHeaders();
    await _flush();
    for (final request in requests.where((request) => !request.completed)) {
      request.reply(['ttwid=anonymous; Path=/']);
    }
    final result = await anonymous;

    expect(oldResultCookie, isNull);
    expect(requests, hasLength(2));
    expect(requests.last.options.headers.containsKey('cookie'), isFalse);
    expect(result['cookie'], 'ttwid=anonymous; ');
  });

  test('A到B再到A仍隔离旧HEAD，不能仅比较cookie字符串', () async {
    site.cookie = 'session=A';
    final old = site.getRequestHeaders();
    await _flush();
    site.cookie = 'session=B';
    site.cookie = 'session=A';
    final current = site.getRequestHeaders();
    await _flush();
    requests.first.reply(['ttwid=old-A; Path=/']);
    final oldResultCookie = (await old)['cookie'];
    final joined = site.getRequestHeaders();
    await _flush();
    for (final request in requests.where((request) => !request.completed)) {
      request.reply(['ttwid=new-A; Path=/']);
    }
    await Future.wait([current, joined]);

    expect(oldResultCookie, 'session=A');
    expect(requests, hasLength(2));
    expect(site.cookie, 'ttwid=new-A; session=A');
  });

  test('新HEAD先完成后，旧HEAD最后返回也不能覆盖新凭据', () async {
    site.cookie = 'session=A';
    final old = site.getRequestHeaders();
    await _flush();
    site.cookie = 'session=B';
    final current = site.getRequestHeaders();
    await _flush();
    requests.last.reply(['ttwid=current; Path=/']);
    final currentCookie = (await current)['cookie'];
    requests.first.reply(['ttwid=old; Path=/']);
    final oldResult = await old;

    expect(currentCookie, 'ttwid=current; session=B');
    expect(oldResult['cookie'], currentCookie);
    expect(site.cookie, currentCookie);
  });

  test('新cookie自带ttwid时立即可用，不等待旧HEAD或重发初始化', () async {
    site.cookie = 'session=A';
    final old = site.getRequestHeaders();
    await _flush();
    site.cookie = 'session=B; ttwid=existing';
    final current = await site.getRequestHeaders();
    final currentCookie = current['cookie'];
    requests.single.reply(['ttwid=old; Path=/']);
    await old;

    expect(requests, hasLength(1));
    expect(currentCookie, 'session=B; ttwid=existing');
    expect(site.cookie, currentCookie);
  });
}

Future<void> _flush() => Future<void>.delayed(Duration.zero);

class _HeadDio extends DioForNative {
  _HeadDio(this.requests);

  final List<_HeadRequest> requests;

  @override
  Future<Response<T>> head<T>(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
    Options? options,
    CancelToken? cancelToken,
  }) {
    final request = _HeadRequest(
      RequestOptions(
        method: 'HEAD',
        path: path,
        headers: Map.of(options?.headers ?? {}),
        queryParameters: queryParameters,
      ),
    );
    requests.add(request);
    return request.completion.future.then(
      (headers) => Response<T>(
        requestOptions: request.options,
        statusCode: 200,
        headers: headers,
      ),
    );
  }
}

class _HeadRequest {
  _HeadRequest(this.options);

  final RequestOptions options;
  final completion = Completer<Headers>();
  bool completed = false;

  void reply([List<String> cookies = const []]) {
    completed = true;
    completion.complete(Headers.fromMap({'set-cookie': cookies}));
  }

  void fail() {
    completed = true;
    completion.completeError(
      DioException(
        requestOptions: options,
        type: DioExceptionType.connectionTimeout,
      ),
    );
  }
}
