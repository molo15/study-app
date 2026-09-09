# 经验文档 · 项目速览与 AI 接手指南（v1.0）

> **用途**：任何新 AI（或新开发者）拿到本仓库后，先读这一篇 + 文档索引 + README，
> 即可在数分钟内建立项目全貌并进入工作状态。
> 本文整合「项目结构速览 + 核心机制速记 + 历史坑位清单 + 工作纪律」，是项目经验的权威入口。
>
> 配套文档：
> - `docs-文档索引-2026-09-09.md` —— docs/ 全部文档的分类导航（按主题与时间）
> - `README.md` —— 产品定位、目录结构、技术链、常用命令
> - `项目交接描述-AI版.md` —— 早期交接说明（部分内容已被本文取代，保留作参考）

---

## 1. 一句话定位

**考研专业课刷题 App**：Flutter 客户端（当前主力交付物）+ Python/Node 题库生产线 + Web spike（未来核心）。
内置 5 科语文类考研题库（现代汉语/古代汉语/中国古代文学史/中国现代文学史/中国当代文学史，4500+ 题），
纯本地运行（SQLite，无后端），核心机制为 **FSRS 间隔重复 + 基础/测试双轨 + 知识点树 + 背题模式 + 综合模拟卷**。

## 2. 当前版本与状态（2026-09-09）

| 项 | 值 |
|---|---|
| App 版本 | v1.4.0（`app/pubspec.yaml`） |
| 题库包 | v0.14.1（formatVersion=4，5 科 4500+ 题） |
| 数据库 | `app_database.dart` v9，`onUpgrade` 增量迁移 |
| git HEAD | `c2765ff`（答题卡无界滚动修复），origin/main 已同步 |
| Release APK | `release/考研刷题-v1.4.0.apk`（66.1MB，**debug 签名**，未配置正式 keystore） |
| 状态管理 | Riverpod（`databaseProvider` / `quizRepositoryProvider` / `srsProvider`） |

**注意**：`release/考研刷题-v1.4.0.apk` 是 git 已跟踪二进制且工作树常有新打包改动；建议发布走 **GitHub Releases** 而非入库（66MB 二进制约膨胀仓库）。

## 3. 技术栈与架构

```
素材（本地思源笔记，127.0.0.1:6806 API）
   │  Node.js（extract.js / siyuan.js）
   ▼
tools/seed-builder（Python 生产线）
   ├─ 素材结构化 → skeleton/materials JSON（章节 → 知识点）
   ├─ 出题生成 gen_*.py（基础题=知识直问直答；测试题=简答/名解）
   ├─ 打包 pack_*.py → v0.14.x（选项洗牌 + answer 文本编码 + knowledge/overviews）
   └─ 校验 verify_*.py / coverage_report.py（模拟 App 解析 / 覆盖率 / 强去重）
   ▼
app/assets/banks/*.zip（5 库题库包，随 APK 内置；App 启动自动导入最高版本）
   ▼
Flutter App（app/）
   ├─ seed_loader → SQLite（questions/knowledge_points/chapter_overviews/answer_logs/card_scheduling）
   ├─ fsrs 包：间隔重复调度（desired_retention 可调）
   ├─ Riverpod：状态管理（单一 QuizRepository + 多个 part mixin）
   └─ 页面：首页 → 题库 → 章节概览 → 刷题/背题/模拟考/统计/我的
   ▼
多端方向：Web（核心，spike 已启动）→ APK（WebView 封装）→ EXE（桌面容器）
   ├─ 响应式断点（lib/ui/responsive.dart）：compact <600 / medium 600–1200 / expanded ≥1200
   └─ 文件存档（.zip）为数据中枢，自动存档 + 主动导入导出，任意端互通
```

## 4. 目录速查

```
D:\study_app
├── app\                      # Flutter 客户端（唯一客户端代码，主力交付物）
│   ├── lib\main.dart         # 入口（全局 FrostBackground 背景层）
│   ├── lib\models\           # 领域模型（Question/BankManifest/KnowledgePoint...）
│   ├── lib\data\             # 数据层：grading(判分纯函数)/quiz_repository*(Repository parts)/app_database/seed_loader/srs_service
│   ├── lib\services\         # 日志、导出/导入、存档（web/io 双实现）、自动存档
│   ├── lib\ui\               # 页面 + widgets（iOS 风格组件体系）
│   │   ├── theme\            # ios_tokens / ios_theme / ios_page_route（iOS 视觉令牌）
│   │   └── widgets\          # LiquidGlass/ios_action_sheet/ios_popover/app_toast/glass 系列...
│   ├── assets\banks\         # 内置题库包 zip（v0.14.x）
│   └── test\                 # 单元 + 组件测试（判分/组卷/回归）
├── tools\seed-builder\       # 题库生产线（pipeline 活跃脚本 / archive 历史脚本）
├── docs\                     # 全部文档（见文档索引）
├── release\                  # 发布产物（APK）
├── resource\ logs\ screenshots\ archive\   # 素材/日志/截图/备份（均不入库）
└── README.md                 # 产品与命令总览
```

## 5. 核心机制速记（改动前必读）

1. **判分**（`lib/data/grading.dart`，全局唯一入口 `gradeQuestion`）：作答与标准答案统一归一化为 `Set<String>`（去空白+小写）后比较。
   - 单选/判断：集合全等 → correct / wrong（无 partial）；**选完即判**（需求「选完显示答案」）
   - 多选：全等 correct；有交集 → partial；无交集 → wrong；点「提交」判
   - 填空/简答：按 `answerVariants`（等价答案分组）逐组判；全中 correct / 部分 partial / 全不中 wrong；点「提交」判
   - 防线：简答禁止「只答参考答的短子串」即判对（反向子串需 ≥4 字）；近义/缩写由数据层显式声明，判分层不做事后放宽
   - 模拟考**全程暂存不判**，交卷时单事务统一判分（百分制 或 150 分制加权，partial 记半分）
2. **FSRS 调度**（`lib/data/srs_service.dart` + fsrs 包）：练习判分后用户自评 rating（四档）驱动；`logAnswerAndSchedule` 单事务原子写 answer_logs + card_scheduling。
3. **背题模式**：不背单词式推送（不会的卡每隔 N 张推回），**不进 FSRS/错题本**；背题卡由基础题自动派生。
4. **题库包格式**：zip = `manifest.json`（formatVersion=4，含 knowledge 树 + overviews 章节概览 + questionCount）+ `questions/基础-<章>.json` + `questions/测试-<章>.json`。选择题 `answer` 为**正确项文本**（洗牌后重算），App 端 `Question.fromBankJson` 映射回 key。
   - 判断题包内 `options` 为空数组，App 自动补「正确/错误」——**不是缺陷，勿改**
   - 题目 id 必须带 `{bankId}:` 前缀，否则拒绝导入
   - 升级走幂等导入：同 id 覆盖、消失的题软归档（保留作答记录）
5. **响应式**：`AppLayout`（compact/medium/expanded）决定页面形态；弹层/答题卡按断点分流（见坑位 1/2）。
6. **UI 主题**：冷磨砂 v2 → V3 iOS 风格（`theme_controller.dart` 3 档：冷磨砂/夜间/复古纸）；`LiquidGlass` 液态玻璃 + 全局 `FrostBackground` 光斑背景；**每屏多个 BackdropFilter，中低端机可能掉帧，可将 `GlassCard.depth` 降为 light**。
7. **存档同步**：文件存档（.zip）为数据中枢（做题记录/FSRS/设置/统计/审题标记），自动存档开关 + 主动导入导出。

## 6. 工作环境与常用命令（Windows）

```powershell
# ⚠️ Flutter SDK 不在 PATH，必须用完整路径
D:\flutter\bin\flutter.bat --version

# 静态检查（纪律：改动后必须 0 issues）
cd D:\study_app\app ; D:\flutter\bin\flutter.bat analyze lib

# 测试
cd D:\study_app\app ; D:\flutter\bin\flutter.bat test

# 安卓打包（release，约 2-3 分钟）
cd D:\study_app\app ; D:\flutter\bin\flutter.bat build apk --release
# 产物：app\build\app\outputs\flutter-apk\app-release.apk → 复制到 release\考研刷题-v1.4.0.apk

# Web 端验证（改 UI 后浏览器实测，见坑位 7/8）
cd D:\study_app\app ; D:\flutter\bin\flutter.bat run -d web-server --web-port=8899 --release

# 题库打包/校验（改数据后必跑 verify + bump manifest.version）
cd D:\study_app\tools\seed-builder\pipeline ; python pack_*.py ; python verify_*.py

# Python 脚本统一加 -X utf8 避免中文乱码；PowerShell 不支持 &&，用 ; 分隔
```

## 7. 历史坑位清单（★ = 反复踩过，务必先读）

1. **★ 答题卡黄线（深色下文字出现黄色双下划线伪影）** —— 根因：Overlay 层（弹层/Toast/Popover）的 `Text` 未包 `DefaultTextStyle` 防御，继承出黄线。修复：`lib/ui/widgets/ios_action_sheet.dart` 导出 `sheetTextScope`，所有 Overlay 弹层统一包裹；答题卡宽屏分支（`showGeneralDialog`）在 `160f5c7` 补齐。**新增任何 Overlay 弹层必须包 `sheetTextScope`**。
2. **★ 答题卡无法滑动（安卓，显示不完整）** —— 根因：手机形态 `showIOSModalSheet` 外层 `SingleChildScrollView`（无界高度）内嵌 `ListView/GridView(shrinkWrap)`，内层 Scrollable 即使自身不可滚也**抢占垂直拖拽手势**，外层滚不动。修复（`c2765ff`）：滚动容器包 `LayoutBuilder`，**无界约束时切 `NeverScrollableScrollPhysics`**（平板/桌面有界浮层保持默认）。同类结构（模拟考答题卡）一并修复。
3. **★ LiquidGlass 约束自适应**（`lib/ui/widgets/liquid_glass.dart`）：`Stack` 全部子级为 positioned 时按 `constraints.biggest` 取尺寸——无界高度下直接断言崩溃（弹层只剩遮罩）、松约束下撑满全屏。容器已做约束判定（两轴紧约束才 `Positioned.fill`，否则非 positioned 子级自适应）。**给 LiquidGlass 传子级时注意其约束语义**。
4. **变灰卡死**（历史）—— 根因与修复见 `docs/变灰卡死与章节概览深入审查报告-604e328-2026-09-05.md`（`07a448c` 根治）。
5. **Popover 点击穿透** —— 面板生长动画期间鼠标 up 会穿透触发下层选项；修复：动画完成前包 `AbsorbPointer(absorbing: !_ctrl.isCompleted)`。`OverlayEntry` 返回值用闭包 `Completer` 实现（避免 future 永不 complete）。
6. **Web 中文字体空白** —— 主题 `fontFamily: '.SF Pro Display'` 在 web 不存在；修复：`ios_theme.dart` 两处加 `fontFamilyFallback: const ['NotoSansSC']`。
7. **★ Web 验证环境**：数据库在 **release 模式才正常**（`sqflite_common_ffi_web` worker 在 debug/DDC 不加载）——浏览器实测必须 `--release` 构建跑 8899。旧 Service Worker 会缓存投毒（`sw.js` 的 `__BUILD_ID__` 占位符问题），见旧画面需注销 SW/硬刷新。
8. **浏览器自动化坐标**（`computer_use_tool` plane=bu）：模拟视口必须 `deviceScaleFactor=1`（=2 会致 Flutter 平铺伪影）；`click_xy` 归一化坐标按真实窗口换算，flutter-view 小于真实窗口时**用 CDP `Input.dispatchMouseEvent` 传真实像素坐标**更可靠；滚轮事件（wheel）比 CDP 拖拽更能触发 Flutter 滚动（拖拽有 touch-slop/合成问题）。
9. **弹层滚动双重容器**：`showIOSModalSheet` 已内置 `ConstrainedBox(maxHeight: 0.82屏)` + `SingleChildScrollView`；内部不要再叠 `DraggableScrollableSheet`（曾致顶部大片空白，P2-2 已去）。
10. **Android 模拟器实测**：见 `docs/安卓模拟器实测报告` 相关（`8189887`）——开发期以 web + 真机为主。
11. **IPA 云构建**：iOS 构建经验见 `docs/iOS-IPA云构建经验总结-2026-09-04.md`（CI 注入 dummy DEVELOPMENT_TEAM）。
12. **发布**：APK 为 debug 签名；正式分发前需补 release keystore。二进制不建议 git 入库（GitHub Releases 更优）。

## 8. 工作纪律与 git 规范

- **修复链路**：精准复现/读代码定位根因 → 最小改动 → `flutter analyze lib` 0 issues → 浏览器/真机实测 → 提交 → push。
- **提交信息风格**：`fix:` / `feat:` / `docs:` / `chore:` / `refactor:` 前缀 + 中文描述（看 `git log --oneline` 对齐风格）。
- **不提交**：临时产物（tmp_*.png、analyze/build 日志、serve_root/、.preview/、tmp_fix/ 等，.gitignore 已覆盖大部分）；release APK 二进制是否入库需用户拍板。
- 改动弹层/主题/判分/题库格式等核心机制前，先读对应机制速记 + 相关坑位。
- 用户偏好：iOS 风格（弹窗锚点原位弹出，否决底部滑出）；「选完即判」的交互已定死；真机 + 浏览器双端验证。

## 9. 未决事项 / 下一步方向

1. release APK 入库 vs GitHub Releases（建议 Releases，待用户拍板）。
2. 正式 keystore 签名（当前 debug 签名）。
3. Web 端为核心的多端封装（APK WebView / EXE 桌面容器）——spike 已启动，见 `多端存档同步实施方案-v1.0.md`。
4. 通知功能未实现（无 local_notifications 依赖），如需按「本地通知 + FSRS 到期提醒」方向扩展。
5. 冷磨砂多 BackdropFilter 的性能优化（中低端机掉帧预案：降 GlassCard.depth）。

---
*文档生成：2026-09-09。内容随项目演进持续更新；新增坑位/机制变更时同步维护本文件。*
