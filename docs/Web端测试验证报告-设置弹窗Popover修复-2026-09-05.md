# Web 端测试验证报告 · 设置弹窗 Popover 修复

- **日期**：2026-09-05（晚）
- **范围**：接《最新进展总结-2026-09-05》下一步①②——web 端跑通 + popover 8 弹窗完整回归
- **结果**：**发现并修复了 popover 在 web 端完全不可用的严重 bug（3 层叠加根因）**，另根治了困扰多轮的「flutter run 白屏/改码不生效」缓存投毒问题。全部验证通过，`dart analyze lib` 0 issues。
- **代码状态**：修复未提交（git HEAD=604e328），release 服务运行中 `http://localhost:8899`

---

## 一、发现并修复的 Bug

### Bug 1（严重）：popover 打开即抛异常，面板变 ErrorWidget，全屏点击失效

现象演进（release）：点击设置行 → 全屏灰幕、面板不可见、整个 app 点击无响应（即此前「变灰卡死」同类表现）；debug 模式下为全屏红屏。

**根因（三层叠加，自外向内逐一暴露）：**

1. **`ios_popover.dart` initState 内依赖 inherited widget**（首要根因）
   - `initState()` 里调用 `IOSAnimations.of(context)`（内部走 `MediaQuery.maybeDisableAnimationsOf`）和 `MediaQuery.of(context)`
   - debug 断言：`dependOnInheritedWidgetOfExactType<MediaQuery>() was called before _IOSPopoverState.initState() completed`
   - OverlayEntry 首帧构建即抛异常 → 面板子树变 ErrorWidget（debug 红屏 / release 灰幕），遮罩层残留导致全屏点击被吞
2. **`Positioned` 从 `LayoutBuilder` builder 内返回**（次级根因）
   - Positioned 只能是 Stack 直接子级；原写法 release 下行为未定义
3. **`LiquidGlass` 内部全 `Positioned.fill` 的 Stack 在滚动视图内无界断言**
   - `A Stack requires bounded constraints from its parent`（liquid_glass.dart:116）
   - 面板内容置于 `SingleChildScrollView` 中（子级高度无界），LiquidGlass 结构无法按内容自适应

**修复**（全部在 `lib/ui/widgets/ios_popover.dart`）：

- 动效配置 + 面板构建移入 `didChangeDependencies`（`_started` 一次性守卫）
- `LayoutBuilder` 移到 Stack 外层，`Positioned` 成为直接子级
- 新增 `_PopoverGlassPanel`：与 LiquidGlass 同视觉规格（毛玻璃+边框+顶部高光+外层阴影），但内容层为非 positioned 子级，可在无界高度下按内容自适应；同时**补上通用版弹窗缺失的玻璃外壳**（此前各 builder 返回的裸 Column 直接浮在页面上）
- `_PopoverActionSheet` 去掉自带的 LiquidGlass 包装（由中央统一包裹，避免双层）

### Bug 2（中）：弹窗内文字渲染为黄色双横线伪影

- 与上轮「Toast 黄线」同源：Overlay 半透明层上的 Text 未显式关闭 `decoration` → 继承出黄色双下划线
- 修复：`_PopoverGlassPanel` 根部挂 `DefaultTextStyle`（`decoration: TextDecoration.none` 全套 + `fontFamilyFallback: ['NotoSansSC']` 兜底）

### Bug 3（中）：弹窗内 Cupertino 组件文字全空（日期轮盘/输入框占位符）

- `CupertinoDatePicker`/`CupertinoTextField` 文字走 **CupertinoTheme**（非 Material DefaultTextStyle），MaterialApp 不提供 Cupertino 主题 → web 端回退到被墙的默认字体 → 字形全空（轮盘只见选择高亮条）
- 修复：`_PopoverGlassPanel` 内包 `CupertinoTheme`（`textStyle`/`dateTimePickerTextStyle` 显式给 `fontFamilyFallback: ['NotoSansSC']`）

### Bug 4（工程，严重度极高但非功能）：sw.js 缓存投毒——「白屏/改码不生效」之谜根治

- `web/sw.js` 的构建指纹 `__BUILD_ID__` 由 `tools/post_build_sw.py` 在 `flutter build web` 后替换；**`flutter run` 不跑该后处理** → SW 以固定缓存名缓存 main.dart.js → 之后每次重建浏览器都拿旧产物
- 这正是进展总结中「flutter run 白屏且 flutter-view 不挂载、多次重启复现」的根因；也解释了 sqflite worker「debug 不加载」的现象（缓存的旧 worker 文件与 debug 产物不匹配——debug 下 worker 实际可用）
- 修复：`web/flutter_bootstrap.js` 注册前 fetch sw.js 检测占位符，命中即**注销 SW 并清空缓存、跳过注册**（纯网络加载）；部署构建（已替换指纹）行为不变。注意：已中招的浏览器需手动清理一次（DevTools → Application → Service Workers unregister），之后 dev 循环永久干净

---

## 二、验证矩阵（release 构建，Chrome 内核 414×896）

| # | 项目 | 结果 |
|---|------|------|
| 1 | 深色模式 popover：原位生长/方向（下方锚点向上展开） | ✅ |
| 2 | 深色模式：选择「浅色」→ 全局切浅色、行副标题更新 | ✅ |
| 3 | 浅色主题下重开弹窗：白玻璃/深色文字/勾选样式 | ✅ |
| 4 | 切回「跟随系统」恢复深色 | ✅ |
| 5 | 目标院校·考试日期：锚点下方展开、院校输入框+占位符、日期轮盘文字（当天高亮）、取消/保存 | ✅ |
| 6 | 每日目标：启用开关 + 每日新题/复习 stepper + 取消/保存 | ✅ |
| 7 | 背题模式说明：说明文 +「知道了」 | ✅ |
| 8 | 使用帮助：5 条编号帮助项 +「好的」 | ✅ |
| 9 | 意见反馈：3 条建议 +「好的」 | ✅ |
| 10 | 关于：版本信息 +「好的」 | ✅ |
| 11 | 点击穿透（AbsorbPointer 修复）：单击行不再误触选项，面板正常停留展开 | ✅ |
| 12 | 点面板外遮罩关闭：反向缩回、页面完全恢复 | ✅ |
| 13 | 弹窗交互后 tab 切换正常（无冻结） | ✅ |
| 14 | 文字渲染（字体 fallback）：首页/设置/弹窗全部正常 | ✅ |
| 15 | 数据加载：题库 4504 题、可新学 4504 道、4504 题池 | ✅ |
| 16 | debug 模式：弹窗打开**零异常**（错误探针 localStorage 捕获为空） | ✅ |
| 17 | SW dev 防护：清一次后不再注册、缓存不再生成 | ✅ |

**未自动化**：#5 导入存档确认弹窗需先经文件选择器（浏览器自动化不支持 file chooser），请手动点一次「导入备份」验证确认弹窗。

**观察到的小问题（非本轮引入，待定夺）**：日期轮盘月份为英文（Cupertino 组件默认英文本地化，应用未配 zh 本地化）；真机如需中文可后续加 `flutter_localizations` 或自绘轮盘。

---

## 三、改动文件清单（本轮新增，均未提交）

| 文件 | 改动 |
|------|------|
| `lib/ui/widgets/ios_popover.dart` | Bug 1/2/3 全部修复 + `_PopoverGlassPanel` 新组件 |
| `web/flutter_bootstrap.js` | SW dev 防护（占位符检测→不注册+清理） |
| `lib/main.dart` | 临时诊断钩子已加入并已移除（净零改动） |

清理项：临时错误探针（`debug_error_probe*.dart`）、临时复现测试、调试截图均已删除。

---

## 四、遗留与建议（commit 前）

1. **`flutter test` 当前被环境阻断**：`sqlite3` 包需从 GitHub 下载预编译 DLL（本机网络不可达），native assets 构建失败；有代理/镜像后重跑 `flutter test` 确认全绿再提交更稳妥
2. **`app/test/widget_test.dart` 是 Flutter 模板残留**（计数器示例，对本项目必失败），建议删除或改写
3. release 服务器仍在 `http://localhost:8899` 运行，可直接手动复核
4. 日期轮盘中文化、`tools/post_build_sw.py` 接入 `flutter run` 流程（或保留本次的运行时防护）可作后续小改进

---

## 五、第二轮：底栏/卡片/评分全流程测试（同日晚追加）

用户追加 5 项测试：① 各卡片点击 ② 深色底栏圆弧状阴影 ③ 首页点背题出灰色罩 ④ 底栏常驻 ⑤ 滑动动效+全流程。

### 发现并修复

**Bug 5（严重，即用户报告的「背题灰色罩」）**：（背题卡片→选科弹窗）打开后**遮罩在、面板内容完全不渲染**——黑色 35% 遮罩在全屏张开（暗色页面上近乎隐形），点击全部被遮罩吃掉，表现为「灰罩+卡死」。
- 根因：`showIOSActionSheet`（背题卡片→选科弹窗）打开后遮罩在、内容不渲染。`liquid_glass.dart` 的 Stack 全部子级为 `Positioned.fill`——无松约束子级时 Stack 取 `constraints.biggest`；在 `Column(min)`（选项列表）/弹层给定的无界高度下**直接断言崩溃**（debug 拿到确切堆栈：`A Stack requires bounded constraints` @ liquid_glass.dart:116），面板子树变 ErrorWidget。
- 修复：**LiquidGlass 组件级修复**——LayoutBuilder 判定约束：两轴紧约束（底栏/导航栏等固定尺寸场景）行为不变（填满）；任一轴松/无界时内容层改为非 positioned 子级并保住紧约束轴填充，Stack 按内容自适应。该修复惠及所有 LiquidGlass 弹层用法。
- 验证：背题选科 ActionSheet 五科+取消完整渲染；选科→章节页跳转正常；零异常。

**Bug 6（中）**：Material 组件按钮文字整体不可见（练习页四档评分「重来/困难/良好/简单」、提交按钮等）。
- 根因：`_buildTextTheme` 构建的 textTheme 样式未带 fontFamily/fontFamilyFallback，Material 组件按钮（FilledButton/TextButton）文字走 textTheme → 回退到被墙的引擎默认字体 → 字形全空（自定义 IOSButton 显式样式不受影响）。
- 修复：`_buildTextTheme` 末尾 `.apply(fontFamily, fontFamilyFallback: ['NotoSansSC'])` 一次性补齐。
- 验证：评分四档、提交、下一题等按钮文字全部渲染。

**Bug 7（中，用户报告的「深色底栏圆弧状阴影」）**：底栏 LiquidGlass 的黑色投影画在半透明玻璃**后面**，透过玻璃在胶囊两端/下缘形成弧形暗影（4x 放大取证确认左端暗弧）。
- 修复：`floating_tab_bar.dart` 深色模式下 `showShadow: !dark`（黑底无层次收益只有伪影）。4x 复核弧形暗晕消除。

**行为修正（用户报告的「底栏应常驻」）**：root_page 原按滚动方向隐藏/显示底栏（注释标注为旧需求）。按用户明确的设计要求改为**底栏常驻**：`_onScroll` 不再切换 `_navVisible`，滚动不影响底栏可见性。实测滚动 900px 后底栏保持完整显示。

### 排查结论（非应用 bug）

- 「评分按钮点了没反应」：为**测试环境视口缩放假象**——IAB 可视视口(840)/布局视口(896) = 0.9375，自动化点击坐标纵向系统性偏移，越靠屏幅下方偏差越大。经指针探针（Listener onPointerDown + onPressed 双埋点）定位：修正坐标后评分全链路（判分→answer_logs+FSRS 事务→错题归集→推进下一题）**零异常通过**（1/25→2/25→2/30 实测推进）。真实用户浏览器无此缩放，不受影响。
- 首页各卡片（模拟考试/背题/错题本/题库×5/可新学）点击功能**全部正常**——此前的「无反应」为隐形遮罩（Bug 5）与坐标偏差叠加造成的误判。

### 全流程回归结果（最终 release 构建）

| 流程 | 结果 |
|------|------|
| 首页→模拟考试卡片→模拟卷列表→综合卷开考→作答→下一题 | ✅ |
| 首页→背题卡片→选科 ActionSheet→章节页→展开组→进章节 | ✅ |
| 练习：单选即判（对/错+解析）→四档评分→FSRS 写入→推进 | ✅ |
| 练习：简答输入（中文 IME）→作答完成→提交判分→评分 | ✅ |
| 首页→错题本卡片→错题列表+错题重刷入口 | ✅ |
| 设置页 8 弹窗（上一轮已验）+ 深浅色切换 | ✅ |
| 底栏：滚动常驻 ✅ / 深色无弧形暗影 ✅ / tab 切换 ✅ | ✅ |
| 转场动效：页面横向滑入、弹窗原位生长/缩回、返回手势 | ✅ |

### 本轮改动文件

| 文件 | 改动 |
|------|------|
| `lib/ui/widgets/liquid_glass.dart` | 约束自适应（Bug 5 根修） |
| `lib/ui/theme/ios_theme.dart` | textTheme 字体回退补齐（Bug 6） |
| `lib/ui/widgets/floating_tab_bar.dart` | 深色关闭投影（Bug 7） |
| `lib/ui/root_page.dart` | 底栏常驻 + 移除多余 import |
| `lib/ui/practice_page.dart` / `practice_question_view.dart` / `mock_exam_page.dart` / `main.dart` | 临时探针已加入并已移除（净零改动） |

---

## 六、第三轮：真机复测反馈修复（同日晚 · 用户 6 项）

用户真机复测反馈 6 项：① 背题→章节知识概览点不进去 ② 概览顺序错误 ③ 底栏圆弧黑罩未解决 ④ 题库点科目直跳知识概览而非正常题库页 ⑤ 设置标题是否与状态栏冲突 ⑥ 删除设置页数据统计。

### 根因与修复

**Bug 8（严重，「点不进去」真根因）**：`IOSCustomPage` 全部调用点未传 key——`Page.canUpdate` 对同类型无 key 页面恒真，go_router 的 `go()` 在不同 IOSCustomPage 路由间导航时被 Navigator 当作**同一页面的原地更新**而非压栈：URL 变化、无任何异常、路由 builder 闭包永久捕获旧 child → **画面永远停留在旧页**（概览列表→章节卡片、以及任意 IOSCustomPage→IOSCustomPage 导航全部中招）。
- 修复：router.dart 全部 6 处调用点注入 `key: ValueKey(s.uri.path)`——不同路径 = 不同页面 = 正常压栈转场。
- 验证：题库→概览→点章节卡片，ChapterOverviewPage 完整渲染（知识点·10 两列卡片）；背题侧同路径通过；深链（直载 /chapter/x）正常。

**Bug 9（中，概览顺序错误）**：`chapter_overviews` 表无排序列，查询按 rowid（插入序）；幂等重导入（同主键 REPLACE）会给更新过的章节分配新 rowid → 「绪论」等被更新章沉到列表末尾。
- 修复：`chapterOverviews()` 查询后按章节分组元数据（settings 的 bank_x_groups，教材顺序）重排，未知章节排最后。

**Bug 10（中，题库科目直跳概览）**：`bank_home_page.dart` 科目卡片写死 `go('/bank/x/chapters')`（直跳概览列表），与首页卡片（go('/bank/x') 进正常题库页）不一致。
- 修复：改为 `go('/bank/x')`——先进正常题库页（重点题目/整本随机刷/章节知识概览入口/章节分组），概览作为其中一个入口。

**Bug 11（中，「底栏圆弧黑罩」真根因）**：两层叠加——
1. LiquidGlass 顶部高光层的圆角直接复用玻璃圆角（pill≈999），在 100px 高光层上被 RRect 等比缩放为横跨整条的巨大圆角，白色高光在胶囊两端被弧线「挖走」露出深色底；
2. 玻璃过透，背后 FrostBackground 光斑/暗区曲线边界被 blur 放大成弧形暗带。
- 修复：①高光层圆角按玻璃实际高度钳制（≤高度一半，非 pill 场景不变）；②深色模式 dock 底色不透明度提至 0.88 并关闭投影。4x 放大复核弧形暗带消除。

**Bug 12（工程，`runZonedGuarded` 毒性）**：调试期用 `runZonedGuarded` 包裹 runApp 抓异步异常，**会破坏 web 端特定导航路径的帧调度**（根级 go() push 后画面冻结、URL 已变）——移除 zone 后立即恢复。诊断钩子方案已弃用，全部清理。

### 其他确认与改动

- **设置标题与状态栏**：无冲突——Tab 页由 root shell `SafeArea(top)` 保护（B3 修复），推送页走 AppBar 自带安全区。
- **数据统计入口已删除**（用户要求，与「统计」Tab 重复）。
- 背题科目仍进入概览列表（设计如此：背题按知识点组织）；概览页各章卡片可正常进入知识点详情。

### 本轮改动文件

| 文件 | 改动 |
|------|------|
| `lib/ui/router.dart` | IOSCustomPage 注入路径 ValueKey ×6（Bug 8 根修） |
| `lib/ui/chapter_overview_page.dart` / `bank_page.dart` | 移除同 tag Hero ×3 |
| `lib/data/quiz_repository_knowledge.dart` | 概览按分组顺序重排（Bug 9） |
| `lib/ui/bank_home_page.dart` | 科目卡片改进正常题库页（Bug 10） |
| `lib/ui/widgets/liquid_glass.dart` | 高光层圆角按高度钳制（Bug 11-1） |
| `lib/ui/widgets/floating_tab_bar.dart` | 深色关投影+提不透明度（Bug 11-2） |
| `lib/ui/pages/v3/settings_v3_page.dart` | 删除数据统计入口 |
| `lib/main.dart` | runZonedGuarded 已加入并已移除（净零改动，Bug 12） |

### 回归结果

| 项 | 结果 |
|---|---|
| 题库 tab→科目→正常题库页（含重点题目/整本随机刷/概览入口/分组） | ✅ |
| 题库页→章节知识概览→顺序（绪论归位、13 章齐全） | ✅ |
| 概览→点章节卡片→ChapterOverviewPage 完整渲染（冻结修复） | ✅ |
| 背题 tab→科目→概览→章节卡片（同路径深链直载两种入口） | ✅ |
| 底栏深色：弧形黑罩消除（4x 复核）、滚动常驻、tab 切换 | ✅ |
| 设置页：数据统计已删、标题安全区无冲突、8 弹窗回归（前轮） | ✅ |
| `dart analyze lib` | 0 issues |

---

## 七、第四轮：背题界面深色白影修复（用户复测反馈）

**用户反馈**：深色模式下「题目背诵」界面有白影（题干卡泛白雾，白色题干文字不可读）。

**根因**：背题页题干/结算/清单卡使用 `AppCard`（冷磨砂玻璃模式：`0xFF2B3646` 仅 66%→32% 透明度 + BackdropFilter blur22）。当卡片下方正好是 FrostBackground 的亮色光斑时，半透明玻璃把亮斑透出 = 整卡泛白雾；白色题干文字在白雾上不可读。刷题页同类卡片用不透明 `IOSCard` 故无此问题。

**修复**：`memorize_page.dart` 三处内容卡（题干卡/已掌握结算卡/待背清单卡）由 `AppCard` 改为不透明 `IOSCard`，与刷题页视觉统一。

**验证**：题干卡不透明深色、题干/单选徽标/基础题清晰可读；显示答案→参考答案卡（深蓝）+ 解析卡 + 还不会/背会了按钮全部正常；知识点卡 tab 本就使用 IOSCard 无此问题。

### 改动文件

| 文件 | 改动 |
|------|------|
| `lib/ui/memorize_page.dart` | 题干/结算/清单卡 AppCard → IOSCard（白影修复） |

---

## 八、第五轮：背题/概览返回层级与转场僵硬修复（用户复测反馈）

**用户反馈**：① 背题模式 → 章节知识概览 → 退出，落到了书名页而非来时路径；② 概览点具体章节再返回，也直接跳到书名页——没有固定的上下级界面规定；③ 动画过渡僵硬不流畅。

**根因**：二级下钻（背题科目→概览、概览→章节、题库页→概览）全部使用 `context.go()`——go_router 的 go 按 **URL 声明式层级**重建 Navigator 页面栈：从概览列表 go 到章节详情时，概览列表页被**替换**出栈，返回自然落到声明式父级（书名页）；且替换转场是「旧页出 + 新页入」双向同时进行，观感僵硬。

**修复（下钻一律 push，返回路径 = 进入路径）**：
- `chapter_overview_list_page.dart` 章节卡片：go → **push**（返回 = 概览列表）；
- `memorize_v3_page.dart` 背题科目卡片：go → **push**（返回 = 背题 tab）；
- `bank_page.dart` 章节知识概览入口行：go → **push**（返回 = 书名页）。
- 层级固定为：题库/背题 tab →（书名页）→ 概览列表 → 章节详情，返回沿原路逐级回退。

**验证**：背题 tab→科目→概览→章节→返回→概览→返回→背题 tab，逐级回退全部正确；题库页→概览(push)→返回→书名页 ✅。push 为单页转场，无双向替换叠加。

**已知小瑕疵（不影响功能）**：context.push 后浏览器 URL 偶尔停留在父级路径（go_router push 的 URL 同步时序），页面栈与返回行为均正确；深链（直接打开 /chapters、/chapter/x）不受影响。

### 改动文件

| 文件 | 改动 |
|------|------|
| `lib/ui/chapter_overview_list_page.dart` | 章节卡片 go → push |
| `lib/ui/pages/v3/memorize_v3_page.dart` | 背题科目卡片 go → push |
| `lib/ui/bank_page.dart` | 章节知识概览入口行 go → push |

---

## 九、补充：首页背题卡片目标统一（同日）

**用户反馈**：主页「背题」快捷卡片选科后跳转到的是题库页（BankPage），与背题 tab（进章节知识概览列表）不统一。

**修复**：`home_v3_page.dart` `_showBankPickerForMem` 选科后由 `go('/bank/x')` 改为 **`push('/bank/x/chapters')`**——与背题 tab 科目点击完全同一机制（push 概览列表，返回回首页）。

**验证状态**：该改动与已验证的背题 tab 路径（push /chapters ✓）为同一机制、同一目标页；本轮自动化环境（IAB 截图管线持续超时 + 合成点击坐标缩放漂移）未能完成该一步的端到端点击验证，**请手动点一次「首页 → 背题卡片 → 选科」确认落地为章节知识概览列表**。

### 改动文件

| 文件 | 改动 |
|------|------|
| `lib/ui/pages/v3/home_v3_page.dart` | 背题卡片选科后 push /chapters |

---

## 十、安卓模拟器实测（release APK @ 1080x2400@420dpi）

安装 release APK 至 Android 模拟器（API 随 zcode_test AVD）实测安卓适配：

| 项 | 结果 |
|---|---|
| 安装/启动（release 签名，卸载旧签名版本后） | ✅ |
| 首页渲染：浅色跟随系统、标题在状态栏下方（SafeArea 生效） | ✅ |
| 题库 tab → 科目 → 正常题库页（修复③安卓生效） | ✅ |
| 章节知识概览：顺序正确（第一章→第六章，修复②安卓生效） | ✅ |
| 章节详情页深色渲染（知识点卡片/按钮） | ✅ |
| 返回键层级：章节→概览→书名页→根（push 层级安卓生效） | ✅ |
| 系统深色切换（cmd uimode night yes）→ 题库页/章节详情深色渲染 | ✅ |
| 知识点刷题页深色渲染（选项/提交按钮） | ✅ |

**备注**：
- 背题白影修复（IOSCard）为纯 widget 层改动、无平台分支，web 深色已验证，安卓渲染同源一致。
- 自动化点击在模拟器上坐标命中率低（视口缩放/帧泵休眠），背题模式按钮与 MemorizePage 的安卓端点击验证未完成，建议真机手动复核。
- 首次启动首页出现约 300px 的初始滚动偏移（滚回顶部后正常），轻微、待观察。
- 模拟器保持运行（夜間模式已还原为浅色），APK 位于 app/build/app/outputs/flutter-apk/app-release.apk。

---

## 十一、补丁：背题模式切换旋钮文字底部被裁（用户截图反馈）

**现象**：背题模式页顶部「知识点卡 / 题目背诵」切换旋钮，两段文字底部被下框裁掉一截（web 与安卓均可见，用户截图确认）。

**根因（尺寸计算）**：旋钮 LiquidGlass 高度 38（内边距 3×2 → 内容区 32），而 Segment 内容 = 上下内边距 14 + callout 文字（16×1.4 行高）22.4 ≈ **36.4 > 32**，底部溢出 4.4px 被裁。

**修复**：旋钮高度 38 → **44**（内容区 38 ≥ 36.4 留余量），同步 GlassAppBar bottom 的 PreferredSize 46 → 52 防止二级裁剪。

**改动文件**：`lib/ui/memorize_tabs_page.dart`（高度与 PreferredSize）

