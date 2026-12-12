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
    this.onCellCommit,
    this.onRecordsEdit,
    this.autoEditKey,
    this.today,
  });

  final CustomerContact contact;
  final double height;
  final bool zebra;
  final ValueChanged<CustomerContact> onEdit;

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

  @override
  State<ContactTableRow> createState() => _ContactTableRowState();
}

class _ContactTableRowState extends State<ContactTableRow> {
  bool _hovered = false;

  static const Color _rule = Color(0xFFEDEFF2);
  static const Color _text = Color(0xFF1F2937);
  static const Color _hover = Color(0xFFF0F6FF);

  @override
  Widget build(BuildContext context) {
    final Color background = _hovered
        ? _hover
        : (widget.zebra ? const Color(0xFFFAFBFC) : Colors.white);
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
          child: Row(
            children: <Widget>[
              // 只渲染可滚动列；姓名等冻结列由表格左侧固定区单独渲染。
              for (final ContactTableColumn column in kScrollableColumns)
                _buildCell(column),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCell(ContactTableColumn column) {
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
        width: column.width,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () =>
                widget.onRecordsEdit?.call(widget.contact, column.key),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              alignment: column.align == TextAlign.center
                  ? Alignment.center
                  : (column.align == TextAlign.right
                        ? Alignment.centerRight
                        : Alignment.centerLeft),
              child: Text(
                empty ? '点击添加记录' : text,
                maxLines: null,
                overflow: TextOverflow.clip,
                softWrap: true,
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.35,
                  color: empty
                      ? const Color(0xFF98A2B3)
                      : (rowForeground ?? _text),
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
        width: column.width,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          alignment: Alignment.center,
          child: (bg != null && rowForeground != null && text.isNotEmpty)
              ? StatusBadge(
                  text: text,
                  foreground: rowForeground,
                  background: bg,
                )
              : Text(
                  text,
                  textAlign: column.align,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.35,
                    color: rowForeground ?? _text,
                  ),
                ),
        ),
      );
    }

    // 可编辑列：点击进入行内编辑。
    if (contactCellEditable(column)) {
      return SizedBox(
        width: column.width,
        child: EditableCell(
          text: contactCellEditText(column, widget.contact),
          onCommit: (String value) =>
              widget.onCellCommit?.call(widget.contact, column, value),
          align: column.align,
          multiline: column.key == 'remark',
          foreground: rowForeground,
          startEditing: widget.autoEditKey == column.key,
        ),
      );
    }

    // 只读列。
    final String text = contactCellText(column, widget.contact);
    return Container(
      width: column.width,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      alignment: column.align == TextAlign.center
          ? Alignment.center
          : (column.align == TextAlign.right
                ? Alignment.centerRight
                : Alignment.centerLeft),
      child: Text(
        text,
        textAlign: column.align,
        maxLines: column.multiline ? null : 2,
        overflow: column.multiline ? TextOverflow.clip : TextOverflow.ellipsis,
        softWrap: true,
        style: TextStyle(
          fontSize: 12.5,
          height: 1.35,
          color: rowForeground ?? _text,
        ),
      ),
    );
  }
}
