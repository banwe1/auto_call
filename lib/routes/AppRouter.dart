import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../pages/dial/index.dart';
import '../pages/customer/index.dart';
import '../pages/settings/index.dart';
import '../pages/settings/components/AccessibilityPage.dart';
import '../pages/settings/components/AssistSettingsPage.dart';
import '../pages/settings/components/DialSettingsPage.dart';
import '../pages/settings/components/PcSyncPage.dart';
import '../pages/settings/components/DataManagementPage.dart';
import '../pages/settings/components/AppLockPage.dart';
import '../pages/settings/components/SmsSettingsPage.dart';
import '../pages/settings/components/TagManagePage.dart';
import '../pages/customer/AddCustomer.dart';
import '../pages/customer/CustomerProfilePage.dart';
import '../pages/todo/TodoPage.dart';
import '../constants/AppConstants.dart';
import '../services/DialServiceEngine.dart';
import '../viewmodels/Customer.dart';

/// 路由管理配置
///
/// 采用 GoRouter 实现声明式路由导航
/// 使用 ShellRoute 实现底部导航栏（BottomNavigationBar）的持久化

// 全局根导航 Key
final GlobalKey<NavigatorState> _rootNavigatorKey = GlobalKey<NavigatorState>();

/// 公开的根导航 Key，供无 context 场景（如「用本 App 打开文件」）推入页面。
/// 与 GoRouter 的 navigatorKey 指向同一个 Key，行为与 [Navigator.push] 一致。
GlobalKey<NavigatorState> get appNavigatorKey => _rootNavigatorKey;
// 底部导航栏 Shell 导航 Key
final GlobalKey<NavigatorState> _shellNavigatorKey =
    GlobalKey<NavigatorState>();

/// 路由实例配置
final router = GoRouter(
  navigatorKey: _rootNavigatorKey,
  initialLocation: '/',
  routes: [
    // 使用 ShellRoute 包裹需要底部导航栏的页面
    ShellRoute(
      navigatorKey: _shellNavigatorKey,
      builder: (context, state, child) {
        return ScaffoldWithNavBar(child: child);
      },
      routes: [
        // 1. 自动拨号页
        GoRoute(
          path: '/',
          builder: (context, state) => const DialPage(),
        ),
        // 2. 客户管理页
        GoRoute(
          path: '/customer',
          builder: (context, state) => const CustomerPage(),
        ),
        // 3. 设置页
        GoRoute(
          path: '/settings',
          builder: (context, state) => const SettingsPage(),
        ),
      ],
    ),

    // --- 子页面路由（通常不显示底部导航栏，或者作为独立页面弹出） ---

    // 无障碍/主题设置
    GoRoute(
      path: '/accessibility',
      parentNavigatorKey: _rootNavigatorKey,
      builder: (context, state) => const AccessibilityPage(),
    ),
    // 辅助功能（扬声器 / 录音 / 自动挂断）
    GoRoute(
      path: '/assist',
      parentNavigatorKey: _rootNavigatorKey,
      builder: (context, state) => const AssistSettingsPage(),
    ),
    // 拨号配置
    GoRoute(
      path: '/dial-settings',
      parentNavigatorKey: _rootNavigatorKey,
      builder: (context, state) => const DialSettingsPage(),
    ),
    // 短信配置
    GoRoute(
      path: '/sms-settings',
      parentNavigatorKey: _rootNavigatorKey,
      builder: (context, state) => const SmsSettingsPage(),
    ),
    // 标签管理
    GoRoute(
      path: '/tag-manage',
      parentNavigatorKey: _rootNavigatorKey,
      builder: (context, state) => const TagManagePage(),
    ),
    // 应用锁（服务中心入口）
    GoRoute(
      path: '/app-lock',
      parentNavigatorKey: _rootNavigatorKey,
      builder: (context, state) => const AppLockPage(),
    ),
    // 电脑同步（配对 + 手动同步）
    GoRoute(
      path: '/pc-sync',
      parentNavigatorKey: _rootNavigatorKey,
      builder: (context, state) => const PcSyncPage(),
    ),
    // 数据管理（清空业务数据 / 重置同步缓存 / 解除配对）
    GoRoute(
      path: '/data-management',
      parentNavigatorKey: _rootNavigatorKey,
      builder: (context, state) => const DataManagementPage(),
    ),
    // 待联系工作台
    GoRoute(
      path: '/todo',
      parentNavigatorKey: _rootNavigatorKey,
      builder: (context, state) => const TodoPage(),
    ),
    GoRoute(
      path: '/customer/add',
      parentNavigatorKey: _rootNavigatorKey,
      builder: (context, state) => const AddCustomerPage(),
    ),
    GoRoute(
      path: '/customer/edit',
      parentNavigatorKey: _rootNavigatorKey,
      builder: (context, state) {
        final customer = state.extra as Customer;
        return AddCustomerPage(initialCustomer: customer);
      },
    ),
    // 客户资料页（从客户列表点客户进入）
    GoRoute(
      path: '/customer/profile',
      parentNavigatorKey: _rootNavigatorKey,
      builder: (context, state) {
        final customer = state.extra as Customer;
        return CustomerProfilePage(customer: customer);
      },
    ),
  ],
);

/// 带有底部导航栏的 Shell 容器组件
class ScaffoldWithNavBar extends ConsumerStatefulWidget {
  const ScaffoldWithNavBar({
    required this.child,
    super.key,
  });

  final Widget child;

  @override
  ConsumerState<ScaffoldWithNavBar> createState() => _ScaffoldWithNavBarState();
}

class _ScaffoldWithNavBarState extends ConsumerState<ScaffoldWithNavBar> {
  /// 提醒弹窗是否正在显示（避免重复弹出）
  bool _reminderDialogOpen = false;

  @override
  Widget build(BuildContext context) {
    // 拨打个数提醒：原生侧每 N 个暂停后，全局弹出「继续 / 停止」
    ref.listen<DialRuntime>(dialEngineProvider,
        (DialRuntime? previous, DialRuntime next) {
      if (next.running && next.reminder && !_reminderDialogOpen) {
        _showReminderDialog(next);
      }
    });

    return Scaffold(
      body: widget.child,
      bottomNavigationBar: BottomNavigationBar(
        // 获取当前路由路径来决定选中的 Tab
        currentIndex: _calculateSelectedIndex(context),
        onTap: (int idx) => _onItemTapped(idx, context),
        // 主题配置（在 ThemeProvider 中统一定义）
        items: const [
          BottomNavigationBarItem(
            icon: Icon(Icons.call_outlined),
            activeIcon: Icon(Icons.call),
            label: AppConstants.NAV_DIAL,
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.people_outline),
            activeIcon: Icon(Icons.people),
            label: AppConstants.NAV_CUSTOMER,
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.settings_outlined),
            activeIcon: Icon(Icons.settings),
            label: AppConstants.NAV_SETTINGS,
          ),
        ],
      ),
    );
  }

  /// 拨打个数提醒弹窗：继续 / 停止
  Future<void> _showReminderDialog(DialRuntime runtime) async {
    _reminderDialogOpen = true;
    final bool? goOn = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('拨打提醒'),
        content: Text('已拨打 ${runtime.index} 个号码，是否继续拨打？'),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('停止'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('继续'),
          ),
        ],
      ),
    );
    _reminderDialogOpen = false;
    if (!mounted) return;
    if (goOn == true) {
      await ref.read(dialEngineProvider.notifier).resume();
    } else {
      await ref.read(dialEngineProvider.notifier).stop();
    }
  }

  /// 计算当前应该高亮的导航索引
  static int _calculateSelectedIndex(BuildContext context) {
    final String location = GoRouterState.of(context).uri.path;
    if (location == '/') return 0;
    if (location == '/customer') return 1;
    if (location == '/settings') return 2;
    return 0;
  }

  /// 导航点击跳转处理
  void _onItemTapped(int index, BuildContext context) {
    switch (index) {
      case 0:
        GoRouter.of(context).go('/');
        break;
      case 1:
        GoRouter.of(context).go('/customer');
        break;
      case 2:
        GoRouter.of(context).go('/settings');
        break;
    }
  }
}
