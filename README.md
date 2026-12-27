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

在 Androws（腾讯应用宝电脑版）运行的红果短剧中自动上滑跳过广告，不抢 Windows 焦点、不占用鼠标。

**环境要求**

- Androws 模拟器已启动，并在里面打开红果短剧（包名 `com.kylin.read`）。
- `HG\hg_skip.ps1` 顶部的 `$ADB` 默认写死为本机路径 `C:\Program Files\Tencent\Androws\Application\5.10.8300.6982\adb.exe`，如果你的 Androws 版本不同，请改成实际路径（`DEV` 默认 `127.0.0.1:5555`）。

**工作原理**

- 每 800ms 轮询一次，动态识别 `com.kylin.read` 窗口所在的 display 及其分辨率（display 编号和横竖屏尺寸都会随窗口变化，每 10 轮复核一次）。
- **竖屏**：`uiautomator dump` 读取 UI 树，命中「上滑继续观看短剧」提示或带有效 bounds 的「广告」角标即判定为广告。
- **横屏**：横屏下 `uiautomator` 经常报 `could not get idle state`，改为优先截屏做像素判定：
  - `edge-bars`：竖版素材居中，左右两侧纯黑边栏占比 > 85%；
  - `edge-cta`：铺满全屏的横屏视频，右下角应用自绘的橙色「查看详情」按钮像素占比 > 6%。
  - UI 树仅每 8 轮兜底一次。
- 命中后通过 `adb shell input -d <display> swipe` 垂直上滑，冷却 6 秒、每分钟最多 3 次，避免过渡帧被连续划走。
- 日志写在 `HG\hg_skip.log`，`SWIPE <来源> ...` 为实际滑动记录，`HB ...` 为每 60 秒心跳（含判定指标，便于调阈值）。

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
│  ├─ hg_skip.ps1            # 轮询 + 广告判定 + 上滑
│  ├─ hg_stop.ps1 / hg_stop.bat
│  ├─ hg_start.bat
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
