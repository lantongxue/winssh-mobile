# 真实 sshd 集成测试夹具

`test/ssh_integration_test.dart` 依赖本目录的**公开测试夹具**，用于验证
dartssh2 协议层（TOFU / 密码与私钥认证 / shell / SFTP / 传输 / 断线）。

> ⚠️ 这里的账号、口令与私钥只用于本机测试，已公开，禁止用于任何真实环境。

## 启动 sshd

```bash
docker build -t winssh-sshd-test test/fixtures/ssh
docker run -d --rm --name winssh-sshd-test -p 127.0.0.1:2222:22 winssh-sshd-test
```

## 运行集成测试

```bash
WINSSH_SSH_TEST_HOST=127.0.0.1 WINSSH_SSH_TEST_PORT=2222 flutter test test/ssh_integration_test.dart
```

未设置 `WINSSH_SSH_TEST_HOST` 时整组测试自动跳过，CI 默认不受影响。

## 账号与密钥

| 项 | 值 |
| --- | --- |
| 用户 | `tester` |
| 口令 | `testpass123` |
| 未加密私钥 | `id_ed25519`（`authorized_keys` 已收录） |
| 加密私钥 | `id_ed25519_enc`，口令 `test-passphrase` |

脚本会在容器内生成主机密钥（ed25519 等），测试首连走 TOFU 弹窗流程。
