//! 引擎全局状态与 winssh-db 接线。
//!
//! 库文件 `dataDir/winssh-pro.db`（dataDir 由 Dart 侧 path_provider 传入，
//! 与桌面端同一份 SCHEMA + MIGRATIONS —— 直接调 `winssh_db::connect`）。
//! 所有异步工作派到 `winssh_db::runtime()`：russh / SeaORM / 传输共用这一份
//! 进程级多线程 tokio，frb 的 async fn 只 await `run` 的信封 future（§3.3）。

use std::collections::HashMap;
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex, OnceLock};

use sea_orm::DatabaseConnection;
use tokio::sync::RwLock;

use crate::api::types::EngineError;
use crate::engine::session::Session;
use crate::engine::transfers::TransferEngine;

pub struct Engine {
    inner: RwLock<Inner>,
    pub sessions: Mutex<HashMap<String, Arc<Session>>>,
    pub transfers: TransferEngine,
}

struct Inner {
    data_dir: PathBuf,
    db: DatabaseConnection,
}

static ENGINE: OnceLock<Engine> = OnceLock::new();

pub fn engine() -> &'static Engine {
    ENGINE.get().expect("engine 未初始化（init_engine 先行）")
}

pub fn initialized() -> bool {
    ENGINE.get().is_some()
}

/// 初始化（或重初始化，测试隔离用）：建目录、开库、清旧会话与传输。
pub async fn init(data_dir: &Path) -> Result<(), EngineError> {
    for sub in ["downloads", "staging", "backups"] {
        tokio::fs::create_dir_all(data_dir.join(sub))
            .await
            .map_err(|e| EngineError::msg(format!("创建数据目录失败: {e}")))?;
    }
    let db = winssh_db::connect(Some(&data_dir.join("winssh-pro.db")))
        .await
        .map_err(EngineError::from)?;
    // 默认分组（mock 口径 id=1 'Default'）：仅在空表时补，桌面端读到的就是普通分组。
    crate::engine::store::ensure_default_group(&db).await?;

    match ENGINE.get() {
        None => {
            let _ = ENGINE.set(Engine {
                inner: RwLock::new(Inner {
                    data_dir: data_dir.to_path_buf(),
                    db,
                }),
                sessions: Mutex::new(HashMap::new()),
                transfers: TransferEngine::new(),
            });
        }
        Some(engine) => {
            // 重初始化：旧会话全部收掉，传输表清空，库连接置换。
            let old: Vec<Arc<Session>> = {
                let mut sessions = engine.sessions.lock().unwrap();
                sessions.drain().map(|(_, s)| s).collect()
            };
            for session in old {
                session.dispose();
            }
            engine.transfers.reset();
            let mut inner = engine.inner.write().await;
            let old_db = inner.db.clone();
            inner.data_dir = data_dir.to_path_buf();
            inner.db = db;
            drop(inner);
            let _ = old_db.close().await;
        }
    }
    Ok(())
}

/// 当前库连接（克隆共享同一连接池，池上限 1，天然串行）。
pub async fn db() -> DatabaseConnection {
    engine().inner.read().await.db.clone()
}

pub async fn data_dir() -> PathBuf {
    engine().inner.read().await.data_dir.clone()
}

/// 整库恢复（§6.5，桌面端同语义）：写锁内关旧连接 → 旧库加时间戳后缀保留 →
/// 置换文件 → 重连（winssh-db 幂等迁移）。失败回滚到旧库，引擎不留半死状态。
pub async fn restore_db_file(bytes: &[u8]) -> Result<(), EngineError> {
    let mut inner = engine().inner.write().await;
    let dir = inner.data_dir.clone();
    let main = dir.join("winssh-pro.db");
    let restored = dir.join("winssh-pro.db.restored");
    let stamp = chrono::Local::now().format("%Y%m%d_%H%M%S");
    let prev = dir.join(format!("winssh-pro.db.pre_restore_{stamp}"));

    tokio::fs::write(&restored, bytes)
        .await
        .map_err(|e| EngineError::msg(format!("写恢复暂存失败: {e}")))?;

    // 先关旧连接再动文件（连接池上限 1，写锁内无其他读写）。
    let old = inner.db.clone();
    let _ = old.close().await;

    let swap = async {
        if main.exists() {
            tokio::fs::rename(&main, &prev)
                .await
                .map_err(|e| EngineError::msg(format!("保留旧库失败: {e}")))?;
        }
        for ext in ["-wal", "-shm"] {
            let side = dir.join(format!("winssh-pro.db{ext}"));
            if side.exists() {
                let _ = tokio::fs::remove_file(&side).await;
            }
        }
        tokio::fs::rename(&restored, &main)
            .await
            .map_err(|e| EngineError::msg(format!("置换库文件失败: {e}")))?;
        Ok::<(), EngineError>(())
    }
    .await;
    if let Err(error) = swap {
        // 回滚：旧库改回原名，重连。
        if prev.exists() && !main.exists() {
            let _ = tokio::fs::rename(&prev, &main).await;
        }
        if let Ok(reopen) = winssh_db::connect(Some(&main)).await {
            inner.db = reopen;
        }
        return Err(error);
    }

    match winssh_db::connect(Some(&main)).await {
        Ok(conn) => {
            // 与 init 同口径：空分组表补默认分组（幂等，不动桌面端已有数据）。
            crate::engine::store::ensure_default_group(&conn).await?;
            inner.db = conn;
            Ok(())
        }
        Err(error) => {
            // 新库打不开：回滚旧库。
            let _ = tokio::fs::remove_file(&main).await;
            if prev.exists() {
                let _ = tokio::fs::rename(&prev, &main).await;
            }
            if let Ok(reopen) = winssh_db::connect(Some(&main)).await {
                inner.db = reopen;
            }
            Err(EngineError::msg(format!("恢复后打开数据库失败: {error:#}")))
        }
    }
}

/// 把异步工作派到引擎 runtime（winssh-db 的进程级 tokio）。
pub fn run<F, T>(work: F) -> impl Future<Output = T>
where
    F: Future<Output = T> + Send + 'static,
    T: Send + 'static,
{
    winssh_db::run(work)
}
