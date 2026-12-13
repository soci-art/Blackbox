# Blackbox

在手机上读「设置 → 隐私与安全性 → 分析与改进」里的全部分析日志，按 app 归类，汇总崩溃、内存不足（Jetsam）和卡死。

- **只读**：不修改、不删除任何系统文件。
- **访问方式**：经 [hotd0g](https://github.com/lostfnm/hotd0g) 取得 `/private/var/mobile/Library` 的只读沙盒扩展，一次授权覆盖 `Logs/CrashReporter` 整个目录。
- **签名要求**：`application-identifier` 必须以 `.<bundle id>` 结尾（精确 App ID = 你的 bundle id，或通配符 profile）。不匹配时 hotd0g 的连接会在 1 ms 内被拒。

## 数据来源

`/private/var/mobile/Library/Logs/CrashReporter/`（含 `Retired/`）：

| 后缀 / bug_type | 含义 |
|---|---|
| `*.ips` + `bug_type=109/210` | 应用崩溃 |
| `*.ips` + `bug_type=298` | 内存不足（Jetsam），含被杀的进程与内存压力 |
| `*.ips` + `bug_type=309/288` | 卡死 / 自旋 |

`.ips` 是两段 JSON：第一行 header（`bug_type`、`timestamp`），空行之后是报告主体（`procName`、`bundleInfo.CFBundleIdentifier`、`exception`、`processes`）。

## 构建

需要 [XcodeGen](https://github.com/yonsson/XcodeGen)：

```sh
xcodegen generate
xcodebuild -project Blackbox.xcodeproj -scheme Blackbox \
  -configuration Release -sdk iphoneos ARCHS=arm64 \
  CODE_SIGNING_ALLOWED=NO
```

产物是未签名 `.app`，自签打包成 ipa。

## 许可

GPL-3.0。`Sources/Access/Hotd0gShim.{h,m}` 来自 [huami1314/BattLab](https://github.com/huami1314/BattLab)（GPL-3.0），后者移植自 [lostfnm/hotd0g](https://github.com/lostfnm/hotd0g)。
