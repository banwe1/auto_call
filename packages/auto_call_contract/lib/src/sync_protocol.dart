/// PC Hub 与手机端共享的同步协议常量。
///
/// 端口与路径属于契约；不要在两端的业务代码里各自硬编码。
class SyncProtocol {
  SyncProtocol._();

  static const int version = 2;
  static const int defaultPort = 47832;
  static const int discoveryPort = 47833;

  /// UDP 广播发现探针（mDNS 被防火墙/路由器挡住时的兜底）。
  static const String discoveryProbe = 'AUTOCALL_DISCOVER_V1';

  static const String serviceType = '_autocall._tcp';
  static const String healthPath = '/api/health';
  static const String pairPath = '/api/pair';
  static const String changesPath = '/api/sync/changes';
  static const String pushPath = '/api/sync/push';

  /// 拨号批次独立同步通道（与客户同步互不混用）。
  static const String batchesPushPath = '/api/sync/batches/push';
  static const String batchesChangesPath = '/api/sync/batches/changes';

  /// 通话记录独立同步通道（事件型：并集去重、不覆盖事实）。
  static const String callsPushPath = '/api/sync/calls/push';
  static const String callsChangesPath = '/api/sync/calls/changes';
  static const String websocketPath = '/api/sync/ws';

  /// 手机在 API / WebSocket 请求中携带的设备身份头。
  static const String deviceIdHeader = 'X-Device-Id';

  // WebSocket 消息类型（PC ↔ 手机 联动）。下行 PC→手机，上行 手机→PC。
  /// 上行：手机登记设备信息。
  static const String msgHello = 'hello';

  /// 下行：服务端确认设备。
  static const String msgHelloAck = 'hello_ack';

  /// 下行：下发拨号任务。
  static const String msgDialTask = 'dial_task';

  /// 上行：手机确认接收任务。
  static const String msgDialAck = 'dial_ack';

  /// 下行：远程暂停 / 继续 / 停止。
  static const String msgDialControl = 'dial_control';

  /// 上行：拨号进度 / 结果回传。
  static const String msgDialStatus = 'dial_status';

  /// 下行：请求手机批次列表。
  static const String msgBatchQuery = 'batch_query';

  /// 上行：手机批次列表回传。
  static const String msgBatchList = 'batch_list';

  /// 下行：PC 测量连接延迟。
  static const String msgLatencyPing = 'latency_ping';

  /// 上行：手机回传延迟。
  static const String msgLatencyPong = 'latency_pong';

  /// 上行：手机定期回传电量/系统版本等遥测。
  static const String msgDeviceTelemetry = 'device_telemetry';

  /// 上行：HTTP/WS 推送实体数据。
  static const String msgPush = 'push';

  /// 下行：推送结果的 ACK（含 acked / toAdopt / serverTime）。
  static const String msgPushAck = 'push_ack';

  /// 下行：PC 通知手机有增量变化。
  static const String msgChanges = 'changes';

  /// 下行：PC 请求某台手机立即执行 Push + Pull。
  static const String msgSyncRequest = 'sync_request';

  /// 上行：手机完成强制同步后的回执。
  static const String msgSyncRequestAck = 'sync_request_ack';

  /// 下行：PC 通知手机切换业务数据同步模式（auto / manual）。
  static const String msgSyncMode = 'sync_mode';

  /// 上行：手机确认已应用同步模式（回执）。
  static const String msgSyncModeAck = 'sync_mode_ack';

  /// 上行：手机用户切换模式后上报 PC（双向同步，按版本取最新生效）。
  static const String msgSyncModeSet = 'sync_mode_set';

  /// 同步模式取值：自动（广播+定时自动同步）与手动（仅手动/强制时同步）。
  static const String syncModeAuto = 'auto';
  static const String syncModeManual = 'manual';
  static const List<String> syncModes = <String>[syncModeAuto, syncModeManual];

  /// 下行：PC 请求手机擦除本地业务数据与配对信息。
  static const String msgWipeRequest = 'wipe_request';

  /// 上行：手机完成远程擦除后的回执。
  static const String msgWipeAck = 'wipe_ack';

  static const String msgPing = 'ping';
  static const String msgPong = 'pong';

  /// 同步实体类型。PC 按 `(entityType, recordId)` 做幂等 Upsert。
  static const String entityContact = 'contact';
  static const String entityFollowUp = 'followUp';
  static const String entityCallLog = 'callLog';
  static const String entityCallBatch = 'callBatch';

  static const List<String> entityTypes = <String>[
    entityContact,
    entityFollowUp,
    entityCallLog,
    entityCallBatch,
  ];
}
