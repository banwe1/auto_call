import 'package:material_ui/material_ui.dart';

/// 一条跟进记录的编辑草稿。
class _RecordRow {
  _RecordRow({required this.at, required String text})
    : controller = TextEditingController(text: text);

  DateTime at;
  final TextEditingController controller;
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
  late final List<_RecordRow> _rows = widget.initial
      .map(
        (Map<String, dynamic> item) => _RecordRow(
          at: DateTime.tryParse('${item['at'] ?? ''}') ?? DateTime.now(),
          text: '${item['text'] ?? ''}',
        ),
      )
      .toList();

  @override
  void dispose() {
    for (final _RecordRow row in _rows) {
      row.controller.dispose();
    }
    super.dispose();
  }

  void _add() {
    setState(() => _rows.add(_RecordRow(at: DateTime.now(), text: '')));
  }

  void _remove(int index) {
    setState(() {
      _rows.removeAt(index).controller.dispose();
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
    final List<Map<String, dynamic>> items = <Map<String, dynamic>>[];
    for (final _RecordRow row in _rows) {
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
      title: Text(widget.title),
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
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              TextButton(
                                onPressed: () => _pickDate(index),
                                child: Text(_formatDate(row.at)),
                              ),
                              const SizedBox(width: 4),
                              Expanded(
                                child: TextField(
                                  controller: row.controller,
                                  minLines: 1,
                                  maxLines: 3,
                                  decoration: const InputDecoration(
                                    isDense: true,
                                    border: OutlineInputBorder(),
                                    hintText: '沟通内容',
                                  ),
                                ),
                              ),
                              IconButton(
                                tooltip: '删除这条',
                                icon: const Icon(
                                  Icons.delete_outline,
                                  size: 18,
                                ),
                                onPressed: () => _remove(index),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: _add,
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