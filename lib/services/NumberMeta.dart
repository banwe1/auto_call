import 'dart:convert';
import 'dart:math';

import '../constants/AppConstants.dart';
import '../viewmodels/Customer.dart';

/// 号码在拨号任务中的元数据。
///
/// 为了不破坏已发布版本的 Isar 数据库结构（本机无法运行 build_runner，
/// CI 也不生成 Isar 代码），这些字段统一以 JSON 形式存放于 [Customer.note]，
/// 与导入时写入的 `batchId` / `remark` / `industries` 等键完全兼容：
///
/// ```json
/// {
///   "batchId": "b_1732...",        // 所属批次（任务）
///   "batch": "11月客户名单",
///   "remark": "备注",
///   "category": "dial_task",
///   "backupPhone": "138...",
///   "industries": ["建材"],
///   "dialed": true,                // 是否已拨打
///   "connected": true,             // 最近一次是否接通
///   "dur": 122,                    // 最近一次通话时长（秒）
///   "dialedAt": "2026-11-27T17:14:08.000", // 最近一次拨打时间
///   "dialCount": 3,                // 累计拨打次数
///   "dialTimes": ["2026-11-27T17:14:08.000"], // 近 30 天拨打时间
///   "mark": 1,                     // 情况：0 未知 / 1 客户 / 2 无用
///   "customerAt": "2026-11-27T17:20:00.000"   // 标记为客户的时间
/// }
/// ```
class NumberMeta {
  NumberMeta._();

  /// 情况：未知（默认）
  static const int markUnknown = 0;

  /// 情况：客户
  static const int markCustomer = 1;

  /// 情况：无用
  static const int markUseless = 2;

  /// 情况的显示文案，索引即 mark 值
  static const List<String> markLabels = <String>['未知', '客户', '无用'];

  static String markLabel(int mark) {
    if (mark < 0 || mark >= markLabels.length) return markLabels[markUnknown];
    return markLabels[mark];
  }

  // ---------------- 读 ----------------

  /// 取出 note 里的完整 JSON（损坏或为空时返回空 Map）
  ///
  /// 结果按 Customer 对象缓存，并以 note 原文校验有效性，
  /// 避免列表筛选/排序时对同一号码反复 jsonDecode。
  static Map<String, dynamic> raw(Customer customer) {
    final String note = customer.note ?? '';
    final _CachedMeta? cached = _cache[customer];
    if (cached != null && cached.note == note) {
      return Map<String, dynamic>.from(cached.data);
    }
    final Map<String, dynamic> data = _decode(note);
    _cache[customer] = _CachedMeta(note, data);
    return Map<String, dynamic>.from(data);
  }

  static final Expando<_CachedMeta> _cache = Expando<_CachedMeta>('NumberMeta');

  static Map<String, dynamic> _decode(String note) {
    if (note.trim().isEmpty) return <String, dynamic>{};
    try {
      final dynamic decoded = jsonDecode(note);
      if (decoded is Map) {
        return decoded.map(
          (dynamic key, dynamic value) =>
              MapEntry<String, dynamic>(key.toString(), value),
        );
      }
    } catch (_) {
      // 老数据不是 JSON，忽略
    }
    return <String, dynamic>{};
  }

  // ---------------- 同步元数据（UID / 版本 / 软删除） ----------------

  static final Random _random = Random.secure();

  /// 全局联系人 UID（同步锚点，存于 note.uid）。
  static String uidOf(Customer customer) {
    final dynamic value = raw(customer)['uid'];
    return value is String ? value.trim() : '';
  }

  /// 生成新的联系人 UID（16 字节随机数的十六进制）。
  static String newUid() {
    final StringBuffer buffer = StringBuffer();
    for (int i = 0; i < 16; i++) {
      buffer.write(_random.nextInt(256).toRadixString(16).padLeft(2, '0'));
    }
    return buffer.toString();
  }

  /// 确保客户有 UID 并返回它；没有时写入 note。
  static String ensureUid(Customer customer) {
    final String existing = uidOf(customer);
    if (existing.isNotEmpty) return existing;
    final String uid = newUid();
    final Map<String, dynamic> data = raw(customer)..['uid'] = uid;
    _write(customer, data);
    return uid;
  }

  static int versionOf(Customer customer) {
    final dynamic value = raw(customer)['version'];
    return value is num ? value.toInt() : 0;
  }

  static DateTime? updatedAtOf(Customer customer) {
    final dynamic value = raw(customer)['updatedAt'];
    if (value is! String) return null;
    return DateTime.tryParse(value);
  }

  static DateTime? deletedAtOf(Customer customer) {
    final dynamic value = raw(customer)['deletedAt'];
    if (value is! String) return null;
    return DateTime.tryParse(value);
  }

  static bool isDeleted(Customer customer) => isDeletedFromMeta(raw(customer));

  /// 基于已解析的 note Map 判断是否已软删除，供批量索引避免重复解析。
  static bool isDeletedFromMeta(Map<String, dynamic> data) =>
      _dateValue(data['deletedAt']) != null;

  /// 首次补齐同步元数据（不递增版本），用于加载旧数据/导入。
  static bool ensureSyncMeta(Customer customer, {DateTime? at}) {
    final Map<String, dynamic> data = raw(customer);
    bool changed = false;
    final String uid = (data['uid'] as String?)?.trim() ?? '';
    if (uid.isEmpty) {
      data['uid'] = newUid();
      changed = true;
    }
    final int version = (data['version'] as num?)?.toInt() ?? 0;
    if (version <= 0) {
      data['version'] = 1;
      changed = true;
    }
    final String updatedAt = (data['updatedAt'] as String?)?.trim() ?? '';
    if (updatedAt.isEmpty) {
      data['updatedAt'] = (at ?? DateTime.now()).toIso8601String();
      changed = true;
    }
    if (changed) _write(customer, data);
    return changed;
  }

  /// 保存前更新同步元数据：确保 UID，版本 +1，刷新更新时间。
  static void prepareForSave(Customer customer, {DateTime? at}) {
    final Map<String, dynamic> data = raw(customer);
    final String uid = (data['uid'] as String?)?.trim() ?? '';
    if (uid.isEmpty) data['uid'] = newUid();
    final int version = (data['version'] as num?)?.toInt() ?? 0;
    data['version'] = version + 1;
    data['updatedAt'] = (at ?? DateTime.now()).toIso8601String();
    _write(customer, data);
  }

  /// 软删除：保留 tombstone 供同步端删除。
  static void markDeleted(Customer customer, {DateTime? at}) {
    final Map<String, dynamic> data = raw(customer);
    final String stamp = (at ?? DateTime.now()).toIso8601String();
    data['deletedAt'] = stamp;
    data['updatedAt'] = stamp;
    data['version'] = ((data['version'] as num?)?.toInt() ?? 0) + 1;
    _write(customer, data);
  }

  /// 旧数据迁移：plot + room + name + area 合并进 Customer.name，并移除
  /// sex/plot/room/area。只应在加载旧数据时调用一次。
  static bool migrateLegacyProfile(Customer customer) {
    final Map<String, dynamic> data = raw(customer);
    final String plot = _legacyText(data['plot']);
    final String room = _legacyText(data['room']);
    final String area = _legacyText(data['area']);
    final bool hasLegacy = data.containsKey('plot') ||
        data.containsKey('room') ||
        data.containsKey('area') ||
        data.containsKey('sex');
    if (!hasLegacy) return false;
    if (plot.isNotEmpty || room.isNotEmpty || area.isNotEmpty) {
      final String current = customer.name.trim();
      customer.name = <String>[plot, room, current, area]
          .where((String e) => e.isNotEmpty)
          .join();
    }
    data.remove('plot');
    data.remove('room');
    data.remove('area');
    data.remove('sex');
    _write(customer, data);
    return true;
  }

  static String _legacyText(dynamic value) =>
      value is String ? value.trim() : '';

  static String batchIdOf(Customer customer) {
    final dynamic value = raw(customer)['batchId'];
    return value is String ? value.trim() : '';
  }

  static bool hasBatch(Customer customer) => batchIdOf(customer).isNotEmpty;

  /// 任务号码关联的原客户 ID（只有批量加入任务生成的号码记录才有）
  static String profileIdOf(Customer customer) {
    final dynamic value = raw(customer)['profileId'];
    return value is String ? value.trim() : '';
  }

  /// 任务记录关联的原客户 UID（新模型，优先使用）
  static String contactUidOf(Customer customer) {
    final dynamic value = raw(customer)['contactUid'];
    return value is String ? value.trim() : '';
  }

  /// 是否是为批量拨号任务生成的号码记录（不是独立客户）
  static bool isTaskNumber(Customer customer) =>
      contactUidOf(customer).isNotEmpty || profileIdOf(customer).isNotEmpty;

  /// 任务号码槽位：1=电话1，2=电话2；普通记录默认 1
  static int phoneSlotOf(Customer customer) {
    final dynamic value = raw(customer)['phoneSlot'];
    return value is num && value.toInt() == 2 ? 2 : 1;
  }

  static String? remarkOf(Customer customer) {
    final dynamic value = raw(customer)['remark'];
    if (value is String && value.trim().isNotEmpty) return value.trim();
    return null;
  }

  static String? backupPhoneOf(Customer customer) {
    final dynamic value = raw(customer)['backupPhone'];
    if (value is String && value.trim().isNotEmpty) return value.trim();
    return null;
  }

  /// 客户标签（预设：到店/已签/微信/外地/春节 + 自定义），存于 note.tags。
  ///
  /// 兼容旧数据：note.tags 为空时回退读取旧的 note.industries（原「行业信息」），
  /// 使历史填写内容不会丢失，统一按标签展示。
  static List<String> tagsOf(Customer customer) {
    final Map<String, dynamic> data = raw(customer);
    final List<String> tags = _stringList(data['tags']);
    if (tags.isNotEmpty) return tags;
    return _stringList(data['industries']);
  }

  static List<String> _stringList(dynamic value) {
    if (value is! List) return <String>[];
    return value
        .whereType<String>()
        .map((String e) => e.trim())
        .where((String e) => e.isNotEmpty)
        .toList();
  }

  /// 是否已收藏（note.fav）
  static bool isFavorite(Customer customer) => raw(customer)['fav'] == true;

  /// 设置收藏状态
  static void setFavorite(Customer customer, bool favorite) {
    final Map<String, dynamic> data = raw(customer);
    if (favorite) {
      data['fav'] = true;
    } else {
      data.remove('fav');
    }
    _write(customer, data);
  }

  /// 写入标签，并移除旧的 industries 键，避免两处数据并存
  static void setTags(Customer customer, List<String> tags) {
    final Map<String, dynamic> data = raw(customer);
    final List<String> cleaned = <String>[];
    for (final String tag in tags) {
      final String value = tag.trim();
      if (value.isNotEmpty && !cleaned.contains(value)) cleaned.add(value);
    }
    if (cleaned.isEmpty) {
      data.remove('tags');
    } else {
      data['tags'] = cleaned;
    }
    data.remove('industries');
    _write(customer, data);
  }

  static bool isDialed(Customer customer) => raw(customer)['dialed'] == true;

  static bool isConnected(Customer customer) =>
      raw(customer)['connected'] == true;

  static int durationSecOf(Customer customer) {
    final dynamic value = raw(customer)['dur'];
    return value is num ? value.toInt() : 0;
  }

  static DateTime? dialedAtOf(Customer customer) =>
      _dateValue(raw(customer)['dialedAt']);

  static int markOf(Customer customer) {
    final dynamic value = raw(customer)['mark'];
    return value is num ? value.toInt() : markUnknown;
  }

  static int dialCountOf(Customer customer) {
    final dynamic value = raw(customer)['dialCount'];
    return value is num ? value.toInt() : 0;
  }

  /// 近 30 天拨打次数（base 的「2次（30天内）」）
  static int dialCount30Of(Customer customer) {
    final dynamic times = raw(customer)['dialTimes'];
    if (times is! List) return dialCountOf(customer);
    final DateTime threshold =
        DateTime.now().subtract(const Duration(days: 30));
    int count = 0;
    for (final dynamic item in times) {
      if (item is! String) continue;
      final DateTime? parsed = DateTime.tryParse(item);
      if (parsed != null && parsed.isAfter(threshold)) count++;
    }
    return count;
  }

  /// 是否应出现在「客户」列表：
  /// 1) 被标记为「客户」的任务号码；
  /// 2) 不属于任何批次的老数据（手工添加的客户，没有 batchId）。
  ///
  /// 导入的任务号码在未标记前不会进入客户列表——
  /// 「没有联系，怎么会成为客户」。
  static bool isCustomer(Customer customer) =>
      isCustomerFromMeta(raw(customer));

  /// 基于已解析的 note Map 判断是否应出现在客户列表，供批量索引使用。
  static bool isCustomerFromMeta(Map<String, dynamic> data) {
    // 批量任务生成的号码记录只是拨号快照，不是独立客户；
    // 它通过 note.contactUid/profileId 关联回原客户，避免客户列表出现重复行。
    if (_legacyText(data['contactUid']).isNotEmpty ||
        _legacyText(data['profileId']).isNotEmpty) {
      return false;
    }
    final dynamic markValue = data['mark'];
    final int mark = markValue is num ? markValue.toInt() : markUnknown;
    if (mark == markCustomer) return true;
    if (mark == markUseless) return false;
    return _legacyText(data['batchId']).isEmpty;
  }

  // ---------------- 客户资料（单标签 / 类型 / 联络计划 / 跟进记录） ----------------

  /// 旧版跟进状态：不再作为标签，统一归入默认标签「客户」
  static const Set<String> _legacyStatuses = <String>{
    '初访',
    '意向',
    '报价',
    '成交',
    '流失',
    '跟进中',
    '有意向',
    '已成交',
    '无效',
  };

  /// 客户标签（单选）：优先 [Customer.tag]；旧数据 tag 是跟进状态时，
  /// 回退到旧多标签数组的第一个，再兜底默认标签「客户」。
  static String labelOf(Customer customer) =>
      labelFromMeta(customer, raw(customer));

  /// 基于已解析的 note Map 取客户标签，供批量索引避免重复解析。
  static String labelFromMeta(
    Customer customer,
    Map<String, dynamic> data,
  ) {
    final String rawTag = customer.tag.trim();
    if (rawTag.isNotEmpty && !_legacyStatuses.contains(rawTag)) return rawTag;
    final List<String> tags = _stringList(data['tags']);
    if (tags.isNotEmpty) return tags.first;
    final List<String> legacy = _stringList(data['industries']);
    if (legacy.isNotEmpty) return legacy.first;
    return AppConstants.DEFAULT_LABEL;
  }

  /// 设置客户标签（单标签），并移除旧的多标签数组，避免同一数据两种来源
  static void setLabel(Customer customer, String label) {
    final String value = label.trim();
    customer.tag = value.isEmpty ? AppConstants.DEFAULT_LABEL : value;
    final Map<String, dynamic> data = raw(customer);
    data.remove('tags');
    data.remove('industries');
    _write(customer, data);
  }

  /// 客户类型 A~E（未知一律 E）
  static String typeOf(Customer customer) {
    final dynamic value = raw(customer)['type'];
    return AppConstants.normalizeCustomerType(value is String ? value : '');
  }

  static void setType(Customer customer, String type) {
    final Map<String, dynamic> data = raw(customer);
    data['type'] = AppConstants.normalizeCustomerType(type);
    _write(customer, data);
  }

  /// 写入一个纯文本字段；空字符串时移除该键
  static void setText(Customer customer, String key, String value) {
    final String text = value.trim();
    final Map<String, dynamic> data = raw(customer);
    if (text.isEmpty) {
      data.remove(key);
    } else {
      data[key] = text;
    }
    _write(customer, data);
  }

  /// 联络时间（note.contactAt）；未记录时返回 null
  static DateTime? contactAtOf(Customer customer) =>
      _dateValue(raw(customer)['contactAt']);

  /// 实际用于计算/展示的联络时间：联络时间 → 最近拨打时间 → 创建时间
  static DateTime effectiveContactAtOf(Customer customer) {
    return contactAtOf(customer) ?? dialedAtOf(customer) ?? customer.createdAt;
  }

  /// 间隔天数（默认 0，限制在 0 ~ MAX_INTERVAL_DAYS）
  static int intervalDaysOf(Customer customer) =>
      _intervalDaysValue(raw(customer)['intervalDays']);

  /// 下次联络 = 联络时间 + 间隔天数
  static DateTime nextContactOf(Customer customer) =>
      nextContactFromMeta(customer, raw(customer));

  /// 基于已解析的 note Map 计算下次联络时间，供批量索引避免重复解析。
  static DateTime nextContactFromMeta(
    Customer customer,
    Map<String, dynamic> data,
  ) {
    final DateTime effective = _dateValue(data['contactAt']) ??
        _dateValue(data['dialedAt']) ??
        customer.createdAt;
    return effective
        .add(Duration(days: _intervalDaysValue(data['intervalDays'])));
  }

  static DateTime? _dateValue(dynamic value) {
    if (value is! String) return null;
    return DateTime.tryParse(value);
  }

  static int _intervalDaysValue(dynamic value) {
    final int days = value is num ? value.toInt() : 0;
    if (days <= 0) return 0;
    return days > AppConstants.MAX_INTERVAL_DAYS
        ? AppConstants.MAX_INTERVAL_DAYS
        : days;
  }

  static void setContactPlan(
    Customer customer, {
    DateTime? contactAt,
    int? intervalDays,
  }) {
    final Map<String, dynamic> data = raw(customer);
    if (contactAt != null) {
      data['contactAt'] = contactAt.toIso8601String();
    }
    if (intervalDays != null) {
      int days = intervalDays < 0 ? 0 : intervalDays;
      if (days > AppConstants.MAX_INTERVAL_DAYS) {
        days = AppConstants.MAX_INTERVAL_DAYS;
      }
      data['intervalDays'] = days;
    }
    _write(customer, data);
  }

  /// 跟进记录（按时间升序存储；展示时可反向取最新在前）。
  ///
  /// [phoneSlot] 1=电话1（note.records），2=电话2（note.records2）。
  static List<FollowRecord> recordsOf(Customer customer, {int phoneSlot = 1}) {
    final dynamic rawList = raw(customer)[_recordsKey(phoneSlot)];
    if (rawList is! List) return <FollowRecord>[];
    final List<FollowRecord> records = <FollowRecord>[];
    for (final dynamic item in rawList) {
      final FollowRecord? record = FollowRecord.fromJson(item);
      if (record != null) records.add(record);
    }
    records.sort((FollowRecord a, FollowRecord b) => a.at.compareTo(b.at));
    return records;
  }

  static String _recordsKey(int phoneSlot) =>
      phoneSlot == 2 ? 'records2' : 'records';

  /// 指定号码最近一条跟进记录
  static FollowRecord? lastRecordOf(Customer customer, {int phoneSlot = 1}) {
    final List<FollowRecord> records =
        recordsOf(customer, phoneSlot: phoneSlot);
    return records.isEmpty ? null : records.last;
  }

  /// 电话1、电话2 中最新的一条跟进记录
  static FollowRecord? latestRecordOf(Customer customer) {
    final FollowRecord? first = lastRecordOf(customer, phoneSlot: 1);
    final FollowRecord? second = lastRecordOf(customer, phoneSlot: 2);
    if (first == null) return second;
    if (second == null) return first;
    return second.at.isAfter(first.at) ? second : first;
  }

  /// 最新一条记录来自哪个号码槽位（没有记录时返回 1）
  static int latestRecordSlotOf(Customer customer) {
    final FollowRecord? first = lastRecordOf(customer, phoneSlot: 1);
    final FollowRecord? second = lastRecordOf(customer, phoneSlot: 2);
    if (second == null) return 1;
    if (first == null) return 2;
    return second.at.isAfter(first.at) ? 2 : 1;
  }

  /// 新增一条跟进记录（时间默认当前时间，App 端不可修改）
  static void addRecord(
    Customer customer,
    String text, {
    DateTime? at,
    int phoneSlot = 1,
  }) {
    final String content = text.trim();
    if (content.isEmpty) return;
    final DateTime recordAt = at ?? DateTime.now();
    final List<FollowRecord> records = recordsOf(customer, phoneSlot: phoneSlot)
      ..add(FollowRecord(at: recordAt, text: content));
    records.sort((FollowRecord a, FollowRecord b) => a.at.compareTo(b.at));
    _writeRecords(customer, records, phoneSlot: phoneSlot);
    _touchContactAt(customer, recordAt);
  }

  static void setRecords(
    Customer customer,
    List<FollowRecord> records, {
    int phoneSlot = 1,
  }) {
    final List<FollowRecord> sorted = List<FollowRecord>.of(records)
      ..sort((FollowRecord a, FollowRecord b) => a.at.compareTo(b.at));
    _writeRecords(customer, sorted, phoneSlot: phoneSlot);
    if (sorted.isNotEmpty) _touchContactAt(customer, sorted.last.at);
  }

  /// 删除指定记录（按时间 + 内容匹配）；返回是否删除成功
  static bool removeRecord(
    Customer customer,
    FollowRecord record, {
    int phoneSlot = 1,
  }) {
    final List<FollowRecord> records =
        recordsOf(customer, phoneSlot: phoneSlot);
    final int index = records.indexWhere(
      (FollowRecord e) => e.at == record.at && e.text == record.text,
    );
    if (index < 0) return false;
    final bool wasContact = contactAtOf(customer) == record.at;
    records.removeAt(index);
    _writeRecords(customer, records, phoneSlot: phoneSlot);
    // 删掉的正好是联络时间时，回退到剩余记录 / 最近通话中最新的一次
    if (wasContact) {
      final DateTime? latest = _latestInteractionOf(customer);
      final Map<String, dynamic> data = raw(customer);
      if (latest == null) {
        data.remove('contactAt');
      } else {
        data['contactAt'] = latest.toIso8601String();
      }
      _write(customer, data);
    }
    return true;
  }

  static void _writeRecords(
    Customer customer,
    List<FollowRecord> records, {
    int phoneSlot = 1,
  }) {
    final Map<String, dynamic> data = raw(customer);
    final String key = _recordsKey(phoneSlot);
    if (records.isEmpty) {
      data.remove(key);
    } else {
      data[key] =
          records.map((FollowRecord e) => e.toJson()).toList(growable: false);
    }
    _write(customer, data);
  }

  /// 联络时间只向更晚的时间推进
  static void _touchContactAt(Customer customer, DateTime at) {
    final DateTime? current = contactAtOf(customer);
    if (current != null && !at.isAfter(current)) return;
    final Map<String, dynamic> data = raw(customer);
    data['contactAt'] = at.toIso8601String();
    _write(customer, data);
  }

  /// 最近一次互动 = 最近通话 / 电话1记录 / 电话2记录 中最新时间
  static DateTime? _latestInteractionOf(Customer customer) {
    final List<DateTime> times = <DateTime>[];
    final DateTime? dialedAt = dialedAtOf(customer);
    if (dialedAt != null) times.add(dialedAt);
    final FollowRecord? first = lastRecordOf(customer, phoneSlot: 1);
    if (first != null) times.add(first.at);
    final FollowRecord? second = lastRecordOf(customer, phoneSlot: 2);
    if (second != null) times.add(second.at);
    if (times.isEmpty) return null;
    times.sort();
    return times.last;
  }

  // ---------------- 写 ----------------

  static void _write(Customer customer, Map<String, dynamic> data) {
    customer.note = data.isEmpty ? null : jsonEncode(data);
  }

  /// 合并写入若干键（保留其它已有键）
  static void merge(Customer customer, Map<String, dynamic> patch) {
    final Map<String, dynamic> data = raw(customer)..addAll(patch);
    _write(customer, data);
  }

  /// 记录一次拨打结果，同时维护累计次数与近 30 天拨打时间
  static void recordDialResult(
    Customer customer, {
    required bool connected,
    required int durationSec,
    required DateTime dialedAt,
  }) {
    final Map<String, dynamic> data = raw(customer);
    final List<String> times = <String>[];
    final dynamic rawTimes = data['dialTimes'];
    if (rawTimes is List) {
      for (final dynamic item in rawTimes) {
        if (item is String && item.isNotEmpty) times.add(item);
      }
    }
    final String stamp = dialedAt.toIso8601String();
    times.add(stamp);
    final DateTime threshold = dialedAt.subtract(const Duration(days: 30));
    times.removeWhere((String item) {
      final DateTime? parsed = DateTime.tryParse(item);
      return parsed == null || parsed.isBefore(threshold);
    });

    data['dialed'] = true;
    data['connected'] = connected;
    data['dur'] = durationSec < 0 ? 0 : durationSec;
    data['dialedAt'] = stamp;
    data['dialCount'] = ((data['dialCount'] as num?)?.toInt() ?? 0) + 1;
    data['dialTimes'] = times;
    final DateTime? currentContact = contactAtOf(customer);
    if (currentContact == null || dialedAt.isAfter(currentContact)) {
      data['contactAt'] = stamp;
    }
    _write(customer, data);
  }

  /// 设置情况（0 未知 / 1 客户 / 2 无用）
  static void setMark(Customer customer, int mark) {
    final Map<String, dynamic> data = raw(customer);
    data['mark'] = mark;
    if (mark == markCustomer) {
      data['customerAt'] =
          (data['customerAt'] as String?) ?? DateTime.now().toIso8601String();
    } else {
      data.remove('customerAt');
    }
    _write(customer, data);
  }

  /// 设置所属批次
  static void setBatch(Customer customer, String batchId, {String? batchName}) {
    merge(customer, <String, dynamic>{
      'batchId': batchId,
      if (batchName != null) 'batch': batchName,
      'category': 'dial_task',
    });
  }
}

/// 一条跟进记录（存于 note.records，展示格式 `yyyy/MM/dd HH:mm:ss：内容`）
class FollowRecord {
  const FollowRecord({required this.at, required this.text});

  /// 记录时间（App 添加时自动取当前时间）
  final DateTime at;

  /// 记录内容（仅文本）
  final String text;

  static FollowRecord? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    final dynamic atValue = raw['at'];
    final dynamic textValue = raw['text'];
    if (textValue is! String || textValue.trim().isEmpty) return null;
    if (atValue is! String) return null;
    final DateTime? at = DateTime.tryParse(atValue);
    if (at == null) return null;
    return FollowRecord(at: at, text: textValue.trim());
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'at': at.toIso8601String(),
        'text': text,
      };
}

/// [NumberMeta.raw] 的缓存项：note 原文 + 解析结果
class _CachedMeta {
  const _CachedMeta(this.note, this.data);

  final String note;
  final Map<String, dynamic> data;
}
