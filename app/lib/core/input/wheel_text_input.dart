/// 经典 iPod 屏内滚轮字符选择器 + 原生键盘弹窗双模文本输入会话模型
enum WheelInputTokenKind {
  submit,
  nativeKeyboard,
  backspace,
  clear,
  preset,
  character,
}

class WheelInputToken {
  final String label;
  final String value;
  final WheelInputTokenKind kind;

  const WheelInputToken({
    required this.label,
    this.value = '',
    required this.kind,
  });
}

class WheelTextInputSession {
  final String title;
  final String hint;
  final bool obscureText;
  final bool isUrlField;
  final Future<void> Function(String value) onSubmitted;

  String text;
  int cursorIndex;
  bool requestNativeDialog;

  WheelTextInputSession({
    required this.title,
    required this.hint,
    required String initialValue,
    this.obscureText = false,
    this.isUrlField = false,
    required this.onSubmitted,
  })  : text = initialValue,
        cursorIndex = 0,
        requestNativeDialog = false;

  List<WheelInputToken> get tokens => isUrlField ? _urlTokens : _standardTokens;

  String get displayText {
    if (text.isEmpty) return '';
    if (!obscureText) return text;
    if (text.length == 1) return text;
    // 密码输入时仅短暂显示最后 1 位方便转盘盲操核对，前面全部掩码
    return '${'•' * (text.length - 1)}${text[text.length - 1]}';
  }

  static final List<WheelInputToken> _urlTokens = [
    const WheelInputToken(label: '完成 ✓', kind: WheelInputTokenKind.submit),
    const WheelInputToken(
      label: '键盘 ⌨',
      kind: WheelInputTokenKind.nativeKeyboard,
    ),
    const WheelInputToken(label: '退格 ⌫', kind: WheelInputTokenKind.backspace),
    const WheelInputToken(label: '清空 ✕', kind: WheelInputTokenKind.clear),
    const WheelInputToken(
      label: 'https://',
      value: 'https://',
      kind: WheelInputTokenKind.preset,
    ),
    const WheelInputToken(
      label: 'http://',
      value: 'http://',
      kind: WheelInputTokenKind.preset,
    ),
    const WheelInputToken(
      label: ':4533',
      value: ':4533',
      kind: WheelInputTokenKind.preset,
    ),
    ..._buildCharTokens(
      'abcdefghijklmnopqrstuvwxyz0123456789.:/-_?=&@ABCDEFGHIJKLMNOPQRSTUVWXYZ',
    ),
  ];

  static final List<WheelInputToken> _standardTokens = [
    const WheelInputToken(label: '完成 ✓', kind: WheelInputTokenKind.submit),
    const WheelInputToken(
      label: '键盘 ⌨',
      kind: WheelInputTokenKind.nativeKeyboard,
    ),
    const WheelInputToken(label: '退格 ⌫', kind: WheelInputTokenKind.backspace),
    const WheelInputToken(label: '清空 ✕', kind: WheelInputTokenKind.clear),
    const WheelInputToken(
      label: '空格 ␣',
      value: ' ',
      kind: WheelInputTokenKind.character,
    ),
    ..._buildCharTokens(
      'abcdefghijklmnopqrstuvwxyz0123456789-_.:/@!#ABCDEFGHIJKLMNOPQRSTUVWXYZ',
    ),
  ];

  static List<WheelInputToken> _buildCharTokens(String chars) {
    return List.generate(chars.length, (i) {
      final ch = chars[i];
      return WheelInputToken(
        label: ch,
        value: ch,
        kind: WheelInputTokenKind.character,
      );
    }, growable: false);
  }
}
