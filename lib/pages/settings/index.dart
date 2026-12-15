import 'package:auto_call/components/CommonToast.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../components/CustomAppBar.dart';
import '../../components/GridItem.dart';
import '../../constants/AppConstants.dart';
import '../../security/MobileSecurityController.dart';
import '../../security/MobileSecuritySettingsCard.dart';
import 'components/SettingsGridSection.dart';

/// 设置页面
class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final MobileSecurityController mobileSecurity =
        ref.watch(mobileSecurityControllerProvider);
    // 服务中心项：保留实际业务入口，移除遗留的登录、会员和团队空间内容。
    final serviceCenterItems = <Widget>[
      GridItem(AppConstants.LABEL_DIAL_SETTINGS, Icons.settings_phone,
          onTap: () => context.push('/dial-settings')),
      GridItem(AppConstants.LABEL_PC_SYNC, Icons.computer,
          onTap: () => context.push('/pc-sync')),
      GridItem(AppConstants.LABEL_DATA_MANAGEMENT, Icons.storage_outlined,
          onTap: () => context.push('/data-management')),
      GridItem(AppConstants.LABEL_ACCESSIBILITY, Icons.accessibility_new,
          onTap: () => context.push('/accessibility')),
      GridItem(AppConstants.LABEL_TAG_MANAGE, Icons.label_outline,
          onTap: () => context.push('/tag-manage')),
      GridItem(AppConstants.LABEL_BACKEND_ADMIN, Icons.dashboard_customize,
          onTap: () {
        CommonToast.show(
            '${AppConstants.LABEL_BACKEND_ADMIN}${AppConstants.MSG_NOT_IMPLEMENTED}',
            context: context);
      }),
      GridItem(AppConstants.LABEL_SMS_SETTINGS, Icons.mail_outline,
          onTap: () => context.push('/sms-settings')),
      const GridItem(AppConstants.LABEL_LAYOUT_SETTINGS, Icons.grid_view),
      const GridItem(AppConstants.LABEL_BLACKLIST, Icons.block_flipped),
    ];

    return Scaffold(
      appBar: const CustomAppBar(
        title: '',
        showDefaultActions: false,
        showLeadingSearch: false,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: AppConstants.PADDING),
        child: Column(
          children: [
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Column(
                children: <Widget>[
                  Text(
                    AppConstants.APP_NAME,
                    style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700),
                  ),
                  SizedBox(height: 4),
                  Text(
                    AppConstants.APP_SUBTITLE,
                    style: TextStyle(fontSize: 13, color: Color(0xFF667085)),
                  ),
                  SizedBox(height: 2),
                  Text(
                    '${AppConstants.APP_NAME_EN} · v${AppConstants.APP_VERSION}',
                    style: TextStyle(fontSize: 12, color: Color(0xFF98A2B3)),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            MobileSecuritySettingsCard(controller: mobileSecurity),
            const SizedBox(height: 16),
            SettingsGridSection(
              title: AppConstants.LABEL_SERVICE_CENTER,
              items: serviceCenterItems,
            ),
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }
}
