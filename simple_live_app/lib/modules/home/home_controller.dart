import 'dart:async';

import 'package:simple_live_app/app/theme/legacy_material.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/controller/base_controller.dart';
import 'package:simple_live_app/app/event_bus.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/modules/home/home_list_controller.dart';
import 'package:simple_live_app/routes/route_path.dart';

class HomeController extends GetxController
    with GetSingleTickerProviderStateMixin {
  late TabController tabController;
  HomeController() {
    tabController = TabController(
      length: Sites.supportSites.length,
      vsync: this,
      animationDuration: const Duration(milliseconds: 150),
    );
  }

  StreamSubscription<dynamic>? streamSubscription;

  @override
  void onInit() {
    streamSubscription = EventBus.instance.listen(
      EventBus.kBottomNavigationBarClicked,
      (index) {
        if (index == 0) {
          refreshOrScrollTop();
        }
      },
    );
    for (var site in Sites.supportSites) {
      Get.put(HomeListController(site), tag: site.id);
    }
    tabController.addListener(_loadSelectedTab);
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadSelectedTab());

    super.onInit();
  }

  void _loadSelectedTab() {
    if (isClosed || Sites.supportSites.isEmpty) return;
    final index = tabController.index.clamp(0, Sites.supportSites.length - 1);
    Get.find<HomeListController>(tag: Sites.supportSites[index].id)
        .ensureInitialLoad();
  }

  void refreshOrScrollTop() {
    var tabIndex = tabController.index;
    BasePageController controller;
    controller =
        Get.find<HomeListController>(tag: Sites.supportSites[tabIndex].id);
    controller.scrollToTopOrRefresh();
  }

  void toSearch() {
    Get.toNamed(RoutePath.kSearch);
  }

  @override
  void onClose() {
    streamSubscription?.cancel();
    tabController.removeListener(_loadSelectedTab);
    tabController.dispose();
    super.onClose();
  }
}
