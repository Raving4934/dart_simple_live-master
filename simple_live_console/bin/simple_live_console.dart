import 'dart:io';

import 'package:simple_live_core/simple_live_core.dart';

Future<void> main(List<String> arguments) async {
  CoreLog.enableLog = false;
  exitCode = await runConsole(arguments);
}

const _help = ['-i [URL] ：获取直播间信息及播放直链', '-d [URL] ：持续输出直播间弹幕'];

Future<int> runConsole(
  List<String> arguments, {
  String? Function()? readLine,
  void Function(String) writeLine = print,
  (LiveSite, String) Function(String) resolveRoom = parseUrl,
}) async {
  final action = arguments.isEmpty
      ? 'h'
      : arguments.first.toLowerCase().replaceAll('-', '');
  if (action == 'h') {
    _help.forEach(writeLine);
    return 0;
  }
  if (action != 'i' && action != 'd') {
    writeLine('未知指令:$action');
    _help.forEach(writeLine);
    return 64;
  }
  if (arguments.length < 2 || arguments[1].isEmpty) {
    writeLine(arguments.length < 2 ? '错误的参数' : '[URL]不能为空');
    _help.forEach(writeLine);
    return 64;
  }

  try {
    final (site, id) = resolveRoom(arguments[1]);
    final detail = await site.getRoomDetail(roomId: id);
    writeLine('来源：${site.name}');
    writeLine('房间号：${detail.roomId}');
    writeLine('房间标题：${detail.title}');
    writeLine('直播用户：${detail.userName}');
    if (action == 'i') writeLine('人气值：${detail.online}');
    writeLine('状态：${detail.status ? "直播中" : "未开播"}');
    if (action == 'd') {
      final danmaku = site.getDanmaku();
      danmaku.onMessage = (message) {
        if (message.type == LiveMessageType.online) {
          writeLine('-----人气值：${message.data}-----');
        } else if (message.type == LiveMessageType.chat) {
          writeLine('${message.userName}：${message.message}');
        }
      };
      danmaku.onClose = writeLine;
      writeLine('【开始获取弹幕】');
      await danmaku.start(detail.danmakuData);
      return 0;
    }
    if (!detail.status) return 0;
    writeLine('可用清晰度：');
    final qualities = await site.getPlayQualites(detail: detail);
    if (qualities.isEmpty) {
      writeLine('无法读取播放清晰度');
      return 1;
    }
    for (var i = 0; i < qualities.length; i++) {
      writeLine('【${i + 1}】${qualities[i].quality}');
    }
    writeLine('请输入【】内数字，获取对应清晰度的直链');
    final index = int.tryParse((readLine ?? stdin.readLineSync)() ?? '') ?? 0;
    if (index < 1 || index > qualities.length) {
      writeLine('清晰度编号必须在 1..${qualities.length} 范围内');
      return 64;
    }
    writeLine('正在获取直链...');
    final url = await site.getPlayUrls(
      detail: detail,
      quality: qualities[index - 1],
    );
    if (url.urls.isEmpty) {
      writeLine('无法读取播放地址');
      return 1;
    }
    for (var i = 0; i < url.urls.length; i++) {
      writeLine('线路${i + 1}:\r\n${url.urls[i]}');
    }
    return 0;
  } catch (error) {
    writeLine('错误：$error');
    return 1;
  }
}

(LiveSite, String) parseUrl(String url) {
  final match = RegExp(
    r'(bilibili\.com|huya\.com|douyu\.com|live\.douyin\.com)/(\w+)',
  ).firstMatch(url);
  final site = switch (match?.group(1)) {
    'bilibili.com' => BiliBiliSite(),
    'huya.com' => HuyaSite(),
    'douyu.com' => DouyuSite(),
    'live.douyin.com' => DouyinSite(),
    _ => throw FormatException('链接解析失败'),
  };
  return (site, match!.group(2)!);
}
