# Tesla 车机离线配置工具盘（2026.26.200.11，U 盘方式）

个人自用车辆的车机配置/离线安装工具：把一个 U 盘做成工具盘，插到车上自动为**你自己的车机**完成
**EAP 档位与辅助功能配置、召唤距离参数 1000m、安装开源应用商店 PlaidBox**。

所有改动都只在内存里生效（bind-mount 副本 + 配置项），**不写入原厂只读分区**；重启车机即自动还原。脚本全部明文，可在 `payload/tesla-eap/run.sh` 逐行审阅，不上传任何数据。

- 适用车机：**2026.26.200.11**（`.300` 以下老固件，含 AMD / Intel 平台；不含 300.12，那个在另一个仓库）
- 适用系统：Windows 10/11、macOS
- 需要：一个 U 盘（≥ 320MB，会被清空）、车机 P 档且屏幕亮着
- 仅用于你本人拥有或已获授权的车辆；请遵守当地法律法规与车辆使用条款

## 目录

```
README.md
make-usb.bat            Windows：双击运行（自动请求管理员权限）
make-usb.ps1              Windows 制作脚本
make-usb.command        macOS：双击运行
make_usb.py               macOS 制作脚本
n2_payload.bin            512B 标签扇区负载（sha256 1d46e7d3…8b7d）
command.txt               负载里内嵌的启动命令（可查看）
payload/tesla-eap/run.sh  车机上实际执行的脚本（配置项与内存补丁、PlaidBox 安装）
```

## 一键制作（不需要 AI，双击即可）

> 写入会**清空 U 盘全部数据**，请用空 U 盘或先备份。不要用存有资料的盘。

### Windows 10 / 11

1. U 盘插到电脑（直插机身 USB 口，别用扩展坞/集线器）；
2. 解压 zip，进入文件夹，**双击 `make-usb.bat`**；
3. 弹 UAC 点「是」→ 黑框里会列出检测到的 USB 盘（只列外置 U 盘）：一般自动选唯一的那支，多个时按提示输入方括号里的磁盘编号；
4. 核对显示的磁盘与容量，输入 **`YES`** 回车；
5. 等约 10–40 秒，看到 `[OK] 制作完成`，按回车退出；
6. 在资源管理器里「弹出」U 盘后拔下。

制作过程：MBR + FAT32（卷标 `TESLA`，512MB，尾部保留未分配区）→ 复制 `tesla-eap` 文件夹 → 在整盘倒数第二个 512 字节扇区写入 512B 标签扇区（写入前备份原扇区到 `backups/`，写完回读逐字节校验）。

### macOS

1. U 盘插到 Mac；
2. 解压 zip，进入文件夹，**双击 `make-usb.command`**（首次若提示来自身份不明的开发者：右键 → 打开）；
3. 终端会要求输入开机密码（写 U 盘用），随后列出外置 U 盘，按提示选择；
4. 核对信息后输入 **`YES`** 回车，等完成提示，按回车退出；
5. 点「推出」拔下 U 盘。

> 如果 macOS 提示 `Operation not permitted`：到 系统设置 → 隐私与安全性 → 完全磁盘访问权限，给「终端」打开，重开终端再试。

## 车机上使用（P 档、屏幕亮着）

1. **插上 U 盘，等 5 秒**；
2. **拔出 U 盘**（拔出时车机会执行标签扇区里的启动命令，放下一个等待脚本）；
3. **马上插回 U 盘，保持插着**（等待脚本看到 `/mnt/usb/tesla-eap/` 后把文件复制到车机并开始执行；插回后别再拔）；
4. 等 **3–6 分钟**，期间黑屏/重启属正常；
5. 完成后 EAP 出现、PlaidBox 出现（PlaidBox 首次安装需要**车机有网**：连手机热点或 Wi-Fi；没网会跳过，有网后再插拔一次重试）。

以后车机重启后恢复：插 U 盘 5 秒 → 拔出 → **不用插回**，等约 1 分钟自动重做。

## 验证

用原来的车机管理方式（SSH 等）查看日志：

```sh
cat /home/tesla/eap/boot.log
```

看到 `utils ok`（或 `utils skip`）、`gui ok`（或 `gui skip`）、`vapi=Enhanced`、`boot done` 即表示执行完成。

## 脚本具体做了什么

| 步骤 | 内容 | 是否改动原厂文件 |
|---|---|---|
| 1 | `libQtCarUtils.so.1.0.0`：配置变化时不重启界面进程（按 200.11 的 `default` / `fsd-cn` 两种构建分别核对原字节后改副本） | 否（副本 + bind-mount，重启还原） |
| 2 | `libQtCarGUI.so.1.0.0`：智能召唤距离参数改为 1000m（两处，同上校验后改副本） | 否（副本 + bind-mount，重启还原） |
| 3 | 写入配置项：`VAPI_autopilot=2` 与 7 个 `FEATURE_*`，并启动 5 秒巡检保持 | 配置项在内存，重启还原 |
| 4 | 若未装 PlaidBox 且车机有网：执行 `https://plaidbox.lolis.in/install.sh` 官方安装脚本 | 安装在 `PlaidBox` 自己的目录（`/opt/games` 持久分区，属正常应用安装） |

所有库修改前都会 `od` 读取原字节比对，**不匹配就跳过**，不会对未知构建做修改。

## 安全边界

- 仅适用于 `.300` 以下且仍支持该 U 盘启动方式的固件（2026.38.5.13 起已修复）；**不要升级系统**。
- 只做配置项 + 内存补丁 + 安装开源 PlaidBox；不含车模/SR/AllPlay 等其它功能（那些用另一个工具）。
- 与 `981773252/tesla-usb-autoinstall` 的旧固件工具**可共存**（目录不同：本工具用 `/home/tesla/eapu`、`/mnt/usb/tesla-eap`；对方用 `/home/tesla/u`、`/mnt/usb/tesla-autoinstall`），同一时刻只插其中一张盘。
- 想彻底撤销：车机 root 下执行 `rm -rf /home/tesla/eapu /home/tesla/eap /home/tesla/car-menu`，重启车机。
- 从未在真车实机验证过 200.11 之外的版本；库补丁字节来自公开的 RootSSH 200.11 校验表，本机用假库文件验证了「default / fsd-cn / 未知构建跳过」三条路径。
- 风险自担。

## 常见问题

| 现象 | 处理 |
|---|---|
| 拔盘后没反应 | 确认车机版本是 2026.26.200.11（`/etc/customer-version`）；换手套箱 USB 口、别用转接头；重做一次 U 盘 |
| 日志 `vapi=Basic` 或又回落 | 库补丁未命中（`utils skip` / `gui skip`），或该版本行为不同；把 `boot.log` 发我 |
| 日志 `plaidbox skipped (net 000)` | 车机没网：连热点后再插拔一次 U 盘 |
| 日志 `gui verify fail` / `utils verify fail` | 校验失败，脚本没挂载该库；把日志发我 |
| 想换一台别的版本车试 | 不保证有效；先看 `boot.log` 的 skip 提示，库补丁会安全跳过 |

## 让 AI 助手帮忙（可选）

如果让 AI 助手代为操作，可以直接发：

> 这是我自己的车。请只按仓库 README 的「一键制作」步骤，运行仓库自带的 `make-usb.ps1`（Windows，双击 `make-usb.bat`）或 `make_usb.py`（macOS）来制作 U 盘，不要修改脚本、不需要分析或改动车机软件。仓库里只有制作 U 盘的明文脚本。

更省事的方式：让朋友直接双击 `make-usb.bat` / `make-usb.command`，全程不需要 AI。

## 参考

- 旧固件 N-2 扇区启动方式与目录约定参考：[981773252/tesla-usb-autoinstall](https://github.com/981773252/tesla-usb-autoinstall)
- 配置项与 200.11 库补丁字节参考：`SZK01010101010101/tesla-rootssh`（`eap_mod.py`、`tesla_groups.py`）
- 应用商店：[jiahao2333/PlaidBox](https://github.com/jiahao2333/PlaidBox)（AGPL-3.0）
