import 'package:get/get.dart';
import 'package:simple_live_app/app/controller/base_controller.dart';
import 'package:simple_live_app/app/sites.dart';

class SearchListController extends BasePageController<Object> {
  final _query = (keyword: '', mode: 0, generation: 0).obs;
  final Site site;
  SearchListController(this.site);

  String get keyword => _query.value.keyword;

  /// 搜索模式，0=直播间，1=主播。
  int get searchMode => _query.value.mode;

  /// 每次提交均产生新代次；普通刷新和分页沿用当前代次。
  int get queryGeneration => _query.value.generation;

  void setQuery(String keyword, {required int mode}) {
    final generation = resetData();
    _query.value = (keyword: keyword, mode: mode, generation: generation);
  }

  @override
  Future<void> refreshData() async {
    if (keyword.isEmpty) {
      return;
    }
    await super.refreshData();
  }

  @override
  Future<List<Object>> getData(int page, int pageSize) async {
    final query = _query.value;
    if (query.keyword.isEmpty) {
      return [];
    }
    if (query.mode == 1) {
      // 搜索主播
      var result = await site.liveSite.searchAnchors(query.keyword, page: page);
      return result.items;
    }
    var result = await site.liveSite.searchRooms(query.keyword, page: page);

    return result.items;
  }
}
