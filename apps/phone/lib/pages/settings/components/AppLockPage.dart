import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../components/CustomAppBar.dart';
import '../../../constants/AppConstants.dart';
import '../../../security/MobileSecurityController.dart';
import '../../../security/MobileSecuritySettingsCard.dart';

/// 应用锁设置页。
///
/// 从「服务中心 → 应用锁」进入，承载密码状态、自动锁定、修改密码与立即锁定。
class AppLockPage extends ConsumerWidget {
  const AppLockPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final MobileSecurityController controller =
        ref.watch(mobileSecurityControllerProvider);
    return Scaffold(
      backgroundColor: const Color(0xFFF9FAFB),
      appBar: const CustomAppBar(
        title: AppConstants.LABEL_APP_LOCK,
        showDefaultActions: false,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(AppConstants.PADDING),
        child: MobileSecuritySettingsCard(controller: controller),
      ),
    );
  }
}
