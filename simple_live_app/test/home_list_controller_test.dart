import 'package:flutter_test/flutter_test.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/modules/home/home_list_controller.dart';
import 'package:simple_live_core/simple_live_core.dart';

void main() {
  test('首页非空最后一页停止加载，刷新仍重新请求第一页', () async {
    final liveSite = _TerminalHomeSite();
    final template = Sites.allSites[Constant.kHuya]!;
    final controller = HomeListController(
      Site(
        id: 'terminal-home',
        name: 'terminal-home',
        logo: '',
        iconData: template.iconData,
        liveSite: liveSite,
      ),
    );
    addTearDown(controller.onClose);

    await controller.loadData();
    expect(controller.list.single.roomId, 'last-room');
    expect(controller.canLoadMore.value, isFalse);

    await controller.loadData();
    expect(liveSite.requests, [1]);

    await controller.refreshData();
    expect(liveSite.requests, [1, 1]);
    expect(controller.list, hasLength(1));
    expect(controller.canLoadMore.value, isFalse);
  });

  test('首页首次请求失败后再次进入会重新加载', () async {
    final controller = _RetryHomeListController();
    addTearDown(controller.onClose);

    await controller.ensureInitialLoad();
    expect(controller.requestCount, 1);
    expect(controller.pageError.value, isTrue);
    expect(controller.list, isEmpty);

    await controller.ensureInitialLoad();
    expect(controller.requestCount, 2);
    expect(controller.pageError.value, isFalse);
    expect(controller.list.single.roomId, 'retry-room');
  });

  test('抖音连续采样只追加未展示房间，并移除同批重复项', () async {
    final source = _SampledHomeSite([
      _rooms(['a', 'b']),
      _rooms(['b', 'c', 'c', 'd']),
    ]);
    final controller = _sampledController(source);

    await controller.loadData();
    await controller.loadData();

    expect(source.requests, [1, 2]);
    expect(controller.list.map((room) => room.roomId), ['a', 'b', 'c', 'd']);
    expect(controller.canLoadMore.value, isTrue);
    expect(controller.currentPage, 3);
  });

  test('抖音全重复批次结束加载，保留已有房间', () async {
    final source = _SampledHomeSite([
      _rooms(['a', 'b']),
      _rooms(['b', 'a', 'b']),
    ]);
    final controller = _sampledController(source);

    await controller.loadData();
    await controller.loadData();
    await controller.loadData();

    expect(source.requests, [1, 2]);
    expect(controller.list.map((room) => room.roomId), ['a', 'b']);
    expect(controller.canLoadMore.value, isFalse);
    expect(controller.pageEmpty.value, isFalse);
    expect(controller.currentPage, 2);
  });

  test('抖音刷新重新采样并重置去重范围，后续页沿用新列表', () async {
    final source = _SampledHomeSite([
      _rooms(['a', 'b']),
      _rooms(['b', 'a']),
      _rooms(['b', 'a', 'b', 'd']),
      _rooms(['a', 'e'], hasMore: false),
    ]);
    final controller = _sampledController(source);

    await controller.loadData();
    await controller.loadData();
    expect(controller.canLoadMore.value, isFalse);
    await controller.refreshData();
    expect(controller.list.map((room) => room.roomId), ['b', 'a', 'd']);
    expect(controller.canLoadMore.value, isTrue);
    await controller.loadData();

    expect(source.requests, [1, 2, 1, 2]);
    expect(controller.list.map((room) => room.roomId), ['b', 'a', 'd', 'e']);
    expect(controller.canLoadMore.value, isFalse);
  });
}

HomeListController _sampledController(_SampledHomeSite source) {
  final controller = HomeListController(
    Site(
      id: Constant.kDouyin,
      name: '抖音采样',
      logo: '',
      iconData: Sites.allSites[Constant.kDouyin]!.iconData,
      liveSite: source,
    ),
  );
  addTearDown(controller.onClose);
  return controller;
}

LivePage<LiveRoomItem> _rooms(List<String> ids, {bool hasMore = true}) =>
    LivePage(
      items: ids
          .map(
            (id) => LiveRoomItem(
              roomId: id,
              title: id,
              cover: '',
              userName: id,
            ),
          )
          .toList(),
      hasMore: hasMore,
    );

class _SampledHomeSite extends LiveSite {
  _SampledHomeSite(this.pages);

  final List<LivePage<LiveRoomItem>> pages;
  final requests = <int>[];

  @override
  Future<LivePage<LiveRoomItem>> getRecommendRooms({int page = 1}) async {
    requests.add(page);
    return pages.removeAt(0);
  }
}

class _TerminalHomeSite extends LiveSite {
  final requests = <int>[];

  @override
  Future<LivePage<LiveRoomItem>> getRecommendRooms({int page = 1}) async {
    requests.add(page);
    return LivePage<LiveRoomItem>(
      hasMore: false,
      items: [
        LiveRoomItem(
          roomId: 'last-room',
          title: 'last',
          cover: '',
          userName: 'tester',
        ),
      ],
    );
  }
}

class _RetryHomeListController extends HomeListController {
  _RetryHomeListController() : super(Sites.allSites[Constant.kHuya]!);

  int requestCount = 0;

  @override
  Future<LivePage<LiveRoomItem>> getData(int page) async {
    requestCount++;
    if (requestCount == 1) {
      throw Exception('temporary failure');
    }
    return LivePage(
      items: [
        LiveRoomItem(
          roomId: 'retry-room',
          title: 'retry',
          cover: '',
          userName: 'tester',
          online: 1,
        ),
      ],
      hasMore: false,
    );
  }
}
