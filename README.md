# uFrog Toys

> 零依赖的 Windows 托盘工具箱 —— PowerShell 5.1 + WinForms

uFrog Toys 是一个常驻 Windows 系统托盘的小工具箱，只用系统自带的 PowerShell 5.1 和 WinForms 写成，不需要 Node、Python 或额外的运行时。每个功能就是根目录下的一个子文件夹，放一个 `feature.json` 描述名称、分组、启停命令和日志位置，托盘界面会自动扫描并生成左侧导航项——选中功能后右侧显示启停操作、专属面板和实时日志，不需要改主程序。

![uFrog Toys 界面](Hub/docs/screenshot.png)

## 特性

- **零依赖**：Windows 10/11 自带 PowerShell 5.1 + WinForms，双击即用
- **常驻托盘**：关闭窗口只是收进托盘；由 `wscript` 隐藏派生，不挂控制台，关掉终端也不受影响；从托盘退出时会先停止所有运行中的功能
- **功能自动发现**：子目录里的 `feature.json` 自动变成左侧导航项，导航项前的圆点亮起 = 运行中、灰掉 = 已停止；加工具不用改主程序
- **一个功能一个视图**：点左侧导航切换功能，右侧操作条统一提供启动/停止（带「启动中... / 停止中...」中间态）、打开目录、日志按钮；功能专属面板与实时日志跟随当前功能切换
- **统一 UI 标准**：颜色、字号、间距、圆角与控件工厂集中在 `Hub/hub_theme.ps1`，新增功能直接复用，不另起一套样式
- **顺手的小细节**：单实例运行、开机自启快捷方式、高 DPI 缩放、独立任务栏图标（不显示 PowerShell 图标）

## 快速开始

1. 下载或克隆本仓库。
2. 双击根目录的 `start.bat`（或带图标的 `uFrogToys.lnk`），托盘出现蓝色图标，界面随即打开。
   - 想固定在「开始」菜单：右键 `uFrogToys.lnk` → **固定到「开始」屏幕**。
3. 点击左侧导航项切换功能，再点右侧操作条的 **启动 / 停止** 管理各功能；右上角 **开机自启** 勾选后开机自动驻留托盘。
4. 关闭窗口不会退出程序（功能继续在后台运行）；要彻底退出，请右键托盘图标 → **退出（停止全部功能）**，会先停掉所有运行中的功能再退出。

> 本机需要已安装的功能所依赖的环境（见「现有功能」），主程序本身不需要任何额外安装。

## 现有功能

### 红果跳广告（`HG/`）

自动划走红果短剧的广告：既支持 Androws（腾讯应用宝电脑版）窗口，也支持 USB / 无线 ADB 连接的手机和平板，可同时监控多台设备；不抢 Windows 焦点、不占用鼠标。

**环境要求**

- **应用宝（Androws）**：Androws 已启动，里面打开红果短剧（包名 `com.kylin.read`）。脚本会自动探测 `C:\Program Files\Tencent\Androws\Application\*\adb.exe`（取最新版本目录），找不到时退回 PATH 里的 `adb`。
  - **必须先开启 ADB 调试**：应用宝 5.10.27.10 起出于安全原因默认关闭 ADB，入口是隐藏的——打开应用宝 → **设置** → 连续点击 **「性能」7 次** 弹出「开发者模式」→ 勾选 **开启开发者模式 / ADB 调试** 并保存（打开一次后卸载前永久生效，见[官方说明](https://sj.qq.com/faq/windows/20250701/how-to-open-adb.html)）。没开的话本地端口会报 `10061 目标计算机积极拒绝`，Hub 里本地应用宝显示离线。
  - **端口不固定**：应用宝优先尝试 `127.0.0.1:5555`，若该端口被 Hyper-V / WSL 的 TCP 保留段占用（绑定报 `WSAEACCES`），会自动退到备用端口（如 `127.0.0.1:15118`）。Hub 与 `hg_skip.ps1` 会自动从应用宝最新 `logs\Androws.log` 里的 `adb proxy server listening on port: N` 读取实际端口，并把 `selected.txt` 中的旧 loopback 端点迁移过去，无需手填 `devices.txt`。
  - 验证：`"<应用宝安装目录>\adb.exe" connect <实际端口>`，出现 `connected to ...` 即正常；随后点 Hub 的「搜索设备」。
- **手机 / 平板**：安装红果免费短剧（包名 `com.phoenix.read`），开启「开发者选项 → USB 调试」。小米 / HyperOS 还需打开「USB 调试（安全设置）」，否则无法模拟滑动；首次连接要在手机上点「允许 USB 调试」。
- 手机需**亮屏并解锁**，在红果里播放剧集；熄屏或锁屏时会自动暂停动作（日志 `HB standby ui=asleep / locked`），避免误触唤醒或解锁。

**连接手机 / 平板**

- **USB**：插上数据线即可，`adb devices` 出现 `device` 状态后脚本会在 10 秒内自动认出并开始工作。
- **无线（Android 11+）**：手机 / 平板打开「无线调试」→ 点「使用配对码配对设备」，把弹窗里的 `IP:端口` 和 6 位配对码填进主界面「红果跳广告 · 设备管理」里的 **配对设备**（搜索框右侧按钮，点开是内联表单，填完点「配对」或按回车，不用敲命令行）。配对成功后 Hub 会**自动扫描该设备的无线调试连接端口并连接**（Android 的配对端口和连接端口不是同一个，而且部分 adb 构建的 mDNS 不可用、部分网络拦组播，所以脚本直接探测 30000–61000 端口段，约 15–20 秒），连上后把 `IP:连接端口` 自动写进 `HG\devices.txt`，设备随即出现在列表里。也可以在命令行手动配对：
  ```bat
  adb pair 手机IP:配对端口
  adb connect 手机IP:无线调试端口
  ```
  如果平板关掉过「无线调试」或重启，连接端口会变化：此时点 **搜索设备**，Hub 发现保存的无线设备离线且主机能 ping 通时，会自动重新扫描端口并更新 `HG\devices.txt`。也可以手动把无线调试主页显示的 `手机IP:端口` 写进 `HG\devices.txt`（每行一个，不入库）。
- **无线（Android 10 及以下）**：先 USB 连接，执行 `adb tcpip 5555`，拔线后把 `手机IP:5555` 写进 `HG\devices.txt`。

诊断：`powershell -File HG\hg_skip.ps1 -Once` 跑一轮发现 + 轮询就退出，并打印当前在线设备。

**在功能页直接查看 / 勾选要管的设备**

选中「红果跳广告」后，右侧直接显示「红果跳广告 · 设备管理」面板，一眼就能看到当前正在给哪些设备自动滑广告：

- 启动托盘时自动扫描一次，之后每 15 秒自动刷新（不用手动点）；也可以点「搜索设备」立即重新发现应用宝窗口与 USB / 无线设备，输入框按设备名或序列号实时过滤。
- **界面不卡顿**：设备扫描（含 `adb connect`、mDNS、型号查询，实测一轮约 7 秒）走独立隐藏子进程，进程状态查询（WMI）走后台线程缓存，UI 线程只读结果；定时器有重入保护，启动/停止等待期间也不会堆积阻塞。
- 同一台设备如果同时出现本地序列号和 TCP 端点（比如应用宝的 `emulator-5554` 和 `127.0.0.1:5555`），按 `ro.serialno` 自动去重只保留一张卡片（优先本地序列号），不会重复划屏。
- 每台设备显示图标、名称、序列号与在线状态，点卡片或复选框即可勾选，改动**立即生效**（写入 `HG\selected.txt`，不用另点保存，也不用停启功能）。
- 面板中的「当前自动滑动」一行直接列出已勾选的设备；右侧显示「已选 M / N 台」及「全选 / 清空」快捷操作。
- 默认「全部设备」：没写选择文件时所有在线设备都会被自动划广告，多台同时生效，每台独立维护冷却与计数。
- 只勾部分设备：`HG\selected.txt` 每行一个设备序列号（不入库），未勾选的设备不会被自动滑动。
- 「全选」即恢复「全部设备」（清空选择文件）；已勾选但暂时离线的设备会带「离线」标记保留，重新连上后仍生效。
- 选择是热加载的：`hg_skip.ps1` 每 10 秒重读一次 `selected.txt`，日志会记 `device filter: ...`、`device excluded: ...`。

**工作原理**

- 每 10 秒扫描一次 `adb devices`（以及 `adb mdns services`、`devices.txt`），发现 / 掉线记 `device online / offline`；每台设备独立维护 display、分辨率、冷却时间和每分钟次数，每 300ms 轮询一轮。
- 每台设备上找 `com.kylin.read`（应用宝）或 `com.phoenix.read`（手机 / 平板）的可见窗口，动态识别其 display 与 `cur=WxH`（display 编号和横竖屏尺寸随窗口变化，每 10 轮复核一次）。
- **竖屏**：`uiautomator dump` 读取 UI 树，命中「上滑继续观看短剧 / 上滑继续看短剧」提示或带有效 bounds 的「广告」角标即判定为广告；若只看到「可继续上滑观看」倒计时文案，则先等倒计时结束再滑。
- **横屏（应用宝模拟器）**：横屏下 `uiautomator` 经常报 `could not get idle state`，改为优先截屏做像素判定：
  - `edge-bars`：竖版素材居中，左右两侧纯黑边栏占比 > 85%；
  - `edge-cta`：铺满全屏的横屏视频，右下角应用自绘的橙色「查看详情」按钮像素占比 > 6%。
  - UI 树仅每 8 轮兜底一次。
- **横屏（手机 / 平板）**：不用像素判定（普通横屏播放本来就是竖版素材加黑边，还有 App 自绘的橙色金币按钮，像素规则会误判），只用 UI 树判定：命中上滑提示、`content-desc="广告"` 角标才算广告。
- 命中后通过 `adb shell input swipe` 垂直上滑（应用宝的虚拟 display 会带 `-d <display>`，手机的 0 号 display 用标准命令，兼容旧版 Android），冷却 2 秒、每分钟最多 6 次，兼顾快速跳过与防连续误划。
- 日志写在 `HG\hg_skip.log`，每行带 `[设备型号]` 前缀：`SWIPE <来源> ...` 为实际滑动记录，`HB ...` 为每 60 秒心跳（含判定指标，便于调阈值）。

### 红果置顶（`TOPMOST/`）

让 Androws 里的红果窗口始终显示在其他窗口之上，切去别的窗口时不会被盖住。

- 每隔 1 秒枚举窗口，匹配 `Androws` 进程、标题含「红果」的可见窗口，调用 `SetWindowPos(HWND_TOPMOST)` 置顶；不改窗口位置大小、不抢焦点。
- 窗口被关掉或重建会自动重新发现并重新置顶；停止功能时会取消置顶。
- **启动会弹一次 UAC**：Androws 以管理员身份运行，Windows 的 UIPI 机制不允许普通权限进程修改高权限窗口的层级，所以点「启动」时由 `topmost_elev.ps1` 请求提权，在 UAC 弹窗点「是」即可。
- **停止不需要 UAC**：`topmost_stop.ps1` 只写一个 `stop.flag` 标志文件，管理员权限的置顶进程每秒检查一次，看到标志就取消置顶（`CLEAR 0x...`）并退出，同时删除 `topmost.pid`。
- **运行状态靠 PID 文件**：worker 以管理员身份运行，其命令行对普通权限的托盘不可见，不能靠 `match` 判断存活；`topmost.ps1` 启动时把自身 PID 写入 `TOPMOST\topmost.pid`、退出时删除，托盘读取该文件并用 `Get-Process` 确认进程仍在，导航圆点与操作条徽章才会正确显示「运行中 + PID」，停止后及时回到「已停止」。
- 日志写在 `TOPMOST\topmost.log`：`PIN 0x... <标题>` 为置顶记录，`CLEAR 0x...` 为取消置顶，`HB pinned=N found=M` 为每 60 秒心跳。

## 目录结构

```
ufrog-toys/
├─ start.bat                 # 根目录一键启动（无黑窗，等价于 Hub\start-hub.bat）
├─ uFrogToys.lnk             # 本地快捷方式（图标 hub.ico，不入库）
├─ Hub/                      # 托盘主程序
│  ├─ hub_tray.ps1           # 主程序（PowerShell 5.1 + WinForms，纯 ASCII + CRLF）
│  ├─ hub_theme.ps1          # UI 标准：颜色/字号/尺寸 token 与可复用控件工厂
│  ├─ hub_devscan.ps1        # 后台设备发现子进程（结果写 devscan.json，不阻塞界面）
│  ├─ hub_ui.json            # 界面文案（UTF-8）
│  ├─ hub.ico                # 多尺寸图标（16 ~ 256）
│  ├─ start-hub.bat          # 双击启动（无黑窗）
│  ├─ launch.vbs             # 由 wscript 隐藏派生 PowerShell
│  └─ docs/screenshot.png
├─ HG/                       # 内置功能示例：红果跳广告
│  ├─ feature.json
│  ├─ hg_skip.ps1            # 多设备轮询 + 广告判定 + 上滑
│  ├─ hg_devices.ps1         # 设备发现 / 勾选持久化（由 Hub 后台扫描子进程调用）
│  ├─ hg_stop.ps1 / hg_stop.bat
│  ├─ hg_start.bat
│  ├─ devices.txt            # 可选：无线设备地址（本地配置，不入库）
│  ├─ hg_find_port.ps1       # 配对/重连时探测无线调试连接端口（隐藏子进程）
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
| `name` | 否 | 导航项与操作条标题，默认取目录名 |
| `desc` | 否 | 功能描述（无 `featDesc` 短描述时用于操作条） |
| `group` | 否 | 分组标签，默认「其他」 |
| `start.cmd` / `start.args` | 是 | 启动命令与参数数组（默认 `powershell.exe`） |
| `stop.cmd` / `stop.args` | 否 | 停止命令与参数数组 |
| `match` | 否 | 正则表达式，用于匹配进程命令行判断是否在运行；留空则始终显示「已停止」 |
| `pidFile` | 否 | 功能把自己的 PID 写入该文件（路径同样支持 `${dir}`）；设置后优先用「PID 文件 + 进程是否存在」判断运行状态，适合提权后命令行不可见的进程 |
| `elevated` | 否 | `true` 表示启动需要管理员确认（UAC）：托盘会弹气泡提示，状态确认超时从 12 秒放宽到 40 秒 |
| `log` | 否 | 日志文件路径，界面「日志」按钮（点击用记事本打开该文件）与底部面板显示其最后 60 行 |

说明：

- 占位符：`${dir}` 替换为该功能目录的绝对路径，`${root}` 替换为项目根目录。
- 启动/停止命令都由主程序以隐藏窗口方式派生，不会弹黑窗；`match` 写对了导航圆点和操作条徽章才能正确显示运行状态和 PID。
- 以 `.` 开头的目录和 `Hub` 自身会被跳过。
- 高权限进程（UAC 提权之后）的命令行对普通权限的托盘不可见，`match` 会匹配不到；这类功能请让脚本把自己的 PID 写入 `pidFile`（可参考 `TOPMOST/topmost.ps1`）。
- 托盘退出时会依次调用所有「运行中」功能的 `stop` 命令，并最多等待 4 秒确认它们退出。

## 常见问题

- **双击 `start.bat` 没反应？** 程序是单实例的，托盘里已有图标就不会再开第二个；看一眼托盘区或溢出面板。
- **关掉窗口程序还在跑？** 这是设计行为，关闭只是隐藏到托盘，功能会继续运行。彻底退出请右键托盘图标 →「退出（停止全部功能）」，会先停掉所有运行中的功能再退出。
- **本地应用宝搜不到 / `adb connect 127.0.0.1:5555` 报 10061？** 两种情况：① 新版应用宝默认关闭 ADB，需在「设置」里连点「性能」7 次解锁开发者模式并勾选 ADB 调试，然后重启应用宝；② 开发者模式已开但 5555 仍拒绝连接，用 `netsh interface ipv4 show excludedportrange protocol=tcp` 看 5555 是否落在 Hyper-V / WSL 保留段内——这时应用宝会改用备用端口（如 15118），Hub 会自动识别并迁移勾选，点「搜索设备」即可，不用改端口（详见「环境要求」）。
- **开机自启存在哪？** `%APPDATA%\Microsoft\Windows\Start Menu\Programs\uFrog Toys.lnk`，取消勾选即删除。
- **脚本执行策略/杀软提示？** 启动参数已带 `-ExecutionPolicy Bypass -NoProfile`，只执行本目录内的脚本。
- **手机 / 平板能识别到广告但滑不动，日志里是 `SWIPE FAILED ... reason=INJECT_EVENTS`？** 系统拒绝了 ADB 模拟输入。小米 / HyperOS 需在「开发者选项」里额外打开 **USB 调试（安全设置）**（允许通过 USB 调试修改权限或模拟点击），打开后脚本立刻恢复，无需重启；其他品牌检查是否关闭了「USB 调试（安全设置）」类选项或开启了「禁止模拟点击」。
- **修改脚本后界面错乱或报错？** `hub_tray.ps1`、`hub_theme.ps1`、`hub_devscan.ps1` 需保持纯 ASCII + CRLF（PowerShell 5.1 读无 BOM 的 UTF-8 会按 GBK 解析），中文文案统一放在 `hub_ui.json`；界面样式请复用 `hub_theme.ps1` 的 token 与控件工厂。

## 声明

本项目仅供个人学习与研究使用，与任何平台或应用无关，请勿用于商业用途。使用本工具产生的一切后果由使用者自行承担。

## 许可证

[MIT](LICENSE) © 2026 ufrog
