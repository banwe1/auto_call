import 'package:auto_call_pc/pc_hub/table/contact_table_columns.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// 可点击进入编辑的单元格。
///
/// - 单击进入编辑，自动聚焦并全选；
/// - `Enter` / 失焦提交，`Esc` 取消；
/// - 非编辑态 hover 显示浅色背景与文本光标，提示可编辑。
class EditableCell extends StatefulWidget {
  const EditableCell({
    super.key,
    required this.text,
    required this.onCommit,
    this.align = TextAlign.left,
    this.multiline = false,
    this.foreground,
    this.hint,
    this.startEditing = false,
    this.fontFamily = '',
    this.fontSize = 12.5,
    this.highlighted = false,
    this.onCtrlTap,
    this.onFillChecked,
    this.onFillDown,
  });

  /// 当前展示文本。
  final String text;

  /// 提交回调；仅在内容变化时触发。
  final ValueChanged<String> onCommit;

  final TextAlign align;

  /// 是否允许多行（备注等）。
  final bool multiline;

  /// 文字颜色（状态染色时由行传入）。
  final Color? foreground;

  final String? hint;

  /// 挂载后立即进入编辑（新增草稿行自动聚焦姓名）。
  final bool startEditing;

  /// 数据字体名；空串表示系统默认。
  final String fontFamily;

  /// 数据字号。
  final double fontSize;

  /// 是否为当前活动单元格（高亮边框）。
  final bool highlighted;

  /// Ctrl+左键点击：切换该行勾选（多选），不进入编辑。
  final VoidCallback? onCtrlTap;

  /// Ctrl+Enter：把当前编辑值批量填充到“已勾选行”的同一列。
  final void Function(String value)? onFillChecked;

  /// Ctrl+D：把当前编辑值向下填充到“本列后续行”。
  final void Function(String value)? onFillDown;

  @override
  State<EditableCell> createState() => _EditableCellState();
}

class _EditableCellState extends State<EditableCell> {
  static const Color _text = Color(0xFF1F2937);
  static const Color _hover = Color(0xFFE9F1FE);
  static const Color _inputFill = Color(0xFFF9F9F9);
  static const Color _focusBorder = Color(0xFF344054);

  final FocusNode _focus = FocusNode();
  late TextEditingController _controller;
  bool _editing = false;
  bool _hovered = false;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.text);
    _focus.addListener(_onFocusChanged);
    if (widget.startEditing) {
      _editing = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focus.requestFocus();
      });
    }
  }

  @override
  void didUpdateWidget(covariant EditableCell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_editing && oldWidget.text != widget.text) {
      _controller.text = widget.text;
    }
    if (widget.startEditing && !oldWidget.startEditing && !_editing) {
      _editing = true;
      _done = false;
      _controller.text = widget.text;
      _controller.selection = TextSelection(
        baseOffset: 0,
        extentOffset: widget.text.length,
      );
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focus.requestFocus();
      });
    }
  }

  @override
  void dispose() {
    _focus.removeListener(_onFocusChanged);
    _focus.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _onFocusChanged() {
    if (!_focus.hasFocus && _editing) _commit();
  }

  void _start() {
    if (_editing) return;
    setState(() {
      _editing = true;
      _done = false;
      _controller.text = widget.text;
      _controller.selection = TextSelection(
        baseOffset: 0,
        extentOffset: widget.text.length,
      );
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  void _commit() {
    if (_done) return;
    _done = true;
    final String value = _controller.text;
    if (mounted) setState(() => _editing = false);
    if (value != widget.text) widget.onCommit(value);
  }

  void _cancel() {
    _done = true;
    _controller.text = widget.text;
    if (mounted) setState(() => _editing = false);
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    if (event.logicalKey == LogicalKeyboardKey.escape) {
      _cancel();
      return KeyEventResult.handled;
    }
    // Ctrl+; 插入今天日期（yyyy-MM-dd）
    if (HardwareKeyboard.instance.isControlPressed &&
        event.logicalKey == LogicalKeyboardKey.semicolon) {
      final String d = _todayText();
      final String text = _controller.text;
      final TextSelection sel = _controller.selection;
      final int start = sel.start >= 0 ? sel.start : text.length;
      final int end = sel.end >= 0 ? sel.end : text.length;
      final String next = text.replaceRange(start, end, d);
      _controller.value = TextEditingValue(
        text: next,
        selection: TextSelection.collapsed(offset: start + d.length),
      );
      return KeyEventResult.handled;
    }
    // Ctrl+Enter：提交并把该值填充到“已勾选行”同一列。
    if (HardwareKeyboard.instance.isControlPressed &&
        event.logicalKey == LogicalKeyboardKey.enter) {
      final String value = _controller.text;
      widget.onFillChecked?.call(value);
      _commit();
      return KeyEventResult.handled;
    }
    // Ctrl+D：提交并把该值向下填充到本列后续行。
    if (HardwareKeyboard.instance.isControlPressed &&
        event.logicalKey == LogicalKeyboardKey.keyD) {
      final String value = _controller.text;
      widget.onFillDown?.call(value);
      _commit();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  static String _todayText() {
    final DateTime n = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${n.year}-${two(n.month)}-${two(n.day)}';
  }

  Alignment get _alignment => widget.align == TextAlign.center
      ? Alignment.center
      : (widget.align == TextAlign.right
            ? Alignment.centerRight
            : Alignment.centerLeft);

  @override
  Widget build(BuildContext context) {
    if (_editing) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        alignment: _alignment,
        child: Focus(
          onKeyEvent: _onKey,
          child: TextField(
            controller: _controller,
            focusNode: _focus,
            autofocus: true,
            maxLines: widget.multiline ? null : 1,
            textAlign: widget.align,
            style: TextStyle(
              fontSize: widget.fontSize,
              height: 1.35,
              color: widget.foreground ?? _text,
              fontFamily: widget.fontFamily.isEmpty ? null : widget.fontFamily,
            ),
            decoration: InputDecoration(
              isDense: true,
              hintText: widget.hint,
              filled: true,
              fillColor: _inputFill,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 8,
                vertical: 7,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(6),
                borderSide: BorderSide.none,
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(6),
                borderSide: const BorderSide(color: Color(0xFFEAECF0)),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(6),
                borderSide: const BorderSide(color: _focusBorder),
              ),
            ),
            onSubmitted: (String _) => _commit(),
            onTapOutside: (_) => _commit(),
          ),
        ),
      );
    }
    final Widget label = Text(
      widget.text,
      textAlign: widget.align,
      maxLines: null,
      overflow: TextOverflow.clip,
      softWrap: true,
      style: TextStyle(
        fontSize: widget.fontSize,
        height: 1.35,
        color: widget.foreground ?? _text,
        fontFamily: widget.fontFamily.isEmpty ? null : widget.fontFamily,
      ),
    );
    return MouseRegion(
      cursor: SystemMouseCursors.text,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          if (HardwareKeyboard.instance.isControlPressed &&
              widget.onCtrlTap != null) {
            widget.onCtrlTap!();
            return;
          }
          _start();
        },
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: kCellHorizontalPadding,
            vertical: kCellVerticalPadding,
          ),
          alignment: _alignment,
          decoration: BoxDecoration(
            color: _hovered ? _hover : null,
            border: widget.highlighted
                ? Border.all(color: const Color(0xFF175CD3), width: 1.5)
                : null,
          ),
          child: widget.text.isEmpty
              ? label
              : Tooltip(
                  message: widget.text,
                  waitDuration: const Duration(milliseconds: 600),
                  child: label,
                ),
        ),
      ),
    );
  }
}

/// 状态胶囊：逾期 / 今天 / 明天。
class StatusBadge extends StatelessWidget {
  const StatusBadge({
    super.key,
    required this.text,
    required this.foreground,
    required this.background,
  });

  final String text;
  final Color foreground;
  final Color background;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: foreground,
        ),
      ),
    );
  }
}
