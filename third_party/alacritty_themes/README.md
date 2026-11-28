# alacritty 终端主题表（vendored）

来源：[alacritty/alacritty-theme](https://github.com/alacritty/alacritty-theme)（Apache-2.0，
见随目录 [LICENSE](LICENSE)），经桌面端 `../winssh-pro/crates/winssh-terminal/themes/` 同步而来。
**上游为事实来源**：主题更新时从桌面端目录整份复制，不在此自行改绘。

`tool/gen_terminal_schemes.dart` 把这份 TOML 转成静态 Dart 表
`lib/ui/terminal_schemes.g.dart`（转换规则与桌面端 `winssh-terminal/build.rs` 逐条一致：
缺档回 alacritty 默认、高亮黑=底色/选区洗色分不开的整题剔除、深色在前浅色在后按名排序）。
改主题后重跑：

```
dart run tool/gen_terminal_schemes.dart
```
