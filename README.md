# Blackbox

在手机上读「设置 → 隐私与安全性 → 分析与改进」里的全部分析日志：按 app 归类崩溃、内存不足（Jetsam）和卡死，并从每天一份的 `Analytics-*` 里读出电池底层遥测。

- **只读**：不修改、不删除任何系统文件。
- **访问方式**：经 [hotd0g](https://github.com/lostfnm/hotd0g) 取得 `/private/var/mobile/Library` 的只读沙盒扩展，一次授权覆盖 `Logs/CrashReporter` 整个目录。
- **签名要求**：`application-identifier` 必须以 `.<bundle id>` 结尾（精确 App ID = 你的 bundle id，或通配符 profile）。不匹配时 hotd0g 的连接会在 1 ms 内被拒。

## 编号

报告第一行的 `bug_type` 决定它是什么：`109/210/211` 崩溃、`288` 自旋、`298` 内存不足、`308/309` 卡死、`202` 诊断现场。app 里每一行记录都带编号和一句人话，标题右侧的 ⓘ 是完整对照表（还有 `exception.type`、信号、`termination.namespace`）。

## 界面

一套「飞行记录仪」的语汇，不是仪表盘堆卡片：

- **时间带**：最近 14 天，一天一根竖条，按崩溃 / 内存 / 卡死比例堆叠。它是页面的标题，替代四个数字方块。
- **每行 app 的分隔线就是数据**：那根 3pt 的横条按各类事件的比例上色，列表里没有一条装饰用的横线。
- **两套皮肤**：浅色是「纸 + 墨」，深色是「石墨 + 暖白」，默认跟随系统，标题右侧可锁定浅色或深色。
- **三种图标**：浅色、深色、着色（tinted），随系统外观自动切换。
- **电池**：一格电池画出真实保持率，下面是一张表——循环、内阻、电芯来源、温度；点进去还有 Ra 内阻表、每日满充容量趋势和全部原始字段。

## 设备

「设备」一段读的是系统本身的接口（`sysctl`、`UIScreen`、`FileManager`、`AVCaptureDevice`）：机型、型号标识、系统与内核、内存、存储、屏幕逻辑尺寸/物理像素/刷新率/色域、摄像头位置与镜头类型、热状态。

**读不到的部分也写在界面上**：屏幕面板厂商（BOE / 三星 / LG）只存在于内核 IORegistry 对象，没有文件也没有公开 API；摄像头的传感器与模组供应商同样不公开。这里不拿型号去猜。

## 数据来源

`/private/var/mobile/Library/Logs/CrashReporter/`（含 `Retired/`）：

| 后缀 / bug_type | 含义 |
|---|---|
| `*.ips` + `bug_type=109/210` | 应用崩溃 |
| `*.ips` + `bug_type=298` | 内存不足（Jetsam），含被杀的进程与内存压力 |
| `*.ips` + `bug_type=309/288` | 卡死 / 自旋 |
| `Analytics-YYYY-MM-DD-*` | 每日汇总，`last_value_*` 里是电池 gas gauge 遥测 |

`.ips` 是两段 JSON：第一行 header（`bug_type`、`timestamp`），空行之后是报告主体（`procName`、`bundleInfo.CFBundleIdentifier`、`exception`、`processes`）。

## 构建

需要 [XcodeGen](https://github.com/yonsson/XcodeGen)：

```sh
xcodegen generate
xcodebuild -project Blackbox.xcodeproj -scheme Blackbox \
  -configuration Release -sdk iphoneos ARCHS=arm64 \
  CODE_SIGNING_ALLOWED=NO
```

产物是未签名 `.app`，自签打包成 ipa。Codemagic 工作流 `blackbox-ipa` 手动触发，不随推送自动出包。

图标由 `tools/make_icons.py` 纯 Python 生成（不依赖 PIL），三版一次画出：

```sh
python3 tools/make_icons.py
```

## 许可

GPL-3.0。电池解析（`Sources/Core/BatteryReader.swift`）移植自 [huami1314/BattLab](https://github.com/huami1314/BattLab)（GPL-3.0）。`Sources/Access/Hotd0gShim.{h,m}` 来自 [huami1314/BattLab](https://github.com/huami1314/BattLab)（GPL-3.0），后者移植自 [lostfnm/hotd0g](https://github.com/lostfnm/hotd0g)。
