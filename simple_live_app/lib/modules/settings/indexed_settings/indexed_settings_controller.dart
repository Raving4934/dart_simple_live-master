import 'package:get/get.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/sites.dart';

class IndexedSettingsController extends GetxController {
  List<Site> get sites => Sites.supportSites;
  RxList<String> get homeSort => AppSettingsController.instance.homeSort;

  void updateSiteSort(int oldIndex, int newIndex) {
    final settings = AppSettingsController.instance;
    final order = settings.siteSort.toList();
    final visible = sites.map((site) => site.id).toList();
    final slots = visible.map(order.indexOf).toList();
    visible.insert(newIndex, visible.removeAt(oldIndex));
    for (var index = 0; index < slots.length; index++) {
      order[slots[index]] = visible[index];
    }
    settings.setSiteSort(order);
  }

  void updateHomeSort(int oldIndex, int newIndex) {
    final order = homeSort.toList();
    order.insert(newIndex, order.removeAt(oldIndex));
    AppSettingsController.instance.setHomeSort(order);
  }
}
