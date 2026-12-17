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

  /// 在线手机列表接口路径。
  static const String devicesPath = '/api/wps/devices';

  /// 单机拨号控制接口路径（开始/暂停/继续/停止/重播/下一个）。
  static const String dialControlPath = '/api/wps/dial-control';

  /// 手机拨号实时状态（含倒计时）查询接口路径。
  static const String statusPath = '/api/wps/status';

  /// 鉴权方案（`Authorization: Bearer <token>`）。
  static const String authScheme = 'Bearer';

  // 统一响应 code 取值（与任务书一致）。
  static const String codeOk = 'OK';
  static const String codeEmptyNumbers = 'EMPTY_NUMBERS';
  static const String codeNoOnlinePhone = 'NO_ONLINE_PHONE';
  static const String codeNoTargetDevice = 'NO_TARGET_DEVICE';
  static const String codeDeviceOffline = 'DEVICE_OFFLINE';
  static const String codeInvalidToken =
      'INVALID_TOKEN'; // security-ignore 错误码常量值，非真实凭据
  static const String codeInvalidBody = 'INVALID_BODY';
  static const String codeLimitExceeded = 'LIMIT_EXCEEDED';
  static const String codeInternalError = 'INTERNAL_ERROR';

  /// 非回环来源（403）时的附加 code，非任务书枚举但便于排错。
  static const String codeNotLoopback = 'NOT_LOOPBACK';

  // 统一错误码（响应体 error 字段）。
  static const String errorInvalidBody = 'invalid_body';
  static const String errorInvalidToken =
      'invalid_token'; // security-ignore 错误码常量值，非真实凭据
  static const String errorNotLoopback = 'not_loopback';
  static const String errorNoOnlineDevice = 'no_online_device';
  static const String errorMethodNotAllowed = 'method_not_allowed';
}
