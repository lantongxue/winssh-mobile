//! 引擎内部实现。api/ 层只做类型镜像与转发，语义都在这里。

pub mod backup;
pub mod backup_config;
pub mod db;
pub mod remote_backup;
pub mod s3;
pub mod session;
pub mod sftp;
pub mod store;
pub mod transfers;
pub mod utf8;
pub mod webdav;

#[cfg(test)]
mod tests;

use std::time::{SystemTime, UNIX_EPOCH};

/// 现在毫秒（传输 createdAt 等 UI 元数据）。
pub fn now_ms() -> i64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_millis() as i64)
        .unwrap_or_default()
}

/// 桌面端时间口径：`YYYY-MM-DD HH:MM:SS`，本地时区（§6.2）。
pub fn timestamp() -> String {
    chrono::Local::now().format("%Y-%m-%d %H:%M:%S").to_string()
}

/// 桌面端 id 规则（host_service / credential_service 同款）：
/// 名字里的 ASCII 字母数字做前缀（小写），纳秒时间戳兜底；非 ASCII 不进 id。
pub fn next_id(name: &str, fallback: &str) -> String {
    let nanos = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_nanos())
        .unwrap_or_default();
    let mut slug: String = name
        .chars()
        .filter(|c| c.is_ascii_alphanumeric())
        .flat_map(|c| c.to_lowercase())
        .collect();
    if slug.is_empty() {
        slug.push_str(fallback);
    }
    format!("{slug}-{nanos}")
}
