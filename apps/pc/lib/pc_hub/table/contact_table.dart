import 'package:auto_call_contract/auto_call_contract.dart';
import 'package:auto_call_pc/pc_hub/table/contact_table_cell.dart';
import 'package:auto_call_pc/pc_hub/table/contact_table_columns.dart';
import 'package:auto_call_pc/pc_hub/table/contact_table_controller.dart';
import 'package:auto_call_pc/pc_hub/table/contact_table_row.dart';
import 'package:auto_call_pc/pc_hub/table/contact_table_row_height_cache.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// 自绘联系人表格：冻结复选框列 + 固定表头 + 双横向滚动同步 + 动态行高。
///
/// 排序、筛选、分页由主页负责，本组件只渲染传入的 [rows]（当前页）。
/// 列宽与列顺序由 [columnWidths] / [columnOrder] 提供，调整后通过回调回传主页。
class ContactTable extends StatefulWidget {
  const ContactTable({
    super.key,
    required this.rows,
    required this.controller,
    required this.onEditRequested,
    this.onCellCommit,
    this.onRecordAppend,
    this.onRecordDelete,
    this.autoEditUid,
    this.sortKey,
    this.sortAscending = true,
    this.onSortRequested,
    this.showFilterRow = false,
    this.filterValues = const <String, String>{},
    this.filterResetToken = 0,
    this.onFilterChanged,
    this.onFilterMenuRequested,
    this.emptyText = '暂无客户',
    this.today,
    this.columnOrder = const <String>[],
    this.columnWidths = const <String, double>{},
    this.onColumnResized,
    this.onColumnReordered,
    this.hiddenColumns = const <String>{},
    this.dataFontFamily = '',
    this.dataFontSize = 12.5,
    this.recordsMaxLines = 10,
    this.showGridBorders = false,
    this.dataAreaBackground,
    this.onSelectAllFiltered,
    this.onQuickDial,
    this.onRowContextMenu,
    this.onCellContextMenu,
    this.restoreScrollOffset = 0,
    this.scrollRestoreToken = 0,
    this.onScrollOffsetChanged,
    this.activeRow = -1,
    this.activeColKey,
    this.editRequestId = 0,
  });

  final List<CustomerContact> rows;
  final ContactTableController controller;
  final ValueChanged<CustomerContact> onEditRequested;

  /// 行内编辑提交回调（contact, column, value）。
  final void Function(
    CustomerContact contact,
    ContactTableColumn column,
    String value,
  )?
  onCellCommit;

  /// 追加一条跟进记录（contact, groupKey, 内容）。
  final void Function(CustomerContact contact, String groupKey, String text)?
  onRecordAppend;

  /// 移除第 index 条跟进记录（contact, groupKey, index）。
  final void Function(CustomerContact contact, String groupKey, int index)?
  onRecordDelete;

  /// 需要自动进入编辑的行 UID（新增草稿行）。
  final String? autoEditUid;
  final String? sortKey;
  final bool sortAscending;
  final ValueChanged<String>? onSortRequested;
  final bool showFilterRow;
  final Map<String, String> filterValues;
  final int filterResetToken;
  final void Function(String key, String value)? onFilterChanged;

  /// 表头筛选菜单回调（列 key, 全局坐标）。
  final void Function(String key, Offset globalPosition)? onFilterMenuRequested;
  final String emptyText;
  final DateTime? today;

  /// 列顺序（key 列表）；缺失的列按定义顺序补齐。
  final List<String> columnOrder;

  /// 列宽覆盖（key → 宽度）；缺失用列定义默认宽度。
  final Map<String, double> columnWidths;

  /// 列宽调整完成回调。
  final void Function(String key, double width)? onColumnResized;

  /// 列顺序调整回调（可滚动列内的旧/新下标）。
  final void Function(int oldIndex, int newIndex)? onColumnReordered;

  /// 被隐藏的列 key（复选框列始终显示）。
  final Set<String> hiddenColumns;

  /// 数据字体名；空串表示系统默认。
  final String dataFontFamily;

  /// 数据字号。
  final double dataFontSize;

  /// 跟进记录单元格最多显示行数。
  final int recordsMaxLines;

  /// 是否显示网格边框（1px #E0E0E0）。
  final bool showGridBorders;

  /// 数据区底色（护眼模式）；为空用白/斑马纹。
  final Color? dataAreaBackground;

  /// 表头下拉「全选当前筛选结果（最多 N 个有效号码）」回调。
  final VoidCallback? onSelectAllFiltered;

  /// 行 Hover 快捷拨号：把该客户加入本次拨号队列。
  final ValueChanged<CustomerContact>? onQuickDial;

  /// 行右键菜单回调（contact, 全局坐标）。
  final void Function(CustomerContact contact, Offset globalPosition)?
  onRowContextMenu;

  /// 单元格右键菜单回调（contact, column, 全局坐标）。
  final void Function(
    CustomerContact contact,
    ContactTableColumn column,
    Offset globalPosition,
  )?
  onCellContextMenu;

  /// 首次/重启恢复时应用到的纵向滚动偏移。
  final double restoreScrollOffset;

  /// 滚动恢复令牌；变化时重新应用 [restoreScrollOffset]。
  final int scrollRestoreToken;

  /// 用户滚动后回传当前纵向偏移，供主页防抖持久化。
  final ValueChanged<double>? onScrollOffsetChanged;

  /// 当前活动行（当前页内下标，-1 表示无）。
  final int activeRow;

  /// 当前活动列 key（用于高亮）。
  final String? activeColKey;

  /// F2/Enter 进入编辑的请求令牌（变化时让活动单元格进入编辑）。
  final int editRequestId;

  @override
  State<ContactTable> createState() => _ContactTableState();
}

class _ContactTableState extends State<ContactTable> {
  final ScrollController _headerH = ScrollController();
  final ScrollController _bodyH = ScrollController();
  final ScrollController _leftV = ScrollController();
  final ScrollController _rightV = ScrollController();

  bool _syncingH = false;
  bool _syncingV = false;
  bool _applyingRestore = false;
  bool _restoreScheduled = false;
  bool _scrollRestored = false;
  int _restoreAttempts = 0;
  double _pendingRestoreOffset = 0;
  bool _hasRecordsColumn = false;
  int _lastEditRequest = 0;

  /// 行高按需计算并缓存，避免大分页每次 build 全量 TextPainter 测高。
  final ContactTableRowHeightCache _heightCache = ContactTableRowHeightCache();

  /// 拖拽调整列宽时的即时宽度（避免等待主页回传造成迟滞）。
  final Map<String, double> _liveWidths = <String, double>{};

  static const Color _headerBg = Color(0xFFEEF3FA);
  static const Color _headerRule = Color(0xFFF0F2F5);
  static const Color _cellRule = Color(0xFFF0F2F5);
  static const Color _zebra = Color(0xFFF7F9FC);
  static const Color _gridLine = Color(0xFFE0E0E0);

  @override
  void initState() {
    super.initState();
    _headerH.addListener(() => _mirrorH(_headerH, _bodyH));
    _bodyH.addListener(() => _mirrorH(_bodyH, _headerH));
    _leftV.addListener(() => _mirrorV(_leftV, _rightV));
    _rightV.addListener(_handleRightScroll);
    widget.controller.addListener(_onSelectionChanged);
    _pendingRestoreOffset = widget.restoreScrollOffset;
    _scheduleScrollRestore();
  }

  void _handleRightScroll() {
    _mirrorV(_rightV, _leftV);
    if (_applyingRestore) return;
    if (_rightV.hasClients) {
      widget.onScrollOffsetChanged?.call(_rightV.offset);
    }
  }

  @override
  void didUpdateWidget(covariant ContactTable oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onSelectionChanged);
      widget.controller.addListener(_onSelectionChanged);
    }
    if (oldWidget.activeRow != widget.activeRow ||
        oldWidget.activeColKey != widget.activeColKey) {
      _scrollActiveIntoView();
    }
    if (oldWidget.scrollRestoreToken != widget.scrollRestoreToken) {
      _pendingRestoreOffset = widget.restoreScrollOffset;
      _scrollRestored = false;
      _restoreAttempts = 0;
      _scheduleScrollRestore();
      return;
    }
    // 数据从空到有（启动加载完成）时补一次恢复尝试。
    if (!_scrollRestored && oldWidget.rows.isEmpty && widget.rows.isNotEmpty) {
      _restoreAttempts = 0;
      _scheduleScrollRestore();
    }
  }

  void _scheduleScrollRestore() {
    if (_restoreScheduled || _scrollRestored) return;
    _restoreScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _restoreScheduled = false;
      if (!mounted || _scrollRestored) return;
      if (!_rightV.hasClients) {
        if (_restoreAttempts++ < 8) _scheduleScrollRestore();
        return;
      }
      final double max = _rightV.position.maxScrollExtent;
      final double target = _pendingRestoreOffset.clamp(0.0, max);
      // 大列表的总高度可能要再等一帧才稳定；目标大于 0 但当前测不出时重试。
      if (_pendingRestoreOffset > 0.5 && max <= 0.5 && _restoreAttempts++ < 8) {
        _scheduleScrollRestore();
        return;
      }
      _applyingRestore = true;
      _rightV.jumpTo(target);
      if (_leftV.hasClients) {
        _leftV.jumpTo(target.clamp(0.0, _leftV.position.maxScrollExtent));
      }
      _applyingRestore = false;
      _scrollRestored = true;
    });
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onSelectionChanged);
    _headerH.dispose();
    _bodyH.dispose();
    _leftV.dispose();
    _rightV.dispose();
    super.dispose();
  }

  void _onSelectionChanged() {
    if (mounted) setState(() {});
  }

  void _mirrorH(ScrollController from, ScrollController to) {
    if (_syncingH || !from.hasClients || !to.hasClients) return;
    _syncingH = true;
    final double target = from.offset.clamp(0.0, to.position.maxScrollExtent);
    if ((to.offset - target).abs() > 0.5) to.jumpTo(target);
    _syncingH = false;
  }

  void _mirrorV(ScrollController from, ScrollController to) {
    if (_syncingV || !from.hasClients || !to.hasClients) return;
    _syncingV = true;
    final double target = from.offset.clamp(0.0, to.position.maxScrollExtent);
    if ((to.offset - target).abs() > 0.5) to.jumpTo(target);
    _syncingV = false;
  }

  /// 允许鼠标/触控板/触控笔拖拽滚动（桌面默认只认触摸）。
  ///
  /// 横向与纵向列表都使用同一组设备：嵌套滚动时由 Flutter 的方向手势竞技场
  /// 按拖动主轴分流，恢复鼠标左键上下/左右拖动。
  static const Set<PointerDeviceKind> _dragDevices = <PointerDeviceKind>{
    PointerDeviceKind.touch,
    PointerDeviceKind.mouse,
    PointerDeviceKind.trackpad,
    PointerDeviceKind.stylus,
  };

  Widget _horizontalScrollView({
    required ScrollController controller,
    required Widget child,
  }) {
    return ScrollConfiguration(
      behavior: ScrollConfiguration.of(context)
          .copyWith(dragDevices: _dragDevices),
      child: SingleChildScrollView(
        controller: controller,
        scrollDirection: Axis.horizontal,
        child: child,
      ),
    );
  }

  void _applyHorizontalWheel(
    ScrollController controller,
    PointerScrollEvent event,
  ) {
    if (!controller.hasClients) return;
    final double delta = event.scrollDelta.dy != 0
        ? event.scrollDelta.dy
        : event.scrollDelta.dx;
    if (delta == 0) return;
    final double target = (controller.offset + delta).clamp(
      0.0,
      controller.position.maxScrollExtent,
    );
    if ((target - controller.offset).abs() > 0.5) controller.jumpTo(target);
  }

  /// 内容区：Shift+滚轮或横向滚轮 → 横向滚动；普通滚轮留给纵向列表。
  void _onBodyPointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    final bool horizontalIntent =
        HardwareKeyboard.instance.isShiftPressed ||
        event.scrollDelta.dx.abs() > event.scrollDelta.dy.abs();
    if (!horizontalIntent) return;
    _applyHorizontalWheel(_bodyH, event);
  }

  /// 表头区没有纵向内容，滚轮直接横向滚动。
  void _onHeaderPointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    _applyHorizontalWheel(_headerH, event);
  }

  /// 按保存的列顺序排序后的全部列。
  List<ContactTableColumn> get _orderedColumns {
    final Map<String, ContactTableColumn> byKey = <String, ContactTableColumn>{
      for (final ContactTableColumn c in kContactTableColumns) c.key: c,
    };
    final List<ContactTableColumn> result = <ContactTableColumn>[];
    final Set<String> used = <String>{};
    for (final String key in widget.columnOrder) {
      final ContactTableColumn? c = byKey[key];
      if (c != null &&
          !used.contains(key) &&
          !widget.hiddenColumns.contains(key)) {
        result.add(c);
        used.add(key);
      }
    }
    for (final ContactTableColumn c in kContactTableColumns) {
      if (!used.contains(c.key) && !widget.hiddenColumns.contains(c.key)) {
        result.add(c);
      }
    }
    return result;
  }

  List<ContactTableColumn> get _frozenColumns => _orderedColumns
      .where((ContactTableColumn c) => kFrozenColumnKeys.contains(c.key))
      .toList(growable: false);

  List<ContactTableColumn> get _scrollColumns => _orderedColumns
      .where((ContactTableColumn c) => !kFrozenColumnKeys.contains(c.key))
      .toList(growable: false);

  double _widthOf(ContactTableColumn column) =>
      _liveWidths[column.key] ??
      widget.columnWidths[column.key] ??
      column.width;

  /// 当前行的真实高度；首次访问才测高，之后命中缓存。
  ///
  /// 记录列底部常驻“添加记录”一行，需要额外预留约 22px（沿用旧实现）。
  double _heightOf(CustomerContact contact) =>
      _heightCache.heightFor(contact) + (_hasRecordsColumn ? 22 : 0);

  /// 列间距：开网格边框时归零，形成连续 Excel 网格；否则用默认间距。
  double get _effectiveGap => widget.showGridBorders ? 0.0 : kColumnGap;

  /// 让当前活动单元格滚入可视区（纵向行 + 横向列）。
  void _scrollActiveIntoView() {
    if (widget.activeRow < 0 || widget.activeRow >= widget.rows.length) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      double y = 0;
      for (int i = 0; i < widget.activeRow; i++) {
        y += _heightOf(widget.rows[i]);
      }
      if (_rightV.hasClients) {
        final double vy = y
            .clamp(0.0, _rightV.position.maxScrollExtent)
            .toDouble();
        _rightV.jumpTo(vy);
      }
      final String? key = widget.activeColKey;
      if (key != null) {
        final int idx = _scrollColumns.indexWhere(
          (ContactTableColumn c) => c.key == key,
        );
        double x = 0;
        if (idx > 0) {
          for (int i = 0; i < idx; i++) {
            x += _widthOf(_scrollColumns[i]) + _effectiveGap;
          }
        }
        if (_bodyH.hasClients) {
          final double vx = x
              .clamp(0.0, _bodyH.position.maxScrollExtent)
              .toDouble();
          _bodyH.jumpTo(vx);
        }
      }
    });
  }

  /// 开网格边框时给单元格右侧补一条 1px 竖线（行底边框由行容器提供）。
  Widget _withRightBorder(Widget child) => widget.showGridBorders
      ? Container(
          decoration: const BoxDecoration(
            border: Border(right: BorderSide(color: _gridLine)),
          ),
          child: child,
        )
      : child;

  /// 左侧冻结区宽度：复选框 + 列间距 + 每个冻结列 + 列间距（含末尾边界间距）。
  double get _frozenAreaWidth {
    double width = kCheckboxColumnWidth + _effectiveGap;
    for (final ContactTableColumn c in _frozenColumns) {
      width += _widthOf(c) + _effectiveGap;
    }
    return width;
  }

  /// 右侧滚动区宽度：列宽之和 + 相邻列之间的列间距。
  double get _scrollTotalWidth {
    final List<ContactTableColumn> cols = _scrollColumns;
    if (cols.isEmpty) return 0;
    double width = 0;
    for (final ContactTableColumn c in cols) {
      width += _widthOf(c);
    }
    return width + _effectiveGap * (cols.length - 1);
  }

  Alignment _alignmentOf(ContactTableColumn column) =>
      column.align == TextAlign.center
      ? Alignment.center
      : (column.align == TextAlign.right
            ? Alignment.centerRight
            : Alignment.centerLeft);

  @override
  Widget build(BuildContext context) {
    final List<ContactTableColumn> columns = _orderedColumns;
    final Map<String, double> widths = <String, double>{
      for (final ContactTableColumn c in columns) c.key: _widthOf(c),
    };
    // 记录列底部常驻“添加记录”一行（含 4px 间距，合计约 22px），需额外预留高度。
    final bool hasRecordsColumn = columns.any(
      (ContactTableColumn c) =>
          c.key == 'records' || c.key == 'records2' || c.key == 'records3',
    );
    _hasRecordsColumn = hasRecordsColumn;
    // 只配置布局签名；行高在实际行进入视口时按需计算并缓存。
    _heightCache.configure(
      columns: columns,
      widths: widths,
      fontSize: widget.dataFontSize,
      fontFamily: widget.dataFontFamily,
      recordsMaxLines: widget.recordsMaxLines,
      showGridBorders: widget.showGridBorders,
    );
    final double headerHeight = 36 + (widget.showFilterRow ? 36 : 0);
    final List<String> pageUids = widget.rows
        .map((CustomerContact contact) => contact.uid)
        .toList(growable: false);
    final bool triggerQuickEdit = widget.editRequestId != _lastEditRequest;
    if (triggerQuickEdit) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _lastEditRequest = widget.editRequestId);
      });
    }
    return Column(
      children: <Widget>[
        SizedBox(height: headerHeight, child: _buildHeader()),
        Expanded(
          child: widget.rows.isEmpty
              ? Center(
                  child: Text(
                    widget.emptyText,
                    style: const TextStyle(color: Color(0xFF667085)),
                  ),
                )
              : Row(
                  children: <Widget>[
                    SizedBox(
                      width: _frozenAreaWidth,
                      child: _buildFrozenList(widths, pageUids),
                    ),
                    Expanded(
                      // 纵向滚动条固定贴视口最右侧：由外层 Scrollbar 驱动 _rightV。
                      // 内部 ListView 的自动滚动条会挂在横向内容右边缘（内容比视口宽时
                      // 被推到视口外），因此下面用 ScrollConfiguration 关掉它。
                      child: Scrollbar(
                        controller: _rightV,
                        thumbVisibility: true,
                        interactive: true,
                        scrollbarOrientation: ScrollbarOrientation.right,
                        // 纵向 ListView 在横向 SingleChildScrollView 内，通知 depth != 0；
                        // 放开谓词，保证外层滚动条能拿到 metrics 并绘制 thumb。
                        notificationPredicate: (ScrollNotification _) => true,
                        child: Scrollbar(
                          controller: _bodyH,
                          thumbVisibility: true,
                          interactive: true,
                          scrollbarOrientation: ScrollbarOrientation.bottom,
                          child: Listener(
                            onPointerSignal: _onBodyPointerSignal,
                            child: _horizontalScrollView(
                              controller: _bodyH,
                              child: SizedBox(
                                width: _scrollTotalWidth,
                                child: ScrollConfiguration(
                                  behavior: ScrollConfiguration.of(context)
                                      .copyWith(
                                        scrollbars: false,
                                        dragDevices: _dragDevices,
                                      ),
                                  child: ListView.builder(
                                    controller: _rightV,
                                    itemCount: widget.rows.length,
                                    itemExtentBuilder: (int index, _) =>
                                        _heightOf(widget.rows[index]),
                                    itemBuilder:
                                        (BuildContext context, int index) {
                                          final CustomerContact contact =
                                              widget.rows[index];
                                          return ContactTableRow(
                                            key: ValueKey<String>(contact.uid),
                                            contact: contact,
                                            height: _heightOf(contact),
                                            zebra: index.isOdd,
                                            today: widget.today,
                                            onEdit: widget.onEditRequested,
                                            onCellCommit: widget.onCellCommit,
                                            onRecordAppend:
                                                widget.onRecordAppend,
                                            onRecordDelete:
                                                widget.onRecordDelete,
                                            autoEditKey:
                                                (index == widget.activeRow &&
                                                    triggerQuickEdit &&
                                                    widget.activeColKey != null)
                                                ? widget.activeColKey
                                                : (widget.autoEditUid ==
                                                          contact.uid
                                                      ? 'name'
                                                      : null),
                                            activeColKey:
                                                index == widget.activeRow
                                                ? widget.activeColKey
                                                : null,
                                            onCtrlTap:
                                                (
                                                  CustomerContact c,
                                                  ContactTableColumn col,
                                                ) => widget.controller
                                                    .toggleChecked(
                                                      c.uid,
                                                      pageUids,
                                                    ),
                                            onFillChecked:
                                                (
                                                  CustomerContact c,
                                                  ContactTableColumn col,
                                                  String v,
                                                ) {
                                                  for (final CustomerContact t
                                                      in widget.controller
                                                          .checkedContacts(
                                                            widget.rows,
                                                          )) {
                                                    if (t.uid == c.uid) {
                                                      continue;
                                                    }
                                                    widget.onCellCommit?.call(
                                                      t,
                                                      col,
                                                      v,
                                                    );
                                                  }
                                                },
                                            onFillDown:
                                                (
                                                  CustomerContact c,
                                                  ContactTableColumn col,
                                                  String v,
                                                ) {
                                                  final int idx = widget.rows
                                                      .indexWhere(
                                                        (CustomerContact x) =>
                                                            x.uid == c.uid,
                                                      );
                                                  if (idx < 0) return;
                                                  for (
                                                    int j = idx + 1;
                                                    j < widget.rows.length;
                                                    j++
                                                  ) {
                                                    widget.onCellCommit?.call(
                                                      widget.rows[j],
                                                      col,
                                                      v,
                                                    );
                                                  }
                                                },
                                            onRowContextMenu:
                                                widget.onRowContextMenu,
                                            onCellContextMenu:
                                                widget.onCellContextMenu,
                                            columns: _scrollColumns,
                                            dataFontFamily:
                                                widget.dataFontFamily,
                                            dataFontSize: widget.dataFontSize,
                                            recordsMaxLines:
                                                widget.recordsMaxLines,
                                            showGridBorders:
                                                widget.showGridBorders,
                                            dataAreaBackground:
                                                widget.dataAreaBackground,
                                            widths: <String, double>{
                                              for (final ContactTableColumn c
                                                  in _scrollColumns)
                                                c.key: widths[c.key] ?? c.width,
                                            },
                                          );
                                        },
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
        ),
      ],
    );
  }

  Widget _buildHeader() {
    return Row(
      children: <Widget>[
        SizedBox(
          width: _frozenAreaWidth,
          child: Column(
            children: <Widget>[
              SizedBox(
                height: 36,
                child: Row(
                  children: <Widget>[
                    SizedBox(
                      width: kCheckboxColumnWidth,
                      child: _withRightBorder(_checkboxHeaderCell()),
                    ),
                    SizedBox(width: _effectiveGap),
                    for (final ContactTableColumn column in _frozenColumns) ...[
                      _withRightBorder(_headerCell(column)),
                      SizedBox(width: _effectiveGap),
                    ],
                  ],
                ),
              ),
              if (widget.showFilterRow)
                SizedBox(
                  height: 36,
                  child: Row(
                    children: <Widget>[
                      Container(
                        width: kCheckboxColumnWidth,
                        decoration: const BoxDecoration(
                          color: Color(0xFFFBFCFD),
                          border: Border(
                            bottom: BorderSide(color: _headerRule),
                          ),
                        ),
                      ),
                      SizedBox(width: _effectiveGap),
                      for (final ContactTableColumn column
                          in _frozenColumns) ...[
                        _withRightBorder(_filterCell(column)),
                        SizedBox(width: _effectiveGap),
                      ],
                    ],
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: Listener(
            onPointerSignal: _onHeaderPointerSignal,
            child: _horizontalScrollView(
              controller: _headerH,
              child: SizedBox(
                width: _scrollTotalWidth,
                child: Column(
                  children: <Widget>[
                    SizedBox(
                      height: 36,
                      child: Row(children: _scrollHeaderCells()),
                    ),
                    if (widget.showFilterRow)
                      SizedBox(
                        height: 36,
                        child: Row(children: _scrollFilterCells()),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  List<Widget> _scrollHeaderCells() {
    final List<ContactTableColumn> cols = _scrollColumns;
    final List<Widget> children = <Widget>[];
    for (int i = 0; i < cols.length; i++) {
      children.add(_withRightBorder(_headerCell(cols[i])));
      if (i < cols.length - 1) children.add(SizedBox(width: _effectiveGap));
    }
    return children;
  }

  List<Widget> _scrollFilterCells() {
    final List<ContactTableColumn> cols = _scrollColumns;
    final List<Widget> children = <Widget>[];
    for (int i = 0; i < cols.length; i++) {
      children.add(_filterCell(cols[i]));
      if (i < cols.length - 1) children.add(SizedBox(width: _effectiveGap));
    }
    return children;
  }

  Widget _checkboxHeaderCell() {
    final int selected = widget.rows
        .where(
          (CustomerContact contact) => widget.controller.isChecked(contact.uid),
        )
        .length;
    final bool? value = selected == 0
        ? false
        : (selected == widget.rows.length ? true : null);
    return Container(
      height: 36,
      decoration: const BoxDecoration(
        color: _headerBg,
        border: Border(bottom: BorderSide(color: _headerRule)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          Checkbox(
            value: value,
            tristate: true,
            visualDensity: VisualDensity.compact,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            onChanged: (bool? next) {
              widget.controller.setAll(
                widget.rows.map((CustomerContact contact) => contact.uid),
                next ?? false,
              );
            },
          ),
          PopupMenuButton<String>(
            key: const ValueKey<String>('contact-checkbox-menu'),
            tooltip: '批量选择',
            padding: EdgeInsets.zero,
            iconSize: 16,
            constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
            icon: const Icon(
              Icons.arrow_drop_down,
              size: 16,
              color: Color(0xFF667085),
            ),
            onSelected: (String action) {
              switch (action) {
                case 'page':
                  widget.controller.setAll(
                    widget.rows.map((CustomerContact contact) => contact.uid),
                    true,
                  );
                case 'filtered':
                  widget.onSelectAllFiltered?.call();
                case 'clear':
                  widget.controller.clearChecked();
              }
            },
            itemBuilder: (BuildContext context) =>
                const <PopupMenuEntry<String>>[
                  PopupMenuItem<String>(value: 'page', child: Text('全选当前页')),
                  PopupMenuItem<String>(
                    value: 'filtered',
                    child: Text('全选当前筛选结果'),
                  ),
                  PopupMenuItem<String>(value: 'clear', child: Text('清空选择')),
                ],
          ),
        ],
      ),
    );
  }

  /// 左侧固定区：复选框列 + 冻结列（当前无冻结数据列，仅复选框列固定）。
  Widget _buildFrozenList(Map<String, double> widths, List<String> pageUids) {
    // 隐藏固定列自身的纵向滚动条，全表只在最右侧保留一条（与 WPS 一致）。
    return ScrollConfiguration(
      behavior: ScrollConfiguration.of(context)
          .copyWith(scrollbars: false, dragDevices: _dragDevices),
      child: ListView.builder(
        controller: _leftV,
        itemCount: widget.rows.length,
        itemExtentBuilder: (int index, _) => _heightOf(widget.rows[index]),
        itemBuilder: (BuildContext context, int index) {
          final CustomerContact contact = widget.rows[index];
          final Color base = widget.dataAreaBackground ?? Colors.white;
          final Color zebraColor = widget.dataAreaBackground == null
              ? _zebra
              : Color.alphaBlend(_zebra.withValues(alpha: 0.45), base);
          final Color background = index.isOdd ? zebraColor : base;
          return Container(
            height: _heightOf(contact),
            decoration: BoxDecoration(
              color: background,
              border: Border(
                bottom: BorderSide(
                  color: widget.showGridBorders ? _gridLine : _cellRule,
                ),
              ),
            ),
            child: Row(
              children: <Widget>[
                SizedBox(
                  width: kCheckboxColumnWidth,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: <Widget>[
                      Checkbox(
                        key: ValueKey<String>('contact-check-${contact.uid}'),
                        value: widget.controller.isChecked(contact.uid),
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        onChanged: (bool? checked) {
                          widget.controller.toggleChecked(
                            contact.uid,
                            pageUids,
                            range: HardwareKeyboard.instance.isShiftPressed,
                          );
                        },
                      ),
                      if (widget.onQuickDial != null)
                        _QuickDialButton(
                          uid: contact.uid,
                          onTap: () => widget.onQuickDial!(contact),
                        ),
                    ],
                  ),
                ),
                SizedBox(width: _effectiveGap),
                for (final ContactTableColumn column in _frozenColumns) ...[
                  _withRightBorder(
                    SizedBox(
                      width: widths[column.key] ?? column.width,
                      child: _frozenCell(column, contact),
                    ),
                  ),
                  SizedBox(width: _effectiveGap),
                ],
              ],
            ),
          );
        },
      ),
    );
  }

  /// 双击列边界：按本列内容估算自适应宽度。
  double _autoFitWidth(ContactTableColumn column) {
    double maxChars = column.title.length.toDouble();
    for (final CustomerContact c in widget.rows) {
      final String t = contactCellText(column, c);
      for (final String line in t.split('\n')) {
        if (line.length > maxChars) maxChars = line.length.toDouble();
      }
    }
    final double w =
        maxChars * widget.dataFontSize * 0.95 + kCellHorizontalPadding * 2 + 24;
    return w.clamp(60.0, 600.0);
  }

  Widget _frozenCell(ContactTableColumn column, CustomerContact contact) {
    if (contactCellEditable(column) && widget.onCellCommit != null) {
      return EditableCell(
        text: contactCellEditText(column, contact),
        onCommit: (String value) =>
            widget.onCellCommit!(contact, column, value),
        align: column.align,
        foreground: contactStatusForeground(contact, today: widget.today),
        startEditing: widget.autoEditUid == contact.uid,
        fontFamily: widget.dataFontFamily,
        fontSize: widget.dataFontSize,
      );
    }
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: kCellHorizontalPadding,
        vertical: kCellVerticalPadding,
      ),
      alignment: _alignmentOf(column),
      child: Text(
        contactCellText(column, contact),
        textAlign: column.align,
        maxLines: null,
        overflow: TextOverflow.clip,
        softWrap: true,
        style: TextStyle(
          fontSize: widget.dataFontSize,
          height: 1.35,
          color: const Color(0xFF1F2937),
          fontWeight: FontWeight.w600,
          fontFamily: widget.dataFontFamily.isEmpty
              ? null
              : widget.dataFontFamily,
        ),
      ),
    );
  }

  Widget _headerCell(ContactTableColumn column) {
    final double width = _widthOf(column);
    final bool sorted = widget.sortKey == column.key;
    final Widget content = InkWell(
      onTap: column.sortable && widget.onSortRequested != null
          ? () => widget.onSortRequested!(column.key)
          : null,
      child: Container(
        width: width,
        height: 36,
        padding: const EdgeInsets.only(left: kCellHorizontalPadding, right: 16),
        alignment: _alignmentOf(column),
        decoration: const BoxDecoration(
          color: _headerBg,
          border: Border(bottom: BorderSide(color: _headerRule)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Flexible(
              child: Text(
                column.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF1F2329),
                ),
              ),
            ),
            if (sorted)
              Icon(
                widget.sortAscending
                    ? Icons.arrow_upward
                    : Icons.arrow_downward,
                size: 13,
                color: const Color(0xFF344054),
              ),
            if (widget.onFilterMenuRequested != null)
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (TapDownDetails d) =>
                    widget.onFilterMenuRequested!(column.key, d.globalPosition),
                child: const Padding(
                  padding: EdgeInsets.only(left: 2),
                  child: Icon(
                    Icons.filter_alt_outlined,
                    size: 14,
                    color: Color(0xFF98A2B3),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
    Widget cell = content;
    if (!kFrozenColumnKeys.contains(column.key) &&
        widget.onColumnReordered != null) {
      final int index = _scrollColumns.indexWhere(
        (ContactTableColumn c) => c.key == column.key,
      );
      cell = DragTarget<String>(
        onWillAcceptWithDetails: (DragTargetDetails<String> details) =>
            details.data != column.key,
        onAcceptWithDetails: (DragTargetDetails<String> details) {
          final int from = _scrollColumns.indexWhere(
            (ContactTableColumn c) => c.key == details.data,
          );
          if (from >= 0 && index >= 0 && from != index) {
            widget.onColumnReordered!(from, index);
          }
        },
        builder:
            (
              BuildContext ctx,
              List<String?> candidate,
              List<dynamic> rejected,
            ) => Draggable<String>(
              data: column.key,
              dragAnchorStrategy: pointerDragAnchorStrategy,
              feedback: Material(
                color: Colors.transparent,
                child: Container(
                  height: 36,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(
                    color: _headerBg,
                    border: Border(bottom: BorderSide(color: _headerRule)),
                    boxShadow: <BoxShadow>[
                      BoxShadow(
                        color: Color(0x22000000),
                        blurRadius: 8,
                        offset: Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Text(
                    column.title,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF1F2329),
                    ),
                  ),
                ),
              ),
              childWhenDragging: Opacity(opacity: 0.35, child: content),
              child: content,
            ),
      );
    }
    return SizedBox(
      width: width,
      height: 36,
      child: Stack(
        children: <Widget>[
          Positioned.fill(child: cell),
          Positioned(
            top: 0,
            bottom: 0,
            right: 0,
            width: 10,
            child: _ColumnResizeHandle(
              width: width,
              onChanged: (double value) {
                if (mounted) setState(() => _liveWidths[column.key] = value);
              },
              onCommit: (double value) {
                widget.onColumnResized?.call(column.key, value);
                if (mounted) setState(() => _liveWidths.remove(column.key));
              },
              onAutoFit: () => widget.onColumnResized?.call(
                column.key,
                _autoFitWidth(column),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _filterCell(ContactTableColumn column) {
    return Container(
      width: _widthOf(column),
      height: 36,
      padding: const EdgeInsets.fromLTRB(4, 3, 4, 3),
      decoration: const BoxDecoration(
        color: Color(0xFFFBFCFD),
        border: Border(bottom: BorderSide(color: _headerRule)),
      ),
      child: TextFormField(
        key: ValueKey<String>(
          'filter-${column.key}-${widget.filterResetToken}',
        ),
        initialValue: widget.filterValues[column.key] ?? '',
        onChanged: (String value) =>
            widget.onFilterChanged?.call(column.key, value),
        style: const TextStyle(fontSize: 12),
        decoration: const InputDecoration(
          isDense: true,
          hintText: '筛选',
          hintStyle: TextStyle(fontSize: 12, color: Color(0xFF98A2B3)),
          contentPadding: EdgeInsets.symmetric(horizontal: 6, vertical: 7),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.all(Radius.circular(4)),
            borderSide: BorderSide(color: Color(0xFFD0D5DD)),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.all(Radius.circular(4)),
            borderSide: BorderSide(color: Color(0xFFD0D5DD)),
          ),
        ),
      ),
    );
  }
}

/// 表头右边缘的列宽拖拽手柄。
class _ColumnResizeHandle extends StatefulWidget {
  const _ColumnResizeHandle({
    required this.width,
    required this.onChanged,
    required this.onCommit,
    this.onAutoFit,
  });

  final double width;
  final ValueChanged<double> onChanged;
  final ValueChanged<double> onCommit;
  final VoidCallback? onAutoFit;

  @override
  State<_ColumnResizeHandle> createState() => _ColumnResizeHandleState();
}

class _ColumnResizeHandleState extends State<_ColumnResizeHandle> {
  static const double _minWidth = 60;
  static const double _maxWidth = 600;

  double _dragWidth = 0;
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.resizeColumn,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onDoubleTap: widget.onAutoFit,
        onHorizontalDragStart: (_) => _dragWidth = widget.width,
        onHorizontalDragUpdate: (DragUpdateDetails details) {
          _dragWidth = (_dragWidth + details.delta.dx).clamp(
            _minWidth,
            _maxWidth,
          );
          widget.onChanged(_dragWidth);
        },
        onHorizontalDragEnd: (_) => widget.onCommit(_dragWidth),
        child: Center(
          child: Container(
            width: 2,
            height: 18,
            color: _hovered ? const Color(0xFF98A2B3) : const Color(0x00000000),
          ),
        ),
      ),
    );
  }
}

/// 行内 Hover 才显现的快捷拨号按钮（加入本次拨号队列）。
class _QuickDialButton extends StatefulWidget {
  const _QuickDialButton({required this.uid, required this.onTap});

  final String uid;
  final VoidCallback onTap;

  @override
  State<_QuickDialButton> createState() => _QuickDialButtonState();
}

class _QuickDialButtonState extends State<_QuickDialButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Tooltip(
        message: '加入拨号队列',
        child: InkWell(
          key: ValueKey<String>('contact-quick-dial-${widget.uid}'),
          onTap: widget.onTap,
          borderRadius: BorderRadius.circular(4),
          child: SizedBox(
            width: 24,
            height: 24,
            child: Icon(
              Icons.phone_callback,
              size: 15,
              color: _hovered
                  ? const Color(0xFF175CD3)
                  : const Color(0xFFB8C0CC),
            ),
          ),
        ),
      ),
    );
  }
}
