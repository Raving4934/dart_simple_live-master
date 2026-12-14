import 'package:simple_live_app/app/controller/base_controller.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/models/db/history.dart';
import 'package:simple_live_app/services/db_service.dart';
import 'package:simple_live_core/simple_live_core.dart';

class HistoryController extends BasePageController<History> {
  @override
  Future<LivePage<History>> getData(int page) async =>
      LivePage(items: DBService.instance.getHistories(), hasMore: false);

  void clean() async {
    var result = await Utils.showAlertDialog("确定要清空观看记录吗?", title: "清空观看记录");
    if (!result) {
      return;
    }
    await DBService.instance.clearHistory();
    refreshData();
  }

  void removeItem(History item) async {
    await DBService.instance.delHistory(item.id);
    refreshData();
  }
}
