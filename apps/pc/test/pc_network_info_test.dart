import 'package:auto_call_pc/pc_hub/device/pc_network_info.dart';
import 'package:flutter_test/flutter_test.dart';

LanIpCandidate _nic(
  String name,
  List<String> addresses, {
  bool loopback = false,
}) => LanIpCandidate(name: name, isLoopback: loopback, addresses: addresses);

void main() {
  group('pickLanIpv4 分级与过滤', () {
    test('192.168.* 优先于 10.*', () {
      final String? ip = pickLanIpv4(<LanIpCandidate>[
        _nic('以太网', <String>['10.1.2.3']),
        _nic('WLAN', <String>['192.168.1.20']),
      ]);
      expect(ip, '192.168.1.20');
    });

    test('无 192.168 时回落到 10.*', () {
      final String? ip = pickLanIpv4(<LanIpCandidate>[
        _nic('以太网', <String>['10.1.2.3']),
      ]);
      expect(ip, '10.1.2.3');
    });

    test('接受 172.16 与 172.31，拒绝 172.15 与 172.32', () {
      expect(
        pickLanIpv4(<LanIpCandidate>[
          _nic('以太网', <String>['172.16.0.9']),
        ]),
        '172.16.0.9',
      );
      expect(
        pickLanIpv4(<LanIpCandidate>[
          _nic('以太网', <String>['172.31.255.1']),
        ]),
        '172.31.255.1',
      );
      expect(
        pickLanIpv4(<LanIpCandidate>[
          _nic('以太网', <String>['172.15.0.1']),
        ]),
        isNull,
      );
      expect(
        pickLanIpv4(<LanIpCandidate>[
          _nic('以太网', <String>['172.32.0.1']),
        ]),
        isNull,
      );
    });

    test('丢弃公网 IP（不显示公网）', () {
      expect(
        pickLanIpv4(<LanIpCandidate>[
          _nic('以太网', <String>['8.8.8.8']),
        ]),
        isNull,
      );
    });

    test('跳过回环网卡与回环地址', () {
      expect(
        pickLanIpv4(<LanIpCandidate>[
          _nic('Loopback Pseudo-Interface 1', <String>[
            '127.0.0.1',
          ], loopback: true),
        ]),
        isNull,
      );
      // 即使网卡名正常，也剔除 127.*
      expect(
        pickLanIpv4(<LanIpCandidate>[
          _nic('以太网', <String>['127.0.0.1']),
        ]),
        isNull,
      );
    });

    test('跳过虚拟网卡（vEthernet / WSL / VMware）', () {
      expect(
        pickLanIpv4(<LanIpCandidate>[
          _nic('vEthernet (WSL)', <String>['192.168.9.9']),
        ]),
        isNull,
      );
      expect(
        pickLanIpv4(<LanIpCandidate>[
          _nic('VMware Network Adapter VMnet8', <String>['192.168.9.9']),
        ]),
        isNull,
      );
      // 真实网卡仍可选出
      expect(
        pickLanIpv4(<LanIpCandidate>[
          _nic('vEthernet (WSL)', <String>['192.168.9.9']),
          _nic('WLAN', <String>['192.168.1.30']),
        ]),
        '192.168.1.30',
      );
    });

    test('丢弃链路本地 169.254.*', () {
      expect(
        pickLanIpv4(<LanIpCandidate>[
          _nic('以太网', <String>['169.254.1.1']),
        ]),
        isNull,
      );
    });

    test('空候选返回 null', () {
      expect(pickLanIpv4(<LanIpCandidate>[]), isNull);
    });
  });
}
