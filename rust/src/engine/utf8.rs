//! 流式 UTF-8 组帧（§3.3 / §3.4）：跨包的多字节字符保留尾字节到下一批；
//! 非法字节 → U+FFFD。终端输出经此解码后才进合帧批处理与 backlog。

#[derive(Default)]
pub struct Utf8Framer {
    /// 上一批留下的不完整尾字节（合法 UTF-8 前缀，最长 3 字节）。
    pending: Vec<u8>,
}

impl Utf8Framer {
    pub fn new() -> Self {
        Self::default()
    }

    pub fn push(&mut self, bytes: &[u8], out: &mut String) {
        self.pending.extend_from_slice(bytes);
        loop {
            match std::str::from_utf8(&self.pending) {
                Ok(text) => {
                    out.push_str(text);
                    self.pending.clear();
                    return;
                }
                Err(error) => {
                    let valid = error.valid_up_to();
                    if valid > 0 {
                        // from_utf8 已保证这段合法。
                        out.push_str(std::str::from_utf8(&self.pending[..valid]).unwrap());
                        self.pending.drain(..valid);
                    }
                    match error.error_len() {
                        Some(len) => {
                            // 确定的非法序列：一个 U+FFFD 替代，继续解后面的。
                            out.push('\u{FFFD}');
                            self.pending.drain(..len);
                        }
                        None => {
                            // 不完整尾字节：合法前缀最长 3 字节，超出即非法。
                            if self.pending.len() > 3 {
                                out.push('\u{FFFD}');
                                self.pending.drain(..1);
                                continue;
                            }
                            return;
                        }
                    }
                }
            }
        }
    }
}

/// 256KB 输出环形缓冲（§3.4）：按字节裁剪，读回时跳过开头的 UTF-8 续字节。
pub struct Backlog {
    buf: std::collections::VecDeque<u8>,
    cap: usize,
}

impl Backlog {
    pub fn new(cap: usize) -> Self {
        Self {
            buf: std::collections::VecDeque::new(),
            cap,
        }
    }

    pub fn push(&mut self, text: &str) {
        self.buf.extend(text.as_bytes());
        while self.buf.len() > self.cap {
            self.buf.pop_front();
        }
    }

    pub fn text(&self) -> String {
        let bytes: Vec<u8> = self.buf.iter().copied().collect();
        // 裁剪可能落在多字节字符中间：跳过开头的续字节（10xxxxxx）。
        let start = bytes
            .iter()
            .position(|b| b & 0xC0 != 0x80)
            .unwrap_or(bytes.len());
        String::from_utf8_lossy(&bytes[start..]).into_owned()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn split_multibyte_across_packets() {
        let mut framer = Utf8Framer::new();
        let mut out = String::new();
        let text = "你好，世界".as_bytes();
        // 从中间切开（「你」= 3 字节）。
        framer.push(&text[..1], &mut out);
        assert_eq!(out, "");
        framer.push(&text[1..5], &mut out);
        framer.push(&text[5..], &mut out);
        assert_eq!(out, "你好，世界");
    }

    #[test]
    fn invalid_bytes_become_replacement() {
        let mut framer = Utf8Framer::new();
        let mut out = String::new();
        framer.push(b"a\xffb", &mut out);
        assert_eq!(out, "a\u{FFFD}b");
    }

    #[test]
    fn overlong_pending_is_rejected() {
        let mut framer = Utf8Framer::new();
        let mut out = String::new();
        // 0xF0 开头需要 3 个续字节；给 4 个续字节即非法。
        framer.push(&[0xF0, 0x90, 0x80, 0x80, 0x80], &mut out);
        assert!(out.contains('\u{FFFD}'));
    }

    #[test]
    fn backlog_caps_at_limit() {
        let mut backlog = Backlog::new(16);
        backlog.push("0123456789");
        backlog.push("abcdefghij");
        let text = backlog.text();
        assert!(text.len() <= 16);
        assert!(text.ends_with("abcdefghij"));
    }
}
