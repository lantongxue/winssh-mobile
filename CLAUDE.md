# WinSSH Pro App · 项目规范

## 产品形态与品牌

- `winssh-app`（iOS / Android，手机 + 平板）与 `../winssh-pro`（桌面端）是**同一产品的不同形态**，
  品牌资产共用。本目录 `assets/`（logo.svg / logo-slim.svg / app-icon.png / icons/）复制自
  `../winssh-pro/assets/`，**上游为事实来源**，品牌更新时从上游同步，不得自行改绘。
- 品牌视觉基因（来自 logo）：深空海军蓝底（#030712 / #07132B / #0E2856）、
  电光青→蓝→紫霓虹渐变（#38BDF8 → #3B82F6 → #8B5CF6）、陶瓷白（#F1F5F9 / #E2E8F0）。
  渐变只用于品牌标识与克制的品牌时刻，日常控件用实色 token。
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
   - 字体统一内嵌（UI：Inter + Noto Sans SC；终端：JetBrains Mono，CJK 回退 Noto Sans SC），
     不依赖 SF Pro / Roboto 的平台差异；图标统一 Lucide（与桌面端 assets/icons 同源）。
   - 导航栈/返回手势语义两端对齐（Android 预测返回与 iOS 边缘返回行为一致）。
4. **唯一允许的差异是 App 无法干预的 OS 层**：状态栏样式、系统软键盘、系统分享面板、
   权限弹窗、系统字体渲染之外的系统 UI。设计稿中此类差异须注明「OS 层」。
5. 评审与测试必须做**双端对照走查**（同页面 iOS/Android 截图比对），见 design-v1.md §11。

## 设计流程

- 先设计后实现：设计文档 `docs/design-v1.md`，视觉稿 `docs/visual-v1.html`
  （深/浅双外观，`?app=light|dark` 可切换）。未经评审不写实现代码。
- 颜色/圆角/间距只允许出现在主题 token；页面一律引用 token，不写字面值。
- 图标一律 Lucide SVG（禁止字符/emoji 当图标）；终端 ANSI 16 色固定采用 VS Code
  调色板，终端面两种外观下恒深色。
- dock 栏为**悬浮圆角**形态（ui 层自绘 FloatingDock，规格见 design-v1.md §7.5）。