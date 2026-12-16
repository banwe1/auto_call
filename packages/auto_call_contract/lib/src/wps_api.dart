/// WPS 表格接入（本机回环 HTTP）契约常量。
///
/// 仅用于 PC Hub 本机回环接口，WPS 插件按这些常量拼请求，
/// 避免两端各自硬编码路径与请求头。
class WpsApi {
  WpsApi._();

  /// 提交拨号任务接口路径。
  static const String dialTaskPath = '/api/wps/dial-task';

  /// WPS 插件携带本地固定 Token 的请求头。
  static const String tokenHeader = 'X-Autocall-Token';

  /// 单次请求号码硬上限（超过时截断前 N 个）。
  static const int maxNumbers = 20;

  /// 请求来源标识。
  static const String sourceWps = 'wps';

  // 统一错误码（响应体 error 字段）。
  static const String errorInvalidBody = 'invalid_body';
  static const String errorInvalidToken =
      'invalid_token'; // security-ignore 错误码常量值，非真实凭据
  static const String errorNotLoopback = 'not_loopback';
  static const String errorNoOnlineDevice = 'no_online_device';
  static const String errorMethodNotAllowed = 'method_not_allowed';
}
