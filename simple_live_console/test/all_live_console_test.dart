import 'dart:async';
import 'dart:io';

import 'package:simple_live_core/simple_live_core.dart';
import 'package:test/test.dart';

import '../bin/simple_live_console.dart' as console;

void main() {
  late _Site site;
  late List<String> output;
  late int resolves;
  late int reads;
  String? input;

  setUp(() {
    site = _Site();
    output = [];
    resolves = 0;
    reads = 0;
    input = '1';
  });

  Future<int> run(List<String> args) => console.runConsole(
    args,
    readLine: () {
      reads++;
      return input;
    },
    writeLine: output.add,
    resolveRoom: (url) {
      resolves++;
      expect(url, _url);
      return (site, '123');
    },
  );

  for (final arguments in <List<String>>[
    [],
    ['-h'],
    ['h'],
    ['-H'],
    ['--h'],
    ['-h', _url],
  ]) {
    test('帮助${argsLabel(arguments)}直接返回，不解析站点或读取输入', () async {
      expect(await run(arguments), 0);
      expect(output, _help);
      expect(resolves, 0);
      expect(reads, 0);
    });
  }

  for (final entry in <(List<String>, String)>[
    (['-x'], '未知指令:x'),
    (['-x', _url], '未知指令:x'),
    (['-i'], '错误的参数'),
    (['-d'], '错误的参数'),
    (['-i', ''], '[URL]不能为空'),
    (['-d', ''], '[URL]不能为空'),
  ]) {
    test('参数${entry.$1}有明确的错误出口', () async {
      expect(await run(entry.$1), 64);
      expect(output, [entry.$2, ..._help]);
      expect(resolves, 0);
      expect(reads, 0);
    });
  }

  for (final selection in [1, 2]) {
    test('选择$selection保留-i正常输出，并在1..N内选择准确清晰度', () async {
      input = '$selection';
      expect(await run(['-i', _url]), 0);
      expect(site.requestedId, '123');
      expect(
        site.selectedQualities.single,
        same(site.qualities[selection - 1]),
      );
      expect(output, [
        ..._roomInfo,
        '人气值：12',
        '状态：直播中',
        '可用清晰度：',
        '【1】原画',
        '【2】高清',
        '请输入【】内数字，获取对应清晰度的直链',
        '正在获取直链...',
        '线路1:\r\nhttps://cdn.example.test/one.flv',
        '线路2:\r\nhttps://cdn.example.test/two.flv',
      ]);
      expect(reads, 1);
    });
  }

  for (final selection in [
    null,
    '',
    '0',
    '-1',
    '3',
    'abc',
    '1.5',
    '99999999999999999999999',
  ]) {
    test('输入$selection在索引前拒绝，不读取任何播放URL', () async {
      input = selection;
      expect(await run(['-i', _url]), 64);
      expect(output.last, '清晰度编号必须在 1..2 范围内');
      expect(output, isNot(contains('正在获取直链...')));
      expect(site.selectedQualities, isEmpty);
      expect(reads, 1);
    });
  }

  test('空清晰度不提示输入且不索引，返回明确错误', () async {
    site.qualities = [];
    expect(await run(['-i', _url]), 1);
    expect(output.last, '无法读取播放清晰度');
    expect(reads, 0);
    expect(site.selectedQualities, isEmpty);
  });

  test('空播放地址返回明确错误', () async {
    site.playUrls = LivePlayUrl(urls: []);
    expect(await run(['-i', _url]), 1);
    expect(output.last, '无法读取播放地址');
    expect(site.selectedQualities, hasLength(1));
  });

  test('未开播信息仍完整输出，不读取清晰度或等待输入', () async {
    site.detail = site.detail.copyWith(status: false);
    expect(await run(['-i', _url]), 0);
    expect(output, [..._roomInfo, '人气值：12', '状态：未开播']);
    expect(site.qualityCalls, 0);
    expect(reads, 0);
  });

  test('-d保留房间、聊天、人气、关闭事件输出，启动后继续接收消息', () async {
    expect(await run(['-d', _url]), 0);
    expect(site.danmaku.startData, same(site.detail.danmakuData));
    site.danmaku.onMessage!(_message(LiveMessageType.chat, text: '你好'));
    site.danmaku.onMessage!(_message(LiveMessageType.online, data: 99));
    site.danmaku.onMessage!(_message(LiveMessageType.gift, text: '礼物'));
    site.danmaku.onClose!('连接已关闭');
    expect(output, [
      ..._roomInfo,
      '状态：直播中',
      '【开始获取弹幕】',
      '观众：你好',
      '-----人气值：99-----',
      '连接已关闭',
    ]);
    expect(site.qualityCalls, 0);
    expect(reads, 0);
    expect(site.danmaku.stopCalls, 0);
  });

  test('-d保留未开播时也可以连接弹幕的行为', () async {
    site.detail = site.detail.copyWith(status: false);
    expect(await run(['-d', _url]), 0);
    expect(site.danmaku.starts, 1);
    expect(output, contains('状态：未开播'));
  });

  test('-d命令等待异步start完成，不遗留未等待的错误', () async {
    site.danmaku.gate = Completer<void>();
    var completed = false;
    final result = run(['-d', _url]).then((value) {
      completed = true;
      return value;
    });
    await site.danmaku.started.future;
    expect(completed, isFalse);
    site.danmaku.gate!.completeError(StateError('启动失败'));
    expect(await result, 1);
    expect(output.last, '错误：Bad state: 启动失败');
  });

  for (final stage in ['detail', 'quality', 'urls']) {
    test('$stage异步请求错误返回非零退出码与原因', () async {
      site.failureStage = stage;
      expect(await run(['-i', _url]), 1);
      expect(output.last, '错误：Bad state: $stage请求失败');
    });
  }

  for (final entry in <(String, String, String)>[
    ('https://live.bilibili.com/123?from=share', 'bilibili', '123'),
    ('https://www.huya.com/abc_123', 'huya', 'abc_123'),
    ('https://www.douyu.com/123', 'douyu', '123'),
    ('https://live.douyin.com/123', 'douyin', '123'),
  ]) {
    test('URL解析保留${entry.$2}房间和站点', () {
      final (platform, id) = console.parseUrl(entry.$1);
      expect(platform.id, entry.$2);
      expect(id, entry.$3);
    });
  }

  for (final url in [
    'https://unknown.example.test/123',
    'https://live.bilibili.com/',
    '',
  ]) {
    test('不支持或缺少房间的URL有明确解析错误：$url', () async {
      expect(
        await console.runConsole(['-i', url], writeLine: output.add),
        url.isEmpty ? 64 : 1,
      );
      expect(output.join('\n'), contains(url.isEmpty ? '[URL]不能为空' : '链接解析失败'));
    });
  }

  test('main把帮助和参数错误的实际退出码传给进程', () async {
    final originalExitCode = exitCode;
    final originalLogging = CoreLog.enableLog;
    try {
      await runZoned(
        () async {
          await console.main(['-h']);
          expect(exitCode, 0);
          expect(output, _help);
          output.clear();
          await console.main(['-i']);
          expect(exitCode, 64);
          expect(output, ['错误的参数', ..._help]);
        },
        zoneSpecification: ZoneSpecification(
          print: (self, parent, zone, line) => output.add(line),
        ),
      );
    } finally {
      exitCode = originalExitCode;
      CoreLog.enableLog = originalLogging;
    }
  });
}

String argsLabel(List<String> args) => args.isEmpty ? '无参数' : args.join(' ');

class _Site extends LiveSite {
  _Site() {
    name = '测试直播';
  }

  LiveRoomDetail detail = LiveRoomDetail(
    roomId: '123',
    title: '直播间',
    cover: '',
    userName: '主播',
    userAvatar: '',
    online: 12,
    status: true,
    url: _url,
    danmakuData: {'room': '123'},
  );
  List<LivePlayQuality> qualities = [
    LivePlayQuality(quality: '原画', data: 10000),
    LivePlayQuality(quality: '高清', data: 400),
  ];
  LivePlayUrl playUrls = LivePlayUrl(
    urls: [
      'https://cdn.example.test/one.flv',
      'https://cdn.example.test/two.flv',
    ],
  );
  final danmaku = _Danmaku();
  String? requestedId;
  String? failureStage;
  var qualityCalls = 0;
  final selectedQualities = <LivePlayQuality>[];

  @override
  Future<LiveRoomDetail> getRoomDetail({required String roomId}) async {
    requestedId = roomId;
    if (failureStage == 'detail') throw StateError('detail请求失败');
    return detail;
  }

  @override
  Future<List<LivePlayQuality>> getPlayQualites({
    required LiveRoomDetail detail,
  }) async {
    qualityCalls++;
    expect(detail, same(this.detail));
    if (failureStage == 'quality') throw StateError('quality请求失败');
    return qualities;
  }

  @override
  Future<LivePlayUrl> getPlayUrls({
    required LiveRoomDetail detail,
    required LivePlayQuality quality,
  }) async {
    selectedQualities.add(quality);
    expect(detail, same(this.detail));
    if (failureStage == 'urls') throw StateError('urls请求失败');
    return playUrls;
  }

  @override
  LiveDanmaku getDanmaku() => danmaku;
}

class _Danmaku extends LiveDanmaku {
  final started = Completer<void>();
  Completer<void>? gate;
  Object? startData;
  var starts = 0;
  var stopCalls = 0;

  @override
  Future<void> start(dynamic args) async {
    starts++;
    startData = args;
    started.complete();
    await gate?.future;
  }

  @override
  Future<void> stop() async {
    stopCalls++;
  }
}

LiveMessage _message(LiveMessageType type, {String text = '', Object? data}) =>
    LiveMessage(
      type: type,
      userName: '观众',
      message: text,
      data: data,
      color: LiveMessageColor.white,
    );

const _url = 'https://live.bilibili.com/123';
const _help = ['-i [URL] ：获取直播间信息及播放直链', '-d [URL] ：持续输出直播间弹幕'];
const _roomInfo = ['来源：测试直播', '房间号：123', '房间标题：直播间', '直播用户：主播'];
