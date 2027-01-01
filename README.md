<div align="center">

<h1>Bangumi Player</h1>

<img src="macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_512.png" width="144" alt="Bangumi Player Logo" />

<br /><br />

<a href="https://github.com/SumilerJR/bangumi-player/releases/latest">
  <img src="https://img.shields.io/github/v/release/SumilerJR/bangumi-player?style=for-the-badge&color=F06292&label=Release" alt="Latest Release" />
</a>
<img src="https://img.shields.io/badge/Flutter-03A9F4?style=for-the-badge&logo=flutter&logoColor=white" alt="Flutter" />
<img src="https://img.shields.io/badge/Dart-00B4AB?style=for-the-badge&logo=dart&logoColor=white" alt="Dart" />
<img src="https://img.shields.io/badge/libmpv-6C3483?style=for-the-badge&logo=mpv&logoColor=white" alt="libmpv" />
<a href="LICENSE">
  <img src="https://img.shields.io/github/license/SumilerJR/bangumi-player?style=for-the-badge&color=E91E63" alt="MIT License" />
</a>

<p>
  基于 <code>Flutter</code> 与 <code>libmpv</code> 开发的开源、轻量级<strong>本地番剧桌面播放器</strong>。<br />
  面向高码率本地番剧（10-bit HEVC MKV、内封/外挂 ASS 特效字幕），深度整合 <strong>Bangumi 追番与自动点格子</strong>、<strong>多源弹幕</strong>与 <strong>Anime4K 实时超分</strong>，并内置跨平台自动更新。
</p>

</div>

## 支持平台

- **macOS**（Apple Silicon `arm64`，提供 `.dmg` 安装包，自包含支持 VapourSynth 滤镜的完整 `libmpv`）
- **Windows 10 / 11**（`x64` 便携版 `.zip`，自动更新时完整保留用户自置的 `vapoursynth64/` 插件目录）

## 屏幕截图

<table>
  <tr>
    <td colspan="2" align="center">
      <img alt="播放页（4K 超分与多源弹幕）" src="docs/screenshots/player.jpg" />
      <br />
      <sub>高画质弹幕播放页（Anime4K 实时超分 · 多源彩色弹幕 · 双语集名）</sub>
    </td>
  </tr>
  <tr>
    <td align="center">
      <img alt="我的追番" src="docs/screenshots/collection.jpg" />
      <br />
      <sub>我的追番（支持 Bangumi Open API v0 / Next API p1）</sub>
    </td>
    <td align="center">
      <img alt="新番放送与季度索引" src="docs/screenshots/season.jpg" />
      <br />
      <sub>新番放送与季度索引</sub>
    </td>
  </tr>
  <tr>
    <td align="center">
      <img alt="本地媒体库" src="docs/screenshots/library.jpg" />
      <br />
      <sub>本地媒体库（静默刮削 · 续播进度 · 特典折叠）</sub>
    </td>
    <td align="center">
      <img alt="全局番剧搜索" src="docs/screenshots/search.jpg" />
      <br />
      <sub>全局番剧搜索（⌘K / Ctrl+K）</sub>
    </td>
  </tr>
</table>

## 功能特性

### 本地播放与画质增强
- [x] `libmpv` 硬件解码与 10-bit HEVC MKV / 内封及外挂 ASS 特效字幕渲染
- [x] 按文件格式自动递归扫描同目录及无视频子目录中的外挂字幕与 `Fonts/` 字体（自动识别多字幕组子目录并按字幕组标注），按目录记忆字幕开关与轨道偏好
- [x] 切集无缝复用原生 `libmpv` 与 OpenGL 渲染上下文，销毁前静默排空帧回调与串行生命周期锁，保障 macOS 切集零闪退
- [x] 内置 **Anime4K v4.0.1** GLSL 实时超分辨率（4K 离屏纹理动态扩容，播放中零中断热切换）
- [x] 保留超分与字幕的双模式一键真帧截图（纯净画面 / 含弹幕完整画面），支持**自定义保存目录、子目录与文件命名模板**（默认按作品分目录 + `EP/SP` 英文编号 + 字母时间单位 + `DM` 标识，设置页提供参数插槽与实时预览）
- [x] 窗口与全屏统一的 **1.5s OSD 自动隐藏**（含暂停态；键盘操控不误弹控条）、统一复用悬浮浮窗（悬停与点击同效、音量图标点击静音/悬停竖向调音）、**右侧贴边竖条音量 HUD** 与**画面鼠标滚轮 / macOS 触控板双指调音**
- [x] 最高 **5.0x** 倍速播放、底部静默细进度条（不入截图）、自定义**大小跳**（小跳 5s / 大跳跳 OP 85s）、**长按 `→` 临时 3.0x 快进**、断点续播（暂停与退出零秒误差落盘）、防息屏锁与窗口尺寸位置记忆
- [x] 临近片尾切集提示、播完自动连播下一集与切集播报
- [x] 拖拽本地视频即播

### Bangumi 追番与自动点格子
- [x] **Open API v0** 与 **Next API p1** 一键全局切换（应对 `api.bgm.tv` 拥堵）
- [x] 我的追番海报墙、每日放送（默认定位今日，支持热度 / 排名 / 评分排序）、季度索引与全库番剧搜索（`⌘K` / `Ctrl+K`），海报卡片统一展示不限名次的站内排名、评分、单行标题、完整首播年份与右下角在看人数；按综合排名 / 大众评分检索自动过滤未上榜噪点并支持零结果回退
- [x] 融合「格子 / 详单」双视图的番剧详情页：头卡参考 Bangumi 网页排布（简介上移至社区标签上方可折叠、观看进度收至右栏、固定高度 10→1 评分分布图 + 固定顺序五态收藏横向占比图），支持顶栏一键直达 `bgm.tv` 网页、按真实类型独立分节展示 `SP / OP / ED / PV` 章节、中/日双语集名、逐集本地观看进度条、宽屏左右分栏单集弹窗（左侧简介与点格子 / 右侧全高单集吐槽楼中楼）与对齐 Bangumi 官方 380 字上限的评分吐槽编辑
- [x] **Bangumi 只读少写自动点格子状态机**：仅对「在看」番剧达到进度阈值后自动点亮单集，不误改整番收藏状态；内置防误拖 3 秒稳态校验、切集收尾与断网离线补点队列

### 本地媒体库与弹幕系统
- [x] 文件夹静默自动刮削（完整适配 `Open API v0` 与 `Next API p1`，支持正片与 `SPnn` 章节自动关联）与失效文件自动清理，全站按「正片 + SP / 特典」分类计数与排序，未关联特典 / OP / ED 按目录树折叠展示
- [x] 三路手动绑定工作流（整番绑定目录 / 指定集绑定文件 / 单文件匹配正片与 SP 并支持集数偏移）
- [x] 弹弹play 开放 API v2 直连鉴权与自定义反向代理切换（含反代缓存隔离防串番）
- [x] 「先匹配 Bangumi 条目 → 再精确拉取弹幕」两层匹配，适配 `danmu_api v1.23.0` 11 源（含 `弹弹play / B站 / 巴哈姆特 / Animeko / 动漫共和国 / 囧次元 / Lanerc / 5dm` 等），支持最多 12 轨动漫源优先流式拉取、按源配色区分与**跨轨道智能去重**
- [x] 内置纯 Dart **OpenCC 弹幕繁转简**、弹幕描边宽度与字重调节、时间偏移微调、**快退 / 跳转进度及暂停态跳转按时间轴精确回填在屏弹幕（防同轨重叠与高能弹幕雨抽样）**、彩色/位置/关键词/正则屏蔽规则持久化
- [x] 弹幕池 Gzip 压缩存储、24 小时过期自动清理与 100 条 LRU 上限维护

### 桌面体验与自动更新
- [x] 5 组横向滑动分类设置页（Bangumi / 弹幕 / 播放与画质 / 快捷键 / 关于与更新），支持全应用快捷键总览、组合键自定义录制、`Esc` 全局返回与再次点击当前栏目一键回首页
- [x] macOS 沉浸式标题栏、非聚焦窗口无缝悬停唤出控制栏、原生中文菜单栏（支持 `⌘,` 直达设置）与统一桌面/应用内图标
- [x] SQLite WAL 模式与分级日志落盘，降低后台磁盘写放大
- [x] 内置零限流 GitHub Releases 自动更新：HTTP `Range` 断点续传、独立线程 SHA-256 校验、macOS `.dmg` 与 Windows 便携版 `.zip` 原地替换与失败自动回滚
- [ ] Linux 桌面端打包支持
- [ ] 更多功能持续开发中

## 下载与安装

前往本仓库的 [Releases](https://github.com/SumilerJR/bangumi-player/releases/latest) 页面下载对应平台的最新安装包：

- **macOS (`arm64`)**：下载 `bangumi-player-<version>-macos.dmg`，将 `BangumiPlayer.app` 拖入「应用程序」文件夹。
- **Windows (`x64`)**：下载 `bangumi-player-<version>-windows-x64.zip`，解压后直接运行即可。

> [!TIP]
> **macOS 首次打开提示“已损坏 / 无法验证开发者”**
> 本项目为开源个人维护，暂未购入 Apple Developer 付费签名证书。如遇系统 Gatekeeper 拦截，在终端执行以下命令移除隔离属性后即可正常打开：
> ```bash
> xattr -cr /Applications/BangumiPlayer.app
> ```
> 安装完成后，后续新版本可直接在应用内「设置 → 检查更新」一键完成下载、校验与原地升级。

## 快捷键速览

以下为默认键位，均可在 **「设置 → 快捷键」** 中查看鼠标手势并录制自定义组合键，在 **「设置 → 播放与画质」** 中自定义大小跳时长与长按倍速：

| 快捷键 | 功能说明 |
| :--- | :--- |
| `⌘K` / `Ctrl + K` | 打开全局番剧搜索 |
| `⌘,` | 打开应用设置（macOS 菜单栏） |
| `Space` | 播放 / 暂停 |
| `←` / `→` | 小跳快退 / 快进（默认 5 秒，可自定义） |
| `长按 →` | 临时高倍速快进（默认 3.0x，松手自动恢复原速） |
| `⌘ + ←/→` / `Ctrl + ←/→` | 大跳快退 / 快进（跳 OP，默认 85 秒，可自定义） |
| `↑` / `↓` / 画面滚轮 / 触控板双指上下滑 | 音量增大 / 减小 5%（右侧贴边竖条实时指示，不弹出底部控条） |
| `S` | 纯净截图（保留超分与字幕，不含弹幕） |
| `Shift + S` | 完整截图（保留超分、字幕与弹幕） |
| `F` / 双击画面 | 切换全屏 |
| `Esc` | 返回上一页 / 关闭详情页（播放全屏时优先退出全屏） |

## Q&A

<details>
<summary>使用相关 Q&A</summary>

#### Q: 为什么没有内置在线番剧源？
A: 本项目的定位是**本地高画质番剧桌面播放器**，专注于服务本地收藏党（10-bit HEVC MKV、特效字幕、超分/补帧、Bangumi 点格子与弹幕同步），不内置任何在线流媒体采集规则。

#### Q: Bangumi 追番列表或详情页加载很慢甚至超时怎么办？
A: 当 `api.bgm.tv` 出现拥堵时，前往「设置 → Bangumi」填入你的 Bangumi 个人访问令牌（PAT），并将接口模式一键切换为 **`Next API p1`**，切换后会自动清理旧缓存并立即全局生效。

#### Q: 自动点格子会不会把我「想看」的番误改成「在看」，或拖进度条时误点亮？
A: 不会。状态机严格遵循**只读少写原则**：仅当番剧本身处于「在看」状态且连续正向播放达到进度阈值时才会点亮单集，绝不自动修改整部作品的收藏状态；拖动进度条跳入高进度区需连续正向播放满 3 秒才放行，防止回看或截图误触发。

#### Q: 如何启用弹幕？支持自建弹幕反代吗？
A: 前往「设置 → 弹幕」配置弹弹play 开放平台 AppId / AppSecret，或直接填入兼容弹弹play 协议的自定义反向代理地址即可使用。播放时会优先基于 Bangumi 条目信息精确定位对应剧集的弹幕源。

#### Q: 开启 Anime4K 超分后发热/掉帧怎么办？
A: 实时超分对 GPU 算力要求较高，因此软件**默认关闭**画质增强。建议按设备显卡性能在播放页按需选择效率档（如线条复原 1x 或均衡超分 Mode A）或关闭超分。

</details>

<details>
<summary>开发与构建 Q&A</summary>

#### Q: 如何在本地运行开发版本或执行测试？
A: 确保已安装 Flutter（Dart SDK `^3.10.0`）及对应桌面端构建工具链，执行下方「本地开发与构建」命令即可。更多模块划分与底层实现细节请参阅 [架构文档](docs/ARCHITECTURE.md)。

</details>

## 本地开发与构建

```bash
flutter pub get
dart run build_runner build
dart analyze --fatal-infos
flutter test
flutter run -d macos # 或 -d windows
```

推送形如 `v0.1.6` 的 Git Tag 后，GitHub Actions（[build.yml](.github/workflows/build.yml)）会自动执行静态分析与单元测试、构建 macOS `.dmg` 与 Windows 便携版 `.zip`、生成 `sha256sums.txt`，并自动发布对应的 GitHub Release。

## 隐私说明

本项目不收集任何用户行为数据，不集成任何第三方统计或遥测 SDK。你填写的 Bangumi 令牌、弹弹play 密钥及观影记录均仅保存在本机。

## 致谢

- [Bangumi](https://bgm.tv/) — 提供番剧条目、剧集元数据、社区讨论与收藏同步 API
- [弹弹play](https://www.dandanplay.com/) — 提供弹幕匹配与弹幕池开放 API
- [Anime4K](https://github.com/bloc97/Anime4K) — 提供开源实时动漫超分辨率 GLSL 着色器
- [media-kit](https://github.com/media-kit/media-kit) & [mpv](https://mpv.io/) — 提供跨平台高性能桌面媒体播放内核
- [canvas_danmaku](https://pub.dev/packages/canvas_danmaku) — 提供轻量高性能的 Flutter Canvas 弹幕渲染组件
- [Drift](https://drift.simonbinder.eu/) — 提供类型安全的本地 SQLite 持久化层
- [OpenCC](https://github.com/BYVoid/OpenCC) — 繁简转换词表与规则参考
- [Bettbox](https://github.com/appshubcc/Bettbox) — 跨平台零限流自更新架构参考

## 开源协议

本项目基于 [MIT License](LICENSE) 开源。使用本项目时请遵守所在地法律法规，所有本地媒体文件均由用户自行管理。
