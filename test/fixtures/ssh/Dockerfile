# 集成测试专用 sshd（design §12 协议层对本地 sshd 集成测试）。
# 仅用于本机测试，账号口令/密钥均为公开夹具，禁止用于任何真实环境。
FROM alpine:latest

RUN apk add --no-cache openssh-server shadow \
 && adduser -D -s /bin/sh tester \
 && echo 'tester:testpass123' | chpasswd \
 && mkdir -p /home/tester/.ssh

COPY authorized_keys /home/tester/.ssh/authorized_keys
COPY sshd_config /etc/ssh/sshd_config

RUN chown -R tester:tester /home/tester/.ssh \
 && chmod 700 /home/tester/.ssh \
 && chmod 600 /home/tester/.ssh/authorized_keys \
 && ssh-keygen -A

EXPOSE 22
CMD ["/usr/sbin/sshd", "-D", "-e"]
