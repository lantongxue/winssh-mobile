//! 传输引擎导出面（§3.5）。

use crate::frb_generated::StreamSink;

use crate::api::types::{EngineError, TransferProgress};
use crate::engine::db::{engine, run};

#[flutter_rust_bridge::frb(sync)]
pub fn transfers_events(sink: StreamSink<TransferProgress>) {
    engine().transfers.register_sink(sink);
}

#[flutter_rust_bridge::frb]
pub async fn transfers_download(
    session_id: String,
    remote_path: String,
    local_path: String,
) -> Result<String, EngineError> {
    run(async move {
        engine()
            .transfers
            .download(&session_id, &remote_path, &local_path)
            .await
    })
    .await
}

#[flutter_rust_bridge::frb]
pub async fn transfers_upload_stage(
    session_id: String,
    remote_path: String,
    total_size: i64,
) -> Result<String, EngineError> {
    run(async move {
        engine()
            .transfers
            .upload_stage(&session_id, &remote_path, total_size)
            .await
    })
    .await
}

#[flutter_rust_bridge::frb]
pub async fn transfers_upload_chunk(
    stage_id: String,
    data_base64: String,
) -> Result<(), EngineError> {
    run(async move {
        engine()
            .transfers
            .upload_chunk(&stage_id, &data_base64)
            .await
    })
    .await
}

#[flutter_rust_bridge::frb]
pub async fn transfers_upload_commit(stage_id: String) -> Result<String, EngineError> {
    run(async move { engine().transfers.upload_commit(&stage_id).await }).await
}

#[flutter_rust_bridge::frb(sync)]
pub fn transfers_upload_abort(stage_id: String) {
    engine().transfers.upload_abort(&stage_id);
}

#[flutter_rust_bridge::frb(sync)]
pub fn transfers_cancel(transfer_id: String) {
    engine().transfers.cancel(&transfer_id);
}

#[flutter_rust_bridge::frb]
pub async fn transfers_retry(transfer_id: String) -> Result<String, EngineError> {
    run(async move { engine().transfers.retry(&transfer_id).await }).await
}

#[flutter_rust_bridge::frb]
pub async fn transfers_list() -> Result<Vec<TransferProgress>, EngineError> {
    run(async move { Ok(engine().transfers.list()) }).await
}

#[flutter_rust_bridge::frb(sync)]
pub fn transfers_clear_finished() {
    engine().transfers.clear_finished();
}
