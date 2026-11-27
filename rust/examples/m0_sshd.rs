//! M0 走查认证分支夹具（design §12 / m0-device-walkthrough.md §8）。
//!
//! 本机 OpenSSH（2222）只开公钥认证；password 分支用本夹具的 russh
//! 进程内服务器覆盖：
//!   - 127.0.0.1:2223  仅 password（口令 `secret`）
//!
//! keyboard-interactive 已按 design §5.3 收敛决策移出 V1（与桌面端对齐，
//! 仅密码/私钥），夹具不再起 k-i 服务器。
//!
//! 运行（走查前启动，复用引擎测试服务器 harness）：
//!   cd rust && cargo run --example m0_sshd
//! 主机钥每次随机：走查经首连 TOFU 信任，不校验固定指纹。

// 复用测试 harness：其部分 API（start/fingerprint/主机钥字段等）仅 cargo test
// 用到，本夹具只取 start_on/port，故对包含模块放行 dead_code（harness 本体不动）。
#[allow(dead_code)]
#[path = "../src/engine/tests/server.rs"]
mod server;

use russh::{MethodKind, MethodSet};
use server::{ServerOpts, TestServer};

#[tokio::main]
async fn main() {
    let pw = TestServer::start_on(
        ServerOpts {
            password: Some("secret".into()),
            methods: MethodSet::from(&[MethodKind::Password][..]),
            ..Default::default()
        },
        2223,
    )
    .await;
    println!("m0_sshd ready: password=127.0.0.1:{}", pw.port());
    // 挂住主任务保活；Ctrl-C 结束。
    std::future::pending::<()>().await;
}
