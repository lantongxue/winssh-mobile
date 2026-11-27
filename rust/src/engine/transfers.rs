//! 传输引擎（§3.5 / §5.6）：全局任务表；每任务独立 SFTP 通道（不阻塞浏览）；
//! 同一连接最多 2 个并行、其余排队；进度节流 ≤4 次/秒/任务。
//!
//! 下载完全在 Rust 侧落盘（UI 只收进度）；上传两段式：分块暂存
//! dataDir/staging/<stageId> → commit 后走独立 SFTP 通道读暂存写远端。
//! 暂存文件保留到任务终结并被清理（done 即删；failed/cancelled 留作 retry
//! 数据源，clearFinished 时删 —— §6.1「commit/abort 后即删」的落实口径：
//! abort 即删，commit 后文件随任务生命周期，绝不泄漏）。

use std::collections::HashMap;
use std::path::PathBuf;
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

use base64::Engine as _;
use tokio::io::{AsyncReadExt, AsyncWriteExt};
use tokio::sync::Semaphore;
use tokio_util::sync::CancellationToken;

use crate::api::types::{
    EngineError, TransferDirection, TransferProgress, TransferState,
};
use crate::engine::db::engine;
use crate::engine::{now_ms, sftp};

/// 同一连接并行上限（§5.6 设计常量）。
const MAX_PARALLEL_PER_SESSION: usize = 2;
/// 进度节流窗口（≤4 次/秒/任务）。
const PROGRESS_WINDOW: Duration = Duration::from_millis(250);
/// 传输块大小。
const CHUNK: usize = 64 * 1024;
/// V1 单文件上限（§3.5 桥接约束，暂存盘占用上限）。
const MAX_UPLOAD_BYTES: i64 = 256 * 1024 * 1024;

struct Task {
    progress: TransferProgress,
    cancel: CancellationToken,
    /// 上传的暂存源文件（下载为 None，目标在 progress.local_path）。
    stage_path: Option<PathBuf>,
}

struct Stage {
    session_id: String,
    remote_path: String,
    total_size: i64,
    path: PathBuf,
    received: i64,
}

pub struct TransferEngine {
    tasks: Mutex<HashMap<String, Task>>,
    stages: Mutex<HashMap<String, Stage>>,
    sinks: Mutex<Vec<crate::frb_generated::StreamSink<TransferProgress>>>,
    gates: Mutex<HashMap<String, Arc<Semaphore>>>,
    seq: AtomicU64,
    /// 宿主测试观察口（无 frb sink 时收进度事件）。
    #[cfg(test)]
    observers: Mutex<Vec<tokio::sync::mpsc::UnboundedSender<TransferProgress>>>,
}

impl TransferEngine {
    pub fn new() -> Self {
        Self {
            tasks: Mutex::new(HashMap::new()),
            stages: Mutex::new(HashMap::new()),
            sinks: Mutex::new(Vec::new()),
            gates: Mutex::new(HashMap::new()),
            seq: AtomicU64::new(0),
            #[cfg(test)]
            observers: Mutex::new(Vec::new()),
        }
    }

    #[cfg(test)]
    pub fn observe(&self) -> tokio::sync::mpsc::UnboundedReceiver<TransferProgress> {
        let (tx, rx) = tokio::sync::mpsc::unbounded_channel();
        self.observers.lock().unwrap().push(tx);
        rx
    }

    fn next_id(&self, prefix: &str) -> String {
        format!("{prefix}{}", self.seq.fetch_add(1, Ordering::Relaxed) + 1)
    }

    pub fn register_sink(&self, sink: crate::frb_generated::StreamSink<TransferProgress>) {
        self.sinks.lock().unwrap().push(sink);
    }

    /// 重初始化：取消全部任务、清表、删暂存。
    pub fn reset(&self) {
        let tasks: Vec<Task> = self.tasks.lock().unwrap().drain().map(|(_, t)| t).collect();
        for task in &tasks {
            task.cancel.cancel();
            if let Some(path) = &task.stage_path {
                let _ = std::fs::remove_file(path);
            }
        }
        let stages: Vec<Stage> = self.stages.lock().unwrap().drain().map(|(_, s)| s).collect();
        for stage in stages {
            let _ = std::fs::remove_file(stage.path);
        }
        self.gates.lock().unwrap().clear();
    }

    fn emit(&self, progress: TransferProgress) {
        {
            let mut tasks = self.tasks.lock().unwrap();
            if let Some(task) = tasks.get_mut(&progress.id) {
                // 取消是终态（retry 的 Queued 除外）：迟到的 Running/Done
                // 进度不得覆盖 Cancelled（cancel 与在途 chunk 的竞态）。
                if task.progress.state == TransferState::Cancelled
                    && !matches!(
                        progress.state,
                        TransferState::Cancelled | TransferState::Queued
                    )
                {
                    return;
                }
                task.progress = progress.clone();
            }
        }
        self.sinks
            .lock()
            .unwrap()
            .retain(|sink| sink.add(progress.clone()).is_ok());
        #[cfg(test)]
        self.observers
            .lock()
            .unwrap()
            .retain(|tx| tx.send(progress.clone()).is_ok());
    }

    fn gate(&self, session_id: &str) -> Arc<Semaphore> {
        self.gates
            .lock()
            .unwrap()
            .entry(session_id.to_owned())
            .or_insert_with(|| Arc::new(Semaphore::new(MAX_PARALLEL_PER_SESSION)))
            .clone()
    }

    fn host_label(&self, session_id: &str) -> String {
        engine()
            .sessions
            .lock()
            .unwrap()
            .get(session_id)
            .map(|s| s.opts.host.clone())
            .unwrap_or_default()
    }

    // ── 下载 ──────────────────────────────────────────────────

    pub async fn download(
        &self,
        session_id: &str,
        remote_path: &str,
        local_path: &str,
    ) -> Result<String, EngineError> {
        let id = self.next_id("t");
        let progress = TransferProgress {
            id: id.clone(),
            direction: TransferDirection::Down,
            session_id: session_id.to_owned(),
            remote_path: remote_path.to_owned(),
            local_path: local_path.to_owned(),
            done: 0,
            total: 0,
            bytes_per_sec: 0,
            state: TransferState::Queued,
            error: None,
            host_label: self.host_label(session_id),
            created_at_ms: now_ms(),
        };
        self.tasks.lock().unwrap().insert(
            id.clone(),
            Task {
                progress: progress.clone(),
                cancel: CancellationToken::new(),
                stage_path: None,
            },
        );
        self.emit(progress);
        spawn_runner(id.clone());
        Ok(id)
    }

    // ── 上传两段式 ────────────────────────────────────────────

    pub async fn upload_stage(
        &self,
        session_id: &str,
        remote_path: &str,
        total_size: i64,
    ) -> Result<String, EngineError> {
        if total_size < 0 || total_size > MAX_UPLOAD_BYTES {
            return Err(EngineError::msg("超出单文件 256MB 上限"));
        }
        let id = self.next_id("st");
        let dir = crate::engine::db::data_dir().await.join("staging");
        tokio::fs::create_dir_all(&dir)
            .await
            .map_err(|e| EngineError::msg(format!("创建暂存目录失败: {e}")))?;
        let path = dir.join(&id);
        tokio::fs::write(&path, [])
            .await
            .map_err(|e| EngineError::msg(format!("创建暂存文件失败: {e}")))?;
        self.stages.lock().unwrap().insert(
            id.clone(),
            Stage {
                session_id: session_id.to_owned(),
                remote_path: remote_path.to_owned(),
                total_size,
                path,
                received: 0,
            },
        );
        Ok(id)
    }

    pub async fn upload_chunk(&self, stage_id: &str, data_base64: &str) -> Result<(), EngineError> {
        let bytes = base64::engine::general_purpose::STANDARD
            .decode(data_base64)
            .map_err(|_| EngineError::msg("分块 base64 无效"))?;
        let (path, received, total) = {
            let mut stages = self.stages.lock().unwrap();
            let stage = stages
                .get_mut(stage_id)
                .ok_or_else(|| EngineError::msg("unknown stage"))?;
            if stage.received + bytes.len() as i64 > stage.total_size {
                return Err(EngineError::msg("分块超出声明的总大小"));
            }
            stage.received += bytes.len() as i64;
            (stage.path.clone(), stage.received, stage.total_size)
        };
        let _ = (received, total);
        let mut file = tokio::fs::OpenOptions::new()
            .append(true)
            .open(&path)
            .await
            .map_err(|e| EngineError::msg(format!("写暂存失败: {e}")))?;
        file.write_all(&bytes)
            .await
            .map_err(|e| EngineError::msg(format!("写暂存失败: {e}")))?;
        Ok(())
    }

    pub async fn upload_commit(&self, stage_id: &str) -> Result<String, EngineError> {
        let stage = self
            .stages
            .lock()
            .unwrap()
            .remove(stage_id)
            .ok_or_else(|| EngineError::msg("unknown stage"))?;
        if stage.received != stage.total_size {
            let _ = tokio::fs::remove_file(&stage.path).await;
            return Err(EngineError::msg(format!(
                "分块不完整：{}/{} 字节",
                stage.received, stage.total_size
            )));
        }
        let id = self.next_id("t");
        let progress = TransferProgress {
            id: id.clone(),
            direction: TransferDirection::Up,
            session_id: stage.session_id.clone(),
            remote_path: stage.remote_path.clone(),
            local_path: String::new(),
            done: 0,
            total: stage.total_size,
            bytes_per_sec: 0,
            state: TransferState::Queued,
            error: None,
            host_label: self.host_label(&stage.session_id),
            created_at_ms: now_ms(),
        };
        self.tasks.lock().unwrap().insert(
            id.clone(),
            Task {
                progress: progress.clone(),
                cancel: CancellationToken::new(),
                stage_path: Some(stage.path),
            },
        );
        self.emit(progress);
        spawn_runner(id.clone());
        Ok(id)
    }

    pub fn upload_abort(&self, stage_id: &str) {
        if let Some(stage) = self.stages.lock().unwrap().remove(stage_id) {
            let _ = std::fs::remove_file(stage.path);
        }
    }

    // ── 控制 ──────────────────────────────────────────────────

    pub fn cancel(&self, transfer_id: &str) {
        let mut tasks = self.tasks.lock().unwrap();
        let Some(task) = tasks.get_mut(transfer_id) else {
            return;
        };
        if !matches!(task.progress.state, TransferState::Queued | TransferState::Running) {
            return;
        }
        task.cancel.cancel();
        task.progress.state = TransferState::Cancelled;
        task.progress.bytes_per_sec = 0;
        let progress = task.progress.clone();
        drop(tasks);
        // 下载残file在此即删（旧 runner 持已 unlink 的 fd 写完即弃）；
        // runner 侧不再删——否则 retry 后旧 runner 会误删新文件。
        if progress.direction == TransferDirection::Down {
            let _ = std::fs::remove_file(&progress.local_path);
        }
        self.emit(progress);
    }

    pub async fn retry(&self, transfer_id: &str) -> Result<String, EngineError> {
        let (progress, stage_path) = {
            let mut tasks = self.tasks.lock().unwrap();
            let task = tasks
                .get_mut(transfer_id)
                .ok_or_else(|| EngineError::msg("unknown transfer"))?;
            if matches!(task.progress.state, TransferState::Queued | TransferState::Running) {
                return Err(EngineError::msg("任务仍在进行"));
            }
            if task.progress.direction == TransferDirection::Up
                && task.stage_path.as_ref().map(|p| !p.exists()).unwrap_or(true)
            {
                return Err(EngineError::msg("上传暂存已清理，无法重试"));
            }
            task.cancel = CancellationToken::new();
            task.progress.done = 0;
            task.progress.bytes_per_sec = 0;
            task.progress.state = TransferState::Queued;
            task.progress.error = None;
            (task.progress.clone(), task.stage_path.clone())
        };
        let _ = stage_path;
        self.emit(progress);
        spawn_runner(transfer_id.to_owned());
        Ok(transfer_id.to_owned())
    }

    pub fn list(&self) -> Vec<TransferProgress> {
        let mut values: Vec<TransferProgress> = self
            .tasks
            .lock()
            .unwrap()
            .values()
            .map(|t| t.progress.clone())
            .collect();
        values.sort_by(|a, b| b.created_at_ms.cmp(&a.created_at_ms));
        values
    }

    pub fn clear_finished(&self) {
        let removed: Vec<Task> = {
            let mut tasks = self.tasks.lock().unwrap();
            let ids: Vec<String> = tasks
                .iter()
                .filter(|(_, t)| {
                    matches!(
                        t.progress.state,
                        TransferState::Done | TransferState::Failed | TransferState::Cancelled
                    )
                })
                .map(|(id, _)| id.clone())
                .collect();
            ids.into_iter()
                .filter_map(|id| tasks.remove(&id))
                .collect()
        };
        for task in removed {
            if let Some(path) = task.stage_path {
                let _ = std::fs::remove_file(path);
            }
        }
    }
}

fn spawn_runner(task_id: String) {
    winssh_db::runtime().spawn(async move {
        engine().transfers.run(task_id).await;
    });
}

impl TransferEngine {
    async fn run(&self, task_id: String) {
        let Some((progress, cancel, stage_path)) = self.snapshot_task(&task_id) else {
            return;
        };
        let gate = self.gate(&progress.session_id);
        // 排队：等并行位，取消即退出。
        let permit = tokio::select! {
            _ = cancel.cancelled() => return,
            permit = gate.acquire_owned() => match permit {
                Ok(permit) => permit,
                Err(_) => return,
            },
        };
        if cancel.is_cancelled() {
            return;
        }
        let mut progress = progress;
        progress.state = TransferState::Running;
        self.emit(progress.clone());

        let result = self
            .transfer(&mut progress, &cancel, stage_path.as_deref())
            .await;
        drop(permit);

        if cancel.is_cancelled() {
            // cancel() 已发过 Cancelled 并清理残file；这里静默退出。
            return;
        }
        match result {
            Ok(()) => {
                progress.done = progress.total;
                progress.state = TransferState::Done;
                progress.bytes_per_sec = 0;
                if let Some(path) = &stage_path {
                    let _ = tokio::fs::remove_file(path).await;
                    if let Some(task) = self.tasks.lock().unwrap().get_mut(&task_id) {
                        task.stage_path = None;
                    }
                }
            }
            Err(error) => {
                progress.state = TransferState::Failed;
                progress.bytes_per_sec = 0;
                progress.error = Some(error.to_string());
                if progress.direction == TransferDirection::Down {
                    let _ = tokio::fs::remove_file(&progress.local_path).await;
                }
            }
        }
        self.emit(progress);
    }

    fn snapshot_task(
        &self,
        task_id: &str,
    ) -> Option<(TransferProgress, CancellationToken, Option<PathBuf>)> {
        self.tasks.lock().unwrap().get(task_id).map(|t| {
            (
                t.progress.clone(),
                t.cancel.clone(),
                t.stage_path.clone(),
            )
        })
    }

    async fn transfer(
        &self,
        progress: &mut TransferProgress,
        cancel: &CancellationToken,
        stage_path: Option<&std::path::Path>,
    ) -> Result<(), EngineError> {
        let session = engine()
            .sessions
            .lock()
            .unwrap()
            .get(&progress.session_id)
            .cloned()
            .ok_or_else(|| EngineError::msg("连接中断"))?;
        let handle = session.handle().ok_or_else(|| EngineError::msg("连接中断"))?;
        let sftp = sftp::open(&progress.session_id).await?;
        let _ = handle;

        let mut window_start = Instant::now();
        let mut window_bytes: i64 = 0;
        let mut buf = vec![0u8; CHUNK];

        match progress.direction {
            TransferDirection::Down => {
                let meta = sftp
                    .metadata(&progress.remote_path)
                    .await
                    .map_err(|e| EngineError::msg(format!("读取远端文件信息失败: {e}")))?;
                progress.total = meta.size.unwrap_or(0) as i64;
                self.emit(progress.clone());
                let mut remote = sftp
                    .open(&progress.remote_path)
                    .await
                    .map_err(|e| EngineError::msg(format!("打开远端文件失败: {e}")))?;
                if let Some(parent) = std::path::Path::new(&progress.local_path).parent() {
                    tokio::fs::create_dir_all(parent)
                        .await
                        .map_err(|e| EngineError::msg(format!("创建下载目录失败: {e}")))?;
                }
                let mut local = tokio::fs::File::create(&progress.local_path)
                    .await
                    .map_err(|e| EngineError::msg(format!("创建本地文件失败: {e}")))?;
                loop {
                    if cancel.is_cancelled() {
                        return Ok(());
                    }
                    let n = remote
                        .read(&mut buf)
                        .await
                        .map_err(|e| EngineError::msg(format!("读取远端失败: {e}")))?;
                    if n == 0 {
                        break;
                    }
                    local
                        .write_all(&buf[..n])
                        .await
                        .map_err(|e| EngineError::msg(format!("写盘失败: {e}")))?;
                    progress.done += n as i64;
                    window_bytes += n as i64;
                    self.throttled_progress(progress, &mut window_start, &mut window_bytes);
                }
                local
                    .flush()
                    .await
                    .map_err(|e| EngineError::msg(format!("写盘失败: {e}")))?;
                // 远端尺寸未知（meta 缺 size）时以实际读到的为准。
                if progress.total == 0 {
                    progress.total = progress.done;
                }
            }
            TransferDirection::Up => {
                let stage_path = stage_path.ok_or_else(|| EngineError::msg("暂存缺失"))?;
                let mut local = tokio::fs::File::open(stage_path)
                    .await
                    .map_err(|e| EngineError::msg(format!("读暂存失败: {e}")))?;
                let mut remote = sftp
                    .create(&progress.remote_path)
                    .await
                    .map_err(|e| EngineError::msg(format!("创建远端文件失败: {e}")))?;
                loop {
                    if cancel.is_cancelled() {
                        return Ok(());
                    }
                    let n = local
                        .read(&mut buf)
                        .await
                        .map_err(|e| EngineError::msg(format!("读暂存失败: {e}")))?;
                    if n == 0 {
                        break;
                    }
                    remote
                        .write_all(&buf[..n])
                        .await
                        .map_err(|e| EngineError::msg(format!("写远端失败: {e}")))?;
                    progress.done += n as i64;
                    window_bytes += n as i64;
                    self.throttled_progress(progress, &mut window_start, &mut window_bytes);
                }
                remote
                    .shutdown()
                    .await
                    .map_err(|e| EngineError::msg(format!("关闭远端文件失败: {e}")))?;
            }
        }
        Ok(())
    }

    fn throttled_progress(
        &self,
        progress: &mut TransferProgress,
        window_start: &mut Instant,
        window_bytes: &mut i64,
    ) {
        let elapsed = window_start.elapsed();
        if elapsed < PROGRESS_WINDOW {
            return;
        }
        progress.bytes_per_sec = (*window_bytes as f64 / elapsed.as_secs_f64()) as i64;
        *window_start = Instant::now();
        *window_bytes = 0;
        self.emit(progress.clone());
    }
}
