<p align="center"><img src="app_icon_256.png" width="96" alt="Kali Resize"></p>

<h1 align="center">Kali 虚拟机磁盘扩容工具</h1>

<p align="center">
一键把 VMware Workstation 里 Kali 的虚拟磁盘「<b>扩容量 → 扩分区 → 扩文件系统</b>」自动做完。
</p>

<p align="center">
<code>Delphi 11 (RAD Studio 23.0)</code> · <code>VCL</code> · <code>Win64</code> · <code>VMware Workstation</code> · <code>Windows OpenSSH</code>
</p>

---

## 📖 简介

面向 VMware + Kali 场景的小型桌面工具。你只需选好 `vmdk`、填目标容量和 SSH 账号，剩下的**静态扩容、启动虚拟机、等待就绪、客户机内扩分区与文件系统**全部自动完成，并在界面里实时打印日志。

产物：`Win64\Debug\KaliResize.exe`（单文件即可分发）。

---

## ✨ 功能特性

- **三步一体自动化**：静态扩盘 → 启动虚拟机 → 客户机内扩分区/文件系统，一条流程走完。
- **智能容量探测**：自动解析 split sparse `vmdk` 的每个分片头，算出真实逻辑容量，并即时计算“需扩充多少”。
- **`0x3e80` 容错**：当目标容量 ≤ 现有容量时，`vmware-vdiskmanager` 会报 `One of the parameters supplied is invalid (0x3e80)`；工具识别为“无需扩展”并继续，而非误判失败。
- **启动方式可选**：默认为**显示 VMware 界面**（可在界面里肉眼旁观）；取消勾选则回退为后台（`nogui`，headless）运行。
- **SSH 全自动登录**：利用 `SSH_ASKPASS` 机制让**本程序自身**充当 askpass 注入密码（`ssh.exe` 没有 `-pw` 参数），无需手动输密码。
- **自动 sudo 提权**：客户机内脚本检测到非 root（如 `kali` 用户）时，用登录密码经 `sudo -S` 提权，密码以 base64 传输，规避引号/特殊字符问题。
- **兼容性强**：优先用 `growpart`，缺失时改用 `parted --pretend-input-tty` 处理“分区正被占用”的在线扩容场景。
- **实时反馈**：日志面板逐行输出每一步命令与结果，配合进度条。

---

## 🖥️ 界面预览

![工具界面](docs/screenshot.png)

---

## 🎨 应用图标

仓库提供符合主题的图标资源（深色科技底 + 蓝色硬盘 + 绿色“扩容”徽章）：

| 文件 | 说明 |
| --- | --- |
| `app_icon_512.png` | 主图，512×512，透明圆角 |
| `app_icon_256.png` / `app_icon_128.png` / `app_icon_64.png` | 多尺寸位图 |
| `app_icon.ico` | 256 尺寸 ICO，可用作程序 / 快捷方式图标 |
| `draw_icon.ps1` | 图标生成脚本（改配色/形状后重跑即可） |

<p><img src="app_icon_512.png" width="120" alt="icon"></p>

---

## 🔧 工作原理（三步）

| 步骤 | 做什么 | 关键命令 | “完成”的判定 |
| --- | --- | --- | --- |
| **① 静态扩容** | 扩大虚拟磁盘逻辑容量（宿主机，虚拟机须关机） | `vmware-vdiskmanager -x <目标>GB "<vmdk>"` | 子进程退出码（同步等待）；`0x3e80` 视为无需扩展 |
| **② 启动 Kali** | 启动虚拟机并等待 SSH 可用 | `vmrun -T ws start "<vmx>" [nogui]` | 每 3 秒 `ssh ... 'echo SSH_OK'` 探活，通了即就绪（最多 5 分钟） |
| **③ 客户机内扩容** | 扩展分区 + 文件系统（SSH 远程执行） | `parted ---pretend-input-tty ... resizepart 1 100%` → `partx -u` → `resize2fs` | 脚本返回 `RESIZE_DONE_OK` |

> 步骤 ②③ 全程由程序自动完成，无需人工点 VMware 界面或输入密码；唯一前提是 Kali 内的 `sshd` 已开启并随系统自启。

---

## ✅ 前置条件

- Windows 宿主机，已安装 **VMware Workstation**（自带 `vmware-vdiskmanager.exe`、`vmrun.exe`）。
- Windows 已启用 **OpenSSH 客户端**（默认 `C:\Windows\System32\OpenSSH\ssh.exe`）。
- Kali 客户机内 **SSH 服务已开启并设置开机自启**：

  ```bash
  sudo systemctl start ssh
  sudo systemctl enable ssh
  ```

- 执行前请务必：
  - **关闭虚拟机**（VMware 中显示“已关闭”，否则 vmdk 被文件锁占用，`-x` 会失败）。
  - **删除所有快照**（存在快照时部分磁盘操作受限）。
  - **备份** `vmdk` / `vmx`（扩容为不可逆操作，建议先做完整备份或快照）。

---

## 🚀 使用步骤

1. 双击运行 `KaliResize.exe`。
2. 【VMDK 文件路径】选择虚拟磁盘，程序会自动：
   - 读取现有镜像容量；
   - 探测同目录下的 `.vmx`；
   - 从 `vdiskmanager` 同目录推导 `vmrun.exe`。
3. 填写【目标容量(GB)】（必须 **大于**现有容量）。
4. 填写 Kali 的【IP 地址 / 用户名 / 密码】（默认 `kali/kali`，或使用 root）。
5. 【启动时显示 VMware 界面】**默认已勾选**——启动后会带出 Workstation 窗口；如需静默后台运行则取消勾选。
6. 勾选【启动时显示 VMware 界面】的状态下点击【开始扩容】，等待日志出现 `扩容成功`。
7. 如自动启动/等待失败，可手动在 VMware 中开机，SSH 可连后点击【手动启动 Kali 后继续】执行第 ③ 步。

---

## 🛠️ 从源码构建

环境：**RAD Studio 23.0（Delphi 11）**，目标平台 **Win64**。

**方式一：IDE**
用 RAD Studio 打开 `KaliResize.dproj`，选择 `Debug / Win64`，Build 即可。

**方式二：命令行（git-bash + MSBuild）**

```bash
export BDS="C:/Program Files (x86)/Embarcadero/Studio/23.0"
export BDSCOMMONDIR="C:/Users/Public/Documents/Embarcadero/Studio/23.0"
export FrameworkDir="C:/Windows/Microsoft.NET/Framework/v4.0.30319"
export FrameworkVersion="v4.5"; export LANGDIR=EN
export PATH="$BDS/bin:$BDS/bin64:$PATH"

"/c/Windows/Microsoft.NET/Framework64/v4.0.30319/MSBuild.exe" \
  KaliResize.dproj -t:Build -p:Config=Debug -p:Platform=Win64 -nologo -v:minimal
```

产物输出到 `Win64\Debug\KaliResize.exe`。

---

## 📁 目录结构

```
.
├── KaliResize.dpr          # 程序入口；含 askpass 分支（被 ssh 调用时输出密码并退出）
├── KaliResize.dproj        # 工程文件（Win32 / Win64）
├── KaliResize.res          # 工程资源
├── KaliResizeUnit.pas      # 主窗体全部逻辑与 UI 构建
├── KaliResizeUnit.dfm      # 窗体资源
├── app_icon_512.png        # 应用图标（多尺寸 + .ico）
├── app_icon_256.png
├── app_icon_128.png
├── app_icon_64.png
├── app_icon.ico
├── draw_icon.ps1           # 图标生成脚本
├── docs/
│   └── screenshot.png      # 界面截图
└── Win64/Debug/            # 编译产物（KaliResize.exe）
```

---

## ⚠️ 常见问题 / FAQ

**Q：`vmware-vdiskmanager -x` 报 `One of the parameters supplied is invalid (0x3e80)`？**
A：通常是**目标容量 ≤ 现有容量**（磁盘可能已经扩过）。工具会先算真实容量，若已达标则跳过静态扩容直接进入后续步骤。

**Q：步骤 ① 报 `FileIO_Lock ... failed` / `Failed to open the disk ... 0x1`？**
A：虚拟机没关机，`vmdk` 被文件锁占用。请在 VMware 中彻底关机后再执行。

**Q：步骤 ③ 提示 `growpart: command not found`？**
A：Kali 默认可能未安装 `cloud-guest-utils`。工具会自动退回到 `parted ---pretend-input-tty` 完成扩分区，无需手动安装。

**Q：一直卡在“等待 SSH 就绪”直到 5 分钟超时？**
A：检查 Kali 是否已开机、`sshd` 是否运行、IP/用户名/密码是否正确、网络是否可达（NAT 下注意网段）。

**Q：VMware 设备栏里的磁盘容量数字没刷新？**
A：`-x` 直接修改的是 `vmdk` 文件，GUI 显示可能需要重启 Workstation 才更新，属显示问题，不影响实际容量与客户机内扩容。

---

## 📝 技术细节

- **vmdk 容量解析**：对 split sparse 分片，读取每个 `*-sNNN.vmdk` 的稀疏头 —— magic `0x564D444B`（`KDMV`），偏移 `12` 为 `capacity`（uint64，单位 512 字节扇区）；累加所有分片 × 512 即整盘逻辑容量。文本描述符格式则累加每行 `RW/RDONLY/NOACCESS <sectors>`。
- **密码注入（askpass）**：`ssh.exe` 不支持命令行传密码。程序把密码写入临时文件，设置 `SSH_ASKPASS=<本程序自身 ParamStr(0)>`、`SSH_ASKPASS_REQUIRE=force`；`ssh` 需要密码时回调本程序，`HandleAskPassIfNeeded` 读文件并写 stdout 后退出（正常双击启动时不命中该分支，继续进 GUI）。
- **sudo 提权**：客户机脚本以 `base64` 存放登录密码，`echo "$PW" | sudo -S -v` 预热，再对特权命令加 `sudo` 前缀。
- **流程控制**：宿主机命令用 `CreateProcess` + `WaitForSingleObject` 同步等待并按退出码判成败；客户机就绪用 `ssh 'echo SSH_OK'` 每 3 秒轮询、最多 5 分钟。

---

## 📄 许可

本仓库未附带特定开源许可证；如需开源发布，请补充 `LICENSE` 文件。