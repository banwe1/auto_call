import 'package:auto_call_pc/pc_hub/contact_grid_adapter.dart';
import 'package:auto_call_pc/pc_hub/table/contact_records_view_model.dart';
import 'package:auto_call_pc/pc_hub/table/contact_table_columns.dart';
import 'package:flutter/gestures.dart';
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
    this.maxLines = kRecordsMaxVisibleLines,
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

  /// 最多显示行数；超出后可悬停滚动。
  final int maxLines;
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
  final ScrollController _scroll = ScrollController();

  bool _editing = false;
  int? _hoverIndex;
  bool _hovered = false;
  bool _overflow = false;
  bool _atTop = true;
  bool _atBottom = true;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    _scheduleMetrics();
  }

  @override
  void didUpdateWidget(covariant RecordsCell oldWidget) {
    super.didUpdateWidget(oldWidget);
    final bool grew = widget.items.length > oldWidget.items.length;
    if (grew) {
      // 倒序展示时最新记录在顶部，新增后回到顶部保持可见。
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _scroll.hasClients) _scroll.jumpTo(0);
        if (mounted) _refreshMetrics();
      });
    } else {
      _scheduleMetrics();
    }
  }

  void _scheduleMetrics({bool anchorBottom = false}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _refreshMetrics(anchorBottom: anchorBottom);
    });
  }

  void _refreshMetrics({bool anchorBottom = false}) {
    if (!_scroll.hasClients) return;
    final ScrollPosition position = _scroll.position;
    final double max = position.maxScrollExtent;
    final bool overflow = max > 0.5;
    final bool atTop = position.pixels <= 0.5;
    final bool atBottom = max - position.pixels <= 0.5;
    if (overflow != _overflow || atTop != _atTop || atBottom != _atBottom) {
      setState(() {
        _overflow = overflow;
        _atTop = atTop;
        _atBottom = atBottom;
      });
    }
    if (anchorBottom && max > 0) {
      _scroll.jumpTo(max);
      if (mounted) {
        setState(() {
          _overflow = true;
          _atTop = false;
          _atBottom = true;
        });
      }
    }
  }

  void _onScroll() {
    if (!mounted || !_scroll.hasClients) return;
    final ScrollPosition position = _scroll.position;
    final double max = position.maxScrollExtent;
    final bool atTop = position.pixels <= 0.5;
    final bool atBottom = max - position.pixels <= 0.5;
    if (atTop != _atTop || atBottom != _atBottom) {
      setState(() {
        _atTop = atTop;
        _atBottom = atBottom;
      });
    }
  }

  /// 悬停且溢出时用 [PointerSignalResolver] 把滚轮“截留”在本单元格：
  /// 只有该方向还能继续滚动时才注册（消费事件）；到顶/到底时不注册，
  /// 让事件冒泡给外层表格继续滚动，避免“卡在单元格边缘”。
  void _handlePointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    if (!_hovered || !_overflow || !_scroll.hasClients) return;
    final ScrollPosition position = _scroll.position;
    final double target = (position.pixels + event.scrollDelta.dy)
        .clamp(position.minScrollExtent, position.maxScrollExtent)
        .toDouble();
    // 该方向已无法移动（顶/底）→ 不消费，交给外层页面。
    if ((target - position.pixels).abs() < 0.01) return;
    GestureBinding.instance.pointerSignalResolver.register(event, (
      PointerSignalEvent _,
    ) {
      if (_scroll.hasClients) _scroll.jumpTo(target);
    });
  }

  @override
  void dispose() {
    _focus.dispose();
    _controller.dispose();
    _scroll.dispose();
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
    final List<PcRecordEntry> entries = buildRecordView(
      widget.items,
      descending: true,
    );
    final List<Widget> lines = <Widget>[];
    for (int i = 0; i < entries.length; i++) {
      final PcRecordEntry entry = entries[i];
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
                    ContactGridAdapter.formatRecordLine(entry.item),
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
                      onTap: widget.canEdit
                          ? () => widget.onDelete(entry.sourceIndex)
                          : null,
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
      padding: EdgeInsets.only(top: entries.isEmpty ? 0 : 4),
      child: SizedBox(
        height: 18,
        child: Row(
          children: <Widget>[
            Icon(Icons.add, size: 14, color: _muted),
            const SizedBox(width: 2),
            Text(
              entries.isEmpty ? '点击添加记录' : '添加记录',
              style: TextStyle(fontSize: widget.fontSize - 0.5, color: _muted),
            ),
          ],
        ),
      ),
    );

    final double viewportMax = recordsViewportMaxHeight(
      widget.fontSize,
      maxLines: widget.maxLines,
    );
    final Widget scrollBody = SingleChildScrollView(
      controller: _scroll,
      // 由外层 Listener + PointerSignalResolver 手动接管滚轮（可判方向），
      // Scrollable 自身不处理指针信号。
      physics: const NeverScrollableScrollPhysics(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: lines,
      ),
    );
    final Widget scrollArea = Listener(
      behavior: HitTestBehavior.translucent,
      onPointerSignal: _handlePointerSignal,
      child: Scrollbar(
        controller: _scroll,
        thumbVisibility: _hovered && _overflow,
        thickness: 3,
        radius: const Radius.circular(2),
        child: scrollBody,
      ),
    );
    final Widget recordsArea = ConstrainedBox(
      constraints: BoxConstraints(maxHeight: viewportMax),
      child: Stack(
        children: <Widget>[
          scrollArea,
          if (_overflow && !_atTop)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: IgnorePointer(
                child: AnimatedOpacity(
                  opacity: _hovered ? 0 : 1,
                  duration: const Duration(milliseconds: 140),
                  child: Container(
                    height: 18,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: <Color>[
                          Colors.white,
                          Colors.white.withValues(alpha: 0),
                        ],
                      ),
                    ),
                    child: const Icon(
                      Icons.keyboard_arrow_up,
                      size: 14,
                      color: _muted,
                    ),
                  ),
                ),
              ),
            ),
          if (_overflow && !_atBottom)
            Positioned(
              right: 0,
              bottom: 0,
              child: IgnorePointer(
                child: AnimatedOpacity(
                  opacity: _hovered ? 0 : 1,
                  duration: const Duration(milliseconds: 140),
                  child: Container(
                    width: 28,
                    height: 18,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.bottomCenter,
                        end: Alignment.topCenter,
                        colors: <Color>[
                          Colors.white,
                          Colors.white.withValues(alpha: 0),
                        ],
                      ),
                    ),
                    child: const Text(
                      '…',
                      style: TextStyle(
                        color: _muted,
                        fontSize: 14,
                        height: 0.9,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );

    final Widget target = MouseRegion(
      cursor: widget.canEdit
          ? SystemMouseCursors.text
          : SystemMouseCursors.basic,
      onEnter: (_) {
        if (!_hovered) setState(() => _hovered = true);
        _scheduleMetrics();
      },
      onExit: (_) {
        if (_hovered) setState(() => _hovered = false);
      },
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
              if (entries.isNotEmpty) recordsArea,
              if (widget.canEdit)
                IgnorePointer(
                  ignoring: !_hovered,
                  child: AnimatedOpacity(
                    opacity: _hovered ? 1 : 0,
                    duration: const Duration(milliseconds: 120),
                    child: addHint,
                  ),
                ),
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
