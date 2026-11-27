//! frb 导出面：lib/native/api.dart §3.5 契约的 Rust 镜像。
//!
//! 类型与函数签名即边界契约；Dart 包装层（lib/native/engine/）把 frb 生成的
//! 绑定适配回 NativeApi 接口，UI/state 层零改动。

pub mod backup;
pub mod init;
pub mod sftp;
pub mod ssh;
pub mod store;
pub mod transfers;
pub mod types;
