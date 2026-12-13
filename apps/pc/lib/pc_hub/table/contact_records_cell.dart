import 'package:auto_call_pc/pc_hub/contact_grid_adapter.dart';
import 'package:auto_call_pc/pc_hub/table/contact_table_columns.dart';
import 'package:material_ui/material_ui.dart';

/// 跟进记录单元格：逐条展示记录（Hover 才显示单条移除图标），
/// 点按记录区域即在单元格下方就地弹出多行输入框追加一条，无需二级弹窗。
class RecordsCell extends StatefulWidget {
  const RecordsCell({
    super.key,
    required this.groupKey,
    required this.items,
    required this.width,
    this.fontFamily = '',
    this.fontSize = 12.5,
    this.foreground,
    this.canEdit = true,
    required this.onAppend,
    required this.onDelete,
  });

  final String groupKey;
  final List<Map<String, dynamic>> items;
  final double width;
  final String fontFamily;
  final double fontSize;
  final Color? foreground;
  final bool canEdit;
  final ValueChanged<String> onAppend;
  final ValueChanged<int> onDelete;

  @override
  State<RecordsCell> createState() => _RecordsCellState();
}

class _RecordsCellState extends State<RecordsCell> {
  static const Color _text = Color(0xFF1F2937);
  static const Color _muted = Color(0xFF98A2B3);
  static const Color _hover = Color(0xFFF2F4F7);
  static const Color _danger = Color(0xFFF56C6C);
  static const Color _dangerIdle = Color(0xFFC0C4CC);

  final LayerLink _link = LayerLink();
  final OverlayPortalController _portal = OverlayPortalController();
  final FocusNode _focus = FocusNode();
  final TextEditingController _controller = TextEditingController();

  bool _editing = false;
  int? _hoverIndex;

  @override
  void dispose() {
    _focus.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _start() {
    if (!widget.canEdit || _editing) return;
    setState(() => _editing = true);
    _portal.show();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  void _commit() {
    if (!_editing) return;
    final String value = _controller.text.trim();
    setState(() => _editing = false);
    _portal.hide();
    _controller.clear();
    if (value.isNotEmpty) widget.onAppend(value);
  }

  TextStyle get _textStyle => TextStyle(
    fontSize: widget.fontSize,
    height: 1.35,
    color: widget.foreground ?? _text,
    fontFamily: widget.fontFamily.isEmpty ? null : widget.fontFamily,
  );

  @override
  Widget build(BuildContext context) {
    final List<Widget> lines = <Widget>[];
    for (int i = 0; i < widget.items.length; i++) {
      final Map<String, dynamic> item = widget.items[i];
      final bool hovered = _hoverIndex == i;
      lines.add(
        MouseRegion(
          onEnter: (_) => setState(() => _hoverIndex = i),
          onExit: (_) {
            if (_hoverIndex == i) setState(() => _hoverIndex = null);
          },
          child: Container(
            color: hovered ? _hover : null,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Expanded(
                  child: Text(
                    ContactGridAdapter.formatRecordLine(item),
                    maxLines: null,
                    softWrap: true,
                    style: _textStyle,
                  ),
                ),
                const SizedBox(width: 4),
                AnimatedOpacity(
                  opacity: hovered ? 1 : 0,
                  duration: const Duration(milliseconds: 120),
                  child: MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: GestureDetector(
                      onTap: widget.canEdit ? () => widget.onDelete(i) : null,
                      child: Icon(
                        Icons.remove_circle_outline,
                        size: 16,
                        color: hovered ? _danger : _dangerIdle,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }
    final Widget addHint = Padding(
      padding: EdgeInsets.only(top: lines.isEmpty ? 0 : 4),
      child: Row(
        children: <Widget>[
          Icon(Icons.add, size: 14, color: _muted),
          const SizedBox(width: 2),
          Text(
            widget.items.isEmpty ? '点击添加记录' : '添加记录',
            style: TextStyle(
              fontSize: widget.fontSize - 0.5,
              color: _muted,
            ),
          ),
        ],
      ),
    );

    final Widget target = MouseRegion(
      cursor: widget.canEdit ? SystemMouseCursors.text : SystemMouseCursors.basic,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.canEdit ? _start : null,
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: kCellHorizontalPadding,
            vertical: kCellVerticalPadding,
          ),
          alignment: Alignment.topLeft,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              ...lines,
              if (widget.canEdit) addHint,
            ],
          ),
        ),
      ),
    );

    final double overlayWidth = widget.width < 220 ? 220 : widget.width;

    return CompositedTransformTarget(
      link: _link,
      child: OverlayPortal(
        controller: _portal,
        overlayChildBuilder: (BuildContext ctx) {
          return CompositedTransformFollower(
            link: _link,
            showWhenUnlinked: false,
            targetAnchor: Alignment.bottomLeft,
            followerAnchor: Alignment.topLeft,
            offset: const Offset(0, 2),
            child: Align(
              alignment: Alignment.topLeft,
              child: Material(
                elevation: 8,
                color: Colors.white,
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  width: overlayWidth,
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFFEAECF0)),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      TextField(
                        controller: _controller,
                        focusNode: _focus,
                        autofocus: true,
                        minLines: 1,
                        maxLines: 6,
                        style: _textStyle,
                        onSubmitted: (String _) => _commit(),
                        onTapOutside: (_) => _commit(),
                        decoration: InputDecoration(
                          isDense: true,
                          hintText: '输入跟进内容，回车或点保存',
                          hintStyle: const TextStyle(
                            fontSize: 12.5,
                            color: _muted,
                          ),
                          filled: true,
                          fillColor: const Color(0xFFF9F9F9),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 9,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(6),
                            borderSide: BorderSide.none,
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(6),
                            borderSide: const BorderSide(
                              color: Color(0xFFEAECF0),
                            ),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(6),
                            borderSide: const BorderSide(
                              color: Color(0xFF344054),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: <Widget>[
                          Text(
                            '失焦或回车即保存',
                            style: TextStyle(fontSize: 11, color: _muted),
                          ),
                          const SizedBox(width: 10),
                          FilledButton(
                            onPressed: _commit,
                            style: FilledButton.styleFrom(
                              minimumSize: const Size(0, 30),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                              ),
                            ),
                            child: const Text('保存'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
        child: target,
      ),
    );
  }
}
