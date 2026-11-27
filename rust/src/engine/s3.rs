//! S3 备份落点的 rust-s3 接线（design §6.5 P1）。
//!
//! ── 复用预案（R3）──────────────────────────────────────────────
//! 桌面端 `winssh-s3/src/client.rs` 的备份子集逐字适配（2026-11-27 核实）：
//! 端点/Region/密钥/寻址风格怎么折成 rust-s3 的 `Region::Custom` /
//! `Credentials` / 路径风格，错误 XML 怎么抽 `<Code>`/`<Message>` 说成人话。
//! 上游经 winssh-domain → gpui_kit 依赖桌面 GUI，不可整包 path 复用；
//! 上游变更时本段逐字同步。rust-s3 钉与桌面 workspace 同版本同特性
//! （=0.38.0，with-tokio + fail-on-err，见 Cargo.toml）。

use ::s3::creds::Credentials;
use ::s3::{Bucket, Region};
use anyhow::{Context as _, Result};

pub use ::s3::error::S3Error;

use crate::engine::backup_config::{S3Addressing, infer_region};

/// 一台 S3 端点的连接参数（桌面端 S3ConnParams 同款）。
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct S3ConnParams {
    /// 端点地址，去掉了首尾空白与收尾的 `/`。可以不带 scheme。
    pub endpoint: String,
    pub access_key: String,
    pub secret_key: String,
    /// 签名用的 Region，连接时定死。
    pub region: String,
    pub addressing: S3Addressing,
}

impl S3ConnParams {
    /// 把表单里的原样输入收拾成连接参数。端点留空（只有备份页允许）时
    /// 按 Region 落到 AWS 的地域端点 `s3.{region}.amazonaws.com`。
    pub fn new(
        endpoint: &str,
        access_key: &str,
        secret_key: &str,
        region: &str,
        addressing: S3Addressing,
    ) -> Self {
        let endpoint = endpoint.trim().trim_end_matches('/');
        let region = resolve_region(region, endpoint);
        let endpoint = match endpoint.is_empty() {
            true => format!("https://s3.{region}.amazonaws.com"),
            false => endpoint.to_string(),
        };
        Self {
            endpoint,
            access_key: access_key.trim().to_string(),
            secret_key: secret_key.trim().to_string(),
            region,
            addressing,
        }
    }

    fn region(&self) -> Region {
        Region::Custom {
            region: self.region.clone(),
            endpoint: self.endpoint.clone(),
        }
    }

    /// 一对密钥都在才签名，缺一样就匿名直发。不走 `Credentials::new(None, ..)`：
    /// 那条路会去翻环境变量与 `~/.aws`（桌面端同款理由）。
    fn credentials(&self) -> Result<Credentials, S3Error> {
        match (self.access_key.as_str(), self.secret_key.as_str()) {
            ("", _) | (_, "") => Ok(Credentials::anonymous()?),
            (access, secret) => Ok(Credentials::new(
                Some(access),
                Some(secret),
                None,
                None,
                None,
            )?),
        }
    }

    /// 装一只指向 `name` 这个桶的客户端。不发请求。
    /// `Auto` 与 `Path` 都走路径风格，只有显式 VirtualHost 才把桶名放进域名。
    pub fn bucket(&self, name: &str) -> Result<Box<Bucket>> {
        let bucket = self
            .credentials()
            .and_then(|credentials| Bucket::new(name, self.region(), credentials))
            .context("构建 S3 存储客户端失败")?;
        Ok(match self.addressing {
            S3Addressing::VirtualHost => bucket,
            S3Addressing::Auto | S3Addressing::Path => bucket.with_path_style(),
        })
    }
}

/// 签名用的 Region：用户填了就用用户的；留空从端点推断；推断不出折回
/// `us-east-1`（桌面端 resolve_region 同款）。
pub fn resolve_region(region: &str, endpoint: &str) -> String {
    match region.trim() {
        "" => infer_region(endpoint).unwrap_or_else(|| "us-east-1".to_string()),
        region => region.to_string(),
    }
}

/// 这个错误是不是对端答了 404（对象 / 桶不存在）。
#[allow(dead_code)] // 上游同款 API（文件面板用）；备份子集保留口径，测试覆盖。
pub fn is_not_found(error: &S3Error) -> bool {
    matches!(error, S3Error::HttpFailWithBody(404, _))
}

/// 把 rust-s3 的错误说成一行给人看的话（桌面端 describe 逐字同款）：
/// 对端拒绝抽 `<Code>`/`<Message>`；其余把错误链接成一行。
pub fn describe(error: &S3Error) -> String {
    match error {
        S3Error::HttpFailWithBody(status, body) => describe_rejection(*status, body),
        other => chain(other),
    }
}

fn describe_rejection(status: u16, body: &str) -> String {
    match (xml_text(body, "Code"), xml_text(body, "Message")) {
        (Some(code), Some(message)) => format!("HTTP {status} {code}: {message}"),
        (Some(code), None) => format!("HTTP {status} {code}"),
        (None, Some(message)) => format!("HTTP {status}: {message}"),
        (None, None) if body.trim().is_empty() => format!("HTTP {status}"),
        (None, None) => format!("HTTP {status}: {}", snippet(body)),
    }
}

/// 取第一个 `<tag>…</tag>` 里的文本并还原那五个预定义实体。
fn xml_text(xml: &str, tag: &str) -> Option<String> {
    let open = format!("<{tag}>");
    let close = format!("</{tag}>");
    let start = xml.find(&open)? + open.len();
    let end = start + xml[start..].find(&close)?;
    let text = xml[start..end].trim();
    (!text.is_empty()).then(|| {
        text.replace("&lt;", "<")
            .replace("&gt;", ">")
            .replace("&quot;", "\"")
            .replace("&apos;", "'")
            .replace("&amp;", "&")
    })
}

/// 错误链连成一行（已经说过的那一截不再重复）。
fn chain(error: &dyn std::error::Error) -> String {
    let mut text = error.to_string();
    let mut source = error.source();
    while let Some(cause) = source {
        let cause_text = cause.to_string();
        if !text.contains(&cause_text) {
            text.push_str(": ");
            text.push_str(&cause_text);
        }
        source = cause.source();
    }
    text
}

/// 正文掐头去尾只留一小段。
fn snippet(body: &str) -> String {
    let trimmed = body.trim();
    match trimmed.chars().count() > 200 {
        true => trimmed.chars().take(200).collect::<String>() + "…",
        false => trimmed.to_string(),
    }
}
