# uFrog Toys

> 零依赖的 Windows 托盘工具箱 —— PowerShell 5.1 + WinForms

uFrog Toys 是一个常驻 Windows 系统托盘的小工具箱，只用系统自带的 PowerShell 5.1 和 WinForms 写成，不需要 Node、Python 或额外的运行时。每个功能就是根目录下的一个子文件夹，放一个 `feature.json` 描述名称、分组、启停命令和日志位置，托盘界面会自动扫描并生成卡片——启动/停止、看实时日志、打开目录、设置开机自启都不需要改主程序。

![uFrog Toys 界面](Hub/docs/screenshot.png)

## 特性

- **零依赖**：Windows 10/11 自带 PowerShell 5.1 + WinForms，双击即用
- **常驻托盘**：关闭窗口只是收进托盘；由 `wscript` 隐藏派生，不挂控制台，关掉终端也不受影响；从托盘退出时会先停止所有运行中的功能
- **功能自动发现**：子目录里的 `feature.json` 自动变成一张功能卡片，加工具不用改主程序
- **卡片操作**：一个按钮切换启动/停止（带「启动中... / 停止中...」中间态，不阻塞界面），外加打开目录、查看最近日志
- **顺手的小细节**：单实例运行、开机自启快捷方式、高 DPI 缩放、独立任务栏图标（不显示 PowerShell 图标）

## 快速开始

1. 下载或克隆本仓库。
2. 双击根目录的 `start.bat`（或带图标的 `uFrog Toys.lnk`），托盘出现蓝色图标，界面随即打开。
3. 点击卡片上的 **启动 / 停止** 管理各功能；右上角 **开机自启** 勾选后开机自动驻留托盘。
4. 关闭窗口不会退出程序（功能继续在后台运行）；要彻底退出，请右键托盘图标 → **退出（停止全部功能）**，会先停掉所有运行中的功能再退出。

> 本机需要已安装的功能所依赖的环境（见「现有功能」），主程序本身不需要任何额外安装。

## 现有功能

### 红果跳广告（`HG/`）

自动划走红果短剧的广告：既支持 Androws（腾讯应用宝电脑版）窗口，也支持 USB / 无线 ADB 连接的手机和平板，可同时监控多台设备；不抢 Windows 焦点、不占用鼠标。

**环境要求**

- **应用宝（Androws）**：Androws 已启动，里面打开红果短剧（包名 `com.kylin.read`）。脚本会自动探测 `C:\Program Files\Tencent\Androws\Application\*\adb.exe`（取最新版本目录），找不到时退回 PATH 里的 `adb`。
- **手机 / 平板**：安装红果免费短剧（包名 `com.phoenix.read`），开启「开发者选项 → USB 调试」。小米 / HyperOS 还需打开「USB 调试（安全设置）」，否则无法模拟滑动；首次连接要在手机上点「允许 USB 调试」。
- 手机需**亮屏并解锁**，在红果里播放剧集；熄屏或锁屏时会自动暂停动作（日志 `HB standby ui=asleep / locked`），避免误触唤醒或解锁。

**连接手机 / 平板**

- **USB**：插上数据线即可，`adb devices` 出现 `device` 状态后脚本会在 10 秒内自动认出并开始工作。
- **无线（Android 11+）**：手机「无线调试」打开，电脑上一次性配对：
  ```bat
  adb pair 手机IP:配对端口
  adb connect 手机IP:无线调试端口
  ```
  配对后脚本会通过 `adb mdns services` 自动发现并连接；mDNS 不可用时，把 `手机IP:端口` 写进 `HG\devices.txt`（每行一个，不入库）。
- **无线（Android 10 及以下）**：先 USB 连接，执行 `adb tcpip 5555`，拔线后把 `手机IP:5555` 写进 `HG\devices.txt`。

诊断：`powershell -File HG\hg_skip.ps1 -Once` 跑一轮发现 + 轮询就退出，并打印当前在线设备。

**多台设备时勾选要管的设备**

点卡片上的「设备」（或右键托盘菜单 → 红果跳广告 → 设备）打开设备选择窗口：

- 打开后**不自动扫描**，先点蓝色「搜索设备」按钮主动发现应用宝窗口与 USB / 无线设备；顶部输入框可按设备名或序列号实时过滤。
- 每台设备是一张卡片，显示设备图标、名称、序列号与在线状态；点卡片或复选框多选，选中的卡片高亮，右上角可「全选 / 清空」，底部显示已选数量。

- 默认「全部设备」：没写选择文件时所有在线设备都会被自动划广告，多台同时生效，每台独立维护冷却与计数。
- 只勾部分设备：保存后写入 `HG\selected.txt`（每行一个设备序列号，不入库），未勾选的设备不会被自动滑动。
- 「全选」并保存即恢复「全部设备」（清空选择文件）；已勾选但暂时离线的设备会带「离线」标记保留，重新连上后仍生效。
- 选择是热加载的：`hg_skip.ps1` 每 10 秒重读一次 `selected.txt`，不用停止/重启功能；日志会记 `device filter: ...`、`device excluded: ...`。

**工作原理**

- 每 10 秒扫描一次 `adb devices`（以及 `adb mdns services`、`devices.txt`），发现 / 掉线记 `device online / offline`；每台设备独立维护 display、分辨率、冷却时间和每分钟次数，每 800ms 轮询一轮。
- 每台设备上找 `com.kylin.read`（应用宝）或 `com.phoenix.read`（手机 / 平板）的可见窗口，动态识别其 display 与 `cur=WxH`（display 编号和横竖屏尺寸随窗口变化，每 10 轮复核一次）。
- **竖屏**：`uiautomator dump` 读取 UI 树，命中「上滑继续观看短剧 / 上滑继续看短剧」提示或带有效 bounds 的「广告」角标即判定为广告；若只看到「可继续上滑观看」倒计时文案，则先等倒计时结束再滑。
- **横屏**：横屏下 `uiautomator` 经常报 `could not get idle state`，改为优先截屏做像素判定：
  - `edge-bars`：竖版素材居中，左右两侧纯黑边栏占比 > 85%；
  - `edge-cta`：铺满全屏的横屏视频，右下角应用自绘的橙色「查看详情」按钮像素占比 > 6%。
  - UI 树仅每 8 轮兜底一次。
- 命中后通过 `adb shell input swipe` 垂直上滑（应用宝的虚拟 display 会带 `-d <display>`，手机的 0 号 display 用标准命令，兼容旧版 Android），冷却 6 秒、每分钟最多 3 次，避免过渡帧被连续划走。
- 日志写在 `HG\hg_skip.log`，每行带 `[设备型号]` 前缀：`SWIPE <来源> ...` 为实际滑动记录，`HB ...` 为每 60 秒心跳（含判定指标，便于调阈值）。

### 红果置顶（`TOPMOST/`）

让 Androws 里的红果窗口始终显示在其他窗口之上，切去别的窗口时不会被盖住。

- 每隔 1 秒枚举窗口，匹配 `Androws` 进程、标题含「红果」的可见窗口，调用 `SetWindowPos(HWND_TOPMOST)` 置顶；不改窗口位置大小、不抢焦点。
- 窗口被关掉或重建会自动重新发现并重新置顶；停止功能时会取消置顶。
- **启动会弹一次 UAC**：Androws 以管理员身份运行，Windows 的 UIPI 机制不允许普通权限进程修改高权限窗口的层级，所以点「启动」时由 `topmost_elev.ps1` 请求提权，在 UAC 弹窗点「是」即可。
- **停止不需要 UAC**：`topmost_stop.ps1` 只写一个 `stop.flag` 标志文件，管理员权限的置顶进程每秒检查一次，看到标志就取消置顶（`CLEAR 0x...`）并退出，同时删除 `topmost.pid`。
- **运行状态靠 PID 文件**：worker 以管理员身份运行，其命令行对普通权限的托盘不可见，不能靠 `match` 判断存活；`topmost.ps1` 启动时把自身 PID 写入 `TOPMOST\topmost.pid`、退出时删除，托盘读取该文件并用 `Get-Process` 确认进程仍在，卡片才会正确显示「运行中 + PID」，停止后及时回到「已停止」。
- 日志写在 `TOPMOST\topmost.log`：`PIN 0x... <标题>` 为置顶记录，`CLEAR 0x...` 为取消置顶，`HB pinned=N found=M` 为每 60 秒心跳。

## 目录结构

```
ufrog-toys/
├─ start.bat                 # 根目录一键启动（无黑窗，等价于 Hub\start-hub.bat）
├─ uFrog Toys.lnk            # 本地快捷方式（图标 hub.ico，不入库）
├─ Hub/                      # 托盘主程序
│  ├─ hub_tray.ps1           # 主程序（PowerShell 5.1 + WinForms，纯 ASCII + CRLF）
│  ├─ hub_ui.json            # 界面文案（UTF-8）
│  ├─ hub.ico                # 多尺寸图标（16 ~ 256）
│  ├─ start-hub.bat          # 双击启动（无黑窗）
│  ├─ launch.vbs             # 由 wscript 隐藏派生 PowerShell
│  └─ docs/screenshot.png
├─ HG/                       # 内置功能示例：红果跳广告
│  ├─ feature.json
│  ├─ hg_skip.ps1            # 多设备轮询 + 广告判定 + 上滑
│  ├─ hg_select.ps1          # 设备多选弹窗
│  ├─ hg_ui.json             # 弹窗界面文案（UTF-8）
│  ├─ hg_stop.ps1 / hg_stop.bat
│  ├─ hg_start.bat
│  ├─ devices.txt            # 可选：无线设备地址（本地配置，不入库）
│  ├─ selected.txt           # 运行时生成：勾选的设备序列号（不入库）
│  └─ launch.vbs
├─ TOPMOST/                  # 内置功能：红果置顶
│  ├─ feature.json
│  ├─ toplib.ps1             # Win32 窗口查找 / 置顶辅助
│  ├─ topmost.ps1            # 置顶循环
│  ├─ topmost_elev.ps1       # 提权包装（UAC）
│  ├─ topmost_stop.ps1
│  ├─ topmost_start.bat / topmost_stop.bat
│  ├─ launch.vbs
│  ├─ topmost.pid            # 运行时生成：worker 的 PID（不入库）
│  └─ stop.flag              # 运行时生成：停止请求标志（不入库）
├─ LICENSE
└─ .gitignore
```

## 添加自己的功能

在项目根目录（与 `Hub`、`HG` 同级）新建一个子文件夹，例如 `MyTool/`，里面放一个 `feature.json`：

```json
{
  "id": "mytool",
  "name": "我的工具",
  "desc": "一句话描述这个功能做什么",
  "group": "杂项",
  "start": {
    "cmd": "powershell.exe",
    "args": ["-NoProfile", "-ExecutionPolicy", "Bypass", "-File", "${dir}\\run.ps1"]
  },
  "stop": {
    "cmd": "powershell.exe",
    "args": ["-NoProfile", "-ExecutionPolicy", "Bypass", "-File", "${dir}\\stop.ps1"]
  },
  "match": "-File[^\\r\\n]*run\\.ps1",
  "log": "${dir}\\run.log"
}
```

| 字段 | 必填 | 说明 |
| --- | --- | --- |
| `id` | 否 | 功能标识，默认取目录名，用于托盘日志 |
| `name` | 否 | 卡片标题，默认取目录名 |
| `desc` | 否 | 卡片描述 |
| `group` | 否 | 右上角分组标签，默认「其他」 |
| `start.cmd` / `start.args` | 是 | 启动命令与参数数组（默认 `powershell.exe`） |
| `stop.cmd` / `stop.args` | 否 | 停止命令与参数数组 |
| `match` | 否 | 正则表达式，用于匹配进程命令行判断是否在运行；留空则始终显示「已停止」 |
| `pidFile` | 否 | 功能把自己的 PID 写入该文件（路径同样支持 `${dir}`）；设置后优先用「PID 文件 + 进程是否存在」判断运行状态，适合提权后命令行不可见的进程 |
| `elevated` | 否 | `true` 表示启动需要管理员确认（UAC）：托盘会弹气泡提示，状态确认超时从 12 秒放宽到 40 秒 |
| `log` | 否 | 日志文件路径，界面「日志」按钮（点击用记事本打开该文件）与底部面板显示其最后 60 行 |
| `select.label` / `select.cmd` / `select.args` | 否 | 卡片上额外的配置按钮（如「设备」）及其启动命令，托盘菜单里也会作为子项出现 |

说明：

- 占位符：`${dir}` 替换为该功能目录的绝对路径，`${root}` 替换为项目根目录。
- 启动/停止命令都由主程序以隐藏窗口方式派生，不会弹黑窗；`match` 写对了卡片才能正确显示运行状态和 PID。
- 以 `.` 开头的目录和 `Hub` 自身会被跳过。
- 高权限进程（UAC 提权之后）的命令行对普通权限的托盘不可见，`match` 会匹配不到；这类功能请让脚本把自己的 PID 写入 `pidFile`（可参考 `TOPMOST/topmost.ps1`）。
- 托盘退出时会依次调用所有「运行中」功能的 `stop` 命令，并最多等待 4 秒确认它们退出。

## 常见问题

- **双击 `start.bat` 没反应？** 程序是单实例的，托盘里已有图标就不会再开第二个；看一眼托盘区或溢出面板。
- **关掉窗口程序还在跑？** 这是设计行为，关闭只是隐藏到托盘，功能会继续运行。彻底退出请右键托盘图标 →「退出（停止全部功能）」，会先停掉所有运行中的功能再退出。
- **开机自启存在哪？** `%APPDATA%\Microsoft\Windows\Start Menu\Programs\uFrog Toys.lnk`，取消勾选即删除。
- **脚本执行策略/杀软提示？** 启动参数已带 `-ExecutionPolicy Bypass -NoProfile`，只执行本目录内的脚本。
- **修改脚本后界面错乱或报错？** `hub_tray.ps1` 需保持纯 ASCII + CRLF（PowerShell 5.1 读无 BOM 的 UTF-8 会按 GBK 解析），中文文案统一放在 `hub_ui.json`。

## 声明

本项目仅供个人学习与研究使用，与任何平台或应用无关，请勿用于商业用途。使用本工具产生的一切后果由使用者自行承担。

## 许可证

[MIT](LICENSE) © 2026 ufrog
