//! WebDAV 备份落点（design §6.5 P1）：reqwest 0.12 直发
//! PROPFIND / GET / PUT / DELETE / MKCOL，Basic 认证。
//!
//! ── 复用预案（R3）──────────────────────────────────────────────
//! wire 语义逐字对齐桌面端 `winssh-webdav/src/client.rs` + `store.rs` 的
//! 备份子集（2026-11-27 核实）：落点路径 `{端点路径}/{root}/{文件名}`、
//! 路径段编码集、href 折算、404 口径、20s 建连超时（不限正文时长）、
//! PROPFIND 请求体与 Depth 头。**不用 reqwest_dav**：它钉 reqwest 0.13
//! （rustls 走 aws-lc-rs + platform-verifier，Android 上前者有卡死报告、
//! 后者要 JNI 上下文，R11）；这里与 rust-s3 共用 reqwest 0.12（ring 后端）。
//! 路径折算函数（normalize / mount_of / request_path / panel_of_href）为
//! 桌面端逐字副本，上游变更时逐字同步。

use std::time::Duration;

use anyhow::{Context as _, Result, anyhow, bail};
use percent_encoding::{AsciiSet, NON_ALPHANUMERIC, utf8_percent_encode};
use reqwest::header::{AUTHORIZATION, CONTENT_TYPE, HeaderMap, HeaderValue};
use reqwest::{Client, Method, StatusCode};
use url::Url;

/// 建连的上限。不含正文传输 —— 大文件传多久都行（桌面端同款）。
const CONNECT_TIMEOUT: Duration = Duration::from_secs(20);

/// 路径段里要编码的字符：除了 RFC 3986 的 unreserved（字母数字与 `-._~`）
/// 一律编码（桌面端 PATH_SEGMENT 逐字同款）。
const PATH_SEGMENT: &AsciiSet = &NON_ALPHANUMERIC
    .remove(b'-')
    .remove(b'.')
    .remove(b'_')
    .remove(b'~');

/// PROPFIND 请求体（reqwest_dav list_raw 同款 allprop）。
const PROPFIND_BODY: &str = r#"<D:propfind xmlns:D="DAV:"><D:allprop/></D:propfind>"#;

// ── 逐字副本 开始（源：winssh-sftp/src/path.rs）──────────────────

/// 折叠 `.` / `..` / 重复斜杠；绝对路径保持绝对。
pub fn normalize(path: &str) -> String {
    if path.is_empty() {
        return String::new();
    }
    let absolute = path.starts_with('/');
    let mut parts: Vec<&str> = Vec::new();

    for segment in path.split('/') {
        match segment {
            "" | "." => {}
            ".." => match parts.last() {
                Some(last) if *last != ".." => {
                    parts.pop();
                }
                _ if !absolute => parts.push(".."),
                _ => {}
            },
            other => parts.push(other),
        }
    }

    let joined = parts.join("/");
    if absolute {
        format!("/{joined}")
    } else if joined.is_empty() {
        ".".to_owned()
    } else {
        joined
    }
}

/// 路径末段名（先去掉收尾斜杠）。
pub fn file_name(path: &str) -> &str {
    let trimmed = path.trim_end_matches('/');
    match trimmed.rsplit_once('/') {
        Some((_, name)) => name,
        None => trimmed,
    }
}

// ── 逐字副本 结束（path.rs）────────────────────────────────────

// ── 逐字副本 开始（源：winssh-webdav/src/client.rs 路径折算）──────

/// 挂载点：端点 URL 的路径部分，已解码、带前导 `/`、不带尾 `/`；
/// 端点就是站点根时为空串。`https://host/dav/` → `/dav`。
pub fn mount_of(url_path: &str) -> String {
    let normalized = normalize(&format!("/{}", percent_decode(url_path)));
    match normalized.as_str() {
        "/" => String::new(),
        _ => normalized,
    }
}

/// 面板路径 → 请求路径：拼上挂载点、逐段编码，不带前导 `/`。
/// `/dav` + `/备份/a b.txt` → `dav/%E5%A4%87%E4%BB%BD/a%20b.txt`。
pub fn request_path(mount: &str, panel: &str) -> String {
    let full = normalize(&format!("{mount}/{panel}"));
    full.split('/')
        .filter(|segment| !segment.is_empty())
        .map(percent_encode)
        .collect::<Vec<_>>()
        .join("/")
}

/// 服务器回的 href → 面板路径：解码、去掉 scheme 与主机、减掉挂载点、折叠。
/// 挂载点按整段减：`/dav` 不能把 `/dav2/x` 减成 `2/x`。
pub fn panel_of_href(mount: &str, href: &str) -> String {
    let href = href.trim();
    let raw_path = match href.find("://") {
        Some(scheme) => match href[scheme + 3..].find('/') {
            Some(index) => &href[scheme + 3 + index..],
            None => "/",
        },
        None => href,
    };
    let decoded = normalize(&format!("/{}", percent_decode(raw_path)));
    if mount.is_empty() {
        return decoded;
    }
    match decoded.strip_prefix(mount) {
        Some("") => "/".to_string(),
        Some(rest) if rest.starts_with('/') => rest.to_string(),
        _ => decoded,
    }
}

/// 百分号解码。解不动就原样返回（桌面端同款宽容）。
pub fn percent_decode(raw: &str) -> String {
    percent_encoding::percent_decode_str(raw)
        .decode_utf8()
        .map(|decoded| decoded.into_owned())
        .unwrap_or_else(|_| raw.to_string())
}

/// 百分号编码一个 URL 路径段（不含 `/`）。
pub fn percent_encode(segment: &str) -> String {
    utf8_percent_encode(segment, PATH_SEGMENT).to_string()
}

// ── 逐字副本 结束（路径折算）────────────────────────────────────

/// PROPFIND 回的一条（备份只关心名字 / 大小 / 是否目录）。
struct DavEntry {
    name: String,
    path: String,
    is_dir: bool,
    size: u64,
}

/// 备份落点：端点 + 一个根目录，四个动作都相对它。
/// 落点路径与桌面端逐字一致：`{端点路径}/{root}/{文件名}`。
#[derive(Clone)]
pub struct WebdavStore {
    agent: Client,
    /// `scheme://host[:port]`，不带路径。
    origin: String,
    /// 挂载点（端点 URL 的路径部分）。
    mount: String,
    /// 落点目录的面板路径（`/winssh_backups`；根目录为空时是 `/`）。
    dir: String,
    /// `Basic base64(user:pass)`（备份档只认 Basic，桌面端 store.rs 同款）。
    auth: String,
}

impl WebdavStore {
    /// 装出一个备份落点。不发请求。
    pub fn new(endpoint: &str, root: &str, username: &str, password: &str) -> Result<Self> {
        let mut endpoint = endpoint.trim().to_string();
        if endpoint.is_empty() {
            bail!("WebDAV 服务器地址不能为空");
        }
        if !endpoint.starts_with("http://") && !endpoint.starts_with("https://") {
            endpoint = format!("https://{endpoint}");
        }
        let url = Url::parse(&endpoint)
            .with_context(|| format!("WebDAV 服务器地址无效: {endpoint}"))?;
        let origin = format!("{}://{}", url.scheme(), host_authority(&url));
        // 不借系统代理（桌面端同款：要的是确定的连法）。
        let agent = Client::builder()
            .connect_timeout(CONNECT_TIMEOUT)
            .no_proxy()
            .build()
            .context("构建 WebDAV HTTP 客户端失败")?;
        let auth = format!(
            "Basic {}",
            base64::Engine::encode(
                &base64::engine::general_purpose::STANDARD,
                format!("{username}:{password}").as_bytes(),
            )
        );
        Ok(Self {
            agent,
            origin,
            mount: mount_of(url.path()),
            dir: normalize(&format!("/{}", root)),
            auth,
        })
    }

    /// 列出落点里直接那一层文件：`(文件名, 大小)`。落点还不存在就是空的
    /// （第一次备份时它本来就不在，那不是错误——桌面端同款）。
    pub async fn list(&self) -> Result<Vec<(String, u64)>> {
        let entries = match self.list_raw(&self.dir, "1").await {
            Ok(entries) => entries,
            Err(error) if is_not_found(&error) => return Ok(Vec::new()),
            Err(error) => return Err(error),
        };
        Ok(entries
            .into_iter()
            .filter(|entry| !entry.is_dir && entry.path != self.dir)
            .map(|entry| (entry.name, entry.size))
            .collect())
    }

    /// 写一个副本（同名覆盖）。PUT 不建父目录，先逐级建出落点目录。
    pub async fn write(&self, name: &str, payload: Vec<u8>) -> Result<()> {
        self.create_dir_all(&self.dir).await?;
        let target = self.target(name);
        let response = self
            .request(Method::PUT, &target, None, Some(payload), Some("application/octet-stream"))
            .await?;
        require_2xx(response.status(), "写入备份副本")?;
        Ok(())
    }

    /// 读回一个副本的全部字节。
    pub async fn read(&self, name: &str) -> Result<Vec<u8>> {
        let target = self.target(name);
        let response = self.request(Method::GET, &target, None, None, None).await?;
        require_2xx(response.status(), "读取备份副本")?;
        let bytes = response
            .bytes()
            .await
            .map_err(|e| anyhow!("读取备份副本正文失败: {e}"))?;
        Ok(bytes.to_vec())
    }

    /// 删一个副本。
    pub async fn delete(&self, name: &str) -> Result<()> {
        let target = self.target(name);
        let response = self.request(Method::DELETE, &target, None, None, None).await?;
        require_2xx(response.status(), "删除备份副本")?;
        Ok(())
    }

    /// 副本的落点路径：`{dir}/{name}`，词法折叠防 `..` 上爬（桌面端同款）。
    fn target(&self, name: &str) -> String {
        normalize(&format!("{}/{}", self.dir, name))
    }

    /// 存不存在：PROPFIND Depth 0。404 是 `Ok(false)`，真错误照旧冒泡。
    async fn exists(&self, panel: &str) -> Result<bool> {
        match self.list_raw(panel, "0").await {
            Ok(entries) => Ok(entries.iter().any(|e| e.path == normalize(&format!("/{panel}")))),
            Err(error) if is_not_found(&error) => Ok(false),
            Err(error) => Err(error),
        }
    }

    /// 逐级建目录，已经在的跳过（MKCOL 只建一级，父不在回 409）。
    async fn create_dir_all(&self, target: &str) -> Result<()> {
        let target = normalize(&format!("/{target}"));
        let mut current = String::new();
        for segment in target.split('/').filter(|segment| !segment.is_empty()) {
            current = format!("{current}/{segment}");
            if !self.exists(&current).await? {
                let response = self
                    .request(
                        Method::from_bytes(b"MKCOL").unwrap(),
                        &current,
                        None,
                        None,
                        None,
                    )
                    .await?;
                // 对着已存在的目录回 405：并发下别人刚建好，跳过即可。
                if response.status() != StatusCode::METHOD_NOT_ALLOWED {
                    require_2xx(response.status(), "创建备份目录")?;
                }
            }
        }
        Ok(())
    }

    /// PROPFIND 列目录（带尾斜杠：有的服务器对不带尾斜杠的集合先回 301）。
    async fn list_raw(&self, dir: &str, depth: &str) -> Result<Vec<DavEntry>> {
        let dir = normalize(&format!("/{dir}"));
        let mut target = request_path(&self.mount, &dir);
        if !target.ends_with('/') {
            target.push('/');
        }
        let url = format!("{}/{target}", self.origin);
        let response = self
            .agent
            .request(Method::from_bytes(b"PROPFIND").unwrap(), &url)
            .header(AUTHORIZATION, &self.auth)
            .header("Depth", depth)
            .header(CONTENT_TYPE, "application/xml")
            .body(PROPFIND_BODY)
            .send()
            .await
            .map_err(describe_reqwest)?;
        let status = response.status();
        if status == StatusCode::NOT_FOUND {
            return Err(not_found_error());
        }
        require_2xx(status, "列出备份目录")?;
        let xml = response
            .text()
            .await
            .map_err(|e| anyhow!("读取 PROPFIND 响应失败: {e}"))?;
        parse_multistatus(&xml, &self.mount)
    }

    /// 发一个请求（认证 / Depth / 正文照桌面端 wire 语义）。
    async fn request(
        &self,
        method: Method,
        panel: &str,
        depth: Option<&str>,
        body: Option<Vec<u8>>,
        content_type: Option<&str>,
    ) -> Result<reqwest::Response> {
        let url = format!("{}/{}", self.origin, request_path(&self.mount, panel));
        let mut headers = HeaderMap::new();
        headers.insert(AUTHORIZATION, HeaderValue::from_str(&self.auth)?);
        if let Some(depth) = depth {
            headers.insert("Depth", HeaderValue::from_str(depth)?);
        }
        if let Some(content_type) = content_type {
            headers.insert(CONTENT_TYPE, HeaderValue::from_str(content_type)?);
        }
        let mut request = self.agent.request(method, &url).headers(headers);
        if let Some(body) = body {
            request = request.body(body);
        }
        request.send().await.map_err(describe_reqwest)
    }
}

/// `scheme://host:port` 里的 `host:port` 那一段。
fn host_authority(url: &Url) -> String {
    match url.port() {
        Some(port) => format!("{}:{}", url.host_str().unwrap_or_default(), port),
        None => url.host_str().unwrap_or_default().to_string(),
    }
}

/// 207 multistatus 解析：每条 response 取 2xx propstat 里的 prop。
/// 不要求 getlastmodified 必须在（桌面端 entry_of 同款宽容：缺字段按空）。
fn parse_multistatus(xml: &str, mount: &str) -> Result<Vec<DavEntry>> {
    let doc = roxmltree::Document::parse(xml)
        .map_err(|e| anyhow!("解析 PROPFIND 响应失败: {e}"))?;
    let mut entries = Vec::new();
    for response in doc
        .root_element()
        .children()
        .filter(|n| n.has_tag_name("response"))
    {
        let Some(href) = response.children().find(|n| n.has_tag_name("href")) else {
            continue;
        };
        let path = panel_of_href(mount, href.text().unwrap_or_default());
        // 找一条 2xx 的 propstat。
        let prop = response
            .children()
            .filter(|n| n.has_tag_name("propstat"))
            .find(|propstat| {
                propstat
                    .children()
                    .find(|n| n.has_tag_name("status"))
                    .and_then(|s| s.text())
                    .is_some_and(|status| {
                        status
                            .split_whitespace()
                            .nth(1)
                            .is_some_and(|code| code.starts_with('2'))
                    })
            })
            .and_then(|propstat| propstat.children().find(|n| n.has_tag_name("prop")));
        let Some(prop) = prop else { continue };
        let is_dir = prop
            .children()
            .find(|n| n.has_tag_name("resourcetype"))
            .is_some_and(|rt| rt.children().any(|n| n.has_tag_name("collection")));
        let size = if is_dir {
            0
        } else {
            prop.children()
                .find(|n| n.has_tag_name("getcontentlength"))
                .and_then(|n| n.text())
                .and_then(|t| t.trim().parse::<i64>().ok())
                .unwrap_or(0)
                .max(0) as u64
        };
        let name = match path.as_str() {
            "/" => "/".to_string(),
            _ => file_name(&path).to_string(),
        };
        entries.push(DavEntry {
            name,
            path,
            is_dir,
            size,
        });
    }
    Ok(entries)
}

/// 404 的标记错误（list/exists 用它认「不存在」）。
fn not_found_error() -> anyhow::Error {
    anyhow!("HTTP 404")
}

fn is_not_found(error: &anyhow::Error) -> bool {
    error.to_string().starts_with("HTTP 404")
}

/// 非 2xx 说成一行人话（桌面端 describe_status 同口径）。
fn require_2xx(status: StatusCode, action: &str) -> Result<()> {
    if status.is_success() {
        return Ok(());
    }
    let code = status.as_u16();
    let detail = match code {
        401 => "认证失败（401）：请检查用户名与密码/应用授权码",
        403 => "没有权限（403）",
        404 => "路径不存在（404）",
        405 => "服务器不接受 WebDAV 方法（405）：请检查端点地址",
        409 => "路径冲突（409）：父目录不存在",
        412 => "前置条件失败（412）",
        507 => "服务器存储空间不足（507）",
        _ => "",
    };
    if detail.is_empty() {
        bail!("{action}失败：HTTP {code}");
    }
    bail!("{action}失败：{detail}");
}

/// reqwest 错误说成一行（超时 / 连不上分开说，桌面端 describe 同口径）。
fn describe_reqwest(error: reqwest::Error) -> anyhow::Error {
    if error.is_timeout() {
        anyhow!("连接超时：请检查服务器地址与网络")
    } else if error.is_connect() {
        anyhow!("无法连接服务器: {error}")
    } else {
        anyhow!("{error}")
    }
}
