//! 测试用回环 WebDAV 服务器（内存文件系统，挂载 `/dav`，Basic 认证）。
//! 形状照桌面端 `winssh-webdav/src/tests/webdav/fake_server.rs` 适配：
//! 挂载点外 405、无凭据 401、MKCOL/PUT 父不在 409、已存在 405。
//! 够把备份落点的路径折算与四动作对着「真发出去的请求」验一遍。

use std::collections::BTreeMap;
use std::net::SocketAddr;
use std::sync::{Arc, Mutex};

use base64::Engine as _;
use tokio::io::{AsyncReadExt, AsyncWriteExt};
use tokio::net::{TcpListener, TcpStream};

use crate::engine::webdav::{normalize, percent_decode, request_path};

pub const USER: &str = "alice";
pub const PASSWORD: &str = "s3cret";
pub const MOUNT: &str = "/dav";

#[derive(Clone)]
enum Node {
    Dir,
    File(Vec<u8>),
}

pub struct FakeServer {
    pub addr: SocketAddr,
    fs: Arc<Mutex<BTreeMap<String, Node>>>,
}

impl FakeServer {
    /// 起一台，监听 127.0.0.1 随机端口（跑在调用方的 tokio runtime 上）。
    pub async fn start() -> Self {
        let fs = Arc::new(Mutex::new(BTreeMap::from([("/".to_string(), Node::Dir)])));
        let listener = TcpListener::bind("127.0.0.1:0").await.expect("绑定回环端口");
        let addr = listener.local_addr().unwrap();
        let shared = fs.clone();
        tokio::spawn(async move {
            loop {
                let Ok((stream, _)) = listener.accept().await else {
                    return;
                };
                let fs = shared.clone();
                tokio::spawn(async move {
                    let _ = serve(stream, fs).await;
                });
            }
        });
        Self { addr, fs }
    }

    pub fn endpoint(&self) -> String {
        format!("http://{}{}", self.addr, MOUNT)
    }

    pub fn file(&self, path: &str) -> Option<Vec<u8>> {
        match self.fs.lock().unwrap().get(path) {
            Some(Node::File(bytes)) => Some(bytes.clone()),
            _ => None,
        }
    }

    pub fn is_dir(&self, path: &str) -> bool {
        matches!(self.fs.lock().unwrap().get(path), Some(Node::Dir))
    }

    /// 测试直接塞一个文件（保留策略夹具用）。
    pub fn put_file(&self, path: &str, bytes: &[u8]) {
        self.fs
            .lock()
            .unwrap()
            .insert(path.to_string(), Node::File(bytes.to_vec()));
    }

    pub fn names(&self) -> Vec<String> {
        self.fs.lock().unwrap().keys().cloned().collect()
    }
}

/// 路径父目录（`/a/b` → `/a`，`/a` → `/`）。
fn parent(path: &str) -> String {
    let normalized = normalize(path);
    match normalized.rsplit_once('/') {
        Some(("", _)) | None => "/".to_string(),
        Some((parent, _)) => parent.to_string(),
    }
}

struct Request {
    method: String,
    path: String,
    headers: Vec<(String, String)>,
    body: Vec<u8>,
}

impl Request {
    fn header(&self, name: &str) -> Option<&str> {
        self.headers
            .iter()
            .find(|(key, _)| key.eq_ignore_ascii_case(name))
            .map(|(_, value)| value.as_str())
    }
}

async fn serve(mut stream: TcpStream, fs: Arc<Mutex<BTreeMap<String, Node>>>) -> std::io::Result<()> {
    let mut buffer = Vec::new();
    loop {
        let Some(request) = read_request(&mut stream, &mut buffer).await? else {
            return Ok(());
        };
        let (status, headers, body) = handle(&request, &fs);
        let mut head = format!("HTTP/1.1 {status}\r\nContent-Length: {}\r\n", body.len());
        for (key, value) in headers {
            head.push_str(&format!("{key}: {value}\r\n"));
        }
        head.push_str("\r\n");
        stream.write_all(head.as_bytes()).await?;
        stream.write_all(&body).await?;
    }
}

async fn read_request(stream: &mut TcpStream, buffer: &mut Vec<u8>) -> std::io::Result<Option<Request>> {
    let header_end = loop {
        if let Some(index) = find(buffer, b"\r\n\r\n") {
            break index;
        }
        let mut chunk = [0u8; 8192];
        let read = stream.read(&mut chunk).await?;
        if read == 0 {
            return Ok(None);
        }
        buffer.extend_from_slice(&chunk[..read]);
    };
    let head = String::from_utf8_lossy(&buffer[..header_end]).to_string();
    buffer.drain(..header_end + 4);
    let mut lines = head.split("\r\n");
    let mut first = lines.next().unwrap_or_default().split_whitespace();
    let method = first.next().unwrap_or_default().to_string();
    let path = first.next().unwrap_or_default().to_string();
    let headers: Vec<(String, String)> = lines
        .filter_map(|line| line.split_once(':'))
        .map(|(key, value)| (key.trim().to_string(), value.trim().to_string()))
        .collect();
    let length: usize = headers
        .iter()
        .find(|(k, _)| k.eq_ignore_ascii_case("content-length"))
        .and_then(|(_, v)| v.parse().ok())
        .unwrap_or(0);
    while buffer.len() < length {
        fill(stream, buffer).await?;
    }
    let body = buffer.drain(..length).collect();
    Ok(Some(Request { method, path, headers, body }))
}

async fn fill(stream: &mut TcpStream, buffer: &mut Vec<u8>) -> std::io::Result<()> {
    let mut chunk = [0u8; 8192];
    let read = stream.read(&mut chunk).await?;
    if read == 0 {
        return Err(std::io::ErrorKind::UnexpectedEof.into());
    }
    buffer.extend_from_slice(&chunk[..read]);
    Ok(())
}

fn find(haystack: &[u8], needle: &[u8]) -> Option<usize> {
    haystack.windows(needle.len()).position(|window| window == needle)
}

type Response = (&'static str, Vec<(String, String)>, Vec<u8>);

fn plain(status: &'static str) -> Response {
    (status, Vec::new(), Vec::new())
}

fn handle(request: &Request, fs: &Arc<Mutex<BTreeMap<String, Node>>>) -> Response {
    let decoded = percent_decode(&request.path);
    let raw = decoded.split('?').next().unwrap_or_default();
    let Some(inside) = strip_mount(raw) else {
        return plain("405 Method Not Allowed");
    };

    let expected = format!(
        "Basic {}",
        base64::engine::general_purpose::STANDARD.encode(format!("{USER}:{PASSWORD}"))
    );
    if request.header("authorization") != Some(expected.as_str()) {
        return (
            "401 Unauthorized",
            vec![("WWW-Authenticate".into(), "Basic realm=\"fake\"".into())],
            Vec::new(),
        );
    }

    let mut fs = fs.lock().unwrap();
    let parent_is_dir = |fs: &BTreeMap<String, Node>, path: &str| {
        matches!(fs.get(&parent(path)), Some(Node::Dir))
    };
    match request.method.as_str() {
        "PROPFIND" => {
            let Some(node) = fs.get(&inside).cloned() else {
                return plain("404 Not Found");
            };
            let depth_one = request.header("depth") == Some("1");
            let mut body = String::from(
                r#"<?xml version="1.0" encoding="utf-8"?><D:multistatus xmlns:D="DAV:">"#,
            );
            body.push_str(&propfind_entry(&inside, &node));
            if depth_one && matches!(node, Node::Dir) {
                for (path, child) in fs.iter() {
                    if path != &inside && parent(path) == inside {
                        body.push_str(&propfind_entry(path, child));
                    }
                }
            }
            body.push_str("</D:multistatus>");
            ("207 Multi-Status", Vec::new(), body.into_bytes())
        }
        "GET" => match fs.get(&inside) {
            Some(Node::File(bytes)) => ("200 OK", Vec::new(), bytes.clone()),
            Some(Node::Dir) => plain("405 Method Not Allowed"),
            None => plain("404 Not Found"),
        },
        "PUT" => {
            if !parent_is_dir(&fs, &inside) {
                return plain("409 Conflict");
            }
            fs.insert(inside, Node::File(request.body.clone()));
            plain("201 Created")
        }
        "MKCOL" => {
            if fs.contains_key(&inside) {
                return plain("405 Method Not Allowed");
            }
            if !parent_is_dir(&fs, &inside) {
                return plain("409 Conflict");
            }
            fs.insert(inside, Node::Dir);
            plain("201 Created")
        }
        "DELETE" => {
            if !fs.contains_key(&inside) {
                return plain("404 Not Found");
            }
            let prefix = format!("{}/", inside.trim_end_matches('/'));
            fs.retain(|path, _| path != &inside && !path.starts_with(&prefix));
            plain("204 No Content")
        }
        _ => plain("405 Method Not Allowed"),
    }
}

/// `/dav/a/b` → `/a/b`，`/dav` 与 `/dav/` → `/`；挂载点之外是 `None`。
fn strip_mount(raw: &str) -> Option<String> {
    let normalized = normalize(raw);
    let rest = normalized.strip_prefix(MOUNT)?;
    match rest {
        "" => Some("/".to_string()),
        rest if rest.starts_with('/') => Some(rest.to_string()),
        _ => None,
    }
}

fn propfind_entry(path: &str, node: &Node) -> String {
    let encoded = request_path(MOUNT, path);
    let href = match node {
        Node::Dir => format!("/{encoded}/"),
        Node::File(_) => format!("/{encoded}"),
    };
    let prop = match node {
        Node::Dir => "<D:resourcetype><D:collection/></D:resourcetype>".to_string(),
        Node::File(bytes) => format!(
            "<D:resourcetype/><D:getcontentlength>{}</D:getcontentlength>\
             <D:getlastmodified>Tue, 13 Oct 2026 08:00:00 GMT</D:getlastmodified>",
            bytes.len()
        ),
    };
    format!(
        "<D:response><D:href>{href}</D:href><D:propstat><D:prop>{prop}</D:prop>\
         <D:status>HTTP/1.1 200 OK</D:status></D:propstat></D:response>"
    )
}
