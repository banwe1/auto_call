import 'package:auto_call_contract/auto_call_contract.dart';

/// 拨号控制台单一状态源（任务书 §3/§11）。
///
/// 负责：`direct`（立即自动拨号页）/ `task`（待启动批次页）两个独立子状态的
/// 草稿与最近结果、全局递增 `revision`、按 `deviceId` 的占用互斥，以及 action 分发。
/// 真正的下发改由注入的闭包完成（复用 [PcHubServer] 的会话与下发能力），
/// 本类不直接持有网络对象，便于单测。
class ConsoleController {
  ConsoleController({
    required this.deviceSnapshot,
    required this.sendDialTask,
    required this.sendControl,
    required this.requestBatches,
    required this.isOnline,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  /// 返回已知设备快照（含 online / running / paused / batches 等）。
  final List<Map<String, dynamic>> Function() deviceSnapshot;

  /// 只向指定设备下发拨号任务；返回是否至少一台在线。
  final bool Function(List<String> deviceIds, DialTask task) sendDialTask;

  /// 只向指定设备下发拨号控制；返回是否至少一台在线。
  final bool Function(List<String> deviceIds, DialControl control) sendControl;

  /// 只向指定设备请求批次列表。
  final void Function(List<String> deviceIds, String requestId) requestBatches;

  /// 设备是否在线。
  final bool Function(String deviceId) isOnline;

  final DateTime Function() _clock;

  int _revision = 0;
  DateTime? _updatedAt;

  /// 版本变化监听：PC 界面据此即时重绘，Hub 长轮询据此唤醒等待者。
  final List<void Function()> _revisionListeners = <void Function()>[];

  void addRevisionListener(void Function() listener) {
    _revisionListeners.add(listener);
  }

  void removeRevisionListener(void Function() listener) {
    _revisionListeners.remove(listener);
  }

  /// 控制台自身记录的占用：deviceId -> 占用者标签（direct/batch taskId）。
  final Map<String, String> _busy = <String, String>{};

  final Map<String, dynamic> _direct = <String, dynamic>{
    'draftNumbers': <String>[],
    'selectedDeviceIds': <String>[],
    'simStrategy': 'auto',
    'limits': <String, dynamic>{
      'perPhoneLimit': 10,
      'roundsPerPhone': 1,
      'totalLimit': 0,
      'intervalSec': 15,
    },
    'preview': <String, dynamic>{'total': 0, 'invalid': 0, 'duplicates': 0},
    'currentTaskId': '',
    'lastResult': null,
  };

  final Map<String, dynamic> _task = <String, dynamic>{
    'selectedBatchId': '',
    'selectedDeviceIds': <String>[],
    'simStrategy': 'auto',
    'limits': <String, dynamic>{
      'perPhoneLimit': 10,
      'roundsPerPhone': 1,
      'totalLimit': 0,
      'intervalSec': 15,
    },
    'currentBatchId': '',
    'currentTaskId': '',
    'lastResult': null,
  };

  /// 客户端上报的页面状态（前台 / 是否在拨号页），供即时校验硬门禁使用。
  final Map<String, dynamic> _pageState = <String, dynamic>{};

  /// 已消费的幂等键（`requestId` / `draftId`）：同一请求重复到达时不再下发。
  final Set<String> _consumed = <String>{};

  int get revision => _revision;

  ConsoleState snapshot() {
    final List<Map<String, dynamic>> devices = deviceSnapshot();
    return ConsoleState(
      revision: _revision,
      direct: <String, dynamic>{
        ..._direct,
        'clientPage': _pageState[ConsoleApi.pageDirect] ?? <String, dynamic>{},
      },
      task: <String, dynamic>{
        ..._task,
        'clientPage': _pageState[ConsoleApi.pageTask] ?? <String, dynamic>{},
      },
      devices: devices,
      updatedAt: _updatedAt,
    );
  }

  void _bump() {
    _revision += 1;
    _updatedAt = _clock();
    for (final void Function() listener in List<void Function()>.of(
      _revisionListeners,
    )) {
      try {
        listener();
      } catch (_) {
        // 单个监听异常不影响其余监听与状态推进。
      }
    }
  }

  /// 外部（如服务端直接下发批次）已改变运行状态时，递增 revision 使轮询端感知刷新。
  void markExternalMutation() {
    _bump();
  }

  /// 手机回执：被拒时清除该设备占用并刷新，避免「被拒一次就永久忙」。
  void onDialAck(
    String deviceId,
    String taskId,
    bool accepted,
    String reason,
    String code,
  ) {
    if (!accepted) {
      _busy.remove(deviceId);
    }
    _bump();
  }

  /// 手机回传状态：未运行（且非待启动）时解除占用，避免自然结束后长期「假忙」。
  ///
  /// 无论运行与否都递增版本：拨号中的「第几个 / 倒计时 / 结果」等进度变化要能
  /// 唤醒 PC 界面监听与 WPS 长轮询，否则两端的进度会停在旧值。
  void onDialStatus(String deviceId, bool running, String phase) {
    if (!running && phase != 'pending') {
      _busy.remove(deviceId);
    }
    _bump();
  }

  /// 判断设备是否占用：控制台登记或手机回传正在运行/暂停。
  bool _deviceBusy(String deviceId) {
    if (_busy.containsKey(deviceId)) return true;
    for (final Map<String, dynamic> d in deviceSnapshot()) {
      if (d['deviceId'] == deviceId) {
        return d['running'] == true || d['paused'] == true;
      }
    }
    return false;
  }

  ConsoleActionResult _ok() {
    _bump();
    return ConsoleActionResult(
      success: true,
      code: ConsoleApi.codeOk,
      message: '成功',
      revision: _revision,
      state: snapshot(),
    );
  }

  ConsoleActionResult _reject(String code, String message) =>
      ConsoleActionResult(
        success: false,
        code: code,
        message: message,
        revision: _revision,
      );

  /// 幂等键：优先 `requestId`，其次 `draftId`；为空表示不参与去重。
  String _requestKey(Map<String, dynamic> body) =>
      '${body['requestId'] ?? body['draftId'] ?? ''}'.trim();

  /// 重复请求的返回：成功但不改变 revision、不重复下发。
  ConsoleActionResult _duplicate() => ConsoleActionResult(
    success: true,
    code: ConsoleApi.codeOk,
    message: '重复请求，已忽略',
    revision: _revision,
    state: snapshot(),
  );

  List<String> _stringList(Object? raw) => raw is List
      ? raw.map((Object? e) => '${e ?? ''}').toList(growable: false)
      : <String>[];

  /// 参数校准（任务书 §12.2）：单机 0–100 / 轮次 1–10 / 间隔 0–120 / 总量 ≥0。
  Map<String, dynamic> _limits(Map<String, dynamic> body) {
    final int per = _intOf(body['perPhoneLimit'], 10).clamp(0, 100);
    final int rounds = _intOf(body['roundsPerPhone'], 1).clamp(1, 10);
    final int interval = _intOf(body['intervalSec'], 0).clamp(0, 120);
    final int totalRaw = _intOf(body['totalLimit'], 0);
    return <String, dynamic>{
      'perPhoneLimit': per,
      'roundsPerPhone': rounds,
      'totalLimit': totalRaw < 0 ? 0 : totalRaw,
      'intervalSec': interval,
    };
  }

  int _intOf(Object? raw, int fallback) {
    if (raw is num) return raw.toInt();
    return int.tryParse('${raw ?? ''}') ?? fallback;
  }

  /// 统一 action 入口；`body` 需含 `action`，其余按动作读取。
  ConsoleActionResult handleAction(Map<String, dynamic> body) {
    final String action = '${body['action'] ?? ''}'.trim();
    final String page = '${body['page'] ?? ''}'.trim();
    switch (action) {
      case ConsoleApi.actionReportPageState:
        final String p = page.isEmpty ? ConsoleApi.pageDirect : page;
        _pageState[p] = <String, dynamic>{
          'onDialPage': body['onDialPage'] == true,
          'foreground': body['foreground'] == true,
          'at': _clock().toIso8601String(),
        };
        return _ok();

      case ConsoleApi.actionSelectDevices:
        final List<String> ids = _stringList(body['deviceIds']);
        if (page == ConsoleApi.pageTask) {
          _task['selectedDeviceIds'] = ids;
        } else {
          _direct['selectedDeviceIds'] = ids;
        }
        return _ok();

      case ConsoleApi.actionSelectBatch:
        _task['selectedBatchId'] = '${body['batchId'] ?? ''}'.trim();
        return _ok();

      case ConsoleApi.actionSetSimStrategy:
        final String strategy = '${body['simStrategy'] ?? 'auto'}'.trim();
        final String s = strategy.isEmpty ? 'auto' : strategy;
        if (page == ConsoleApi.pageTask) {
          _task['simStrategy'] = s;
        } else {
          _direct['simStrategy'] = s;
        }
        return _ok();

      case ConsoleApi.actionSetLimits:
        final Map<String, dynamic> limits = _limits(body);
        if (page == ConsoleApi.pageTask) {
          _task['limits'] = limits;
        } else {
          _direct['limits'] = limits;
        }
        return _ok();

      case ConsoleApi.actionUpdateDraftPreview:
        final List<String> numbers = _stringList(body['numbers']);
        _direct['draftNumbers'] = numbers;
        _direct['preview'] = _previewOf(numbers);
        return _ok();

      case ConsoleApi.actionDirectDial:
        return _directDial(body);

      case ConsoleApi.actionSendDialTask:
        return _sendDialTask(body);

      case ConsoleApi.actionStartBatch:
        return _startBatch(body);

      case ConsoleApi.actionPauseBatch:
        return _control('pause');
      case ConsoleApi.actionResumeBatch:
        return _control('resume');
      case ConsoleApi.actionNextNumber:
        return _control('next');
      case ConsoleApi.actionRetryFailed:
        return _control('redial');
      case ConsoleApi.actionStopBatch:
        return _stop();

      case ConsoleApi.actionRefreshBatch:
        final List<String> raw = _stringList(body['deviceIds']);
        final List<String> ids = raw.isEmpty
            ? _stringList(_task['selectedDeviceIds'])
            : raw;
        final String rid = 'console_b_${_clock().millisecondsSinceEpoch}';
        if (ids.isNotEmpty) requestBatches(ids, rid);
        return _ok();

      case ConsoleApi.actionRemovePendingNumber:
        return _removePending(body, restore: false);
      case ConsoleApi.actionRestorePendingNumber:
        return _removePending(body, restore: true);

      default:
        return _reject(ConsoleApi.reasonInvalidState, '不支持的 action：$action');
    }
  }

  Map<String, dynamic> _previewOf(List<String> numbers) {
    final Set<String> seen = <String>{};
    int invalid = 0;
    int dup = 0;
    for (final String n in numbers) {
      final String t = n.trim();
      if (t.isEmpty) continue;
      if (!RegExp(r'^\+?\d{3,20}$').hasMatch(t)) invalid += 1;
      if (!seen.add(t)) dup += 1;
    }
    return <String, dynamic>{
      'total': numbers.where((String n) => n.trim().isNotEmpty).length,
      'invalid': invalid,
      'duplicates': dup,
    };
  }

  List<String> _currentTargets(String page) => _stringList(
    page == ConsoleApi.pageTask
        ? _task['selectedDeviceIds']
        : _direct['selectedDeviceIds'],
  );

  ConsoleActionResult _directDial(Map<String, dynamic> body) {
    final String reqKey = _requestKey(body);
    if (reqKey.isNotEmpty && _consumed.contains(reqKey)) {
      return _duplicate();
    }
    final List<String> ids = _currentTargets(ConsoleApi.pageDirect);
    final List<String> numbers = _stringList(_direct['draftNumbers'])
        .map((String n) => n.trim())
        .where((String n) => n.isNotEmpty)
        .toList(growable: false);
    if (ids.isEmpty) {
      return _reject(ConsoleApi.reasonInvalidState, '请先选择拨号设备');
    }
    if (numbers.isEmpty) {
      return _reject(ConsoleApi.reasonInvalidState, '号码列表为空');
    }
    final List<String> offline = ids
        .where((String id) => !isOnline(id))
        .toList(growable: false);
    if (offline.isNotEmpty) {
      return _reject(
        ConsoleApi.reasonDeviceOffline,
        '存在离线设备：${offline.join(',')}',
      );
    }
    final List<String> busy = ids.where(_deviceBusy).toList(growable: false);
    if (busy.isNotEmpty) {
      return _reject(ConsoleApi.reasonDeviceBusy, '设备正忙：${busy.join(',')}');
    }
    final String taskId = 'direct_${_clock().millisecondsSinceEpoch}';
    final List<DialTaskItem> items = <DialTaskItem>[
      for (int i = 0; i < numbers.length; i++)
        DialTaskItem(uid: 'd$i', phone: numbers[i]),
    ];
    final dynamic lim = _direct['limits'];
    final int intervalSec = lim is Map ? _intOf(lim['intervalSec'], 0) : 0;
    final DialTask task = DialTask(
      taskId: taskId,
      batchName: '立即拨号',
      items: items,
      intervalSec: intervalSec,
      autoStart: true,
    );
    final bool sent = sendDialTask(ids, task);
    if (!sent) {
      return _reject(ConsoleApi.reasonDeviceOffline, '目标手机已离线');
    }
    for (final String id in ids) {
      _busy[id] = taskId;
    }
    _direct['currentTaskId'] = taskId;
    _direct['lastResult'] = <String, dynamic>{
      'taskId': taskId,
      'accepted': true,
      'total': numbers.length,
      'at': _clock().toIso8601String(),
    };
    if (reqKey.isNotEmpty) _consumed.add(reqKey);
    return _ok();
  }

  ConsoleActionResult _sendDialTask(Map<String, dynamic> body) {
    final String reqKey = _requestKey(body);
    if (reqKey.isNotEmpty && _consumed.contains(reqKey)) {
      return _duplicate();
    }
    final List<String> ids = _currentTargets(ConsoleApi.pageTask);
    final String batchId = '${_task['selectedBatchId'] ?? ''}'.trim();
    if (ids.isEmpty) {
      return _reject(ConsoleApi.reasonInvalidState, '请先选择拨号设备');
    }
    if (batchId.isEmpty) {
      return _reject(ConsoleApi.reasonBatchNotFound, '请先选择批次');
    }
    final List<String> offline = ids
        .where((String id) => !isOnline(id))
        .toList(growable: false);
    if (offline.isNotEmpty) {
      return _reject(
        ConsoleApi.reasonDeviceOffline,
        '存在离线设备：${offline.join(',')}',
      );
    }
    final List<String> busy = ids.where(_deviceBusy).toList(growable: false);
    if (busy.isNotEmpty) {
      return _reject(ConsoleApi.reasonDeviceBusy, '设备正忙：${busy.join(',')}');
    }
    // 进入 PENDING_START：仅装载，不自动拨号。
    final bool sent = sendControl(
      ids,
      DialControl(taskId: '', action: 'arm_batch', batchId: batchId),
    );
    if (!sent) {
      return _reject(ConsoleApi.reasonDeviceOffline, '目标手机已离线');
    }
    _task['currentBatchId'] = batchId;
    _task['lastResult'] = <String, dynamic>{
      'batchId': batchId,
      'accepted': true,
      'state': ConsoleApi.batchPendingStart,
      'at': _clock().toIso8601String(),
    };
    if (reqKey.isNotEmpty) _consumed.add(reqKey);
    return _ok();
  }

  ConsoleActionResult _startBatch(Map<String, dynamic> body) {
    final List<String> ids = _currentTargets(ConsoleApi.pageTask);
    String batchId = '${body['batchId'] ?? ''}'.trim();
    if (batchId.isEmpty) {
      batchId = '${_task['currentBatchId'] ?? ''}'.trim();
    }
    if (batchId.isEmpty) {
      batchId = '${_task['selectedBatchId'] ?? ''}'.trim();
    }
    if (ids.isEmpty) {
      return _reject(ConsoleApi.reasonInvalidState, '请先选择拨号设备');
    }
    if (batchId.isEmpty) {
      return _reject(ConsoleApi.reasonBatchNotFound, '请先选择批次');
    }
    final List<String> busy = ids.where(_deviceBusy).toList(growable: false);
    if (busy.isNotEmpty) {
      return _reject(ConsoleApi.reasonDeviceBusy, '设备正忙：${busy.join(',')}');
    }
    // 方案乙：不再单独提供“发送/装载”步骤，点“启动”时若该批次尚未装载则先装载。
    if ('${_task['currentBatchId'] ?? ''}'.trim() != batchId) {
      final bool armed = sendControl(
        ids,
        DialControl(taskId: '', action: 'arm_batch', batchId: batchId),
      );
      if (!armed) {
        return _reject(ConsoleApi.reasonDeviceOffline, '目标手机已离线');
      }
      _task['currentBatchId'] = batchId;
    }
    final String taskId = 'batch_${_clock().millisecondsSinceEpoch}';
    final bool sent = sendControl(
      ids,
      DialControl(taskId: taskId, action: 'start_batch', batchId: batchId),
    );
    if (!sent) {
      return _reject(ConsoleApi.reasonDeviceOffline, '目标手机已离线');
    }
    for (final String id in ids) {
      _busy[id] = taskId;
    }
    _task['currentTaskId'] = taskId;
    _task['currentBatchId'] = batchId;
    _task['lastResult'] = <String, dynamic>{
      'taskId': taskId,
      'batchId': batchId,
      'accepted': true,
      'state': ConsoleApi.batchRunning,
      'at': _clock().toIso8601String(),
    };
    return _ok();
  }

  ConsoleActionResult _control(String mobileAction) {
    // 暂停/继续/下一个同时作用于「待启动批次页」与「立即拨号页」已选设备，
    // 使两个页面都能控制各自正在进行的拨号。
    final List<String> ids = <String>{
      ..._currentTargets(ConsoleApi.pageTask),
      ..._currentTargets(ConsoleApi.pageDirect),
    }.toList(growable: false);
    final String taskTask = '${_task['currentTaskId'] ?? ''}'.trim();
    final String taskId = taskTask.isNotEmpty
        ? taskTask
        : '${_direct['currentTaskId'] ?? ''}'.trim();
    if (ids.isEmpty) {
      return _reject(ConsoleApi.reasonInvalidState, '当前无运行设备');
    }
    final bool sent = sendControl(
      ids,
      DialControl(taskId: taskId, action: mobileAction),
    );
    if (!sent) {
      return _reject(ConsoleApi.reasonDeviceOffline, '目标手机已离线');
    }
    _task['lastResult'] = <String, dynamic>{
      'action': mobileAction,
      'accepted': true,
      'at': _clock().toIso8601String(),
    };
    return _ok();
  }

  ConsoleActionResult _stop() {
    final List<String> ids = <String>{
      ..._currentTargets(ConsoleApi.pageTask),
      ..._currentTargets(ConsoleApi.pageDirect),
      ..._busy.keys,
    }.toList(growable: false);
    if (ids.isEmpty) {
      return _reject(ConsoleApi.reasonInvalidState, '当前无运行设备');
    }
    final String taskId =
        '${_task['currentTaskId'] ?? _direct['currentTaskId'] ?? ''}'.trim();
    final bool sent = sendControl(
      ids,
      DialControl(taskId: taskId, action: 'stop'),
    );
    if (!sent) {
      return _reject(ConsoleApi.reasonDeviceOffline, '目标手机已离线');
    }
    for (final String id in ids) {
      _busy.remove(id);
    }
    _task['currentTaskId'] = '';
    _direct['currentTaskId'] = '';
    _task['lastResult'] = <String, dynamic>{
      'action': 'stop',
      'accepted': true,
      'state': ConsoleApi.batchStopped,
      'at': _clock().toIso8601String(),
    };
    return _ok();
  }

  ConsoleActionResult _removePending(
    Map<String, dynamic> body, {
    required bool restore,
  }) {
    final List<String> numbers = List<String>.from(
      _stringList(_direct['draftNumbers']),
    );
    final int index = _intOf(body['index'], -1);
    final String phone = '${body['phone'] ?? ''}'.trim();
    if (restore) {
      if (phone.isNotEmpty) numbers.add(phone);
    } else if (index >= 0 && index < numbers.length) {
      numbers.removeAt(index);
    } else if (phone.isNotEmpty) {
      numbers.remove(phone);
    } else {
      return _reject(ConsoleApi.reasonInvalidState, '缺少 index 或 phone');
    }
    _direct['draftNumbers'] = numbers;
    _direct['preview'] = _previewOf(numbers);
    return _ok();
  }
}
