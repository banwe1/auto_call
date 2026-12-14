import 'package:material_ui/material_ui.dart';

/// 护眼背景预设色板（ARGB，全部不透明）。
const List<int> kPcEyeCarePresetColors = <int>[
  0xFFC7EDCC, // 豆沙绿（默认）
  0xFFD5E8D4, // 浅豆绿
  0xFFE6F4EA, // 薄荷
  0xFFFFF2CC, // 暖黄
  0xFFFDE2E4, // 淡粉
  0xFFE8EAF6, // 淡蓝
  0xFFF5F5F5, // 中性灰
  0xFFFFFFFF, // 纯白
];

/// 打开"护眼背景色"取色器。
///
/// 自绘 HSV 取色：色相条 + 饱和度/明度面板 + 预设色板 + 十六进制输入，
/// 不依赖任何第三方取色包。返回 0xAARRGGBB；取消返回 `null`。
Future<int?> showPcEyeCareColorPicker(
  BuildContext context, {
  required int initialColor,
}) {
  return showDialog<int>(
    context: context,
    builder: (BuildContext context) =>
        _PcEyeCareColorPickerDialog(initialColor: initialColor),
  );
}

class _PcEyeCareColorPickerDialog extends StatefulWidget {
  const _PcEyeCareColorPickerDialog({required this.initialColor});

  final int initialColor;

  @override
  State<_PcEyeCareColorPickerDialog> createState() =>
      _PcEyeCareColorPickerDialogState();
}

class _PcEyeCareColorPickerDialogState
    extends State<_PcEyeCareColorPickerDialog> {
  late HSVColor _hsv;
  late final TextEditingController _hexController;
  String? _hexError;

  @override
  void initState() {
    super.initState();
    _hsv = HSVColor.fromColor(Color(widget.initialColor));
    _hexController = TextEditingController(text: _hexText(_hsv.toColor()));
  }

  @override
  void dispose() {
    _hexController.dispose();
    super.dispose();
  }

  static String _hexText(Color color) {
    final int rgb = color.toARGB32() & 0xFFFFFF;
    return '#${rgb.toRadixString(16).padLeft(6, '0').toUpperCase()}';
  }

  void _setHsv(HSVColor hsv, {bool syncHex = true}) {
    setState(() {
      _hsv = hsv;
      if (syncHex) _hexController.text = _hexText(hsv.toColor());
    });
  }

  void _applyHex(String raw) {
    String value = raw.trim();
    if (value.startsWith('#')) value = value.substring(1);
    if (value.length == 3) {
      value = value.split('').map((String char) => '$char$char').join();
    }
    if (value.length != 6 || !RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(value)) {
      setState(() => _hexError = '请输入 6 位十六进制，如 #C7EDCC');
      return;
    }
    final Color color = Color(int.parse('FF$value', radix: 16));
    setState(() {
      _hexError = null;
      _hsv = HSVColor.fromColor(color);
    });
  }

  void _pickSv(Offset position, double width, double height) {
    final double saturation = (position.dx / width).clamp(0.0, 1.0);
    final double value = 1 - (position.dy / height).clamp(0.0, 1.0);
    _setHsv(_hsv.withSaturation(saturation).withValue(value));
  }

  void _pickHue(double dx, double width) {
    final double hue = (dx / width * 360).clamp(0.0, 360.0);
    _setHsv(_hsv.withHue(hue));
  }

  Widget _buildSvPanel() {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double width = constraints.maxWidth;
        const double height = 170;
        final Color hueColor = HSVColor.fromAHSV(1, _hsv.hue, 1, 1).toColor();
        return GestureDetector(
          onPanDown: (DragDownDetails details) =>
              _pickSv(details.localPosition, width, height),
          onPanUpdate: (DragUpdateDetails details) =>
              _pickSv(details.localPosition, width, height),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: SizedBox(
              width: width,
              height: height,
              child: Stack(
                children: <Widget>[
                  Positioned.fill(child: ColoredBox(color: hueColor)),
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: <Color>[
                            Colors.white,
                            Colors.white.withValues(alpha: 0),
                          ],
                        ),
                      ),
                    ),
                  ),
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: <Color>[Colors.transparent, Colors.black],
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    left: (_hsv.saturation * width - 8).clamp(-8.0, width - 8),
                    top: ((1 - _hsv.value) * height - 8).clamp(
                      -8.0,
                      height - 8,
                    ),
                    child: Container(
                      width: 16,
                      height: 16,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: _hsv.toColor(),
                        border: Border.all(color: Colors.white, width: 2),
                        boxShadow: const <BoxShadow>[
                          BoxShadow(color: Colors.black26, blurRadius: 3),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildHueSlider() {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double width = constraints.maxWidth;
        return GestureDetector(
          onPanDown: (DragDownDetails details) =>
              _pickHue(details.localPosition.dx, width),
          onPanUpdate: (DragUpdateDetails details) =>
              _pickHue(details.localPosition.dx, width),
          child: Container(
            height: 22,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(4),
              border: Border.all(color: const Color(0xFFD0D5DD)),
              gradient: LinearGradient(
                colors: <Color>[
                  for (int i = 0; i <= 6; i++)
                    HSVColor.fromAHSV(1, i * 60.0, 1, 1).toColor(),
                ],
              ),
            ),
            child: Align(
              alignment: Alignment((_hsv.hue / 180) - 1, 0),
              child: Container(
                width: 8,
                height: 26,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(2),
                  border: Border.all(color: const Color(0xFF667085)),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildPresets() {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: <Widget>[
        for (final int colorValue in kPcEyeCarePresetColors)
          InkWell(
            borderRadius: BorderRadius.circular(6),
            onTap: () => _setHsv(HSVColor.fromColor(Color(colorValue))),
            child: Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: Color(colorValue),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                  color: _hsv.toColor().toARGB32() == colorValue
                      ? const Color(0xFF1677FF)
                      : const Color(0xFFD0D5DD),
                  width: _hsv.toColor().toARGB32() == colorValue ? 2 : 1,
                ),
              ),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 430),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text('护眼背景色', style: theme.textTheme.titleMedium),
              const SizedBox(height: 12),
              _buildSvPanel(),
              const SizedBox(height: 12),
              _buildHueSlider(),
              const SizedBox(height: 12),
              const Text('预设色板', style: TextStyle(fontSize: 12)),
              const SizedBox(height: 8),
              _buildPresets(),
              const SizedBox(height: 12),
              Row(
                children: <Widget>[
                  const Text('#'),
                  const SizedBox(width: 6),
                  Expanded(
                    child: TextField(
                      controller: _hexController,
                      decoration: InputDecoration(
                        isDense: true,
                        hintText: 'C7EDCC',
                        border: const OutlineInputBorder(),
                        errorText: _hexError,
                      ),
                      onSubmitted: _applyHex,
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton(
                    onPressed: () => _applyHex(_hexController.text),
                    child: const Text('应用'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: <Widget>[
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: _hsv.toColor(),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: const Color(0xFFD0D5DD)),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    '预览：${_hexText(_hsv.toColor())}',
                    style: const TextStyle(fontSize: 12.5),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: <Widget>[
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('取消'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: () =>
                        Navigator.of(context).pop(_hsv.toColor().toARGB32()),
                    child: const Text('确定'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
