import 'package:auto_call_contract/auto_call_contract.dart';
import 'package:auto_call_pc/pc_hub/contact_grid_adapter.dart';
import 'package:auto_call_pc/pc_hub/table/contact_records_cell.dart';
import 'package:auto_call_pc/pc_hub/table/contact_table_cell.dart';
import 'package:auto_call_pc/pc_hub/table/contact_table_columns.dart';
import 'package:material_ui/material_ui.dart';

/// 一行数据（右侧滚动区）。复选框固定在左侧单独一列，不在这里。
class ContactTableRow extends StatefulWidget {
  const ContactTableRow({
    super.key,
    required this.contact,
    required this.height,
    required this.zebra,
    required this.onEdit,
    required this.columns,
    required this.widths,
    this.onCellCommit,
    this.onRecordAppend,
    this.onRecordDelete,
    this.autoEditKey,
    this.activeColKey,
    this.onCtrlTap,
    this.onFillChecked,
    this.onFillDown,
    this.onRowContextMenu,
    this.onCellContextMenu,
    this.today,
    this.dataFontFamily = '',
    this.dataFontSize = 12.5,
    this.recordsMaxLines = 10,
    this.showGridBorders = false,
    this.dataAreaBackground,
  });

  final CustomerContact contact;
  final double height;
  final bool zebra;
  final ValueChanged<CustomerContact> onEdit;

  /// 需要渲染的可滚动列（按主页保存的列顺序）。
  final List<ContactTableColumn> columns;

  /// 各列当前宽度（key → width）。
  final Map<String, double> widths;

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

  /// 需要自动进入编辑的列 key（新增草稿行自动聚焦姓名）。
  final String? autoEditKey;

  /// 当前活动列 key（高亮边框）。
  final String? activeColKey;

  /// Ctrl+左键：切换该行勾选。
  final void Function(CustomerContact contact, ContactTableColumn column)?
  onCtrlTap;

  /// Ctrl+Enter：填充到已勾选行同一列。
  final void Function(
    CustomerContact contact,
    ContactTableColumn column,
    String value,
  )?
  onFillChecked;

  /// Ctrl+D：向下填充本列后续行。
  final void Function(
    CustomerContact contact,
    ContactTableColumn column,
    String value,
  )?
  onFillDown;

  /// 行右键菜单。
  final void Function(CustomerContact contact, Offset globalPosition)?
  onRowContextMenu;

  /// 单元格右键菜单（contact, column, 全局坐标）。
  final void Function(
    CustomerContact contact,
    ContactTableColumn column,
    Offset globalPosition,
  )?
  onCellContextMenu;

  final DateTime? today;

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

  @override
  State<ContactTableRow> createState() => _ContactTableRowState();
}

class _ContactTableRowState extends State<ContactTableRow> {
  bool _hovered = false;

  static const Color _rule = Color(0xFFF0F2F5);
  static const Color _gridLine = Color(0xFFE0E0E0);
  static const Color _text = Color(0xFF1F2937);
  static const Color _hover = Color(0xFFF7FAFF);
  static const Color _zebra = Color(0xFFF7F9FC);

  @override
  Widget build(BuildContext context) {
    final Color base = widget.dataAreaBackground ?? Colors.white;
    final Color zebraColor = widget.dataAreaBackground == null
        ? _zebra
        : Color.alphaBlend(_zebra.withValues(alpha: 0.45), base);
    final Color hoverColor = widget.dataAreaBackground == null
        ? _hover
        : Color.alphaBlend(_hover.withValues(alpha: 0.7), base);
    final Color background = _hovered
        ? hoverColor
        : (widget.zebra ? zebraColor : base);
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onDoubleTap: () => widget.onEdit(widget.contact),
        onSecondaryTapDown: (TapDownDetails d) =>
            widget.onRowContextMenu?.call(widget.contact, d.globalPosition),
        child: Container(
          height: widget.height,
          decoration: BoxDecoration(
            color: background,
            border: Border(
              bottom: BorderSide(
                color: widget.showGridBorders ? _gridLine : _rule,
              ),
            ),
          ),
          child: Row(children: _cells()),
        ),
      ),
    );
  }

  List<Widget> _cells() {
    final List<Widget> children = <Widget>[];
    final double gap = widget.showGridBorders ? 0.0 : kColumnGap;
    for (int i = 0; i < widget.columns.length; i++) {
      final ContactTableColumn column = widget.columns[i];
      Widget cell = _buildCell(column);
      if (widget.onCellContextMenu != null) {
        cell = GestureDetector(
          behavior: HitTestBehavior.translucent,
          onSecondaryTapDown: (TapDownDetails d) => widget.onCellContextMenu!(
            widget.contact,
            column,
            d.globalPosition,
          ),
          child: cell,
        );
      }
      children.add(
        widget.showGridBorders
            ? Container(
                decoration: const BoxDecoration(
                  border: Border(right: BorderSide(color: _gridLine)),
                ),
                child: cell,
              )
            : cell,
      );
      if (i < widget.columns.length - 1) {
        children.add(SizedBox(width: gap));
      }
    }
    return children;
  }

  Alignment _alignmentOf(ContactTableColumn column) =>
      column.align == TextAlign.center
      ? Alignment.center
      : (column.align == TextAlign.right
            ? Alignment.centerRight
            : Alignment.centerLeft);

  Widget _buildCell(ContactTableColumn column) {
    final double width = widget.widths[column.key] ?? column.width;
    // 状态色只作用于「联系时间/间隔/下次联系/提醒」4 列，其余列不染色。
    final Color? statusForeground =
        kContactStatusColumnKeys.contains(column.key)
        ? contactStatusForeground(widget.contact, today: widget.today)
        : null;

    // 跟进记录列：逐条展示，点按就地追加（无二级弹窗），Hover 显示移除图标。
    if (column.key == 'records' ||
        column.key == 'records2' ||
        column.key == 'records3') {
      final List<Map<String, dynamic>> items = ContactGridAdapter.recordItems(
        widget.contact.note[column.key],
      );
      return SizedBox(
        width: width,
        child: RecordsCell(
          groupKey: column.key,
          items: items,
          width: width,
          fontFamily: widget.dataFontFamily,
          fontSize: widget.dataFontSize,
          maxLines: widget.recordsMaxLines,
          foreground: statusForeground,
          onAppend: (String text) =>
              widget.onRecordAppend?.call(widget.contact, column.key, text),
          onDelete: (int index) =>
              widget.onRecordDelete?.call(widget.contact, column.key, index),
        ),
      );
    }

    // 提醒列：用胶囊 Badge 展示状态。
    if (column.key == 'reminder') {
      final Color? bg = contactStatusBackground(
        widget.contact,
        today: widget.today,
      );
      final String text = contactCellText(column, widget.contact);
      return SizedBox(
        width: width,
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: kCellHorizontalPadding,
            vertical: kCellVerticalPadding,
          ),
          alignment: Alignment.center,
          child: (bg != null && statusForeground != null && text.isNotEmpty)
              ? StatusBadge(
                  text: text,
                  foreground: statusForeground,
                  background: bg,
                )
              : _tooltipText(text, column.align, statusForeground ?? _text),
        ),
      );
    }

    // 可编辑列：点击进入行内编辑。
    if (contactCellEditable(column)) {
      return SizedBox(
        width: width,
        child: EditableCell(
          text: contactCellEditText(column, widget.contact),
          onCommit: (String value) =>
              widget.onCellCommit?.call(widget.contact, column, value),
          align: column.align,
          multiline: column.key == 'remark',
          foreground: statusForeground,
          startEditing: widget.autoEditKey == column.key,
          highlighted: widget.activeColKey == column.key,
          fontFamily: widget.dataFontFamily,
          fontSize: widget.dataFontSize,
          onCtrlTap: widget.onCtrlTap == null
              ? null
              : () => widget.onCtrlTap!(widget.contact, column),
          onFillChecked: widget.onFillChecked == null
              ? null
              : (String v) => widget.onFillChecked!(widget.contact, column, v),
          onFillDown: widget.onFillDown == null
              ? null
              : (String v) => widget.onFillDown!(widget.contact, column, v),
        ),
      );
    }

    // 只读列。
    final String text = contactCellText(column, widget.contact);
    return Container(
      width: width,
      padding: const EdgeInsets.symmetric(
        horizontal: kCellHorizontalPadding,
        vertical: kCellVerticalPadding,
      ),
      alignment: _alignmentOf(column),
      child: _tooltipText(text, column.align, statusForeground ?? _text),
    );
  }

  /// 只读文本：悬停时用 Tooltip 展示完整内容（不限行高，不省略）。
  Widget _tooltipText(String text, TextAlign align, Color color) {
    final Widget label = Text(
      text,
      textAlign: align,
      maxLines: null,
      overflow: TextOverflow.clip,
      softWrap: true,
      style: TextStyle(
        fontSize: widget.dataFontSize,
        height: 1.35,
        fontFamily: widget.dataFontFamily.isEmpty
            ? null
            : widget.dataFontFamily,
        color: color,
      ),
    );
    if (text.isEmpty) return label;
    return Tooltip(
      message: text,
      waitDuration: const Duration(milliseconds: 600),
      child: label,
    );
  }
}
