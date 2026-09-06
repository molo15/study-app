/// V3 锚点原位弹出面板（Popover）
///
/// 动画核心："点哪里就从哪里出来，再回到哪里去"。
/// 面板从触发控件的位置原位生长展开（scale + fade + 轻微位移，生长原点
/// 水平对准锚点），关闭时反向缩回锚点——替代底部 Action Sheet / Modal Sheet
/// 的"从屏幕底部滑出"形态，切换无"跳背景"感。
///
/// 用法（选项列表便捷版）：
/// ```dart
/// final v = await showIOSPopoverSheet<int>(
///   context: context,
///   anchorContext: anchorContext, // 触发行的 context，作为锚点
///   title: '深色模式',
///   selectedValue: current,
///   items: [
///     IOSPopoverItem(value: 1, title: '跟随系统', subtitle: '自动匹配'),
///   ],
/// );
/// ```
///
/// 通用版（自定义内容）：
/// ```dart
/// final v = await showIOSPopover<int>(
///   context: context,
///   anchorContext: anchorContext,
///   builder: (ctx, close) => MyPanel(onDone: (v) => close(v)),
/// );
/// ```
library;

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../theme/ios_animations.dart';
import '../theme/ios_tokens.dart';

/// 单个选项
class IOSPopoverItem<T> {
  const IOSPopoverItem({
    required this.value,
    required this.title,
    this.subtitle,
    this.icon,
    this.destructive = false,
  });

  final T value;
  final String title;
  final String? subtitle;
  final IconData? icon;
  final bool destructive;
}

/// 弹出锚点原位面板（通用版）
///
/// [builder] 接收一个 [close] 回调：内容完成选择后调用 `close(value)`
/// 即可带返回值关闭（先播缩回动画，再移除 Overlay）。
Future<T?> showIOSPopover<T>({
  required BuildContext context,
  required BuildContext anchorContext,
  required Widget Function(BuildContext context, void Function(T?) close)
      builder,
  double widthFactor = 0.92,
  double maxHeightFactor = 0.6,
  double horizontalInset = IOSSpacing.s16,
  double gap = IOSSpacing.s8,
}) {
  final overlay = Overlay.of(context);
  final RenderBox? box =
      anchorContext.findRenderObject() as RenderBox?;
  final Rect? anchor = (box == null || !box.attached)
      ? null
      : box.localToGlobal(Offset.zero) & box.size;

  final completer = Completer<T?>();
  late OverlayEntry entry;
  entry = OverlayEntry(
    builder: (ctx) => _IOSPopover<T>(
      anchorRect: anchor,
      builder: builder,
      widthFactor: widthFactor,
      maxHeightFactor: maxHeightFactor,
      horizontalInset: horizontalInset,
      gap: gap,
      onClosed: (v) {
        entry.remove();
        if (!completer.isCompleted) completer.complete(v);
      },
    ),
  );
  overlay.insert(entry);
  return completer.future;
}

/// 弹出锚点原位选项面板（选项列表便捷版）
Future<T?> showIOSPopoverSheet<T>({
  required BuildContext context,
  required BuildContext anchorContext,
  String? title,
  required List<IOSPopoverItem<T>> items,
  T? selectedValue,
}) {
  return showIOSPopover<T>(
    context: context,
    anchorContext: anchorContext,
    builder: (ctx, close) => _PopoverActionSheet<T>(
      title: title,
      items: items,
      selectedValue: selectedValue,
      close: close,
    ),
  );
}

class _IOSPopover<T> extends StatefulWidget {
  const _IOSPopover({
    required this.anchorRect,
    required this.builder,
    required this.onClosed,
    required this.widthFactor,
    required this.maxHeightFactor,
    required this.horizontalInset,
    required this.gap,
  });

  final Rect? anchorRect;
  final Widget Function(BuildContext context, void Function(T?) close) builder;
  final void Function(T?) onClosed;
  final double widthFactor;
  final double maxHeightFactor;
  final double horizontalInset;
  final double gap;

  @override
  State<_IOSPopover<T>> createState() => _IOSPopoverState<T>();
}

class _IOSPopoverState<T> extends State<_IOSPopover<T>>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _scale;
  late final Animation<double> _fade;
  late final Animation<Offset> _slide;
  late final bool _expandDown;
  late final Widget _panel;
  bool _closing = false;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    // 注意：initState 内禁止依赖 inherited widget（MediaQuery/Theme 等），
    // 否则 overlay 首帧构建即抛断言——面板变 ErrorWidget（debug 红屏/release
    // 灰幕）且整屏点击失效。动效配置与面板构建统一推迟到 didChangeDependencies。
    _ctrl = AnimationController(vsync: this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _setupAndPlay();
  }

  void _setupAndPlay() {
    debugPrint('[popover] opened, anchor=${widget.anchorRect}');
    final anim = IOSAnimations.of(context);
    final mq = MediaQuery.of(context);
    final screenH = mq.size.height;
    final anchorCenterY = widget.anchorRect?.center.dy ?? screenH * 0.4;
    // 锚点在上半屏 → 面板向下展开；下半屏 → 向上展开（始终朝屏幕内侧）
    _expandDown = anchorCenterY <= screenH / 2;

    _ctrl.duration = anim.effectiveDuration(const Duration(milliseconds: 220));
    final curved = CurvedAnimation(
      parent: _ctrl,
      curve: anim.effectiveCurve(IOSCurve.standard),
    );
    _scale = Tween<double>(begin: 0.72, end: 1.0).animate(curved);
    _fade = CurvedAnimation(
      parent: _ctrl,
      curve: anim.effectiveCurve(IOSCurve.fadeIn),
    );
    // 从锚点方向轻微位移到最终位置
    _slide = Tween<Offset>(
      begin: _expandDown ? const Offset(0, -0.018) : const Offset(0, 0.018),
      end: Offset.zero,
    ).animate(curved);

    // 面板内容只构建一次（动画期间重建无意义）
    _panel = widget.builder(context, _close);
    _ctrl.forward();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  /// 关闭：先播缩回动画（回到锚点方向），再移除。
  void _close(T? result) {
    debugPrint('[popover] close called, result=$result, closing=$_closing');
    if (_closing) return;
    _closing = true;
    _ctrl.reverse().whenComplete(() {
      widget.onClosed(result);
    });
  }

  @override
  Widget build(BuildContext context) {
    // 展开动画完成前吸收指针事件：避免「点击行的 mouseup 穿透到新面板」误触选项
    // 注意：LayoutBuilder 必须包在 Stack 外层——Positioned 只能作为 Stack 的直接子级
    // （放在 LayoutBuilder builder 内返回属于非法 ParentData 用法，release 下渲染未定义）
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (context, _) {
        final ready = _ctrl.isCompleted || _closing;
        return AbsorbPointer(
          absorbing: !ready,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final screenW = constraints.maxWidth;
              final screenH = constraints.maxHeight;
              final panelWidth = math.min(
                screenW - widget.horizontalInset * 2,
                screenW * widget.widthFactor,
              );
              final left = (screenW - panelWidth) / 2;
              final anchor = widget.anchorRect;

              // 生长原点：水平对准锚点中心（-1..1），纵向朝锚点一侧边缘
              final anchorDx = anchor == null
                  ? 0.0
                  : (((anchor.center.dx - left) / panelWidth) * 2 - 1)
                      .clamp(-1.0, 1.0);
              final alignment = Alignment(
                anchorDx,
                _expandDown ? -1.0 : 1.0,
              );

              final Widget panel = ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: screenH * widget.maxHeightFactor,
                ),
                child: ScaleTransition(
                  scale: _scale,
                  alignment: alignment,
                  child: FadeTransition(
                    opacity: _fade,
                    child: SlideTransition(
                      position: _slide,
                      // 玻璃外壳统一在这里包裹：内容层为非 positioned 子级，
                      // 可在滚动视图的无界高度下按内容自适应
                      //（LiquidGlass 的全 fill Stack 在此会因无界约束断言）。
                      child: SingleChildScrollView(
                        child: _PopoverGlassPanel(child: _panel),
                      ),
                    ),
                  ),
                ),
              );

              // 面板定位：纵向贴锚点（下展开 top=锚点底+gap / 上展开 bottom=屏高-锚点顶+gap），
              // 横向屏内居中；高度内容自适应（ConstrainedBox maxHeight + 可滚动）。
              return Stack(
                children: [
                  // 轻量遮罩：点击面板外关闭（半透明，标注可点区域）
                  Positioned.fill(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => _close(null),
                      child: ColoredBox(
                        color: Colors.black.withValues(alpha: 0.15),
                      ),
                    ),
                  ),
                  if (_expandDown)
                    Positioned(
                      left: left,
                      width: panelWidth,
                      top: (anchor?.bottom ?? screenH * 0.4) + widget.gap,
                      child: panel,
                    )
                  else
                    Positioned(
                      left: left,
                      width: panelWidth,
                      bottom: screenH - (anchor?.top ?? screenH * 0.6) + widget.gap,
                      child: panel,
                    ),
                ],
              );
            },
          ),
        );
      },
    );
  }
}

/// 弹窗玻璃面板：与 LiquidGlass 同视觉规格（毛玻璃 + 半透明底 + 0.5px 边框 +
/// 顶部高光 + 外层阴影），但内容层为非 positioned 子级——Stack 按内容自适应
/// 高度，可在 SingleChildScrollView 的无界高度约束下正常布局
///（LiquidGlass 内部为全 Positioned.fill 的 Stack，只能用于有界约束场景）。
class _PopoverGlassPanel extends StatelessWidget {
  const _PopoverGlassPanel({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final colors = dark ? IOSColors.dark : IOSColors.light;
    final radius = BorderRadius.circular(IOSRadius.md);
    final sigma = IOSGlass.blurRegular;

    final content = Stack(
      children: [
        // 内容层（非 positioned：决定面板高度按内容自适应）
        //
        // DefaultTextStyle 防御（同 app_toast 修复）：Overlay 半透明层上的 Text
        // 若不显式关闭 decoration，会出现黄色双横线伪影（真机/web 均曾复现）；
        // 同时兜底 NotoSansSC 字体回退，保证 web 端中文正常渲染。
        Container(
          width: double.infinity,
          decoration: BoxDecoration(
            color: colors.glass,
            borderRadius: radius,
            border: Border.all(
              color: colors.glassBorder,
              width: IOSGlass.borderWidth,
            ),
          ),
          child: CupertinoTheme(
            // 弹窗内容可能含 Cupertino 组件（CupertinoDatePicker/TextField 等），
            // 其文字走 CupertinoTheme 而非 Material DefaultTextStyle；
            // MaterialApp 不提供 Cupertino 主题，需在此显式给字体回退，
            // 否则 web 端回退到被墙的默认字体 → 轮盘/占位文字全空。
            data: CupertinoThemeData(
              brightness: dark ? Brightness.dark : Brightness.light,
              primaryColor: colors.primary,
              textTheme: CupertinoTextThemeData(
                textStyle: TextStyle(
                  fontSize: 16,
                  color: colors.text,
                  decoration: TextDecoration.none,
                  fontFamilyFallback: const ['NotoSansSC'],
                ),
                dateTimePickerTextStyle: TextStyle(
                  fontSize: 20,
                  color: colors.text,
                  decoration: TextDecoration.none,
                  fontFamilyFallback: const ['NotoSansSC'],
                ),
              ),
            ),
            child: DefaultTextStyle(
              style: IOSTypography.body(color: colors.text).copyWith(
                decoration: TextDecoration.none,
                decorationColor: Colors.transparent,
                decorationStyle: TextDecorationStyle.solid,
                decorationThickness: 0,
                fontFamilyFallback: const ['NotoSansSC'],
              ),
              child: child,
            ),
          ),
        ),
        // 顶部高光渐变（100px，与 LiquidGlass 一致）
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: IgnorePointer(
            child: Container(
              height: 100,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.vertical(top: radius.topLeft),
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    colors.glassHighlight,
                    colors.glassHighlight.withValues(alpha: 0),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );

    // BackdropFilter 需要 ClipRect 包裹；阴影在 ClipRRect 外层（同 LiquidGlass）
    return RepaintBoundary(
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: radius,
          boxShadow: IOSShadow.glass(dark: dark),
        ),
        child: ClipRRect(
          borderRadius: radius,
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
            child: content,
          ),
        ),
      ),
    );
  }
}

/// 选项列表面板（标题 + 选项行 + 选中勾）；玻璃外壳由 _IOSPopover 统一包裹。
class _PopoverActionSheet<T> extends StatelessWidget {
  const _PopoverActionSheet({
    required this.title,
    required this.items,
    required this.selectedValue,
    required this.close,
  });

  final String? title;
  final List<IOSPopoverItem<T>> items;
  final T? selectedValue;
  final void Function(T?) close;

  @override
  Widget build(BuildContext context) {
    final colors = IOSColors.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (title != null) ...[
          Padding(
            padding: const EdgeInsets.symmetric(
              vertical: IOSSpacing.s12,
              horizontal: IOSSpacing.s16,
            ),
            child: Text(
              title!,
              textAlign: TextAlign.center,
              style: IOSTypography.footnote(color: colors.text2)
                  .copyWith(fontWeight: FontWeight.w500),
            ),
          ),
          Divider(
            height: 0.5,
            thickness: 0.5,
            color: colors.separator,
          ),
        ],
        for (var i = 0; i < items.length; i++) ...[
          if (i > 0)
            Divider(
              height: 0.5,
              thickness: 0.5,
              color: colors.separator,
              indent: IOSSpacing.s16,
            ),
          _PopoverRow<T>(
            item: items[i],
            selected: items[i].value == selectedValue,
            onTap: () => close(items[i].value),
          ),
        ],
      ],
    );
  }
}

/// 单行选项（无涟漪按压：AnimatedScale 0.98）
class _PopoverRow<T> extends StatefulWidget {
  const _PopoverRow({
    required this.item,
    required this.selected,
    required this.onTap,
  });

  final IOSPopoverItem<T> item;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_PopoverRow<T>> createState() => _PopoverRowState<T>();
}

class _PopoverRowState<T> extends State<_PopoverRow<T>> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final colors = IOSColors.of(context);
    final anim = IOSAnimations.of(context);
    final item = widget.item;
    final titleColor = item.destructive ? colors.danger : colors.text;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) => setState(() => _pressed = false),
      onTapCancel: () => setState(() => _pressed = false),
      onTap: widget.onTap,
      child: AnimatedScale(
        scale: _pressed ? 0.98 : 1.0,
        duration: anim.effectiveDuration(IOSDuration.fast),
        curve: anim.effectiveCurve(IOSCurve.press),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: IOSSpacing.s16,
            vertical: IOSSpacing.s12,
          ),
          child: Row(
            children: [
              if (item.icon != null) ...[
                Icon(item.icon, size: 22, color: titleColor),
                const SizedBox(width: IOSSpacing.s12),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.title,
                      style: IOSTypography.body(color: titleColor),
                    ),
                    if (item.subtitle != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        item.subtitle!,
                        style: IOSTypography.caption1(color: colors.text2),
                      ),
                    ],
                  ],
                ),
              ),
              if (widget.selected)
                Icon(Icons.check, color: colors.primary, size: 22)
              else
                const SizedBox(width: 22),
            ],
          ),
        ),
      ),
    );
  }
}
