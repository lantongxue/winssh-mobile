//! SSH 会话状态机（§3.5 / §5.3）：connecting → hostkey → auth → ready →
//! disconnected/failed，reconnect 沿用同一 id 与配置重走状态机。
//!
//! 形态（§3.3，主机侧已验证）：每个会话一个 actor 任务持有 russh Handle 与
//! shell channel；命令经有界 mpsc 进入，事件经有界 mpsc → 事件泵 → frb
//! StreamSink 单流保序交付。终端字节流先经流式 UTF-8 组帧，再按 12ms 窗口
//! 合帧（§3.4：data 事件 ≤ ~83/s，单 payload 无上限），backlog 256KB 环形
//! 缓冲跨 reconnect 保留。
//!
//! TOFU：`check_server_key` 在 russh 会话任务里查 trusted_hosts —— 匹配静默
//! 通过并刷新 last_seen；未知/变更发 hostkey 事件并等 respond_host_key 应答
//! （oneshot），信任落库 / 拒绝断开（§6.4）。

use std::sync::atomic::{AtomicBool, AtomicU8, Ordering};
use std::sync::{Arc, Mutex};
use std::time::Duration;

use russh::client::{self, AuthResult, DisconnectReason, Handle, Handler, Msg as ClientMsg};
use russh::keys::{HashAlg, PrivateKeyWithHashAlg, PublicKeyOrCertificate, decode_secret_key};
use russh::{Channel, ChannelMsg, Disconnect, MethodKind, MethodSet, Pty};
use tokio::sync::{Notify, mpsc, oneshot};
use tokio::time::Instant;

use crate::api::types::{
    AuthMethodKind, ConnectOptions, EngineError, HostKeyStatusKind, InteractivePrompt,
    SessionEvent, SessionStateKind,
};
use crate::engine::utf8::{Backlog, Utf8Framer};
use crate::engine::{next_id, store};

/// 命令队列容量：键入/resize 之外都是低频控制命令。
const CMD_CAP: usize = 64;
/// 事件队列容量（有界，绝不无界缓冲，§3.3）。
const EVENT_CAP: usize = 256;
/// 合帧窗口（§3.4：8–16ms）。
const FRAME_WINDOW: Duration = Duration::from_millis(12);
/// backlog 上限（§3.4）。
const BACKLOG_CAP: usize = 256 * 1024;

enum Command {
    RespondHostKey(bool),
    AuthPassword(String),
    AuthKey { pem: String, passphrase: Option<String> },
    RespondInteractive(Vec<String>),
    OpenShell { cols: u32, rows: u32 },
    Write(Vec<u8>),
    Resize { cols: u32, rows: u32 },
    Reconnect,
    Disconnect,
    Dispose,
}

pub struct Session {
    pub id: String,
    pub opts: ConnectOptions,
    cmd_tx: mpsc::Sender<Command>,
    shared: Arc<Shared>,
}

struct Shared {
    /// actor 退出时置 None：泵排空后即退出，绝不滞留任务（§3.3）。
    event_tx: Mutex<Option<mpsc::Sender<SessionEvent>>>,
    /// 事件泵死亡（Dart 侧取消订阅）后置位：emit 不再阻塞 actor。
    events_closed: AtomicBool,
    backlog: Mutex<Backlog>,
    /// ready 后共享给 SFTP / 传输（同一连接多路复用）。
    handle: Mutex<Option<Arc<Handle<EngineHandler>>>>,
    state: AtomicU8,
    sink_slot: Mutex<Option<crate::frb_generated::StreamSink<SessionEvent>>>,
    sink_notify: Notify,
}

impl Shared {
    async fn emit(&self, event: SessionEvent) {
        if self.events_closed.load(Ordering::Relaxed) {
            return;
        }
        let tx = self.event_tx.lock().unwrap().clone();
        match tx {
            Some(tx) => {
                if tx.send(event).await.is_err() {
                    self.events_closed.store(true, Ordering::Relaxed);
                }
            }
            None => self.events_closed.store(true, Ordering::Relaxed),
        }
    }

    async fn emit_state(&self, state: SessionStateKind, reason: Option<&str>) {
        let current = self.state.load(Ordering::Relaxed);
        // 断线去重：actor 与 Handler::disconnected 都可能报。
        if state == SessionStateKind::Disconnected
            && (current == SessionStateKind::Disconnected as u8
                || current == SessionStateKind::Failed as u8)
        {
            return;
        }
        self.state.store(state as u8, Ordering::Relaxed);
        self.emit(SessionEvent::State {
            state,
            reason: reason.map(str::to_owned),
        })
        .await;
    }

    async fn flush_data(&self, batch: &mut String) {
        if batch.is_empty() {
            return;
        }
        let text = std::mem::take(batch);
        self.backlog.lock().unwrap().push(&text);
        self.emit(SessionEvent::Data { data: text }).await;
    }
}

impl Session {
    pub fn start(opts: ConnectOptions) -> Arc<Session> {
        let (session, event_rx) = Self::spawn(opts);
        winssh_db::runtime().spawn(event_pump(event_rx, session.shared.clone()));
        session
    }

    /// 测试入口：直接消费事件队列（宿主测试无 frb sink）。
    #[cfg(test)]
    pub fn start_with_events(
        opts: ConnectOptions,
    ) -> (Arc<Session>, mpsc::Receiver<SessionEvent>) {
        Self::spawn(opts)
    }

    fn spawn(opts: ConnectOptions) -> (Arc<Session>, mpsc::Receiver<SessionEvent>) {
        let id = next_id("", "s");
        let (cmd_tx, cmd_rx) = mpsc::channel(CMD_CAP);
        let (event_tx, event_rx) = mpsc::channel(EVENT_CAP);
        let shared = Arc::new(Shared {
            event_tx: Mutex::new(Some(event_tx)),
            events_closed: AtomicBool::new(false),
            backlog: Mutex::new(Backlog::new(BACKLOG_CAP)),
            handle: Mutex::new(None),
            state: AtomicU8::new(SessionStateKind::Connecting as u8),
            sink_slot: Mutex::new(None),
            sink_notify: Notify::new(),
        });
        let session = Arc::new(Session {
            id: id.clone(),
            opts: opts.clone(),
            cmd_tx,
            shared: shared.clone(),
        });
        winssh_db::runtime().spawn(actor(cmd_rx, shared.clone(), opts));
        (session, event_rx)
    }

    /// 注册事件流（frb StreamSink）。可重注册：泵在 sink 关闭后等新 sink。
    pub fn attach_sink(&self, sink: crate::frb_generated::StreamSink<SessionEvent>) {
        *self.shared.sink_slot.lock().unwrap() = Some(sink);
        self.shared.sink_notify.notify_one();
    }

    pub fn handle(&self) -> Option<Arc<Handle<EngineHandler>>> {
        self.shared.handle.lock().unwrap().clone()
    }

    async fn send(&self, cmd: Command) -> Result<(), EngineError> {
        self.cmd_tx
            .send(cmd)
            .await
            .map_err(|_| EngineError::msg("会话已结束"))
    }

    pub async fn respond_host_key(&self, trust: bool) -> Result<(), EngineError> {
        self.send(Command::RespondHostKey(trust)).await
    }

    pub async fn auth_password(&self, password: String) -> Result<(), EngineError> {
        self.send(Command::AuthPassword(password)).await
    }

    pub async fn auth_key(
        &self,
        pem: String,
        passphrase: Option<String>,
    ) -> Result<(), EngineError> {
        self.send(Command::AuthKey { pem, passphrase }).await
    }

    pub async fn respond_interactive(&self, answers: Vec<String>) -> Result<(), EngineError> {
        self.send(Command::RespondInteractive(answers)).await
    }

    pub async fn open_shell(&self, cols: u32, rows: u32) -> Result<(), EngineError> {
        self.send(Command::OpenShell { cols, rows }).await
    }

    /// 同步键入：try_send，队列满即丢（键入流量极小；绝不阻塞 UI isolate）。
    pub fn write(&self, data: &str) {
        let _ = self.cmd_tx.try_send(Command::Write(data.as_bytes().to_vec()));
    }

    pub fn resize(&self, cols: u32, rows: u32) {
        let _ = self.cmd_tx.try_send(Command::Resize { cols, rows });
    }

    pub async fn reconnect(&self) -> Result<(), EngineError> {
        self.send(Command::Reconnect).await
    }

    pub fn disconnect(&self) {
        let _ = self.cmd_tx.try_send(Command::Disconnect);
    }

    /// 回前台探活（§5.4）：keepalive 由 russh Config 周期驱动，
    /// 这里读连接存活并补一发 keepalive 触发探测。
    pub async fn probe(&self) -> bool {
        // state 先于事件存储：Disconnected 事件可见时 probe 必已 false，
        // 不依赖 russh is_closed 的异步传播时序。
        if self.shared.state.load(Ordering::Relaxed) != SessionStateKind::Ready as u8 {
            return false;
        }
        let handle = self.handle();
        match handle {
            Some(handle) if !handle.is_closed() => {
                let _ = handle.send_keepalive(true).await;
                !handle.is_closed()
            }
            _ => false,
        }
    }

    pub fn backlog(&self) -> String {
        self.shared.backlog.lock().unwrap().text()
    }

    pub fn dispose(&self) {
        let _ = self.cmd_tx.try_send(Command::Dispose);
    }
}

/// 事件泵：有界队列 → frb StreamSink。sink 未注册时事件留在有界队列里
/// （注册发生在 connect 返回后的同一拍）；sink 关闭后等新 sink，期间
/// emit 侧经 events_closed 感知，不阻塞 actor。
async fn event_pump(mut rx: mpsc::Receiver<SessionEvent>, shared: Arc<Shared>) {
    loop {
        let sink = loop {
            if let Some(sink) = shared.sink_slot.lock().unwrap().take() {
                break sink;
            }
            // actor 已退出且无 sink：剩余事件无从交付，直接收尾。
            if shared.event_tx.lock().unwrap().is_none() {
                shared.events_closed.store(true, Ordering::Relaxed);
                return;
            }
            shared.sink_notify.notified().await;
        };
        while let Some(event) = rx.recv().await {
            if sink.add(event).is_err() {
                shared.events_closed.store(true, Ordering::Relaxed);
                break;
            }
            shared.events_closed.store(false, Ordering::Relaxed);
        }
        if rx.is_closed() && rx.is_empty() {
            return;
        }
    }
}

// ── actor：状态机 ─────────────────────────────────────────────

enum ConnectOutcome {
    Connected(Handle<EngineHandler>),
    Retry,
    Exit,
    Failed(String),
    Disconnected,
}

enum AuthOutcome {
    Ready(Handle<EngineHandler>),
    Retry,
    Exit,
    Failed(String),
    Disconnected,
}

enum ReadyOutcome {
    Retry,
    Exit,
    Failed(String),
    Disconnected(&'static str),
}

async fn actor(
    mut cmd_rx: mpsc::Receiver<Command>,
    shared: Arc<Shared>,
    opts: ConnectOptions,
) {
    loop {
        shared.emit_state(SessionStateKind::Connecting, None).await;
        *shared.handle.lock().unwrap() = None;

        let handle = match connect_phase(&mut cmd_rx, &shared, &opts).await {
            ConnectOutcome::Connected(handle) => handle,
            ConnectOutcome::Retry => continue,
            ConnectOutcome::Exit => break,
            ConnectOutcome::Failed(reason) => {
                shared
                    .emit_state(SessionStateKind::Failed, Some(&reason))
                    .await;
                if wait_phase(&mut cmd_rx, &shared).await {
                    continue;
                }
                break;
            }
            ConnectOutcome::Disconnected => {
                if wait_phase(&mut cmd_rx, &shared).await {
                    continue;
                }
                break;
            }
        };

        let handle = match auth_phase(handle, &mut cmd_rx, &shared, &opts).await {
            AuthOutcome::Ready(handle) => handle,
            AuthOutcome::Retry => continue,
            AuthOutcome::Exit => break,
            AuthOutcome::Failed(reason) => {
                shared
                    .emit_state(SessionStateKind::Failed, Some(&reason))
                    .await;
                if wait_phase(&mut cmd_rx, &shared).await {
                    continue;
                }
                break;
            }
            AuthOutcome::Disconnected => {
                if wait_phase(&mut cmd_rx, &shared).await {
                    continue;
                }
                break;
            }
        };

        let handle = Arc::new(handle);
        *shared.handle.lock().unwrap() = Some(handle.clone());
        shared.emit_state(SessionStateKind::Ready, None).await;

        match ready_phase(handle, &mut cmd_rx, &shared).await {
            ReadyOutcome::Retry => continue,
            ReadyOutcome::Exit => break,
            ReadyOutcome::Failed(reason) => {
                shared
                    .emit_state(SessionStateKind::Failed, Some(&reason))
                    .await;
                if wait_phase(&mut cmd_rx, &shared).await {
                    continue;
                }
                break;
            }
            ReadyOutcome::Disconnected(reason) => {
                shared
                    .emit_state(SessionStateKind::Disconnected, Some(reason))
                    .await;
                if wait_phase(&mut cmd_rx, &shared).await {
                    continue;
                }
                break;
            }
        }
    }
    *shared.handle.lock().unwrap() = None;
    // 关闭事件源：泵排空后退出（notify 唤醒可能在等 sink 的泵）。
    *shared.event_tx.lock().unwrap() = None;
    shared.sink_notify.notify_one();
}

/// 断线/失败后的等待：只认 reconnect / dispose。返回 true = 重连。
async fn wait_phase(cmd_rx: &mut mpsc::Receiver<Command>, shared: &Shared) -> bool {
    // 非 ready 即无可用连接：probe 立刻 false，SFTP/传输不再误用旧 handle。
    *shared.handle.lock().unwrap() = None;
    loop {
        match cmd_rx.recv().await {
            None | Some(Command::Dispose) => return false,
            Some(Command::Reconnect) => return true,
            Some(Command::Disconnect) => {
                shared
                    .emit_state(SessionStateKind::Disconnected, Some("user"))
                    .await;
            }
            _ => {}
        }
    }
}

async fn connect_phase(
    cmd_rx: &mut mpsc::Receiver<Command>,
    shared: &Arc<Shared>,
    opts: &ConnectOptions,
) -> ConnectOutcome {
    let trust_slot: Arc<Mutex<Option<oneshot::Sender<bool>>>> = Arc::new(Mutex::new(None));
    let (done_tx, mut done_rx) = oneshot::channel();
    let handler = EngineHandler {
        shared: shared.clone(),
        hostname: opts.host.clone(),
        port: opts.port as u16,
        trust_slot: trust_slot.clone(),
    };
    let dial_opts = opts.clone();
    winssh_db::runtime().spawn(async move {
        let result = dial(&dial_opts, handler).await;
        let _ = done_tx.send(result);
    });

    loop {
        tokio::select! {
            cmd = cmd_rx.recv() => match cmd {
                None | Some(Command::Dispose) => {
                    cancel_trust(&trust_slot);
                    return ConnectOutcome::Exit;
                }
                Some(Command::RespondHostKey(trust)) => {
                    if let Some(tx) = trust_slot.lock().unwrap().take() {
                        let _ = tx.send(trust);
                    }
                }
                Some(Command::Disconnect) => {
                    cancel_trust(&trust_slot);
                    shared.emit_state(SessionStateKind::Disconnected, Some("user")).await;
                    return ConnectOutcome::Disconnected;
                }
                Some(Command::Reconnect) => {
                    cancel_trust(&trust_slot);
                    return ConnectOutcome::Retry;
                }
                _ => {}
            },
            result = &mut done_rx => {
                return match result {
                    Ok(Ok(handle)) => ConnectOutcome::Connected(handle),
                    Ok(Err(error)) => ConnectOutcome::Failed(format!("{error:#}")),
                    Err(_) => ConnectOutcome::Failed("连接任务意外结束".into()),
                };
            }
        }
    }
}

fn cancel_trust(slot: &Mutex<Option<oneshot::Sender<bool>>>) {
    if let Some(tx) = slot.lock().unwrap().take() {
        let _ = tx.send(false);
    }
}

async fn dial(
    opts: &ConnectOptions,
    handler: EngineHandler,
) -> anyhow::Result<Handle<EngineHandler>> {
    use anyhow::Context as _;
    let config = client::Config {
        inactivity_timeout: Some(Duration::from_secs(600)),
        keepalive_interval: Some(Duration::from_secs(opts.keepalive_secs.max(1) as u64)),
        keepalive_max: 3,
        nodelay: true,
        ..Default::default()
    };
    let timeout = Duration::from_millis(opts.connect_timeout_ms.max(1) as u64);
    let stream = tokio::time::timeout(
        timeout,
        tokio::net::TcpStream::connect((opts.host.as_str(), opts.port as u16)),
    )
    .await
    .map_err(|_| anyhow::anyhow!("连接超时（{}ms）", opts.connect_timeout_ms))?
    .with_context(|| format!("无法连接 {}:{}", opts.host, opts.port))?;
    let _ = stream.set_nodelay(true);
    let handle = client::connect_stream(Arc::new(config), stream, handler)
        .await
        .with_context(|| format!("SSH 握手失败 {}:{}", opts.host, opts.port))?;
    Ok(handle)
}

fn map_methods(methods: &MethodSet) -> Vec<AuthMethodKind> {
    let mut out = Vec::new();
    if methods.contains(&MethodKind::Password) {
        out.push(AuthMethodKind::Password);
    }
    if methods.contains(&MethodKind::PublicKey) {
        out.push(AuthMethodKind::Publickey);
    }
    if methods.contains(&MethodKind::KeyboardInteractive) {
        out.push(AuthMethodKind::KeyboardInteractive);
    }
    if out.is_empty() {
        // 对端没给剩余方法（异常情形）：按全量展示，尝试时以对端答复为准。
        out.extend([
            AuthMethodKind::Password,
            AuthMethodKind::Publickey,
            AuthMethodKind::KeyboardInteractive,
        ]);
    }
    out
}

async fn auth_phase(
    mut handle: Handle<EngineHandler>,
    cmd_rx: &mut mpsc::Receiver<Command>,
    shared: &Arc<Shared>,
    opts: &ConnectOptions,
) -> AuthOutcome {
    shared.emit_state(SessionStateKind::Auth, None).await;
    let user = opts.username.clone();
    let mut last_methods = vec![
        AuthMethodKind::Password,
        AuthMethodKind::Publickey,
        AuthMethodKind::KeyboardInteractive,
    ];

    // none 探路：拿对端允许的认证方法（§5.3 认证卡片依据）。
    match handle.authenticate_none(user.clone()).await {
        Ok(result) if result.success() => return AuthOutcome::Ready(handle),
        Ok(AuthResult::Failure {
            remaining_methods, ..
        }) => {
            last_methods = map_methods(&remaining_methods);
            if last_methods == [AuthMethodKind::KeyboardInteractive] {
                // 仅 k-i（OTP 场景）：直接发问答，UI 无显式 k-i 入口。
                match start_interactive(&mut handle, &user, shared).await {
                    Ok(Some(())) => return AuthOutcome::Ready(handle),
                    Ok(None) => {}
                    Err(error) => return AuthOutcome::Failed(format!("{error}")),
                }
            } else {
                shared
                    .emit(SessionEvent::Auth {
                        methods: last_methods.clone(),
                        failure: None,
                    })
                    .await;
            }
        }
        Ok(_) => {}
        Err(error) => return AuthOutcome::Failed(format!("认证探测失败: {error}")),
    }

    loop {
        let cmd = match cmd_rx.recv().await {
            None | Some(Command::Dispose) => return AuthOutcome::Exit,
            Some(Command::Disconnect) => {
                // 先发 user 再断连：russh disconnected 回调的 network 会被去重。
                shared
                    .emit_state(SessionStateKind::Disconnected, Some("user"))
                    .await;
                let _ = handle.disconnect(Disconnect::ByApplication, "", "en").await;
                return AuthOutcome::Disconnected;
            }
            Some(Command::Reconnect) => {
                let _ = handle.disconnect(Disconnect::ByApplication, "", "en").await;
                return AuthOutcome::Retry;
            }
            Some(cmd) => cmd,
        };
        match cmd {
            Command::AuthPassword(password) => {
                match handle.authenticate_password(user.clone(), password).await {
                    Ok(result) if result.success() => return AuthOutcome::Ready(handle),
                    Ok(AuthResult::Failure {
                        remaining_methods, ..
                    }) => {
                        last_methods = map_methods(&remaining_methods);
                        if last_methods == [AuthMethodKind::KeyboardInteractive] {
                            match start_interactive(&mut handle, &user, shared).await {
                                Ok(Some(())) => return AuthOutcome::Ready(handle),
                                Ok(None) => {}
                                Err(error) => {
                                    return AuthOutcome::Failed(format!("{error}"));
                                }
                            }
                        } else {
                            shared
                                .emit(SessionEvent::Auth {
                                    methods: last_methods.clone(),
                                    failure: Some("password".into()),
                                })
                                .await;
                        }
                    }
                    Ok(_) => {}
                    Err(error) => {
                        return AuthOutcome::Failed(format!("认证失败: {error}"));
                    }
                }
            }
            Command::AuthKey { pem, passphrase } => {
                let passphrase = passphrase.filter(|p| !p.is_empty());
                let key = match decode_secret_key(&pem, passphrase.as_deref()) {
                    Ok(key) => key,
                    Err(error) => {
                        let failure = match error {
                            russh::keys::Error::KeyIsEncrypted => "私钥已加密，需要口令",
                            _ if passphrase.is_some() => "私钥口令错误",
                            _ => "私钥无效",
                        };
                        shared
                            .emit(SessionEvent::Auth {
                                methods: last_methods.clone(),
                                failure: Some(failure.into()),
                            })
                            .await;
                        continue;
                    }
                };
                let hash_alg = handle
                    .best_supported_rsa_hash()
                    .await
                    .ok()
                    .flatten()
                    .flatten();
                match handle
                    .authenticate_publickey(
                        user.clone(),
                        PrivateKeyWithHashAlg::new(Arc::new(key), hash_alg),
                    )
                    .await
                {
                    Ok(result) if result.success() => return AuthOutcome::Ready(handle),
                    Ok(AuthResult::Failure {
                        remaining_methods, ..
                    }) => {
                        last_methods = map_methods(&remaining_methods);
                        shared
                            .emit(SessionEvent::Auth {
                                methods: last_methods.clone(),
                                failure: Some("key".into()),
                            })
                            .await;
                    }
                    Ok(_) => {}
                    Err(error) => {
                        return AuthOutcome::Failed(format!("认证失败: {error}"));
                    }
                }
            }
            Command::RespondInteractive(answers) => {
                match handle
                    .authenticate_keyboard_interactive_respond(answers)
                    .await
                {
                    Ok(russh::client::KeyboardInteractiveAuthResponse::Success) => {
                        return AuthOutcome::Ready(handle);
                    }
                    Ok(russh::client::KeyboardInteractiveAuthResponse::InfoRequest {
                        name,
                        instructions,
                        prompts,
                    }) => {
                        emit_interactive(shared, name, instructions, prompts).await;
                    }
                    Ok(russh::client::KeyboardInteractiveAuthResponse::Failure {
                        remaining_methods,
                        ..
                    }) => {
                        last_methods = map_methods(&remaining_methods);
                        shared
                            .emit(SessionEvent::Auth {
                                methods: last_methods.clone(),
                                failure: Some("interactive".into()),
                            })
                            .await;
                        // 仅 k-i 剩余：自动重发问答（UI 无显式 k-i 入口）。
                        if last_methods == [AuthMethodKind::KeyboardInteractive] {
                            match start_interactive(&mut handle, &user, shared).await {
                                Ok(Some(())) => return AuthOutcome::Ready(handle),
                                Ok(None) => {}
                                Err(error) => {
                                    return AuthOutcome::Failed(format!("{error}"));
                                }
                            }
                        }
                    }
                    Err(error) => {
                        return AuthOutcome::Failed(format!("问答认证失败: {error}"));
                    }
                }
            }
            _ => {}
        }
    }
}

/// 发起 keyboard-interactive。Ok(Some(())) = 直接成功；Ok(None) = 已发问答/失败事件。
async fn start_interactive(
    handle: &mut Handle<EngineHandler>,
    user: &str,
    shared: &Arc<Shared>,
) -> Result<Option<()>, russh::Error> {
    match handle
        .authenticate_keyboard_interactive_start(user.to_owned(), None)
        .await?
    {
        russh::client::KeyboardInteractiveAuthResponse::Success => Ok(Some(())),
        russh::client::KeyboardInteractiveAuthResponse::InfoRequest {
            name,
            instructions,
            prompts,
        } => {
            emit_interactive(shared, name, instructions, prompts).await;
            Ok(None)
        }
        russh::client::KeyboardInteractiveAuthResponse::Failure { .. } => {
            shared
                .emit(SessionEvent::Auth {
                    methods: vec![AuthMethodKind::KeyboardInteractive],
                    failure: Some("interactive".into()),
                })
                .await;
            Ok(None)
        }
    }
}

async fn emit_interactive(
    shared: &Arc<Shared>,
    name: String,
    instruction: String,
    prompts: Vec<russh::client::Prompt>,
) {
    shared
        .emit(SessionEvent::Interactive {
            name,
            instruction,
            prompts: prompts
                .into_iter()
                .map(|p| InteractivePrompt {
                    prompt: p.prompt,
                    echo: p.echo,
                })
                .collect(),
        })
        .await;
}

async fn open_shell_channel(
    handle: &Handle<EngineHandler>,
    cols: u32,
    rows: u32,
) -> anyhow::Result<Channel<ClientMsg>> {
    use anyhow::Context as _;
    let channel = handle
        .channel_open_session()
        .await
        .context("打开会话通道失败")?;
    channel
        .request_pty(
            false,
            "xterm-256color",
            cols.max(1),
            rows.max(1),
            0,
            0,
            &[(Pty::TTY_OP_ISPEED, 14400), (Pty::TTY_OP_OSPEED, 14400)],
        )
        .await
        .context("请求 PTY 失败")?;
    channel.request_shell(true).await.context("请求 shell 失败")?;
    Ok(channel)
}

enum ReadyStep {
    Cmd(Option<Command>),
    Msg(Option<ChannelMsg>),
    Flush,
}

async fn ready_phase(
    handle: Arc<Handle<EngineHandler>>,
    cmd_rx: &mut mpsc::Receiver<Command>,
    shared: &Arc<Shared>,
) -> ReadyOutcome {
    let mut shell: Option<Channel<ClientMsg>> = None;
    let mut framer = Utf8Framer::new();
    let mut batch = String::new();
    let mut deadline: Option<Instant> = None;

    loop {
        let Some(mut channel) = shell.take() else {
            // shell 未开：只等 open_shell / 控制命令。
            match cmd_rx.recv().await {
                None | Some(Command::Dispose) => return ReadyOutcome::Exit,
                Some(Command::OpenShell { cols, rows }) => {
                    match open_shell_channel(&handle, cols, rows).await {
                        Ok(channel) => shell = Some(channel),
                        Err(error) => return ReadyOutcome::Failed(format!("{error:#}")),
                    }
                }
                Some(Command::Disconnect) => {
                    shared
                        .emit_state(SessionStateKind::Disconnected, Some("user"))
                        .await;
                    let _ = handle.disconnect(Disconnect::ByApplication, "", "en").await;
                    return ReadyOutcome::Disconnected("user");
                }
                Some(Command::Reconnect) => {
                    let _ = handle.disconnect(Disconnect::ByApplication, "", "en").await;
                    return ReadyOutcome::Retry;
                }
                _ => {}
            }
            continue;
        };

        let step = {
            let flush_at = deadline;
            tokio::select! {
                cmd = cmd_rx.recv() => ReadyStep::Cmd(cmd),
                msg = channel.wait() => ReadyStep::Msg(msg),
                _ = async {
                    match flush_at {
                        Some(at) => tokio::time::sleep_until(at).await,
                        None => std::future::pending().await,
                    }
                } => ReadyStep::Flush,
            }
        };

        match step {
            ReadyStep::Flush => {
                shared.flush_data(&mut batch).await;
                deadline = None;
                shell = Some(channel);
            }
            ReadyStep::Cmd(None) | ReadyStep::Cmd(Some(Command::Dispose)) => {
                let _ = channel.close().await;
                return ReadyOutcome::Exit;
            }
            ReadyStep::Cmd(Some(Command::Write(bytes))) => {
                if channel.data(&bytes[..]).await.is_err() {
                    shared.flush_data(&mut batch).await;
                    return ReadyOutcome::Disconnected("network");
                }
                shell = Some(channel);
            }
            ReadyStep::Cmd(Some(Command::Resize { cols, rows })) => {
                let _ = channel.window_change(cols, rows, 0, 0).await;
                shell = Some(channel);
            }
            ReadyStep::Cmd(Some(Command::OpenShell { cols, rows })) => {
                let _ = channel.close().await;
                match open_shell_channel(&handle, cols, rows).await {
                    Ok(channel) => shell = Some(channel),
                    Err(error) => return ReadyOutcome::Failed(format!("{error:#}")),
                }
            }
            ReadyStep::Cmd(Some(Command::Disconnect)) => {
                shared
                    .emit_state(SessionStateKind::Disconnected, Some("user"))
                    .await;
                let _ = channel.close().await;
                let _ = handle.disconnect(Disconnect::ByApplication, "", "en").await;
                return ReadyOutcome::Disconnected("user");
            }
            ReadyStep::Cmd(Some(Command::Reconnect)) => {
                let _ = channel.close().await;
                let _ = handle.disconnect(Disconnect::ByApplication, "", "en").await;
                return ReadyOutcome::Retry;
            }
            ReadyStep::Cmd(Some(_)) => shell = Some(channel),
            ReadyStep::Msg(Some(ChannelMsg::Data { data })) => {
                framer.push(&data, &mut batch);
                if deadline.is_none() {
                    deadline = Some(Instant::now() + FRAME_WINDOW);
                }
                shell = Some(channel);
            }
            ReadyStep::Msg(Some(ChannelMsg::ExtendedData { data, .. })) => {
                // stderr 一并当终端输出（与桌面端桥一致）。
                framer.push(&data, &mut batch);
                if deadline.is_none() {
                    deadline = Some(Instant::now() + FRAME_WINDOW);
                }
                shell = Some(channel);
            }
            ReadyStep::Msg(Some(ChannelMsg::ExitStatus { exit_status })) => {
                shared.flush_data(&mut batch).await;
                shared
                    .emit(SessionEvent::Exit {
                        code: Some(exit_status as i32),
                    })
                    .await;
                return ReadyOutcome::Disconnected("exit");
            }
            ReadyStep::Msg(Some(ChannelMsg::ExitSignal { .. })) => {
                shared.flush_data(&mut batch).await;
                shared.emit(SessionEvent::Exit { code: None }).await;
                return ReadyOutcome::Disconnected("exit");
            }
            ReadyStep::Msg(Some(ChannelMsg::Close)) | ReadyStep::Msg(None) => {
                shared.flush_data(&mut batch).await;
                return ReadyOutcome::Disconnected("closed");
            }
            ReadyStep::Msg(Some(_)) => shell = Some(channel),
        }
    }
}

// ── russh Handler：TOFU 与断线感知 ────────────────────────────

pub struct EngineHandler {
    shared: Arc<Shared>,
    hostname: String,
    port: u16,
    trust_slot: Arc<Mutex<Option<oneshot::Sender<bool>>>>,
}

impl Handler for EngineHandler {
    type Error = russh::Error;

    async fn check_server_key(
        &mut self,
        server_public_key: &PublicKeyOrCertificate,
    ) -> Result<bool, Self::Error> {
        let public_key = server_public_key.public_key();
        let fingerprint = public_key.fingerprint(HashAlg::Sha256).to_string();
        let key_type = public_key.algorithm().as_str().to_owned();
        let port = self.port as i64;

        let record = store::trust_get(&self.hostname, port).await.ok().flatten();
        match record {
            Some(record) if record.fingerprint == fingerprint => {
                // 信任匹配：静默通过，刷新 last_seen（§6.4）。
                let _ = store::trust_touch(&self.hostname, port).await;
                Ok(true)
            }
            other => {
                let status = if other.is_some() {
                    HostKeyStatusKind::Changed
                } else {
                    HostKeyStatusKind::Unknown
                };
                self.shared
                    .emit_state(SessionStateKind::Hostkey, None)
                    .await;
                self.shared
                    .emit(SessionEvent::HostKey {
                        status,
                        key_type: key_type.clone(),
                        fingerprint_sha256: fingerprint.clone(),
                    })
                    .await;
                let (tx, rx) = oneshot::channel();
                *self.trust_slot.lock().unwrap() = Some(tx);
                let trust = rx.await.unwrap_or(false);
                if !trust {
                    return Ok(false);
                }
                let _ = store::trust_record(&self.hostname, port, &key_type, &fingerprint).await;
                Ok(true)
            }
        }
    }

    async fn disconnected(
        &mut self,
        _reason: DisconnectReason<Self::Error>,
    ) -> Result<(), Self::Error> {
        self.shared
            .emit_state(SessionStateKind::Disconnected, Some("network"))
            .await;
        Ok(())
    }
}
