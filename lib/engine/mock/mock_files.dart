/// mock 文件落盘：移动端/桌面测试走真实 IO，web 预览走内存。
library;

export 'mock_files_memory.dart' if (dart.library.io) 'mock_files_io.dart';