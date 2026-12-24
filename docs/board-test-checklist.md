# 上板验收清单（P6）

烧录 `dist/Orangepizero3_debian_trixie_13.8_server_linux7.4.img` 到 SD 卡，
USB-TTL（CH343，`/dev/ttyACM0`，115200 8N1）接板载 3-pin 调试串口。

## 启动

- [ ] 串口出现 U-Boot 横幅（`U-Boot 2026.10`）并自动引导
- [ ] 出现 Linux 7.4 内核日志，`printk: console [ttyS0] enabled`
- [ ] 到达 `orangepizero3 login:`

## 系统

- [ ] 串口登录 `orangepi/orangepi` 成功；`root` 也能登录
- [ ] `uname -r` 为 `7.4.0-opi1`
- [ ] `cat /etc/debian_version` 为 `13.8`
- [ ] `lsb_release -a` / `/etc/os-release` 为 Debian 13 trixie
- [ ] `systemctl --failed` 无失败单元
- [ ] `apt-get update` 正常

## 硬件

- [ ] 有线网口 Link 正常，`ip a` 可获取地址（DHCP 或静态）
- [ ] SSH 可登录（`ssh orangepi@<ip>`，root 允许登录）
- [ ] USB 主机口可用（插 U 盘出现 `/dev/sda`）
- [ ] SD 卡识别正常、根分区可写

## 稳定性

- [ ] `reboot` 连续两次正常回到登录提示符
- [ ] 断电冷启动正常
- [ ] 首次启动分区自动扩展到整张 SD 卡（如实现了该功能）

## 记录

- 镜像 sha256：
- 内核：`7.4.0-opi1`
- 测试日期 / 测试人：
- 异常与备注：
