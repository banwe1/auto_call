import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// 6 位大间距配对码输入：6 个格子 + 透明输入层。
///
/// 透明输入层负责键盘、粘贴、退格与系统输入法；格子只负责展示，
/// 因此不引入 6 个独立 controller 的焦点跳转问题。
class PcPairingCodeField extends StatefulWidget {
  const PcPairingCodeField({
    super.key,
    required this.controller,
    this.focusNode,
    this.enabled = true,
    this.onChanged,
    this.onSubmitted,
  });

  final TextEditingController controller;
  final FocusNode? focusNode;
  final bool enabled;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  @override
  State<PcPairingCodeField> createState() => _PcPairingCodeFieldState();
}

class _PcPairingCodeFieldState extends State<PcPairingCodeField> {
  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_refresh);
  }

  @override
  void didUpdateWidget(covariant PcPairingCodeField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_refresh);
      widget.controller.addListener(_refresh);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  void _changed(String value) {
    final String digits = value.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits != value) {
      widget.controller.value = TextEditingValue(
        text: digits,
        selection: TextSelection.collapsed(offset: digits.length),
      );
    }
    widget.onChanged?.call(digits);
    if (digits.length == 6) widget.onSubmitted?.call(digits);
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final String code = widget.controller.text;
    final int active = code.length >= 6 ? 5 : code.length;
    return Stack(
      children: <Widget>[
        Row(
          children: <Widget>[
            for (int i = 0; i < 6; i++) ...<Widget>[
              if (i > 0) const SizedBox(width: 8),
              Expanded(
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 120),
                  height: 56,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: widget.enabled
                        ? theme.colorScheme.surfaceContainerHighest.withValues(
                            alpha: 0.35,
                          )
                        : theme.disabledColor.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: i == active && widget.enabled
                          ? theme.colorScheme.primary
                          : theme.colorScheme.outlineVariant,
                      width: i == active && widget.enabled ? 2 : 1,
                    ),
                  ),
                  child: Text(
                    i < code.length ? code[i] : '',
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
        Positioned.fill(
          child: TextField(
            controller: widget.controller,
            focusNode: widget.focusNode,
            enabled: widget.enabled,
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.done,
            maxLength: 6,
            showCursor: false,
            enableInteractiveSelection: false,
            inputFormatters: <TextInputFormatter>[
              FilteringTextInputFormatter.digitsOnly,
            ],
            style: const TextStyle(color: Colors.transparent, fontSize: 1),
            decoration: const InputDecoration(
              border: InputBorder.none,
              counterText: '',
              contentPadding: EdgeInsets.zero,
            ),
            onChanged: _changed,
            onSubmitted: widget.onSubmitted,
          ),
        ),
      ],
    );
  }
}
