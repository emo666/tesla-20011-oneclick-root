# 老固件（.300 以下）一键 root U 盘 · 2026.26.200.11

> 适用于 `.300` 以下老固件（目标 `2026.26.200.11`）· N-2 扇区方式；不含 300.12 的 ESP32/U 盘方案（那个在 `emo666/tesla-30012-oneclick-root`）。

给 **`.300` 以下老固件（目标 2026.26.200.11）** 用的 U 盘一键包：插上 U 盘自动完成

**root → 开 EAP（增强辅助驾驶）→ 召唤 1000m → 安装 PlaidBox**

原理与 [981773252/tesla-usb-autoinstall](https://github.com/981773252/tesla-usb-autoinstall) 的「旧固件 · N-2 扇区方式」一致：
在 U 盘整盘倒数第二个扇区（N-2）写一段 `Intel Raid ISM` 签名 + `E:REMOVE_CMD=` 触发命令，**拔盘瞬间**车机 udev 以 root 执行它；命令只负责放一个「监视脚本」到 `/home/tesla/eapu/g.sh`，等你把 U 盘插回（`/mnt/usb/tesla-eap/run.sh` 出现）就把负载拷到车机并执行 `run.sh` 完成全部操作。

> ⚠️ **未在真车验证**：本机只有 300.12 的车可测。库补丁偏移/原字节取自 RootSSH 的 200.11 双构建校验表（`default` / `fsd-cn`），EAP 的 sdv 开关法来自 RootSSH `eap_mod.py`（2026.26.200.11 说明）。脚本在写入前逐字节校验原字节，**对不上就跳过，不会乱改**。
> 其他 `.300` 以下版本（非 200.11）：N-2 触发理论上同样有效，但库补丁不会命中（跳过），只剩 sdv 开 EAP + 装 PlaidBox 可试，未验证。

## 目录

```
make_usb.py                 macOS 制作脚本（格式化 + 拷负载 + 写 N-2 扇区 + 回读校验）
n2_payload.bin              512B N-2 扇区触发负载（sha256 1d46e7d3…8b7d）
command.txt                 上面负载里内嵌的触发命令（透明可查）
payload/tesla-eap/run.sh    插上后真正执行的脚本（EAP + 召唤 1000m + PlaidBox）
```

## 制作 U 盘（macOS，需空 U 盘 ≥ 320MB；写入会清空整盘）

U 盘插 Mac，终端执行：

```bash
python3 make_usb.py --list                # 看外置 U 盘是哪个 /dev/diskN
sudo python3 make_usb.py /dev/diskN       # 制作；会显示容量并让你输入 YES 确认
```

- 若 `dd` 报 `Operation not permitted`：到 **系统设置 → 隐私与安全性 → 完全磁盘访问权限** 给「终端」打开，重开终端再试。
- 制作内容：MBR + FAT32（卷标 `TESLA`，512MB，尾部保留未分配区给 N-2）＋ 拷入 `tesla-eap/` ＋ 写 N-2 扇区（回读一致才算成功，原始 N-2 备份在 `backups/`）。
- 完成后推出 U 盘拔下。

## 车机上使用（P 档、屏幕亮着）

1. **插上 U 盘，等 5 秒**；
2. **拔出 U 盘**（关键：拔出瞬间运行触发命令，放下监视脚本）；
3. **马上插回 U 盘，保持插着**（监视脚本看到 `/mnt/usb/tesla-eap/` 就拷负载并开跑，**插回后别再拔**）；
4. 等 **3–6 分钟**（期间黑屏/重启属正常）；
5. EAP 出现即完成。

- 首次安装 PlaidBox **需要车机有网**（让车机连手机热点/Wi-Fi）。没网时脚本会记 `plaidbox skipped (net …)` 并跳过，EAP 照常生效；有网后再插拔一次 U 盘会重试安装。
- 第二次起（已装过）：插上 5 秒 → 拔出 → **不用插回**，等约 1 分钟自动恢复 EAP（因为 `/home/tesla/eapu/run.sh` 已留在车机上）。

## 验证

用你原来的 root 通道（SSH / Mark 面板等）看日志：

```sh
cat /home/tesla/eap/boot.log
```

依次看到 `utils ok`（或 `utils skip`）、`gui ok`（或 `gui skip`）、`vapi=Enhanced`、`boot done` 即成功。
`utils skip / gui skip` 表示这台车的库不是 200.11 的两种构建，脚本没动库；此时 EAP 仍走 sdv 开关法，是否生效看 `vapi=` 那行。

## 它会做什么

| 步骤 | 内容 |
|---|---|
| 1. Utils 补丁 | `libQtCarUtils.so.1.0.0`（`default` off 4706215 / `fsd-cn` off 4675737）调用点改成 `mov eax,1`：配置变化不再重启 QtCar |
| 2. GUI 补丁 | `libQtCarGUI.so.1.0.0` 召唤 Travel/Proximity 限值 → `1000.0f`（`default` off 47460321/47460353；`fsd-cn` off 44353809/44353840） |
| 3. 开 EAP | 保活脚本 `/home/tesla/eap/ka.sh`（5 秒巡检）＋ 停 `qtcar`/`qtcar-vehicle` → 起 `qtcar-vehicle` → `sdv VAPI_autopilot 2` + 7 个 `FEATURE_*` → 起 `qtcar` |
| 4. PlaidBox | 没装且车机有网：`curl -fsSL https://plaidbox.lolis.in/install.sh \| bash` |

所有库改动都是「复制到 `/home/tesla/car-menu/*.patch` → 改副本 → 关 `xpin` → bind-mount 覆盖原库」，**不改原厂文件**。

## 重启后怎么恢复

- EAP/召唤补丁是内存挂载 + 保活进程，**车机重启后失效**：插 U 盘 5 秒 → 拔出（不用插回）即可重做。
- PlaidBox 和已装应用在持久分区，不受影响。

## 排查

| 现象 | 处理 |
|---|---|
| 拔盘后毫无反应 | 确认车机版本属于 2026.26.200.11（`/etc/customer-version`）；U 盘无分区表要求，但要直插手套箱 USB 口、别用转接头；2019 款 Intel 车机与 22 款 AMD 车机都可能有 200.11，先确认 |
| 日志有 `vapi=Basic` 或一直回落 | 库补丁未命中（skip）或该版本行为不同；把 `boot.log` 发我看看 |
| 日志 `plaidbox skipped (net 000)` | 车机当时没网：连热点后再插拔一次 U 盘 |
| 日志 `gui verify fail` / `utils verify fail` | 校验失败，脚本未挂载该库；把日志发我 |
| 想彻底撤销 | 车机 root 下：`rm -rf /home/tesla/eapu /home/tesla/eap /home/tesla/car-menu`，重启车机（挂载与保活随之消失） |

## 注意

- 仅 **P 档驻车** 时操作；别在行驶中插拔。
- 只适用于 `.300` 以下且 N-2 路径未修复的固件（2026.38.5.13 起已修复）。**不要升级系统**。
- 本包只做 root + EAP + 召唤 1000m + PlaidBox；车模 / SR / AllPlay 等功能请用上面的 tesla-usb-autoinstall 工具（两者目录不冲突：它用 `/home/tesla/u`，本包用 `/home/tesla/eapu` 和 `/mnt/usb/tesla-eap`，但不要同时插两张盘）。
- 风险自负；请遵守当地法律法规与车辆使用条款。
