/// 拨号控制台（Console）本机回环接口契约常量。
///
/// 任务书《WPS 插件与 PC 端联动拨号控制台》§11。PC 与 WPS 双页控制台
/// 通过此一族接口读写统一状态；按 Q3 决策最终统一到此接口（替换旧 /api/wps/*）。
class ConsoleApi {
  ConsoleApi._();

  static const String statePath = '/api/console/state';
  static const String batchesPath = '/api/console/batches';
  static const String devicesPath = '/api/console/devices';
  static const String actionPath = '/api/console/action';

  /// 兼容旧 WPS 的固定 Token 头；同时支持 `Authorization: Bearer`。
  static const String tokenHeader = 'X-Autocall-Token';
  static const String authScheme = 'Bearer';

  // 批次状态（任务书 §3.2）。
  static const String batchPendingStart = 'PENDING_START';
  static const String batchRunning = 'RUNNING';
  static const String batchPaused = 'PAUSED';
  static const String batchStopped = 'STOPPED';
  static const String batchCompleted = 'COMPLETED';
  static const String batchFailed = 'FAILED';

  // 结果码。
  static const String codeOk = 'OK';
  static const String codeInvalidBody = 'INVALID_BODY';
  static const String codeInvalidToken =
      'INVALID_TOKEN'; // security-ignore 错误码常量值，非真实凭据
  static const String codeNotLoopback = 'NOT_LOOPBACK';

  // 拒绝原因码（任务书 §11.6）。
  static const String reasonNotOnDialPage = 'NOT_ON_DIAL_PAGE';
  static const String reasonForegroundRequired = 'FOREGROUND_REQUIRED';
  static const String reasonDeviceOffline = 'DEVICE_OFFLINE';
  static const String reasonDeviceBusy = 'DEVICE_BUSY';
  static const String reasonInCall = 'IN_CALL';
  static const String reasonBatchNotFound = 'BATCH_NOT_FOUND';
  static const String reasonBatchStopped = 'BATCH_STOPPED';
  static const String reasonInvalidState = 'INVALID_STATE';

  // action 名称（任务书 §11.2）。
  static const String actionSelectDevices = 'select_devices';
  static const String actionSelectBatch = 'select_batch';
  static const String actionUpdateDraftPreview = 'update_draft_preview';
  static const String actionSetSimStrategy = 'set_sim_strategy';
  static const String actionSetLimits = 'set_limits';
  static const String actionDirectDial = 'direct_dial';
  static const String actionSendDialTask = 'send_dial_task';

  /// 从号码列表按容量分配到所选手机、创建待启动批次（供 WPS 预览页统一走 console）。
  static const String actionCreateTask = 'create_task';
  static const String actionStartBatch = 'start_batch';
  static const String actionPauseBatch = 'pause_batch';
  static const String actionResumeBatch = 'resume_batch';
  static const String actionStopBatch = 'stop_batch';
  static const String actionNextNumber = 'next_number';
  static const String actionRefreshBatch = 'refresh_batch';
  static const String actionRetryFailed = 'retry_failed';
  static const String actionRemovePendingNumber = 'remove_pending_number';
  static const String actionRestorePendingNumber = 'restore_pending_number';
  static const String actionReportPageState = 'report_page_state';

  // 页面标识。
  static const String pageDirect = 'direct';
  static const String pageTask = 'task';
}
