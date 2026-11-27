//! WinSSH Pro App 协议引擎（design-v1.md §3）。
//!
//! - `api/`：frb 导出面（§3.5 契约的 Rust 镜像），codegen 由此生成 Dart 绑定。
//! - `engine/`：内部实现 —— russh 会话状态机、SFTP、传输引擎、winssh-db 接线、
//!   .wspbak 容器。所有异步工作跑在 `winssh_db::runtime()`（进程级 tokio），
//!   frb 侧只 await 信封 future，加解密与 IO 不占 UI isolate（§3.3）。
//!
//! 数据格式硬规则：SQLite schema 与迁移复用桌面端 `winssh-db` crate；
//! .wspbak 容器加密两函数为桌面端 `winssh-backup` 的逐字副本（见 engine/backup.rs）。

pub mod api;
pub(crate) mod engine;
mod frb_generated;
