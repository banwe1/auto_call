import 'package:auto_call_contract/auto_call_contract.dart';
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
    this.onRecordsEdit,
    this.autoEditKey,
    this.today,
    this.dataFontFamily = '',
    this.dataFontSize = 12.5,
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

  /// 跟进记录编辑回调（contact, groupKey）。
  final void Function(CustomerContact contact, String groupKey)? onRecordsEdit;

  /// 需要自动进入编辑的列 key（新增草稿行自动聚焦姓名）。
  final String? autoEditKey;
  final DateTime? today;

  /// 数据字体名；空串表示系统默认。
  final String dataFontFamily;

  /// 数据字号。
  final double dataFontSize;

  @override
  State<ContactTableRow> createState() => _ContactTableRowState();
}

class _ContactTableRowState extends State<ContactTableRow> {
  bool _hovered = false;

  static const Color _rule = Color(0xFFF0F2F5);
  static const Color _text = Color(0xFF1F2937);
  static const Color _hover = Color(0xFFF7FAFF);
  static const Color _zebra = Color(0xFFF7F9FC);
  static const Color _muted = Color(0xFF98A2B3);

  @override
  Widget build(BuildContext context) {
    final Color background = _hovered
        ? _hover
        : (widget.zebra ? _zebra : Colors.white);
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onDoubleTap: () => widget.onEdit(widget.contact),
        child: Container(
          height: widget.height,
          decoration: BoxDecoration(
            color: background,
            border: const Border(bottom: BorderSide(color: _rule)),
          ),
          child: Row(children: _cells()),
        ),
      ),
    );
  }

  List<Widget> _cells() {
    final List<Widget> children = <Widget>[];
    for (int i = 0; i < widget.columns.length; i++) {
      children.add(_buildCell(widget.columns[i]));
      if (i < widget.columns.length - 1) {
        children.add(const SizedBox(width: kColumnGap));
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
    // 整行文字按状态染色（逾期红 / 今天紫 / 明天黄）。
    final Color? rowForeground = contactStatusForeground(
      widget.contact,
      today: widget.today,
    );

    // 跟进记录列：点击打开记录编辑卡片（不进入行内编辑）。
    if (column.key == 'records' ||
        column.key == 'records2' ||
        column.key == 'records3') {
      final String text = contactCellText(column, widget.contact);
      final bool empty = text.isEmpty;
      return SizedBox(
        width: width,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () =>
                widget.onRecordsEdit?.call(widget.contact, column.key),
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: kCellHorizontalPadding,
                vertical: kCellVerticalPadding,
              ),
              alignment: _alignmentOf(column),
              child: Text(
                empty ? '点击添加记录' : text,
                maxLines: null,
                overflow: TextOverflow.clip,
                softWrap: true,
                style: TextStyle(
                  fontSize: widget.dataFontSize,
                  height: 1.35,
                  fontFamily: widget.dataFontFamily.isEmpty
                      ? null
                      : widget.dataFontFamily,
                  color: empty ? _muted : (rowForeground ?? _text),
                ),
              ),
            ),
          ),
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
          child: (bg != null && rowForeground != null && text.isNotEmpty)
              ? StatusBadge(
                  text: text,
                  foreground: rowForeground,
                  background: bg,
                )
              : _tooltipText(
                  text,
                  column.align,
                  rowForeground ?? _text,
                ),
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
          foreground: rowForeground,
          startEditing: widget.autoEditKey == column.key,
          fontFamily: widget.dataFontFamily,
          fontSize: widget.dataFontSize,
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
      child: _tooltipText(text, column.align, rowForeground ?? _text),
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