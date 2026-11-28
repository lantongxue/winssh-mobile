# WinSSH Pro App · 项目规范

## 产品形态与品牌

- `winssh-app`（iOS / Android，手机 + 平板）与 `../winssh-pro`（桌面端）是**同一产品的不同形态**，
  品牌资产共用。本目录 `assets/`（logo.svg / logo-slim.svg / app-icon.png / icons/）复制自
  `../winssh-pro/assets/`，**上游为事实来源**，品牌更新时从上游同步，不得自行改绘。
- 品牌视觉基因（来自 logo）：深空海军蓝底（#030712 / #07132B / #0E2856）、
  电光青→蓝→紫霓虹渐变（#38BDF8 → #3B82F6 → #8B5CF6）、陶瓷白（#F1F5F9 / #E2E8F0）。
  品牌基因只体现在品牌资产（logo / 启动图 / 关于页）；**日常 UI 采用双视觉系统**
  （2026-11-28 修订，参考 [FlClash](https://github.com/Vialibrex/FlClash) 的 Material 默认 +
  可选 liquid glass 先例）：默认「经典」= FlClash 风格 Material 3（M3 色彩系统 /
  实色面 / tonal 胶囊指示器，中性 M3 蓝），可选「液态玻璃」= liquid_glass_widgets
  库默认观感（iOS 系统色 token）。两体系同一布局/导航/手势，设置键 `app.visual_style`
  切换（design §7.1/7.7）；Cupertino 图标、系统字体，不注入品牌色/自定义字形。
- **数据格式必须与桌面端完全一致**：同一 SQLite schema（Dart 侧 sqlite3 镜像 `winssh-db` 的 DDL）、
  同一 `.wspbak` 备份容器（pointycastle 重实现，与桌面 `winssh-backup` 同字节，见 design §6.5）。
  兼容靠格式契约，不复用桌面 Rust 代码；不另造存储格式；未知表/列/设置键原样保留。详见 docs/design-v1.md 第 6 章。
- **技术栈（2026-11-27 定案，Dart 优先）**：纯 Flutter/Dart——Dart UI + Impeller 自绘，
  协议引擎 dartssh2、数据 sqlite3、备份加密 pointycastle、WebDAV/S3 用 http 自实现；
  终端用 xterm.dart 自维护 fork。**能用 Dart 实现的绝不用 Rust**，构建只需 Flutter SDK；
  Rust 仅在真有需要时再单独评审。选型依据 docs/tech-selection-v1.md。

## 跨平台一致性（硬规则，不可违背）

1. **iOS 与 Android 必须保持一致的视觉与操作体验，不搞平台差异。**
   同一套设计 token、同一套 ui 层组件、同一布局/导航/手势/动效。
   不做「iOS 一套观感、Android Material 3 另一套」的分叉。
2. **iPad 与 Android 平板同样：视觉与操作完全一致。**
   手机与平板的区别**只是形态**（紧凑单栏 vs 常规双栏），组件、token、交互同源。
3. 实现手段：
   - 凡两端渲染不一致的系统控件（TabBar、SegmentedControl、Switch、Select 弹层、
     SplitView 行为等）**一律 ui 层自绘或行为对齐**，不直接落平台原生件。
   - UI 字体用系统字体（iOS SF Pro / Android Roboto，CJK 系统回退）——这是唯一
     接受的字体级平台差异；终端统一内嵌 JetBrains Mono。图标统一 Cupertino
     图标字体（CupertinoIcons.ttf 随 `cupertino_icons` pub 包打包，非 SDK 内嵌，
     pubspec 必须保留此依赖；双端同源渲染）。
   - 导航栈/返回手势语义两端对齐（Android 预测返回与 iOS 边缘返回行为一致）。
4. **允许的差异仅限**：App 无法干预的 OS 层（状态栏样式、系统软键盘、系统分享面板、
   权限弹窗等，设计稿注明「OS 层」）+ 系统字体字形（UI 用系统字体，见第 3 条）。
5. 评审与测试必须做**双端对照走查**（同页面 iOS/Android 截图比对），见 design-v1.md §11。

## 设计流程

- 先设计后实现：设计文档 `docs/design-v1.md`，视觉稿 `docs/visual-v1.html`
  （深/浅双外观 × 经典/玻璃双体系，`?app=light|dark&style=classic|glass` 可切换）。
  未经评审不写实现代码。
- 颜色/圆角/间距只允许出现在主题 token；页面一律引用 token，不写字面值。
- 图标一律经 `AppIcons` 名字 → `ui/icon.dart` 单点映射 Cupertino 图标
  （禁止字符/emoji 当图标）；终端默认档 ANSI 16 色采用 VS Code Dark+ 调色板，
  终端面两种外观下默认恒深色。**终端配色方案可切换**（2026-11-28 移植桌面端）：
  方案表与桌面端同一份 alacritty 主题（`third_party/alacritty_themes/` →
  `tool/gen_terminal_schemes.dart` 生成静态表），设置页落全局键 `terminal.scheme`、
  会话内落主机列 `hosts.terminal_scheme`（空串语义见 design §7.4）；
  挑定方案后终端整面随方案底色，浅色方案同样生效。
- 玻璃体系：Glass 组件不注入自定义 color/shape/textStyle 覆盖——一律库默认
  （accent = Cupertino 系统蓝，开关 ON = 系统绿）；solid 内容面为库推荐用法。
  经典体系：ui 层自绘 M3 solid 组件，token 驱动（design §7.5）；开关 ON = primary。
- dock 栏为**悬浮圆角**形态（ui 层自绘 FloatingDock，两体系同几何：玻璃=折射 platter，
  经典=实色面 + tonal 胶囊指示器；规格见 design-v1.md §7.5）。