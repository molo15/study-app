/// 统一路由转场（界面切换优化）
///
/// 全局转场风格由 V3 iOS 设计系统统一为 iOS 式横向滑动；
/// 本文件提供统一的慢速时长与页面跳转入口，保证全 App 转场时长一致、可一处调整。
///
/// 继承 IOSPageRoute（CupertinoPageRoute 子类），自动获得全屏右滑返回手势
/// （gestureWidthRatio=0.4，左侧 40% 屏宽可触发返回）。
library;

import 'package:flutter/material.dart';

import 'theme/ios_page_route.dart';

/// 统一页面路由：iOS 式横向滑动 + 全屏右滑返回 + 慢速过渡
///
/// 转场时长统一引用 [routeDuration]（400ms 正向 / [routeReverseDuration] 350ms 返回），
/// 与 go_router 的 IOSCustomPage 完全一致。
/// 继承 [IOSPageRoute]（CupertinoPageRoute 子类），保留 Cupertino 标准转场动画，
/// 并通过 [IOSPageRoute.buildTransitions] 包裹全屏返回手势检测器。
class AppPageRoute<T> extends IOSPageRoute<T> {
  AppPageRoute({required super.builder, super.settings})
      : super(
          gestureWidthRatio: 0.4,
          transitionDurationOverride: routeDuration,
          reverseTransitionDurationOverride: routeReverseDuration,
        );
}

/// 统一页面跳转：iOS 式横向滑动 + 全屏右滑返回 + 慢速过渡
Future<T?> pushPage<T>(BuildContext context, Widget page) {
  return Navigator.of(context).push(AppPageRoute<T>(builder: (_) => page));
}
