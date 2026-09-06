/// V3 iOS 全屏滑动返回 PageRoute
///
/// 用户需求："不需要在边界向右滑动仍可返回"——Flutter 默认 CupertinoPageRoute
/// 只支持左边缘滑动返回（gestureWidth 默认为屏幕宽度的 1/10，约 40pt）。
/// 本类扩展手势识别区域到全屏（或至少 90% 屏幕宽度），实现 iOS 17+ 风格的
/// 全屏交互式返回。
///
/// 实现方式（与 Flutter 内置 _CupertinoBackGestureController 同构）：
/// - 禁用 CupertinoPageRoute 内置左边缘手势（[popGestureEnabled] = false），
///   避免与自定义手势在竞技场冲突；
/// - 自定义手势识别区域（左侧 [gestureWidthRatio] 比例屏宽）；
/// - 拖拽时直接驱动路由的 controller.value（标准 Cupertino 转场跟手进行，
///   当前页右移的同时露出并恢复【真实下层页面】，不再用黑色遮罩模拟压暗）；
/// - 松手按进度/速度决定 controller.reverse（pop）或 forward（回弹）。
///
/// 历史问题修复（界面切换黑幕/灰幕）：
/// 旧实现拖拽时用 Transform.translate 手动位移、并在 Stack 底层垫一层
/// `ColoredBox(black alpha 0.35*progress)` 模拟下层压暗，导致：
/// 1. 拖拽露出的是纯黑层而非真实下层页面（"返回一层黑幕"）；
/// 2. 松手 pop 后标准转场与手动 Transform.translate 双重位移、黑层残留，
///    快速滑动时多层叠加呈灰幕。现改为直接驱动 controller，问题根除。
///
/// 用法：
/// ```dart
/// Navigator.of(context).push(IOSPageRoute(builder: (_) => NextPage()));
/// ```
library;

import 'package:flutter/cupertino.dart';
import 'package:flutter/gestures.dart';

/// 统一页面 push 转场时长（慢档）：400ms 正向 / 350ms 返回。
/// 集中定义，AppPageRoute 与 go_router 的 IOSCustomPage 共用，保证全 App
/// 页面切换动效时长一致（修复：go_router 二级页返回 400ms 与其他页 350ms 不一致）。
const Duration routeDuration = Duration(milliseconds: 400);
const Duration routeReverseDuration = Duration(milliseconds: 350);

/// 全屏滑动返回 PageRoute
///
/// 继承 CupertinoPageRoute，保持 iOS 标准右滑入转场效果。
/// 通过 [gestureWidthRatio] 控制返回手势识别区域占屏幕宽度的比例。
class IOSPageRoute<T> extends CupertinoPageRoute<T> {
  IOSPageRoute({
    required super.builder,
    super.settings,
    super.maintainState = true,
    super.fullscreenDialog = false,
    this.gestureWidthRatio = 0.4,
    this.transitionDurationOverride,
    this.reverseTransitionDurationOverride,
  });

  /// 禁用 CupertinoPageRoute 内置的左边缘返回手势（_CupertinoBackGestureController），
  /// 避免与 _FullScreenBackGestureDetector 的自定义全屏手势在竞技场中冲突。
  @override
  bool get popGestureEnabled => false;

  /// 手势识别区域占屏幕宽度的比例
  /// - 0.4 = 左侧 40% 屏宽（默认：兼顾"非边缘右滑"与页面内部横向交互）
  /// - 0.9 = 90% 屏幕宽度
  /// - 0.1 = iOS 默认（约 40pt 左边缘）
  final double gestureWidthRatio;

  /// 转场时长覆盖（null = Cupertino 默认 400ms）
  final Duration? transitionDurationOverride;

  /// 返回转场时长覆盖（null = Cupertino 默认 400ms）
  final Duration? reverseTransitionDurationOverride;

  /// 转场时长：未显式指定时用 Cupertino 默认（400ms）。
  @override
  Duration get transitionDuration =>
      transitionDurationOverride ?? super.transitionDuration;

  /// 返回转场时长：未显式指定时用 Cupertino 默认（400ms）。
  @override
  Duration get reverseTransitionDuration =>
      reverseTransitionDurationOverride ?? super.reverseTransitionDuration;

  // ============================================================
  // 全屏手势 → 路由动画控制器驱动（同构系统内置交互式返回）
  // ============================================================

  /// 手势接管瞬间：通知 Navigator 用户开始手势（暂停 Hero 等共享元素动画）。
  void beginBackGesture() => navigator?.didStartUserGesture();

  /// 拖拽更新：[fraction] = 本次水平增量 / 屏宽（右滑为正，动画值减小，
  /// 当前页跟手右移、下层页同步恢复）。
  void updateBackGesture(double fraction) {
    final c = controller;
    if (c == null) return;
    c.value = (c.value - fraction).clamp(0.0, 1.0);
  }

  /// 当前路由动画进度（1=完全覆盖屏幕，0=完全移出）。
  double get backGestureProgress => controller?.value ?? 1.0;

  /// 手势结束：进度过半或快速右滑则 pop，否则 forward 回弹到原位。
  /// 返回 true 表示执行了 pop。
  bool endBackGesture({
    required double velocity,
    required double velocityThreshold,
  }) {
    final c = controller;
    navigator?.didStopUserGesture();
    if (c == null) return false;
    if (c.value <= 0.5 || velocity > velocityThreshold) {
      // controller 反向到 0 后 TransitionRoute 会自动 didPop 移除路由
      navigator?.pop();
      return true;
    }
    c.forward();
    return false;
  }

  /// 手势取消/未超阈：结束手势通知并回弹到原位。
  void cancelBackGesture() {
    navigator?.didStopUserGesture();
    controller?.forward();
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    // 标准 iOS 页面切换效果（右滑入 + 下层缩放/淡出）。
    // 手势拖拽时直接驱动 controller，该标准转场会跟手渲染真实下层页面。
    final transitions =
        super.buildTransitions(context, animation, secondaryAnimation, child);

    // fullscreenDialog 或首页不启用返回手势
    if (fullscreenDialog || isFirst) {
      return transitions;
    }

    // 用全屏手势检测器包裹（仅负责识别手势并驱动 controller，不再做位移/遮罩）
    return LayoutBuilder(
      builder: (context, constraints) {
        final gestureWidth = constraints.maxWidth * gestureWidthRatio;
        return _FullScreenBackGestureDetector<T>(
          gestureWidth: gestureWidth,
          route: this,
          child: transitions,
        );
      },
    );
  }
}

/// 全屏返回手势检测器
///
/// 在屏幕左侧 [gestureWidth] 区域内监听水平拖动手势，
/// 触发时直接驱动 route 的动画控制器（标准 Cupertino 转场跟手）。
class _FullScreenBackGestureDetector<T> extends StatefulWidget {
  const _FullScreenBackGestureDetector({
    required this.gestureWidth,
    required this.route,
    required this.child,
  });

  final double gestureWidth;
  final IOSPageRoute<T> route;
  final Widget child;

  @override
  State<_FullScreenBackGestureDetector<T>> createState() =>
      _FullScreenBackGestureDetectorState<T>();
}

class _FullScreenBackGestureDetectorState<T>
    extends State<_FullScreenBackGestureDetector<T>> {
  late final HorizontalDragGestureRecognizer _recognizer;
  bool _isBackGesture = false; // 方向锁定后接管（规避横向滚动冲突）

  /// 接管返回手势所需的最小右移距离（pt），避免误触
  static const double _lockThreshold = 12;
  /// 右滑速度阈值（pt/s）
  static const double _velocityThreshold = 300;

  /// 方向锁定阶段累计的右移距离
  double _accumulatedDx = 0;

  @override
  void initState() {
    super.initState();
    _recognizer = HorizontalDragGestureRecognizer()
      ..onStart = _handleDragStart
      ..onUpdate = _handleDragUpdate
      ..onEnd = _handleDragEnd
      ..onCancel = _handleDragCancel;
  }

  @override
  void dispose() {
    _recognizer.dispose();
    super.dispose();
  }

  void _handleDragStart(DragStartDetails details) {
    // 弹窗/对话框（modal barrier）在场时禁用手势：bottom sheet 等 overlay 会盖住当前路由，
    // 此时右滑应作用于弹窗自身的关闭手势，而非页面返回。
    if (!widget.route.isCurrent ||
        widget.route.animation?.status != AnimationStatus.completed) {
      _isBackGesture = false;
      _accumulatedDx = 0;
      return;
    }
    _isBackGesture = false;
    _accumulatedDx = 0;
  }

  void _handleDragUpdate(DragUpdateDetails details) {
    final delta = details.primaryDelta ?? 0;
    if (!_isBackGesture) {
      // 方向锁定：左滑透传给内部横向滚动；右滑超阈值才接管为返回手势
      if (delta < 0) return;
      _accumulatedDx += delta;
      if (_accumulatedDx <= _lockThreshold) return;
      _isBackGesture = true;
      // 接管瞬间通知 Navigator 用户手势开始（与系统内置手势时机一致）
      widget.route.beginBackGesture();
    }
    final width = MediaQuery.of(context).size.width;
    if (width <= 0) return;
    // 直接驱动路由动画：标准 Cupertino 转场跟手右移并露出真实下层页面
    widget.route.updateBackGesture(delta / width);
  }

  void _handleDragEnd(DragEndDetails details) {
    if (!_isBackGesture) return;
    widget.route.endBackGesture(
      velocity: details.primaryVelocity ?? 0,
      velocityThreshold: _velocityThreshold,
    );
    _isBackGesture = false;
    _accumulatedDx = 0;
  }

  void _handleDragCancel() {
    if (_isBackGesture) {
      widget.route.cancelBackGesture();
    }
    _isBackGesture = false;
    _accumulatedDx = 0;
  }

  @override
  Widget build(BuildContext context) {
    // child 即 super.buildTransitions 的标准 Cupertino 转场，它会监听
    // route.controller 自动完成位移与下层页面渲染，因此这里【不再】垫黑色
    // 压暗层、【不再】用 Transform.translate 手动位移——拖拽全程看到的都是
    // 真实下层页面，从根本上消除返回黑幕/快速滑动灰幕。
    return Stack(
      children: [
        widget.child,
        // 全屏手势识别区域：从左边缘延伸到 gestureWidth
        Positioned(
          left: 0,
          top: 0,
          bottom: 0,
          width: widget.gestureWidth,
          child: Listener(
            onPointerDown: (event) {
              // 变灰卡死根因修复：弹窗（bottom sheet/dialog/overlay）在场时，
              // 当前路由不再 isCurrent，此时不把指针加入手势识别器。
              // 原实现无条件 addPointer，HorizontalDragGestureRecognizer 会在竞技场中
              // 阻止 ModalBarrier 的 tap 识别，导致 barrier 出现但点不动、用户卡死。
              if (!widget.route.isCurrent) return;
              _recognizer.addPointer(event);
            },
            behavior: HitTestBehavior.translucent,
            child: const SizedBox.expand(),
          ),
        ),
      ],
    );
  }
}

/// 便捷函数：创建全屏返回路由
IOSPageRoute<T> iosPageRoute<T>(
  WidgetBuilder builder, {
  RouteSettings? settings,
  bool fullscreenDialog = false,
  double gestureWidthRatio = 0.4,
}) =>
    IOSPageRoute<T>(
      builder: builder,
      settings: settings,
      fullscreenDialog: fullscreenDialog,
      gestureWidthRatio: gestureWidthRatio,
    );

/// go_router 用的自定义 Page：createRoute 返回 IOSPageRoute，统一全屏右滑返回。
///
/// 替代 CupertinoPage（左边缘返回），使 go_router 路由与 AppPageRoute/iosPageRoute
/// 的全屏返回手势一致（gestureWidthRatio=0.4，左侧 40% 屏宽可触发）。
class IOSCustomPage<T> extends Page<T> {
  const IOSCustomPage({
    required this.child,
    this.gestureWidthRatio = 0.4,
    this.transitionDurationOverride = routeDuration,
    this.reverseTransitionDurationOverride = routeReverseDuration,
    super.key,
    super.name,
    super.arguments,
  });

  final Widget child;
  final double gestureWidthRatio;

  /// 与 AppPageRoute 一致的慢速档（400ms / 350ms），保证全 App 转场时长统一。
  final Duration? transitionDurationOverride;
  final Duration? reverseTransitionDurationOverride;

  @override
  Route<T> createRoute(BuildContext context) {
    return IOSPageRoute<T>(
      builder: (_) => child,
      settings: this,
      gestureWidthRatio: gestureWidthRatio,
      transitionDurationOverride: transitionDurationOverride,
      reverseTransitionDurationOverride: reverseTransitionDurationOverride,
    );
  }
}
