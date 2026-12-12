import 'package:auto_call_contract/auto_call_contract.dart';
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
    this.today,
  });

  final CustomerContact contact;
  final double height;
  final bool zebra;
  final ValueChanged<CustomerContact> onEdit;
  final DateTime? today;

  @override
  State<ContactTableRow> createState() => _ContactTableRowState();
}

class _ContactTableRowState extends State<ContactTableRow> {
  bool _hovered = false;

  static const Color _rule = Color(0xFFE6E8EB);
  static const Color _cellRule = Color(0xFFEDEFF2);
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
              for (final ContactTableColumn column in kContactTableColumns)
                _buildCell(column),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCell(ContactTableColumn column) {
    final String text = contactCellText(column, widget.contact);
    final bool statusColumn =
        column.key == 'contactAt' ||
        column.key == 'intervalDays' ||
        column.key == 'nextAt' ||
        column.key == 'reminder';
    final Color? background = statusColumn
        ? contactStatusBackground(widget.contact, today: widget.today)
        : null;
    final Color? foreground = statusColumn
        ? contactStatusForeground(widget.contact, today: widget.today)
        : null;
    return Container(
      width: column.width,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      alignment: column.align == TextAlign.center
          ? Alignment.center
          : (column.align == TextAlign.right
                ? Alignment.centerRight
                : Alignment.centerLeft),
      decoration: BoxDecoration(
        color: background,
        border: const Border(right: BorderSide(color: _cellRule)),
      ),
      child: Text(
        text,
        textAlign: column.align,
        maxLines: column.multiline ? null : 2,
        overflow: column.multiline ? TextOverflow.clip : TextOverflow.ellipsis,
        softWrap: true,
        style: TextStyle(
          fontSize: 12.5,
          height: 1.35,
          color: foreground ?? _text,
        ),
      ),
    );
  }
}
