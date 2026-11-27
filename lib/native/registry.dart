/// 桥接实现的条件注册（§11.1）：
/// io（iOS/Android/桌面测试）→ 真实 Rust 引擎；web 预览 → mock。
/// 测试仍直接注入 MockNativeApi，不经此入口。
library;

export 'registry_web.dart' if (dart.library.io) 'registry_io.dart';