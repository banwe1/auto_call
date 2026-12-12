import 'package:auto_call_contract/auto_call_contract.dart';
import 'package:auto_call_pc/pc_hub/table/contact_table_cell.dart';
import 'package:auto_call_pc/pc_hub/table/contact_table_columns.dart';
import 'package:auto_call_pc/pc_hub/table/contact_table_controller.dart';
import 'package:auto_call_pc/pc_hub/table/contact_table_row.dart';
import 'package:material_ui/material_ui.dart';

/// 自绘联系人表格：冻结复选框列 + 固定表头 + 双横向滚动同步 + 动态行高。
///
/// 排序、筛选、分页由主页负责，本组件只渲染传入的 [rows]（当前页）。
class ContactTable extends StatefulWidget {
  const ContactTable({
    super.key,
    required this.rows,
    required this.controller,
    required this.onEditRequested,
    this.onCellCommit,
    this.onRecordsEdit,
    this.autoEditUid,
    this.sortKey,
    this.sortAscending = true,
    this.onSortRequested,
    this.showFilterRow = false,
    this.filterValues = const <String, String>{},
    this.filterResetToken = 0,
    this.onFilterChanged,
    this.emptyText = '暂无客户',
    this.today,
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

  /// 跟进记录编辑回调（contact, groupKey）。
  final void Function(CustomerContact contact, String groupKey)? onRecordsEdit;

  /// 需要自动进入编辑的行 UID（新增草稿行）。
  final String? autoEditUid;
  final String? sortKey;
  final bool sortAscending;
  final ValueChanged<String>? onSortRequested;
  final bool showFilterRow;
  final Map<String, String> filterValues;
  final int filterResetToken;
  final void Function(String key, String value)? onFilterChanged;
  final String emptyText;
  final DateTime? today;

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

  static const Color _headerBg = Color(0xFFF5F7FA);
  static const Color _headerRule = Color(0xFFDDE1E6);
  static const Color _cellRule = Color(0xFFEDEFF2);

  @override
  void initState() {
    super.initState();
    _headerH.addListener(() => _mirrorH(_headerH, _bodyH));
    _bodyH.addListener(() => _mirrorH(_bodyH, _headerH));
    _leftV.addListener(() => _mirrorV(_leftV, _rightV));
    _rightV.addListener(() => _mirrorV(_rightV, _leftV));
    widget.controller.addListener(_onSelectionChanged);
  }

  @override
  void didUpdateWidget(covariant ContactTable oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onSelectionChanged);
      widget.controller.addListener(_onSelectionChanged);
    }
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

  double get _totalWidth => kScrollableColumns.fold<double>(
    0,
    (double sum, ContactTableColumn column) => sum + column.width,
  );

  @override
  Widget build(BuildContext context) {
    final List<double> heights = widget.rows
        .map(contactRowHeight)
        .toList(growable: false);
    final double headerHeight = 36 + (widget.showFilterRow ? 36 : 0);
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
                      width: kCheckboxColumnWidth + kFrozenWidth,
                      child: _buildFrozenList(heights),
                    ),
                    Expanded(
                      child: SingleChildScrollView(
                        controller: _bodyH,
                        scrollDirection: Axis.horizontal,
                        child: SizedBox(
                          width: _totalWidth,
                          child: ListView.builder(
                            controller: _rightV,
                            itemCount: widget.rows.length,
                            itemBuilder: (BuildContext context, int index) {
                              final CustomerContact contact =
                                  widget.rows[index];
                              return ContactTableRow(
                                key: ValueKey<String>(contact.uid),
                                contact: contact,
                                height: heights[index],
                                zebra: index.isOdd,
                                today: widget.today,
                                onEdit: widget.onEditRequested,
                                onCellCommit: widget.onCellCommit,
                                onRecordsEdit: widget.onRecordsEdit,
                                autoEditKey: widget.autoEditUid == contact.uid
                                    ? 'name'
                                    : null,
                              );
                            },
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
          width: kCheckboxColumnWidth + kFrozenWidth,
          child: Column(
            children: <Widget>[
              SizedBox(
                height: 36,
                child: Row(
                  children: <Widget>[
                    SizedBox(
                      width: kCheckboxColumnWidth,
                      child: _checkboxHeaderCell(),
                    ),
                    for (final ContactTableColumn column in kFrozenColumns)
                      _headerCell(column),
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
                            right: BorderSide(color: _headerRule),
                            bottom: BorderSide(color: _headerRule),
                          ),
                        ),
                      ),
                      for (final ContactTableColumn column in kFrozenColumns)
                        _filterCell(column),
                    ],
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            controller: _headerH,
            scrollDirection: Axis.horizontal,
            child: SizedBox(
              width: _totalWidth,
              child: Column(
                children: <Widget>[
                  SizedBox(
                    height: 36,
                    child: Row(
                      children: <Widget>[
                        for (final ContactTableColumn column
                            in kScrollableColumns)
                          _headerCell(column),
                      ],
                    ),
                  ),
                  if (widget.showFilterRow)
                    SizedBox(
                      height: 36,
                      child: Row(
                        children: <Widget>[
                          for (final ContactTableColumn column
                              in kScrollableColumns)
                            _filterCell(column),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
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
        border: Border(
          right: BorderSide(color: _headerRule),
          bottom: BorderSide(color: _headerRule),
        ),
      ),
      child: Center(
        child: Checkbox(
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
      ),
    );
  }

  /// 左侧固定区：复选框列 + 冻结列（姓名），不随横向滚动。
  Widget _buildFrozenList(List<double> heights) {
    return ListView.builder(
      controller: _leftV,
      itemCount: widget.rows.length,
      itemBuilder: (BuildContext context, int index) {
        final CustomerContact contact = widget.rows[index];
        final Color background = index.isOdd
            ? const Color(0xFFFAFBFC)
            : Colors.white;
        return Container(
          height: heights[index],
          decoration: BoxDecoration(
            color: background,
            border: const Border(bottom: BorderSide(color: _cellRule)),
          ),
          child: Row(
            children: <Widget>[
              SizedBox(
                width: kCheckboxColumnWidth,
                child: Center(
                  child: Checkbox(
                    key: ValueKey<String>('contact-check-${contact.uid}'),
                    value: widget.controller.isChecked(contact.uid),
                    visualDensity: VisualDensity.compact,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    onChanged: (bool? checked) => widget.controller.setChecked(
                      contact.uid,
                      checked ?? false,
                    ),
                  ),
                ),
              ),
              for (final ContactTableColumn column in kFrozenColumns)
                SizedBox(
                  width: column.width,
                  child:
                      contactCellEditable(column) &&
                          widget.onCellCommit != null
                      ? EditableCell(
                          text: contactCellEditText(column, contact),
                          onCommit: (String value) => widget.onCellCommit!(
                            contact,
                            column,
                            value,
                          ),
                          align: column.align,
                          foreground: contactStatusForeground(
                            contact,
                            today: widget.today,
                          ),
                          startEditing: widget.autoEditUid == contact.uid,
                        )
                      : Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          alignment: column.align == TextAlign.center
                              ? Alignment.center
                              : (column.align == TextAlign.right
                                    ? Alignment.centerRight
                                    : Alignment.centerLeft),
                          child: Text(
                            contactCellText(column, contact),
                            textAlign: column.align,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12.5,
                              height: 1.35,
                              color: Color(0xFF1F2937),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _headerCell(ContactTableColumn column) {
    final bool sorted = widget.sortKey == column.key;
    return InkWell(
      onTap: column.sortable && widget.onSortRequested != null
          ? () => widget.onSortRequested!(column.key)
          : null,
      child: Container(
        width: column.width,
        height: 36,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        alignment: column.align == TextAlign.center
            ? Alignment.center
            : (column.align == TextAlign.right
                  ? Alignment.centerRight
                  : Alignment.centerLeft),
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
          ],
        ),
      ),
    );
  }

  Widget _filterCell(ContactTableColumn column) {
    return Container(
      width: column.width,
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
