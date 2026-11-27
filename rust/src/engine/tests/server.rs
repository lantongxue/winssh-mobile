//! 进程内 SSH/SFTP 测试服务器：russh server + russh-sftp server Handler。
//! 认证方式可配（password/publickey/keyboard-interactive）、shell 回显、
//! SFTP  rooted 于临时目录；仅供协议集成测试，不进生产二进制。

use std::borrow::Cow;
use std::collections::HashMap;
use std::net::SocketAddr;
use std::path::{Path, PathBuf};
use std::sync::Arc;
use std::time::Duration;

use russh::keys::{Algorithm, HashAlg, PrivateKey, PublicKey};
use russh::server::{Auth, ChannelOpenHandle, Msg, Response, Session as ServerSession};
use russh::{Channel, ChannelId, MethodKind, MethodSet, Pty};
use russh_sftp::protocol::{
    Attrs, Data, File, FileAttributes, Handle, Name, OpenFlags, Status, StatusCode, Version,
};

#[derive(Clone)]
pub struct ServerOpts {
    pub password: Option<String>,
    pub pubkey: Option<PublicKey>,
    pub ki_answer: Option<String>,
    pub methods: MethodSet,
    pub sftp_root: Option<PathBuf>,
    /// 每次 SFTP read 前的人为延迟（并行闸门/取消测试用）。
    pub read_delay: Option<Duration>,
}

impl Default for ServerOpts {
    fn default() -> Self {
        Self {
            password: Some("secret".into()),
            pubkey: None,
            ki_answer: None,
            methods: MethodSet::from(&[MethodKind::Password][..]),
            sftp_root: None,
            read_delay: None,
        }
    }
}

pub struct TestServer {
    pub addr: SocketAddr,
    pub host_key: PrivateKey,
}

impl TestServer {
    pub async fn start(opts: ServerOpts) -> Self {
        Self::start_on(opts, 0).await
    }

    /// 固定端口启动（M0 走查夹具 m0_sshd 用；0 为随机端口）。
    pub async fn start_on(opts: ServerOpts, port: u16) -> Self {
        let host_key = PrivateKey::random(&mut rand::rng(), Algorithm::Ed25519).unwrap();
        let config = Arc::new(russh::server::Config {
            auth_rejection_time: Duration::from_millis(1),
            auth_rejection_time_initial: Some(Duration::ZERO),
            keys: vec![host_key.clone()],
            methods: opts.methods.clone(),
            ..Default::default()
        });
        let listener = tokio::net::TcpListener::bind(("127.0.0.1", port))
            .await
            .unwrap();
        let addr = listener.local_addr().unwrap();
        tokio::spawn(async move {
            loop {
                let Ok((stream, _)) = listener.accept().await else {
                    break;
                };
                let config = config.clone();
                let opts = opts.clone();
                tokio::spawn(async move {
                    let handler = SshHandler {
                        opts,
                        channels: Arc::new(tokio::sync::Mutex::new(HashMap::new())),
                        shells: std::collections::HashSet::new(),
                    };
                    if let Ok(running) = russh::server::run_stream(config, stream, handler).await {
                        // 会话在内部任务里跑；这里挂住句柄保活，测试结束随 runtime 收掉。
                        let _handle = running.handle();
                        std::future::pending::<()>().await;
                    }
                });
            }
        });
        Self { addr, host_key }
    }

    pub fn port(&self) -> u16 {
        self.addr.port()
    }

    pub fn fingerprint(&self) -> String {
        self.host_key
            .public_key()
            .fingerprint(HashAlg::Sha256)
            .to_string()
    }
}

struct SshHandler {
    opts: ServerOpts,
    channels: Arc<tokio::sync::Mutex<HashMap<ChannelId, Channel<Msg>>>>,
    /// 只回显 shell 通道：russh 对子系统通道同样会调 handler.data，
    /// 若一并回显会把 SFTP 协议字节喂回客户端 reader（致命）。
    shells: std::collections::HashSet<ChannelId>,
}

impl SshHandler {
    fn reject(&self) -> Auth {
        Auth::Reject {
            proceed_with_methods: Some(self.opts.methods.clone()),
            partial_success: false,
        }
    }
}

impl russh::server::Handler for SshHandler {
    type Error = anyhow::Error;

    async fn auth_none(&mut self, _user: &str) -> Result<Auth, Self::Error> {
        Ok(self.reject())
    }

    async fn auth_password(&mut self, _user: &str, password: &str) -> Result<Auth, Self::Error> {
        if self.opts.password.as_deref() == Some(password) {
            Ok(Auth::Accept)
        } else {
            Ok(self.reject())
        }
    }

    async fn auth_publickey(
        &mut self,
        _user: &str,
        key: russh::server::VerifiedPublicKey<'_>,
    ) -> Result<Auth, Self::Error> {
        if self.opts.pubkey.as_ref() == Some(key.public_key) {
            Ok(Auth::Accept)
        } else {
            Ok(self.reject())
        }
    }

    async fn auth_keyboard_interactive<'a>(
        &'a mut self,
        _user: &str,
        _submethods: &str,
        response: Option<Response<'a>>,
    ) -> Result<Auth, Self::Error> {
        match response {
            None => Ok(Auth::Partial {
                name: Cow::Borrowed("OTP"),
                instructions: Cow::Borrowed("Enter the code"),
                prompts: Cow::Owned(vec![(Cow::Borrowed("Code: "), false)]),
            }),
            Some(mut resp) => {
                let answer = resp
                    .next()
                    .map(|b| String::from_utf8_lossy(&b).into_owned())
                    .unwrap_or_default();
                if self.opts.ki_answer.as_deref() == Some(answer.as_str()) {
                    Ok(Auth::Accept)
                } else {
                    Ok(self.reject())
                }
            }
        }
    }

    async fn channel_open_session(
        &mut self,
        channel: Channel<Msg>,
        reply: ChannelOpenHandle,
        _session: &mut ServerSession,
    ) -> Result<(), Self::Error> {
        self.channels.lock().await.insert(channel.id(), channel);
        reply.accept().await;
        Ok(())
    }

    async fn pty_request(
        &mut self,
        channel: ChannelId,
        _term: &str,
        _w: u32,
        _h: u32,
        _pw: u32,
        _ph: u32,
        _modes: &[(Pty, u32)],
        session: &mut ServerSession,
    ) -> Result<(), Self::Error> {
        session.channel_success(channel)?;
        Ok(())
    }

    async fn shell_request(
        &mut self,
        channel: ChannelId,
        session: &mut ServerSession,
    ) -> Result<(), Self::Error> {
        self.shells.insert(channel);
        session.channel_success(channel)?;
        session.data(channel, b"welcome\n".to_vec())?;
        Ok(())
    }

    async fn data(
        &mut self,
        channel: ChannelId,
        data: &[u8],
        session: &mut ServerSession,
    ) -> Result<(), Self::Error> {
        if !self.shells.contains(&channel) {
            return Ok(());
        }
        if data == b"exit\n" {
            session.exit_status_request(channel, 0)?;
            session.close(channel)?;
            return Ok(());
        }
        // 回显：终端数据面测试。
        session.data(channel, data.to_vec())?;
        Ok(())
    }

    async fn subsystem_request(
        &mut self,
        channel_id: ChannelId,
        name: &str,
        session: &mut ServerSession,
    ) -> Result<(), Self::Error> {
        if name == "sftp" && self.opts.sftp_root.is_some() {
            let channel = self.channels.lock().await.remove(&channel_id).unwrap();
            session.channel_success(channel_id)?;
            let handler = FsHandler::new(
                self.opts.sftp_root.clone().unwrap(),
                self.opts.read_delay,
            );
            russh_sftp::server::run(channel.into_stream(), handler).await;
        } else {
            session.channel_failure(channel_id)?;
        }
        Ok(())
    }
}

// ── SFTP 文件系统 Handler（root  jail 于临时目录）─────────────

struct FsHandler {
    root: PathBuf,
    files: HashMap<String, std::fs::File>,
    dirs: HashMap<String, std::vec::IntoIter<File>>,
    next_handle: u64,
    read_delay: Option<Duration>,
}

impl FsHandler {
    fn new(root: PathBuf, read_delay: Option<Duration>) -> Self {
        // macOS 临时目录 /var → /private/var：root 先规范化，
        // 客户端 realpath 回来的绝对路径才能正确 starts_with。
        let root = std::fs::canonicalize(&root).unwrap_or(root);
        Self {
            root,
            files: HashMap::new(),
            dirs: HashMap::new(),
            next_handle: 0,
            read_delay,
        }
    }

    fn handle_id(&mut self) -> String {
        self.next_handle += 1;
        format!("h{}", self.next_handle)
    }

    /// 绝对路径若不在 root 下则按相对 root 解释（客户端 realpath 口径）。
    fn resolve(&self, path: &str) -> PathBuf {
        let p = Path::new(path);
        if p.is_absolute() && p.starts_with(&self.root) {
            p.to_path_buf()
        } else {
            self.root.join(path.trim_start_matches('/'))
        }
    }

    fn attrs(meta: &std::fs::Metadata) -> FileAttributes {
        use std::os::unix::fs::MetadataExt;
        FileAttributes {
            size: Some(meta.len()),
            uid: Some(meta.uid()),
            user: None,
            gid: Some(meta.gid()),
            group: None,
            permissions: Some(meta.mode()),
            atime: Some(meta.atime() as u32),
            mtime: Some(meta.mtime() as u32),
        }
    }

    fn err_code(e: &std::io::Error) -> StatusCode {
        match e.kind() {
            std::io::ErrorKind::NotFound => StatusCode::NoSuchFile,
            std::io::ErrorKind::PermissionDenied => StatusCode::PermissionDenied,
            _ => StatusCode::Failure,
        }
    }

    fn ok(id: u32) -> Status {
        Status {
            id,
            status_code: StatusCode::Ok,
            error_message: "Ok".into(),
            language_tag: "en".into(),
        }
    }
}

impl russh_sftp::server::Handler for FsHandler {
    type Error = StatusCode;

    fn unimplemented(&self) -> Self::Error {
        StatusCode::OpUnsupported
    }

    async fn init(
        &mut self,
        _version: u32,
        _extensions: HashMap<String, String>,
    ) -> Result<Version, Self::Error> {
        Ok(Version::new())
    }

    async fn open(
        &mut self,
        id: u32,
        filename: String,
        pflags: OpenFlags,
        _attrs: FileAttributes,
    ) -> Result<Handle, Self::Error> {
        let path = self.resolve(&filename);
        let file = std::fs::OpenOptions::from(pflags)
            .open(&path)
            .map_err(|e| Self::err_code(&e))?;
        let handle = self.handle_id();
        self.files.insert(handle.clone(), file);
        Ok(Handle { id, handle })
    }

    async fn close(&mut self, id: u32, handle: String) -> Result<Status, Self::Error> {
        self.files.remove(&handle);
        self.dirs.remove(&handle);
        Ok(Self::ok(id))
    }

    async fn read(
        &mut self,
        id: u32,
        handle: String,
        offset: u64,
        len: u32,
    ) -> Result<Data, Self::Error> {
        use std::io::{Read, Seek, SeekFrom};
        if let Some(delay) = self.read_delay {
            tokio::time::sleep(delay).await;
        }
        let file = self.files.get_mut(&handle).ok_or(StatusCode::Failure)?;
        file.seek(SeekFrom::Start(offset))
            .map_err(|e| Self::err_code(&e))?;
        let mut buf = vec![0u8; len as usize];
        let n = file.read(&mut buf).map_err(|e| Self::err_code(&e))?;
        if n == 0 {
            return Err(StatusCode::Eof);
        }
        buf.truncate(n);
        Ok(Data { id, data: buf })
    }

    async fn write(
        &mut self,
        id: u32,
        handle: String,
        offset: u64,
        data: Vec<u8>,
    ) -> Result<Status, Self::Error> {
        use std::io::{Seek, SeekFrom, Write};
        let file = self.files.get_mut(&handle).ok_or(StatusCode::Failure)?;
        file.seek(SeekFrom::Start(offset))
            .map_err(|e| Self::err_code(&e))?;
        file.write_all(&data).map_err(|e| Self::err_code(&e))?;
        Ok(Self::ok(id))
    }

    async fn lstat(&mut self, id: u32, path: String) -> Result<Attrs, Self::Error> {
        let meta = std::fs::symlink_metadata(self.resolve(&path))
            .map_err(|e| Self::err_code(&e))?;
        Ok(Attrs {
            id,
            attrs: Self::attrs(&meta),
        })
    }

    async fn stat(&mut self, id: u32, path: String) -> Result<Attrs, Self::Error> {
        let meta =
            std::fs::metadata(self.resolve(&path)).map_err(|e| Self::err_code(&e))?;
        Ok(Attrs {
            id,
            attrs: Self::attrs(&meta),
        })
    }

    async fn fstat(&mut self, id: u32, handle: String) -> Result<Attrs, Self::Error> {
        let file = self.files.get(&handle).ok_or(StatusCode::Failure)?;
        let meta = file.metadata().map_err(|e| Self::err_code(&e))?;
        Ok(Attrs {
            id,
            attrs: Self::attrs(&meta),
        })
    }

    async fn setstat(
        &mut self,
        id: u32,
        path: String,
        attrs: FileAttributes,
    ) -> Result<Status, Self::Error> {
        if let Some(perms) = attrs.permissions {
            use std::os::unix::fs::PermissionsExt;
            std::fs::set_permissions(
                self.resolve(&path),
                std::fs::Permissions::from_mode(perms & 0o7777),
            )
            .map_err(|e| Self::err_code(&e))?;
        }
        Ok(Self::ok(id))
    }

    async fn opendir(&mut self, id: u32, path: String) -> Result<Handle, Self::Error> {
        let dir = std::fs::read_dir(self.resolve(&path)).map_err(|e| Self::err_code(&e))?;
        let mut files = Vec::new();
        for entry in dir {
            let entry = entry.map_err(|e| Self::err_code(&e))?;
            let meta = entry.metadata().map_err(|e| Self::err_code(&e))?;
            files.push(File::new(
                entry.file_name().to_string_lossy().into_owned(),
                Self::attrs(&meta),
            ));
        }
        let handle = self.handle_id();
        self.dirs.insert(handle.clone(), files.into_iter());
        Ok(Handle { id, handle })
    }

    async fn readdir(&mut self, id: u32, handle: String) -> Result<Name, Self::Error> {
        let iter = self.dirs.get_mut(&handle).ok_or(StatusCode::Failure)?;
        let batch: Vec<File> = iter.by_ref().take(64).collect();
        if batch.is_empty() {
            return Err(StatusCode::Eof);
        }
        Ok(Name { id, files: batch })
    }

    async fn remove(&mut self, id: u32, filename: String) -> Result<Status, Self::Error> {
        std::fs::remove_file(self.resolve(&filename)).map_err(|e| Self::err_code(&e))?;
        Ok(Self::ok(id))
    }

    async fn mkdir(
        &mut self,
        id: u32,
        path: String,
        _attrs: FileAttributes,
    ) -> Result<Status, Self::Error> {
        std::fs::create_dir(self.resolve(&path)).map_err(|e| Self::err_code(&e))?;
        Ok(Self::ok(id))
    }

    async fn rmdir(&mut self, id: u32, path: String) -> Result<Status, Self::Error> {
        std::fs::remove_dir(self.resolve(&path)).map_err(|e| Self::err_code(&e))?;
        Ok(Self::ok(id))
    }

    async fn realpath(&mut self, id: u32, path: String) -> Result<Name, Self::Error> {
        let resolved = self.resolve(&path);
        let canonical = std::fs::canonicalize(&resolved).unwrap_or(resolved);
        Ok(Name {
            id,
            files: vec![File::dummy(canonical.to_string_lossy().into_owned())],
        })
    }

    async fn rename(
        &mut self,
        id: u32,
        oldpath: String,
        newpath: String,
    ) -> Result<Status, Self::Error> {
        std::fs::rename(self.resolve(&oldpath), self.resolve(&newpath))
            .map_err(|e| Self::err_code(&e))?;
        Ok(Self::ok(id))
    }

    async fn readlink(&mut self, id: u32, path: String) -> Result<Name, Self::Error> {
        let target =
            std::fs::read_link(self.resolve(&path)).map_err(|e| Self::err_code(&e))?;
        Ok(Name {
            id,
            files: vec![File::dummy(target.to_string_lossy().into_owned())],
        })
    }
}