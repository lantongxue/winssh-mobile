import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

import 'icon.dart';
import 'icons.dart';
import 'tokens.dart';

/// 键盘扩展栏修饰键状态（附录 A）：Ctrl/Alt 粘滞，组合后自动复位。
class KeyBarController extends ChangeNotifier {
  bool ctrl = false;
  bool alt = false;

  void toggleCtrl() {
    ctrl = !ctrl;
    notifyListeners();
  }

  void toggleAlt() {
    alt = !alt;
    notifyListeners();
  }

  void reset() {
    if (!ctrl && !alt) return;
    ctrl = false;
    alt = false;
    notifyListeners();
  }

  /// 对终端用户输入合成控制序列：Ctrl+字母 → C0，Alt+x → ESC 前缀。
  String apply(String data) {
    if (!ctrl && !alt) return data;
    var out = data;
    if (ctrl && data.length == 1) {
      final c = data.codeUnitAt(0);
      if (c >= 65 && c <= 90) {
        out = String.fromCharCode(c - 64); // Ctrl+A → 0x01
      } else if (c >= 97 && c <= 122) {
        out = String.fromCharCode(c - 96); // Ctrl+a → 0x01
      } else if (data == ' ') {
        out = '\x00';
      } else if (data == '[') {
        out = '\x1b';
      } else if (data == '\\') {
        out = '\x1c';
      } else if (data == ']') {
        out = '\x1d';
      }
    }
    if (alt) out = '\x1b$out';
    reset();
    return out;
  }
}

/// ui/KeyBar：V2 阳极氧化触感扩展键栏（恒深铬底 + 键帽微描边 + Ctrl/Alt 发光粘滞态）。
/// 单行横排可滑动；不抢终端焦点；所有按键 Haptics.selection()。
class KeyBar extends StatelessWidget {
  const KeyBar({
    super.key,
    required this.controller,
    required this.onSend,
    required this.onPaste,
    required this.onCollapse,
  });

  final KeyBarController controller;
  final void Function(String data) onSend;
  final VoidCallback onPaste;
  final VoidCallback onCollapse;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Container(
      height: 48,
      decoration: BoxDecoration(
        color: t.terminalChrome,
        border: Border(top: BorderSide(color: t.keycapBorder)),
      ),
      child: ListenableBuilder(
        listenable: controller,
        builder: (context, _) => ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.sm,
            vertical: 6,
          ),
          children: [
            _KeyCap(label: 'Esc', onTap: () => onSend('\x1b')),
            _KeyCap(label: 'Tab', onTap: () => onSend('\t')),
            _KeyCap(
              label: 'Ctrl',
              sticky: controller.ctrl,
              onTap: controller.toggleCtrl,
            ),
            _KeyCap(
              label: 'Alt',
              sticky: controller.alt,
              onTap: controller.toggleAlt,
            ),
            const _Divider(),
            _RepeatKeyCap(
              icon: AppIcons.arrowLeft,
              data: '\x1b[D',
              onSend: onSend,
            ),
            _RepeatKeyCap(
              icon: AppIcons.arrowDown,
              data: '\x1b[B',
              onSend: onSend,
            ),
            _RepeatKeyCap(
              icon: AppIcons.arrowUp,
              data: '\x1b[A',
              onSend: onSend,
            ),
            _RepeatKeyCap(
              icon: AppIcons.arrowRight,
              data: '\x1b[C',
              onSend: onSend,
            ),
            const _Divider(),
            _KeyCap(label: '|', onTap: () => onSend('|')),
            _KeyCap(label: '~', onTap: () => onSend('~')),
            _KeyCap(label: '-', onTap: () => onSend('-')),
            _KeyCap(label: '/', onTap: () => onSend('/')),
            const _Divider(),
            _KeyCap(
              label: 'keybar.paste'.tr,
              icon: AppIcons.paste,
              onTap: onPaste,
            ),
            _KeyCap(
              icon: AppIcons.chevronDown,
              onTap: onCollapse,
              tooltip: 'keybar.collapse'.tr,
            ),
          ],
        ),
      ),
    );
  }
}

class _Divider extends StatelessWidget {
  const _Divider();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 1,
      height: 18,
      margin: const EdgeInsets.symmetric(horizontal: 5, vertical: 8),
      color: context.tokens.keycapBorder,
    );
  }
}

class _KeyCap extends StatelessWidget {
  const _KeyCap({
    this.label,
    this.icon,
    this.sticky = false,
    required this.onTap,
    this.tooltip,
  });

  final String? label;
  final String? icon;
  final bool sticky;
  final VoidCallback onTap;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final fg = sticky ? t.primaryForeground : t.terminalFg;
    return Semantics(
      button: true,
      label: tooltip ?? label,
      toggled: sticky,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: AnimatedContainer(
          duration: AppMotion.of(context, AppMotion.fast),
          constraints: const BoxConstraints(minWidth: 38),
          height: 34,
          margin: const EdgeInsets.only(right: 5),
          padding: const EdgeInsets.symmetric(horizontal: 9),
          decoration: BoxDecoration(
            color: sticky ? t.primary : t.keycapBg,
            borderRadius: BorderRadius.circular(7),
            border: Border.all(
              color: sticky
                  ? t.sky.withValues(alpha: 0.7)
                  : t.keycapBorder,
            ),
            boxShadow: sticky
                ? [
                    BoxShadow(
                      color: t.primary.withValues(alpha: 0.45),
                      blurRadius: 10,
                    ),
                  ]
                : [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.35),
                      blurRadius: 2,
                      offset: const Offset(0, 1),
                    ),
                  ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (icon != null) AppIcon(icon!, size: 15, color: fg),
              if (icon != null && label != null)
                const SizedBox(width: AppSpacing.xs),
              if (label != null)
                Text(
                  label!,
                  style: TextStyle(
                    fontFamily: 'JetBrains Mono',
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: fg,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 方向键：长按 500ms 后以 100ms 间隔连发（附录 A）。
class _RepeatKeyCap extends StatefulWidget {
  const _RepeatKeyCap({
    required this.icon,
    required this.data,
    required this.onSend,
  });

  final String icon;
  final String data;
  final void Function(String data) onSend;

  @override
  State<_RepeatKeyCap> createState() => _RepeatKeyCapState();
}

class _RepeatKeyCapState extends State<_RepeatKeyCap> {
  Timer? _delay;
  Timer? _repeat;

  void _startRepeat() {
    _delay = Timer(const Duration(milliseconds: 500), () {
      _repeat = Timer.periodic(const Duration(milliseconds: 100), (_) {
        HapticFeedback.selectionClick();
        widget.onSend(widget.data);
      });
    });
  }

  void _stopRepeat() {
    _delay?.cancel();
    _repeat?.cancel();
    _delay = null;
    _repeat = null;
  }

  @override
  void dispose() {
    _stopRepeat();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        HapticFeedback.selectionClick();
        widget.onSend(widget.data);
      },
      onLongPressStart: (_) => _startRepeat(),
      onLongPressEnd: (_) => _stopRepeat(),
      onLongPressCancel: _stopRepeat,
      child: Container(
        constraints: const BoxConstraints(minWidth: 36),
        height: 34,
        margin: const EdgeInsets.only(right: 5),
        decoration: BoxDecoration(
          color: t.keycapBg,
          borderRadius: BorderRadius.circular(7),
          border: Border.all(color: t.keycapBorder),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.35),
              blurRadius: 2,
              offset: const Offset(0, 1),
            ),
          ],
        ),
        child: Center(
          child: AppIcon(widget.icon, size: 15, color: t.terminalFg),
        ),
      ),
    );
  }
}
