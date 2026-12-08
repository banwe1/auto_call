import 'package:flutter/material.dart';

/// 应用颜色常量
class AppColors {
  static const Color PRIMARY = Color(0xFF2196F3);
  static const Color BACKGROUND = Color(0xFFF5F7FA);
  static const Color CARD_BACKGROUND = Colors.white;
  static const Color TEXT_PRIMARY = Color(0xFF333333);
  static const Color TEXT_SECONDARY = Color(0xFF999999);
  static const Color DIVIDER = Color(0xFFEEEEEE);
  static const Color SUCCESS = Color(0xFF4CAF50);
  static const Color WARNING = Color(0xFFFFC107);
  static const Color ERROR = Color(0xFFF44336);
  static const Color TEAM_SPACE_BLUE = Color(0xFF4A78F0);
  static const Color MEMBER_BTN_DARK = Color(0xFF2D2D3A);
  static const Color VIP_GOLD = Color(0xFFFFD700);

  /// 跟进状态标签配色：初访蓝 / 意向绿 / 报价红 / 成交橙 / 流失黑
  static const Color FOLLOW_INITIAL = Color(0xFF2196F3);
  static const Color FOLLOW_INTENT = Color(0xFF4CAF50);
  static const Color FOLLOW_QUOTE = Color(0xFFF44336);
  static const Color FOLLOW_DEAL = Color(0xFFFF9800);
  static const Color FOLLOW_LOST = Color(0xFF000000);

  /// 收藏红心
  static const Color FAVORITE = Color(0xFFE53935);

  /// 客户类型配色：A 红 / B 橙 / C 蓝 / D 绿 / E 黑
  static const Color TYPE_A = Color(0xFFE53935);
  static const Color TYPE_B = Color(0xFFFF9800);
  static const Color TYPE_C = Color(0xFF2196F3);
  static const Color TYPE_D = Color(0xFF4CAF50);
  static const Color TYPE_E = Color(0xFF000000);
}

/// 全局业务常量与文案配置
class AppConstants {
  // 应用基本配置
  static const String APP_NAME = '自动拨号';
  static const double BORDER_RADIUS = 12.0;
  static const double PADDING = 16.0;

  // 安全修复（.clinerules 二-密钥与凭证）：微信 SDK 配置不硬编码在源码中，改为构建期注入
  //   本地：flutter run --dart-define=WECHAT_APP_ID=wx... --dart-define=WECHAT_UNIVERSAL_LINK=https://...
  //   CI  ：仓库 Variables（WECHAT_APP_ID / WECHAT_UNIVERSAL_LINK）注入，见 .github/workflows/build-apk.yml
  static const String WECHAT_APP_ID = String.fromEnvironment('WECHAT_APP_ID');
  static const String WECHAT_UNIVERSAL_LINK =
      String.fromEnvironment('WECHAT_UNIVERSAL_LINK');

  // 页面标题
  static const String TITLE_DIAL = '自动拨号';
  static const String TITLE_CUSTOMER = '客户管理';
  static const String TITLE_STATS = '拨打统计';
  static const String TITLE_PROFILE = '个人中心';
  static const String TITLE_LOGIN = '登录';
  static const String TITLE_REGISTER = '注册';
  static const String TITLE_USER_INFO = '个人信息';

  // 底部导航栏标签
  static const String NAV_DIAL = '拨号';
  static const String NAV_CUSTOMER = '客户';
  static const String NAV_SETTINGS = '设置';

  // 客户与待办标签
  static const String LABEL_CUSTOMER = '客户';
  static const String LABEL_TODO = '待办';
  static const String LABEL_EXPORT = '导出';
  static const String LABEL_ADD = '新增';
  static const String LABEL_BATCH = '批量';

  // 按钮文本
  static const String BTN_CANCEL = '取消';
  static const String BTN_DIAL = '拨打';
  static const String BTN_CONFIRM = '确定';

  // 提示语
  static const String HINT_INPUT_PHONE = '请输入电话号码';
  static const String MSG_NOT_IMPLEMENTED = '功能暂未实现';
  static const String MSG_NO_CONTENT = '暂无内容';
  static const String MSG_CLICK_TO_REFRESH = '点击刷新';
  static const String MSG_LOADING_ERROR = '加载出错: ';
  static const String MSG_NO_CUSTOMER_DATA = '暂无客户数据';
  static const String MSG_NO_TODO_DATA = '暂无待办事项';
  static const String HINT_SEARCH_CUSTOMER = '搜索姓名 / 电话 / 备注';
  static const String MSG_NO_SEARCH_RESULT = '没有匹配的客户';

  // 标签（预设 + 自定义）
  static const String LABEL_TAGS = '标签信息';
  static const String LABEL_TAG_MANAGE = '标签管理';
  static const String LABEL_TAG = '标签';
  static const String HINT_INPUT_TAG = '请输入标签';
  static const String MSG_TAG_LIMIT_REACHED = '最多添加 10 个标签';
  static const String MSG_TAG_TOO_LONG = '标签不能超过 10 个字';
  static const String MSG_TAG_EXISTS = '该标签已存在';
  static const String LABEL_CLEAR_FILTER = '清除筛选';

  /// 标签文字样式（全站统一）
  static const double TAG_FONT_SIZE = 14.0;
  static const double TAG_GAP_H = 12.0;

  /// Toast 距底部距离：避开底部导航栏（约 56dp）与页面底部操作按钮
  static const double TOAST_BOTTOM_MARGIN = 76.0;

  /// 性别选项（存英文枚举，避免中文值变更影响数据）
  static const String SEX_MALE = 'male';
  static const String SEX_FEMALE = 'female';
  static const String SEX_UNKNOWN = 'unknown';

  static const String LABEL_SEX = '性别';
  static const String SEX_MALE_LABEL = '男';
  static const String SEX_FEMALE_LABEL = '女';
  static const String SEX_UNKNOWN_LABEL = '未知';

  /// 每个客户最多可选标签数
  static const int MAX_TAGS_PER_CUSTOMER = 10;

  /// 单个标签最大字数
  static const int MAX_TAG_LENGTH = 10;

  /// 默认标签：客户只能属于一个标签，未指定时归入「客户」
  static const String DEFAULT_LABEL = '客户';

  /// 下拉筛选的「全部」项
  static const String LABEL_ALL_LABELS = '全部';

  /// 自定义标签数量上限（表格工作表名作为标签时不受此限制）
  static const int MAX_CUSTOM_TAGS = 30;
  static const String MSG_CUSTOM_TAG_LIMIT = '自定义标签最多 30 个';

  /// 客户类型：A 最重要客户，E 最不重要客户
  static const String LABEL_CUSTOMER_TYPE = '客户类型';
  static const List<String> CUSTOMER_TYPES = <String>['A', 'B', 'C', 'D', 'E'];
  static const String DEFAULT_CUSTOMER_TYPE = 'E';

  static const Map<String, Color> CUSTOMER_TYPE_COLORS = <String, Color>{
    'A': AppColors.TYPE_A,
    'B': AppColors.TYPE_B,
    'C': AppColors.TYPE_C,
    'D': AppColors.TYPE_D,
    'E': AppColors.TYPE_E,
  };

  /// 客户类型归一化：仅识别 A~E（容忍「A类 / a 级」写法），否则回退 E
  static String normalizeCustomerType(String raw) {
    final String value = raw.trim().toUpperCase();
    if (value.isEmpty) return DEFAULT_CUSTOMER_TYPE;
    final String first = value[0];
    return CUSTOMER_TYPES.contains(first) ? first : DEFAULT_CUSTOMER_TYPE;
  }

  static Color customerTypeColor(String raw) =>
      CUSTOMER_TYPE_COLORS[normalizeCustomerType(raw)] ?? AppColors.TYPE_E;

  /// 联络计划字段
  static const String LABEL_CONTACT_TIME = '联络时间';
  static const String LABEL_INTERVAL_DAYS = '间隔（天）';
  static const String LABEL_NEXT_CONTACT = '下次联络';
  static const String LABEL_LAST_CALL = '上次通话';
  static const String LABEL_LAST_RECORD = '最后一条跟进记录';
  static const String LABEL_FOLLOW_RECORDS = '跟进记录';
  static const String LABEL_PHONE1_RECORDS = '电话1跟进记录';
  static const String LABEL_PHONE2_RECORDS = '电话2跟进记录';
  static const String LABEL_REMARK = '备注';
  static const String LABEL_ADD_RECORD = '添加记录';
  static const String HINT_RECORD_INPUT = '请输入跟进内容';
  static const String MSG_DELETE_RECORD_CONFIRM = '删除该项目吗？';
  static const String MSG_PHONE2_NOT_FILLED = '未填写电话2';
  static const int DEFAULT_INTERVAL_DAYS = 30;
  static const int MAX_INTERVAL_DAYS = 3650;
  static const String LABEL_DAYS_SUFFIX = '天';

  /// 客户列表批量加入自动拨号任务
  static const String LABEL_BATCH_SELECT = '批量选择';
  static const String LABEL_SELECT_ALL_CURRENT = '全选当前';
  static const String LABEL_ADD_TO_DIAL_TASK = '加入自动拨号任务';
  static const String LABEL_INCLUDE_PHONE2 = '同时加入电话2（如有）';
  static const String LABEL_SELECTED_COUNT = '已选';
  static const String MSG_SELECT_CUSTOMER_FIRST = '请先选择客户';
  static const String MSG_NO_PHONE_TO_ADD = '没有可加入的号码';
  static const String LABEL_NEW_TASK = '新建任务';
  static const String LABEL_EXISTING_TASK = '加入已有任务';
  static const String LABEL_TASK_NAME = '任务名称';

  /// 客户资料页空值占位（仅空值占位显示下划线）
  static const String LABEL_EMPTY_VALUE = '未填写';
  static const String LABEL_ADD_PHONE2 = '添加号码';

  /// 客户列表批量操作菜单
  static const String LABEL_BATCH_OPERATION = '批量操作';
  static const String LABEL_BATCH_DELETE_CUSTOMERS = '删除选中客户';
  static const String LABEL_BATCH_SET_TYPE = '客户类型设置';
  static const String LABEL_BATCH_SET_INTERVAL = '联络间隔设置';
  static const String LABEL_BATCH_SET_LABEL = '客户标签修改';
  static const String LABEL_BATCH_JOIN_DIAL = '加入拨号任务';
  static const String LABEL_BATCH_DELETE_SUBTITLE = '不可撤销';
  static const String LABEL_BATCH_TYPE_SUBTITLE = '统一设为 A~E';
  static const String LABEL_BATCH_INTERVAL_SUBTITLE = '统一设为 7/15/30 天';
  static const String LABEL_BATCH_LABEL_SUBTITLE = '统一设为同一标签';
  static const String LABEL_BATCH_JOIN_SUBTITLE = '可选同时加入电话2';
  static const String LABEL_BATCH_MENU_SEPARATOR = '·';
  static const List<int> BATCH_INTERVAL_CHOICES = <int>[7, 15, 30];

  static String msgBatchDeleteConfirm(int count) =>
      '确定删除选中的 $count 个客户吗？此操作不可撤销。';
  static String msgBatchDeleted(int count) => '已删除 $count 个客户';
  static String msgBatchTypeUpdated(int count) => '已修改 $count 个客户的类型';
  static String msgBatchIntervalUpdated(int count) => '已修改 $count 个客户的间隔';
  static String msgBatchLabelUpdated(int count) => '已修改 $count 个客户的标签';

  /// 客户资料字段
  static const String LABEL_PLOT = '楼盘';
  static const String LABEL_ROOM = '房号';
  static const String LABEL_AREA = '面积';
  static const String LABEL_PHONE1 = '电话1';
  static const String LABEL_PHONE2 = '电话2';
  static const String LABEL_CONTACT_NAME = '联系人';

  /// 日期时间格式（对齐模板 yyyy/m/d h:mm:ss）
  static const String DATE_FORMAT_DATE_TIME = 'yyyy/MM/dd HH:mm:ss';
  static const String DATE_FORMAT_DATE = 'yyyy/MM/dd';

  /// 排序
  static const String LABEL_SORT = '排序';
  static const String LABEL_SORT_ASC = '顺序';
  static const String LABEL_SORT_DESC = '逆序';

  /// 客户导入导出
  static const String LABEL_IMPORT_CUSTOMERS = '导入';
  static const String LABEL_EXPORT_CUSTOMERS = '导出';
  static const String TITLE_CUSTOMER_IMPORT = '导入客户';
  static const String TITLE_CUSTOMER_PROFILE = '客户资料';
  static const String LABEL_DOWNLOAD_TEMPLATE = '下载模板';
  static const String MSG_IMPORT_EMPTY = '表格里没有可导入的客户';
  static const String MSG_IMPORT_XLSX_ONLY = '请选择 xlsx 格式的表格文件';
  static const String MSG_EXPORT_EMPTY = '没有可导出的客户';
  static const String MSG_EXPORT_UNSUPPORTED = '当前平台暂不支持导出到文件';
  static const String MSG_TEMPLATE_UNSUPPORTED = '当前平台暂不支持导出模板';

  /// 跟进状态（与参考 app 一致）
  static const List<String> FOLLOW_STATUS_OPTIONS = <String>[
    '初访',
    '意向',
    '报价',
    '成交',
    '流失',
  ];

  /// 旧数据兼容：把历史 tag 值映射到新的跟进状态选项
  static String normalizeFollowStatus(String raw) {
    const Map<String, String> legacy = <String, String>{
      '跟进中': '意向',
      '有意向': '意向',
      '已成交': '成交',
      '无效': '流失',
    };
    return legacy[raw] ?? raw;
  }

  /// 跟进状态 → 标签配色（无法识别时回退主题蓝）
  static const Map<String, Color> FOLLOW_STATUS_COLORS = <String, Color>{
    '初访': AppColors.FOLLOW_INITIAL,
    '意向': AppColors.FOLLOW_INTENT,
    '报价': AppColors.FOLLOW_QUOTE,
    '成交': AppColors.FOLLOW_DEAL,
    '流失': AppColors.FOLLOW_LOST,
  };

  /// 取跟进状态标签颜色（入参为原始 tag，内部先做旧数据归一化）
  static Color followStatusColor(String raw) {
    return FOLLOW_STATUS_COLORS[normalizeFollowStatus(raw.trim())] ??
        AppColors.PRIMARY;
  }

  /// 客户列表时间格式（创建时间）
  static const String DATE_FORMAT_FULL = 'yyyy年MM月dd日 HH:mm:ss';

  /// 预设标签（不可删除，只能勾选/取消）
  static const List<String> PRESET_TAGS = <String>[
    '到店',
    '已签',
    '微信',
    '外地',
    '春节',
  ];

  // 统计与列表标签
  static const String LABEL_DIALED_TODAY = '今日已拨打: ';
  static const String LABEL_CONNECTED_TODAY = '已接通: ';
  static const String LABEL_ALL_CUSTOMERS = '全部客户';
  static const String LABEL_LATEST_ADDED = '最新添加';
  static const String LABEL_FILTER = '筛选';

  // 设置页与功能标签
  static const String LABEL_DIAL_SETTINGS = '拨号设置';
  static const String LABEL_ACCESSIBILITY = '辅助功能';
  static const String LABEL_BACKEND_ADMIN = '后台管理';
  static const String LABEL_SMS_SETTINGS = '短信设置';
  static const String LABEL_LAYOUT_SETTINGS = '布局设置';
  static const String LABEL_BLACKLIST = '黑名单';
  static const String LABEL_SHARE_APP = '分享App';
  static const String LABEL_PRIVACY_POLICY = '隐私政策';
  static const String LABEL_CONTACT_SERVICE = '联系客服';
  static const String LABEL_ABOUT_US = '关于我们';
  static const String LABEL_INSTRUCTIONS = '使用说明';
  static const String LABEL_SUPPORT = '好评支持';
  static const String LABEL_TEAM_SPACE = '团队空间';
  static const String LABEL_TEAM_SPACE_SUBTITLE = '数据统计、任务分配';
  static const String LABEL_SERVICE_CENTER = '服务中心';
  static const String LABEL_MORE_SETTINGS = '更多设置';
  static const String LABEL_BUY_MEMBER = '购买会员';
  static const String LABEL_MEMBER_EXPIRED = '会员已过期';
  static const String LABEL_PERSONAL_INFO = '个人信息';
  static const String LABEL_LEARN_MORE = '了解更多';
  static const String LABEL_MANUAL_DIAL = '手动拨号';
  static const String LABEL_IMPORT_PHONE = '导入号码';
  static const String LABEL_REFRESH = '刷新';
  static const String LABEL_SEARCH = '搜索';
  static const String LABEL_SHARE = '分享';
  static const String LABEL_DOWNLOAD = '下载';

  // 字段文本
  static const String FIELD_CONTACT = '联系人：';
  static const String FIELD_PHONE = '电话：';

  // 收藏红心（无障碍读屏文案）
  static const String LABEL_FAVORITE = '收藏';
  static const String LABEL_FAVORITE_CANCEL = '取消收藏';

  // 字体大小配置
  static const double FONT_SIZE_TITLE = 18.0;
  static const double FONT_SIZE_BODY = 16.0;
  static const double FONT_SIZE_SMALL = 12.0;
  static const double FONT_SIZE_MINI = 10.0;

  // 公共文本样式
  static const TextStyle TITLE_STYLE = TextStyle(
    fontSize: FONT_SIZE_TITLE,
    fontWeight: FontWeight.w400,
    color: AppColors.TEXT_PRIMARY,
  );
}
