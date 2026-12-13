import 'dart:io';

import 'package:auto_call_contract/auto_call_contract.dart';
import 'package:auto_call_pc/pc_hub/pc_hub_server.dart';

Future<void> main() async {
  final int port =
      int.tryParse(Platform.environment['AUTO_CALL_PC_PORT'] ?? '') ??
      SyncProtocol.defaultPort;
  final PcHubServer server = PcHubServer(
    port: port,
    pairingCode: Platform.environment['AUTO_CALL_PC_PAIRING_CODE'],
  );
  await server.start();
  stdout.writeln('PC Hub listening on http://0.0.0.0:${server.port}');
  stdout.writeln('Pairing code: ${server.pairingCode}');
  stdout.writeln('Server ID: ${server.serverId}');
  stdout.writeln('Device tokens: per-device, stored securely');
  stdout.writeln(
    'Health: http://127.0.0.1:${server.port}${SyncProtocol.healthPath}',
  );
}
