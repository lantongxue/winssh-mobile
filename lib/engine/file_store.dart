/// 下载/暂存文件存储（design §6.1：`dataDir/downloads/<hostId>/…`）。
///
/// 移动端/桌面测试走真实 IO（[IoFileStore]），web 预览 / widget 测试
/// 走内存（[MemoryFileStore]）。条件导出由 [createFileStore] 统一切换。
library;

export 'file_store_base.dart';
