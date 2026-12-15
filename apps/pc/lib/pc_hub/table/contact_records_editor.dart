import 'package:material_ui/material_ui.dart';

/// 一条跟进记录的编辑草稿。
class _RecordRow {
  _RecordRow({
    required this.at,
    required String text,
    required this.sourceIndex,
  }) : controller = TextEditingController(text: text),
       focusNode = FocusNode();

  DateTime at;
  final int sourceIndex;
  final TextEditingController controller;
  final FocusNode focusNode;
}

/// 跟进记录编辑卡片：日期 + 内容，可增删，保存后回写 `note[groupKey]`。
class ContactRecordsEditor extends StatefulWidget {
  const ContactRecordsEditor({
    super.key,
    required this.title,
    required this.initial,
    required this.onSave,
  });

  final String title;

  /// 初始记录：`{at: ISO 字符串, text: 内容}`。
  final List<Map<String, dynamic>> initial;

  final ValueChanged<List<Map<String, dynamic>>> onSave;

  @override
  State<ContactRecordsEditor> createState() => _ContactRecordsEditorState();
}

class _ContactRecordsEditorState extends State<ContactRecordsEditor> {
  late final List<_RecordRow> _rows;
  int _nextSourceIndex = 0;

  /// 当前悬停的行下标（用于把删除图标染红）。
  int? _hoveredIndex;

  static const Color _dateColor = Color(0xFF909399);
  static const Color _deleteIdle = Color(0xFFC0C4CC);
  static const Color _deleteHover = Color(0xFFF56C6C);

  @override
  void initState() {
    super.initState();
    _rows = _initialRows();
  }

  List<_RecordRow> _initialRows() {
    final List<_RecordRow> rows = <_RecordRow>[];
    for (int i = 0; i < widget.initial.length; i++) {
      final Map<String, dynamic> item = widget.initial[i];
      rows.add(
        _RecordRow(
          at: DateTime.tryParse('${item['at'] ?? ''}') ?? DateTime.now(),
          text: '${item['text'] ?? ''}',
          sourceIndex: i,
        ),
      );
    }
    _nextSourceIndex = rows.length;
    rows.sort(_compareRowsDescending);
    return rows;
  }

  static int _compareRowsDescending(_RecordRow a, _RecordRow b) {
    final int byTime = b.at.compareTo(a.at);
    if (byTime != 0) return byTime;
    return b.sourceIndex.compareTo(a.sourceIndex);
  }

  static int _compareRowsAscending(_RecordRow a, _RecordRow b) {
    final int byTime = a.at.compareTo(b.at);
    if (byTime != 0) return byTime;
    return a.sourceIndex.compareTo(b.sourceIndex);
  }

  @override
  void dispose() {
    for (final _RecordRow row in _rows) {
      row.controller.dispose();
      row.focusNode.dispose();
    }
    super.dispose();
  }

  void _add() {
    final _RecordRow row = _RecordRow(
      at: DateTime.now(),
      text: '',
      sourceIndex: _nextSourceIndex++,
    );
    setState(() => _rows.insert(0, row));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) row.focusNode.requestFocus();
    });
  }

  void _remove(int index) {
    setState(() {
      final _RecordRow removed = _rows.removeAt(index);
      removed.controller.dispose();
      removed.focusNode.dispose();
    });
  }

  Future<void> _pickDate(int index) async {
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: _rows[index].at,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked == null) return;
    setState(() => _rows[index].at = picked);
  }

  static String _formatDate(DateTime at) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${at.year}-${two(at.month)}-${two(at.day)}';
  }

  void _save() {
    final List<_RecordRow> ordered = List<_RecordRow>.of(_rows)
      ..sort(_compareRowsAscending);
    final List<Map<String, dynamic>> items = <Map<String, dynamic>>[];
    for (final _RecordRow row in ordered) {
      final String text = row.controller.text.trim();
      if (text.isEmpty) continue;
      items.add(<String, dynamic>{
        'at': row.at.toIso8601String(),
        'text': text,
      });
    }
    widget.onSave(items);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title, style: const TextStyle(fontSize: 16)),
      content: SizedBox(
        width: 460,
        height: 340,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Expanded(
              child: _rows.isEmpty
                  ? const Center(
                      child: Text(
                        '还没有记录，点下方按钮新增一条',
                        style: TextStyle(color: Color(0xFF667085)),
                      ),
                    )
                  : ListView.builder(
                      itemCount: _rows.length,
                      itemBuilder: (BuildContext context, int index) {
                        final _RecordRow row = _rows[index];
                        final bool hovered = _hoveredIndex == index;
                        return MouseRegion(
                          onEnter: (_) => setState(() => _hoveredIndex = index),
                          onExit: (_) => setState(() {
                            if (_hoveredIndex == index) _hoveredIndex = null;
                          }),
                          child: Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                TextButton(
                                  onPressed: () => _pickDate(index),
                                  style: TextButton.styleFrom(
                                    foregroundColor: _dateColor,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 6,
                                    ),
                                    minimumSize: const Size(0, 34),
                                    tapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap,
                                  ),
                                  child: Text(
                                    _formatDate(row.at),
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: TextField(
                                    controller: row.controller,
                                    focusNode: row.focusNode,
                                    minLines: 1,
                                    maxLines: 4,
                                    style: const TextStyle(fontSize: 12.5),
                                    decoration: InputDecoration(
                                      isDense: true,
                                      hintText: '沟通内容',
                                      hintStyle: const TextStyle(
                                        fontSize: 12.5,
                                        color: Color(0xFF98A2B3),
                                      ),
                                      filled: true,
                                      fillColor: const Color(0xFFF9F9F9),
                                      contentPadding:
                                          const EdgeInsets.symmetric(
                                            horizontal: 10,
                                            vertical: 9,
                                          ),
                                      border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(8),
                                        borderSide: BorderSide.none,
                                      ),
                                      enabledBorder: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(8),
                                        borderSide: const BorderSide(
                                          color: Color(0xFFEAECF0),
                                        ),
                                      ),
                                      focusedBorder: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(8),
                                        borderSide: const BorderSide(
                                          color: Color(0xFF344054),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                IconButton(
                                  tooltip: '删除这条',
                                  visualDensity: VisualDensity.compact,
                                  icon: Icon(
                                    Icons.delete_outline,
                                    size: 18,
                                    color: hovered ? _deleteHover : _deleteIdle,
                                  ),
                                  onPressed: () => _remove(index),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),
            Center(
              child: TextButton.icon(
                onPressed: _add,
                style: TextButton.styleFrom(
                  foregroundColor: const Color(0xFF344054),
                ),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('新增一条'),
              ),
            ),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(onPressed: _save, child: const Text('保存')),
      ],
    );
  }
}

/// 打开跟进记录编辑器；用户保存后才回调 [onSave]。
Future<void> showContactRecordsEditor({
  required BuildContext context,
  required String title,
  required List<Map<String, dynamic>> initial,
  required ValueChanged<List<Map<String, dynamic>>> onSave,
}) async {
  final List<Map<String, dynamic>>? result =
      await showDialog<List<Map<String, dynamic>>>(
        context: context,
        barrierColor: const Color(0x1A000000),
        builder: (BuildContext ctx) => ContactRecordsEditor(
          title: title,
          initial: initial,
          onSave: (List<Map<String, dynamic>> items) =>
              Navigator.of(ctx).pop(items),
        ),
      );
  if (result != null) onSave(result);
}
