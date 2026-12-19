import 'dart:io';

import 'package:battery_plus/battery_plus.dart';

/// 手机端设备遥测：电量 / 系统版本 / 型号（能取到才上报）。
///
/// 读取失败一律返回空值，不影响配对、同步与心跳。
class DeviceTelemetry {
  DeviceTelemetry._();

  static final Battery _battery = Battery();

  static Future<int?> batteryLevel() async {
    try {
      final int level = await _battery.batteryLevel;
      return level < 0 ? null : level;
    } catch (_) {
      return null;
    }
  }

  static Future<Map<String, dynamic>> snapshot() async {
    final int? level = await batteryLevel();
    return <String, dynamic>{
      'deviceModel': '',
      'systemVersion': Platform.operatingSystemVersion,
      'appVersion': '',
      if (level != null) 'batteryLevel': level,
    };
  }
}
