/// PC Hub 与手机端共享的同步协议常量。
///
/// 端口与路径属于契约；不要在两端的业务代码里各自硬编码。
class SyncProtocol {
  SyncProtocol._();

  static const int version = 1;
  static const int defaultPort = 47832;

  static const String serviceType = '_autocall._tcp';
  static const String healthPath = '/api/health';
  static const String pairPath = '/api/pair';
  static const String changesPath = '/api/sync/changes';
  static const String pushPath = '/api/sync/push';
  static const String websocketPath = '/api/sync/ws';
}
