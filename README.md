# Peach iOS Test

**简体中文** · [English](./README_EN.md)

![Platform](https://img.shields.io/badge/Platform-iOS%2017.0%2B-coral)
![Swift](https://img.shields.io/badge/Swift-6.0-F05138)
![UI](https://img.shields.io/badge/UI-SwiftUI-0A84FF)
![Playback](https://img.shields.io/badge/Playback-AVPlayer%20%2B%20VLCKit%204.0-5E5CE6)

面向自托管 **Peach 媒体服务端** 的独立原生 SwiftUI iPhone 客户端。支持局域网 HTTP 与公网 HTTPS 接入，覆盖首页推荐与跨设备续播、组合筛选馆藏、演员/标签实体索引、AVPlayer + VLCKit 双引擎原片直放、沉浸连播、二维播放墙及个人互动记录。

| 基本信息 | 说明 |
| --- | --- |
| 应用名称 | `Peach Test`（工程名 `PeachTest`） |
| Bundle ID | `com.axcz1.peachios.test` |
| 系统与架构 | iOS 17.0+ · iPhone ARM64（兼容 iOS 26+ Liquid Glass 与宽屏 / iPhone Duo 布局） |
| 服务端兼容 | Peach `0.52.0+`（自动探测服务端版本并按能力渐进解锁 `0.59`–`0.65+` 特性） |
| 分发产物 | 无签名 `Peach-iOS-Test-unsigned.ipa`（独立于 `NAS-ios` 工程） |

---

## 核心特性

### 1. 四栏架构与自适应布局
- **首页 · 馆藏 · 索引 · 我的**：窄屏采用底部毛玻璃导航栏；宽屏与 iPhone Duo 自动切换为右侧悬浮毛玻璃导航栏（iOS 26+ 原生 Liquid Glass，旧版自动磨砂回退）及右上侧避障返回按钮。
- **独立首页（Highlights）**：并行加载跨设备**继续观看**、**最近入库**横向画廊，以及可换组的双层 **Mix 相似作品连播大卡片**（支持一键连播或点选队列任意单集起播）。
- **SFW 柔焦模式**：首页、馆藏与「我的」页面支持一键开启封面、头像与预览图柔焦模糊；SFW 状态下从首页发起播放会弹出二次确认保护。

### 2. 馆藏检索、组合筛选与预览
- **双密度自适应网格**：支持**大图模式**（1–2 列 3:4 海报卡，支持静音原片片段预览并在可视面积 ≥65% 时保持连贯播放）与**密集模式**（2–4 列自适应网格）一键切换。
- **搜索与组合筛选**：支持番号、片名、演员、标签检索与服务端搜索历史同步；高级筛选面板支持媒体库、观看状态、演员、厂牌、包含/排除标签（交集或并集）、发行年份、产地、画幅及评分/分辨率/体积/时长/次数区间。
- **已保存筛选**：支持将常用筛选条件保存在本机或同步至 Peach 服务端，并可作为动态队列直接连播。
- **实体索引与原地筛选**：涵盖演员、厂牌、标签、系列、创作者名册及实体收藏；进入演员等实体主页后支持页内标签原地交集筛选，返回时保留滚动位置。

### 3. 双引擎原片直放与多形态播放
- **AVPlayer + VLCKit 原片直放**：按 HTTP Range 直接读取原视频流，优先采用系统 `AVPlayer` 硬解；遇到 MKV 或系统不支持的封装/编码时自动切换 `VLCKit 4.0`（支持软解兜底、`:clock-master=input` 即时倍速切换与 `VLCAVSampleAudioSyncBridge` 音频时钟同步补偿），不回退服务端 HLS 转码。
- **三种播放体验**：
  - **普通播放器**：支持来源列表自动续载与 Mix 相似作品动态队列面板、实时读取网速与系统时钟、视频规格与解码器状态显示、进度条高潮时间点标记与缩略图预览、横竖屏切换及系统画中画（PiP）。
  - **沉浸模式（随机连播）**：基于当前筛选拉取固定随机种子分页队列，全屏上下翻页即播，与普通播放共享全屏控制栏及小窗切换。
  - **二维播放墙（Video Wall）**：还原 4 套 12 格几何模板，支持二维平移缩放、聚焦放大重排、封面/缩略图切换、独立声音开关及无筛选无限探索。
- **精细手势控制**：
  - 左 / 中 / 右分区双击（快退 / 播放暂停 / 快进，连续单击自动累加时间窗并显示累计秒数）。
  - 画面左右横滑进度预览（可在「我的 → 播放手势」中独立调节快进与快退灵敏度 `1–100`）。
  - 长按 `250ms` 触发 `2×` 倍速，松手即恢复 `1×`。
  - 画面左右侧上下滑动调节亮度与音量，竖屏下滑关闭播放器。

### 4. 作品详情、个人记录与双轨缓存
- **个人记录与标签编辑**：支持五星评分（0–100 分，复点清除）、**记一次高潮**（实时计数、防重单次撤销及播放时间点标记）、喜欢 / 不合口味 / 看过了、稍后看书签、播放列表创建与续播，以及详情页直接搜索/增删标签（支持长按移除与撤销）和相似作品推荐。
- **预览胶片条与原尺寸抽帧**：详情页展示 30 帧时间轴预览，点击可从原时间点解码原尺寸画面、缩放查看并以 PNG 缓存。
- **双轨独立缓存**：
  - **详情原尺寸预览图（PNG）**：支持整库后台扫描缓存、断点续做与体积统计。
  - **进度条缩略图（WebP）**：通过滚动并发队列提前同步 Media Browser 已生成的小图，离开设置页仍可持续同步。
- **安全登录与脱敏日志**：登录密码保存在设备系统钥匙串（Keychain），会话过期自动续登，退出即清除；内置 1 小时滚动保留的脱敏运行日志（`ios-runtime.jsonl`）及断网补传机制。

---

## 服务端版本能力适配

客户端启动后会自动识别 Peach 服务端版本（`PeachVersion`），在低版本保持兼容、高版本自动开启扩展能力：

| Peach 版本 | 解锁能力 |
| --- | --- |
| `0.52.0+` | 基础馆藏浏览、全文检索、基础筛选与排序、实体索引、详情与标签编辑、原片播放、沉浸模式、播放墙、评分/高潮/喜欢/稍后看、只读任务与配置 |
| `0.59.0+` | 排除标签、评分与分辨率等列级组合筛选（`supportsColumns`） |
| `0.60.0+` | 文件体积、时长与观看/高潮次数等区间筛选（`supportsRanges`） |
| `0.63.0+` | 服务端同步保存筛选与筛选动态连播队列（`supportsFilterQueues`） |
| `0.64.0+` | 服务端播放历史与跨设备精准续播记忆（`supportsPlayerHistory`） |
| `0.65.0+` | 个人清单视图与状态过滤（「我喜欢的」「不合口味」「看过了」，`supportsPersonalLists`） |

---

## 工程结构

```text
Peach-iOS-Test/
├── PeachTest/
│   ├── App/                 # 应用入口 (PeachTestApp) 与登录态根路由 (RootView)
│   ├── Core/                # 与 UI 解耦的核心模块（同时作为 SwiftPM PeachTestCore target）
│   │   ├── PeachAPI.swift           # 服务端 REST 客户端、Cookie 会话与契约编解码
│   │   ├── PlaybackController.swift # 播放状态机、续播记忆、观看统计上报与小窗调度
│   │   ├── VLCOriginalPlayer.swift  # VLCKit 原片解码、帧级跳转确认与音频时钟同步桥接
│   │   ├── PlaybackQueue.swift      # 来源续载队列与相似作品 Mix 队列管理
│   │   ├── CatalogFilters.swift     # 服务端版本探测与高级组合筛选模型
│   │   ├── NavigationRailLayout.swift # 宽屏 / Duo 右侧导航栏与避障返回键几何计算
│   │   └── ...                      # 磁盘缓存、缩略图同步、手势序列、运行日志与脱敏
│   ├── Features/
│   │   ├── Auth/            # 登录页与钥匙串密码持久化
│   │   ├── Library/         # 独立首页 (Highlights)、馆藏网格、高级筛选面板与已保存筛选
│   │   ├── Browse/          # 演员/厂牌/标签/系列/创作者索引与实体详情页
│   │   ├── Detail/          # 作品详情、标签编辑器与相似作品推荐
│   │   ├── Player/          # 普通播放器、共享控制栏、动态队列面板与实时网速/规格状态
│   │   ├── Immersive/       # 全屏上下翻页随机连播模式
│   │   ├── Wall/            # 二维几何封面播放墙与聚焦视图
│   │   └── Account/         # 「我的」中心、个人清单、统计、播放手势、缓存同步、只读管理与日志
│   ├── Shared/              # Liquid Glass 组件、手势覆盖层、时间轴胶片条与远程图片视图
│   └── Resources/           # AppIcon 与配色资源
├── PeachTestTests/          # 24 组核心单元测试与音视频/HTTP 测试夹具 (Fixtures)
├── Configuration/           # Info.plist 配置
├── scripts/                 # 无签名 IPA 一键构建 (build-unsigned-ipa.sh) 与包结构校验 (verify-ipa.py)
├── Package.swift            # SwiftPM 核心库与宿主机快速单测配置 (PeachTestCore)
├── Podfile                  # CocoaPods 依赖声明 (VLCKit 4.0.0a25)
├── PeachTest.xcconfig       # 编译参数、Bundle ID 与 Swift 严格并发配置
└── codemagic.yaml           # Codemagic 云端无签名 ARM64 Release IPA 构建流水线
```

---

## 本地测试与构建

### 环境要求
- macOS 14.0+ 与 Xcode（含 iOS 17+ SDK）
- Swift 6.0+ 工具链
- CocoaPods（用于安装 `VLCKit`）
- Python 3（用于执行 IPA 结构与元数据校验脚本）

### 1. 运行核心单元测试（无需模拟器）
核心网络协议、筛选器、播放生命周期、连播队列、布局计算、缓存与日志脱敏均抽离在 `Package.swift` 的 `PeachTestCore` 中，可直接在宿主机快速运行：

```bash
swift test
swift test --configuration release
```

### 2. 在 Xcode 中打开工程
安装 CocoaPods 依赖后，务必通过生成的 `.xcworkspace` 打开：

```bash
pod install
open PeachTest.xcworkspace
```

### 3. 一键构建并校验无签名 Release IPA
仓库提供与 Codemagic CI 完全一致的构建与包校验脚本（依次执行 Debug/Release 核心单测、`pod install`、ARM64 Release 无签名编译、IPA 打包、`verify-ipa.py` 校验及 SHA256 生成）：

```bash
BUILD_NUMBER=1 bash scripts/build-unsigned-ipa.sh
```

构建完成后产物位于 `artifacts/`：
- `artifacts/Peach-iOS-Test-unsigned.ipa` — 无签名 iPhone ARM64 安装包（可使用自备签名工具签名安装）
- `artifacts/Peach-iOS-Test-unsigned.ipa.sha256` — 安装包 SHA256 校验值
- `artifacts/ipa-validation.json` — Bundle ID、架构、最低系统版本与包结构校验报告
- `artifacts/build-summary.txt` — 构建摘要信息

---

## 设计与安全边界

- **工程隔离**：本应用使用独立 Bundle ID（`com.axcz1.peachios.test`）与独立 Codemagic 构建工作流（`ios-unsigned-ipa`），不依赖、不覆盖 `NAS-ios` 工程及其构建产物。
- **生产馆藏保护（管理只读）**：「任务中心」与「数据管理与配置」仅提供只读状态查看，**不包含**文件删除、回收站清空、全库扫描/刮削触发、下载任务提交或服务端密码/隧道/公网配置修改操作。
- **隐私与凭据安全**：仓库不硬编码任何账号凭据或令牌；服务地址与密码仅保存在用户设备本机，运行日志在落盘与上传前均经过 `PeachLogRedactor` 自动脱敏。

---

## 相关文档

- [FEATURE-MATRIX.md](./FEATURE-MATRIX.md) — 与 Peach 网页端的功能及 API 逐项对照表
- [ACCEPTANCE.md](./ACCEPTANCE.md) — 历次构建产物记录与 iPhone 真机验收清单
- [HANDOVER.md](./HANDOVER.md) — 阶段构建演进、解码器调优基线与工程交接记录
