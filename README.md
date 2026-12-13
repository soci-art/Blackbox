# Blackbox

> 一台手机上的「黑匣子」：只读地打开 iOS 的**分析数据**，把崩溃、内存不足、卡死按 app 归类，再从 `sysdiagnose` 里读出屏幕面板、电池电芯这类底层硬件标识。

全部读取走 [hotd0g](https://github.com/lostfnm/hotd0g) 拿到的只读沙盒扩展，**不写、不删任何系统文件**，也不需要越狱。

---

## 能做什么

**App 页 —— 事故清单**
- 按 app 归类崩溃（`bug_type` 109/210/211）、内存不足（298）、卡死（308/309/288）
- 顶部一条 14 天的时间带，按类型堆叠，一眼看出这台机器最近在什么时候出过事
- 每条事件都带编号和一句人话（`309` → 主线程长时间不响应，被判定挂起），标题栏 ⓘ 是完整对照表

**事件页 —— 时间线**
- 把每一份文件里的事件摊平成按天分组的时间线，点开能看到它来自哪一份 `.ips`

**文件页 —— 证据**
- 磁盘上每一份分析日志都在清单里，解析失败的也留位置（标「未解析」）
- 同名文件按前缀归组（`JetsamEvent-*` → `JetsamEvent`），组 → 文件 → 明细三级，几千份也不卡

**电池页 —— 容量与健康**
- 真实保持率（满充 ÷ 这块电芯自己的历史峰值，永远 ≤ 100%）
- 循环次数、内阻 Ra 表、Qtrend、温度、电芯是否原装、生产周
- 数据来自每天的 `Analytics-*.ips`

**硬件页 —— 设备与水印**
- 机型 / 内存 / 存储 / 屏幕尺寸与刷新率 / 摄像头镜头类型 —— 系统接口直接读
- **面板厂商**：从 `sysdiagnose` 的 `raw-panel-serial-number` 前缀对照（`G9N` → 三星显示）
- 面板序列号、盖板序列号、光感序列号、内存颗粒厂商、Wi-Fi 芯片编号、电芯序列号与厂商码
- 导入一次就记住，不必每次重来

## 导入 sysdiagnose

硬件标识不在 CrashReporter 那批固定文件里，在 `sysdiagnose` 包的 `ioreg/IODeviceTree.txt` 里。

1. **触发**：按住右侧电源键不放，同时按一下音量加和音量减，保持约 1 秒；或辅助触控里把某一项换成「分析」，点圆点触发
2. **等** 5–10 分钟生成
3. **取**：设置 → 隐私与安全性 → 分析与改进 → 分析数据 → 搜索 `sysdiagnose` → 分享 → 存储到「文件」
4. **导**：硬件页 → 导入分析文件 → 选那个 `.tar.gz`（app 自己解 gzip + tar，不用先解压）

包很大（几百 MB）也不怕：解包是流式的，只收 `ioreg` / 设备树 / `Analytics-*` 这类有小体积上限的文件，解析在后台线程跑。

## 安装

Release 里是**未签名** ipa，需要自行签名后安装（SideStore / AltStore / Xcode / 自签工具均可）。

签名有个硬要求：`application-identifier` 必须以 `.<bundle id>` 结尾，也就是用**通配符 profile** 签，或者让 bundle id 等于 profile 里的精确 App ID。不匹配时 hotd0g 的连接会在 1 ms 内被拒，页面会停在「读不到分析日志」。

## 版本号约定

- `MARKETING_VERSION` 是给用户看的版本（1.0.2）；`CURRENT_PROJECT_VERSION` 是构建号
- **升版本号时，构建号重置为 1**：`1.0.2 → 1.0.3 (1)`，同一版本内再构建才往上加（1.0.3 (2)）

## 构建

需要 [XcodeGen](https://github.com/yonsson/XcodeGen)：

```sh
xcodegen generate
xcodebuild -project Blackbox.xcodeproj -scheme Blackbox \
  -configuration Release -sdk iphoneos ARCHS=arm64 \
  CODE_SIGNING_ALLOWED=NO
```

CI 用 Codemagic（`codemagic.yaml` 的 `blackbox-ipa` 工作流，手动触发），产物是未签名 ipa。

图标由 `tools/make_icons.py` 纯 Python 生成（不依赖 PIL），一次画出亮色 / 暗色 / 着色三版：

```sh
python3 tools/make_icons.py
```

## 关于「面板厂商」这类判断

- 前缀对照表是社区长期积累的经验映射，**不是 Apple 官方字段**，界面上会标明出处
- 表里没有的前缀只显示原始序列号，不硬编一个厂商名
- 摄像头传感器与模组厂商、NAND 闪存供应商在用户态读不到，界面上直接写「读不到」，不按机型推测

## 许可

GPL-3.0。

- `Sources/Access/Hotd0gShim.{h,m}` 取自 [huami1314/Facet](https://github.com/huami1314/Facet)（GPL-3.0），它又来自 [huami1314/BattLab](https://github.com/huami1314/BattLab)，上游是 [lostfnm/hotd0g](https://github.com/lostfnm/hotd0g)
- 令牌持久化（`Sources/Core/LogAccess.swift`）借自 Facet 的 `Hotd0g.swift`：把已拿到的只读扩展重新签成 token 存盘，下次直接 consume，不再每次去敲 `siriactionsd`
- 电池遥测的解析思路同样来自 BattLab
