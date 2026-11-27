//! 引擎初始化：Dart 侧传入 App 数据目录（path_provider），
//! 库文件 dataDir/winssh-pro.db（与桌面端同一 schema，winssh-db 接线）。

use crate::api::types::EngineError;
use crate::engine::db;

/// 初始化（或重初始化，测试隔离用）。main 启动时调用一次。
#[flutter_rust_bridge::frb]
pub async fn init_engine(data_dir: String) -> Result<(), EngineError> {
    db::run(async move { db::init(std::path::Path::new(&data_dir)).await }).await
}
