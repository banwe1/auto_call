import 'dart:io';

/// 单块网卡的候选信息（用于纯函数分级与单元测试注入）。
class LanIpCandidate {
  const LanIpCandidate({
    required this.name,
    required this.isLoopback,
    required this.addresses,
  });

  /// 网卡名称，如 `WLAN`、`以太网`、`vEthernet (WSL)`。
  final String name;

  /// 是否为回环网卡。
  final bool isLoopback;

  /// 该网卡上的 IPv4 地址列表。
  final List<String> addresses;
}

/// 虚拟/非物理网卡名称关键字（小写包含匹配），命中即跳过。
///
/// 覆盖常见虚拟机、WSL、Docker、VPN/隧道、蓝牙等，避免把虚拟网卡地址当作局域网地址。
const Set<String> _virtualAdapterKeywords = <String>{
  'vmware',
  'virtualbox',
  'vbox',
  'hyper-v',
  'vethernet',
  'wsl',
  'docker',
  'tap',
  'tun',
  'loopback',
  'pseudo',
  'bluetooth',
  'pan',
  'teredo',
  'isatap',
  'virtual',
};

bool _isVirtualName(String name) {
  final String lower = name.toLowerCase();
  for (final String keyword in _virtualAdapterKeywords) {
    if (lower.contains(keyword)) return true;
  }
  return false;
}

/// 私有网段分级：1 = `192.168.*`（最高优先）；2 = `10.*` / `172.16–31.*`；0 = 其它（丢弃）。
int _privateTier(String ip) {
  final List<String> parts = ip.split('.');
  if (parts.length != 4) return 0;
  final List<int> nums = <int>[];
  for (final String part in parts) {
    final int? value = int.tryParse(part);
    if (value == null || value < 0 || value > 255) return 0;
    nums.add(value);
  }
  if (nums[0] == 192 && nums[1] == 168) return 1;
  if (nums[0] == 10) return 2;
  if (nums[0] == 172 && nums[1] >= 16 && nums[1] <= 31) return 2;
  return 0;
}

/// 纯函数：从候选网卡中选出最优局域网 IPv4；无合适地址返回 `null`。
///
/// 规则：
/// - 过滤回环网卡、名称命中虚拟网卡关键字的网卡、回环地址（`127.*`）、链路本地（`169.254.*`）；
/// - 只接受私有网段，`192.168.*` 优先，其次 `10.*` / `172.16–31.*`；
/// - **绝不**返回公网 IP，也不回退到回环地址。
String? pickLanIpv4(Iterable<LanIpCandidate> candidates) {
  String? tier1;
  String? tier2;
  for (final LanIpCandidate nic in candidates) {
    if (nic.isLoopback) continue;
    if (_isVirtualName(nic.name)) continue;
    for (final String raw in nic.addresses) {
      final String ip = raw.trim();
      if (ip.isEmpty) continue;
      if (ip.startsWith('127.')) continue;
      if (ip.startsWith('169.254.')) continue;
      final int tier = _privateTier(ip);
      if (tier == 1) {
        tier1 ??= ip;
      } else if (tier == 2) {
        tier2 ??= ip;
      }
    }
  }
  return tier1 ?? tier2;
}

/// 获取本机局域网 IPv4，供设置页展示与二维码使用。
///
/// 只读取网卡地址，不读取 MAC / hardwareAddress。
Future<String?> localIpv4() async {
  try {
    final List<NetworkInterface> interfaces = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
      includeLoopback: true,
      includeLinkLocal: false,
    );
    final List<LanIpCandidate> candidates = <LanIpCandidate>[
      for (final NetworkInterface interface in interfaces)
        LanIpCandidate(
          name: interface.name,
          isLoopback:
              interface.name.toLowerCase().contains('loopback') ||
              (interface.addresses.isNotEmpty &&
                  interface.addresses.every(
                    (InternetAddress address) => address.isLoopback,
                  )),
          addresses: <String>[
            for (final InternetAddress address in interface.addresses)
              address.address,
          ],
        ),
    ];
    return pickLanIpv4(candidates);
  } catch (_) {
    return null;
  }
}
