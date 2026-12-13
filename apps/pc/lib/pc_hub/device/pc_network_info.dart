import 'dart:io';

/// 获取本机局域网 IPv4，供设置页展示与二维码使用。
///
/// 只读取网卡地址，不读取 MAC / hardwareAddress。
Future<String?> localIpv4() async {
  try {
    final List<NetworkInterface> interfaces = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
      includeLoopback: false,
      includeLinkLocal: false,
    );
    final List<String> candidates = <String>[];
    for (final NetworkInterface interface in interfaces) {
      for (final InternetAddress address in interface.addresses) {
        final String value = address.address;
        if (value.startsWith('169.254.')) continue;
        candidates.add(value);
      }
    }
    if (candidates.isEmpty) {
      final List<NetworkInterface> loopback = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: true,
      );
      for (final NetworkInterface interface in loopback) {
        for (final InternetAddress address in interface.addresses) {
          candidates.add(address.address);
        }
      }
    }
    if (candidates.isEmpty) return null;
    candidates.sort((String a, String b) {
      final bool aPrivate = _isPrivateIpv4(a);
      final bool bPrivate = _isPrivateIpv4(b);
      if (aPrivate == bPrivate) return a.compareTo(b);
      return aPrivate ? -1 : 1;
    });
    return candidates.first;
  } catch (_) {
    return null;
  }
}

bool _isPrivateIpv4(String value) {
  final List<String> parts = value.split('.');
  if (parts.length != 4) return false;
  final List<int> nums = <int>[];
  for (final String part in parts) {
    final int? n = int.tryParse(part);
    if (n == null || n < 0 || n > 255) return false;
    nums.add(n);
  }
  if (nums[0] == 10 || nums[0] == 127) return true;
  if (nums[0] == 192 && nums[1] == 168) return true;
  if (nums[0] == 172 && nums[1] >= 16 && nums[1] <= 31) return true;
  return false;
}