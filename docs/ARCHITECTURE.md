# 架构说明文档

`bangumi-player` 采用 **Feature-First（按业务特性垂直分层）+ `core/` 共享基础设施层** 的 Flutter 主流跨端架构。

## 目录结构

- `lib/app/`：
  - 使用 `GoRouter` 管理顶层路由：追番首页 `/`、新番放送与季度索引 `/season`、全局搜索 `/search`、本地媒体库 `/library`、播放工作台 `/player` 和设置 `/settings`，共用左侧常驻自适应导航（展示统一 `assets/images/app_logo.png` 品牌图标；宽屏左侧纵向 `NavigationRail`、窄屏底部 `NavigationBar`，全屏播放时自动隐藏，支持全局 `⌘K` / `Ctrl+K` 快捷检索、`Esc` 全局返回、再次点击当前栏目退回栏目首页与「设置」更新红点提示），并通过 `AppLifecycleListener.onExitRequested` 在应用退出前立即刷盘播放进度与待写日志。
  - `VerticalTabTransitionPage`：按导航索引方向感知切换动效（宽屏上下滑动、窄屏左右滑动，尊重系统减弱动效）。
  - `BangumiTheme`、`BangumiToast`、`BangumiPopupMenu`：统一樱花粉视觉主题、顶部毛玻璃轻提示、自定义弹出菜单与共用悬浮浮窗骨架（`BangumiPopoverPanel` / `BangumiPopoverBadge`）。
- `lib/core/`：
  - `constants/`：默认 API 域名、GitHub 仓库标识、编译期 `--dart-define` 与运行期 `package_info_plus` 自动读取并严格校验的 SemVer 版本号（`APP_VERSION` / `APP_ASSET_SUFFIX`）、Bangumi `User-Agent` 模板与自动点格子阈值。
  - `logging/`：`AppLogger` 分级日志模块（`debug / info / warning / error / off`；`debug / info` 经 `kDebugMode` 守卫支持 Release AOT 裁剪，250ms 缓冲批量落盘与 512 KiB 轮转，Release 仅记录告警与错误）。
  - `database/`：使用 Drift（schema v3，事务化幂等升级并防 `duplicate column` 重复加列）管理媒体目录、目录绑定、番剧条目、本地文件（含 `episode_type` 区分本篇/SP/特典）、弹幕缓存和同步队列六张表，开启 SQLite `WAL` 模式与 `synchronous = NORMAL` 降低写放大。
  - `network/`：Dio 客户端、系统代理自动解析器（`SystemProxyResolver`）、图片缓存收敛配置与弹弹play v2、Bangumi v0 鉴权拦截器。
  - `player/`：`PlayerEngine` 抽象接口、`MpvPlayerEngine`（`media_kit` 实现，切集复用原生 `Player` / `TextureHW`、全局生命周期串行锁与销毁前静默排空主队列帧回调防 macOS UAF 闪退，Release 自动收敛 mpv 日志级别并关闭调试遥测定时器）、按格式递归扫描无视频子目录的外挂字幕/弹幕扫描器（`LocalSidecarScanner`）、Anime4K GLSL 着色器预设管理器、防息屏锁与支持自定义路径模板（默认 `{title}-{subject_id}/{ep}_{pos}_{datetime}_{quality}_{danmaku}`、空参数折叠与路径穿越防护）的双模式视频帧截图引擎（`VideoScreenshotService`）。
  - `window/`：桌面窗口最小尺寸约束与防抖尺寸/坐标持久化。
  - `utils/`：运行在 Dart `Isolate` 中的前 16MB MD5 指纹计算器（`FileHashUtil`）、文件名话数兜底解析器（`EpisodeParser`）及跨平台外链/目录唤起工具（`ExternalUrlLauncher`）。
- `lib/features/`：
  - `bangumi/`：追番列表、番剧全维度详情页（顶栏网页直达、参考 Bangumi 网页的头卡三栏排布：简介上移至标签上方并支持折叠、紧凑观看进度收至右侧、固定 84px 高度 10→1 评分分布柱图与固定顺序五态收藏横向占比图、按真实类型独立分节展示 `SP / OP / ED / PV / MAD` 的融合「格子 / 详单」剧集视图、宽屏左右分栏单集弹窗与 380 字评分吐槽编辑）、PAT 鉴权与共享 `/v0/me` 缓存、Bangumi `Open API v0` / `Next API p1` 双模式适配器、详情并发容错与短时保活缓存及离线重试队列。
  - `season/`：当季每日放送表（`v0: /calendar`、`p1: /p1/calendar`，默认定位「今日」并复用热度/排名/评分排序）与历年 1/4/7/10 月季度新番索引（`v0: /v0/search/subjects`、`p1: /p1/subjects`，按排名/评分检索自动附加 `rank > 0` 过滤并支持零结果回退），以及统一紧凑海报卡片（左上不限名次排名、右上评分、单行标题、完整首播年份与右下角在看人数），按 `domain`、`data` 与 `presentation` 三层解耦。
  - `search/`：Bangumi 全局番剧搜索（`v0` / `p1` 双模式，排名/评分排序同步附加 `rank > 0` 过滤与零结果回退）、条目 ID / 链接直达、请求代数防竞态无限分页与本地搜索历史持久化（`search_history.json`）。
  - `library/`：本地文件夹管理、失效记录清理、跟随全局 `v0 / p1` 模式的无弹窗静默自动刮削（支持正片与 `SPnn` 章节自动关联）、正片/SP 分类计数与排序（`LocalEpisodeCounts`）、目录树展示、三路手动绑定与番剧聚合海报墙。
  - `player/`：播放视口（独立 `RepaintBoundary` 隔离支持纯净/完整双模式截图，截图外层叠加可开关底部细进度条）、统一窗口/全屏 1.5s OSD 自动隐藏与静默键盘交互、右侧贴边音量 HUD（支持物理鼠标滚轮与 macOS `PointerPanZoomUpdateEvent` 触控板双指调音）、基于 `BangumiPopoverPanel` 统一排版的非模态悬停/点击底部浮窗（含点击静音/悬停竖向滑块音量浮窗与聚焦 Anime4K 超分的画质浮窗）、外挂字幕去重与按目录偏好记忆（`subtitle_preferences.json`）、窗口/全屏双语集名顶栏、选集进度条、大小跳与长按临时倍速（及最高 5.0x 倍速）、暂停即刻落盘与 10 秒兜底持久化、画质诊断弹窗暂停停询，以及按 `(session, filePath)` 隔离的单集自动点格子显式状态机（`EpisodeSyncTracker`）。
  - `danmaku/`：弹弹play 匹配与 `danmu_api v1.23.0` 11 源适配（识别 `dongmanguo / jcy / lanerc / 5dm` 等动漫源并按 `platformKey` 优先排序、剥离 `(N/A)` 标题噪声、支持 12 轨流式拉取与仅跨轨道生效的轻量时间窗口去重）、Gzip 压缩弹幕池缓存与启动后空闲维护（24h TTL / 100 条 LRU / 自定义代理语义哈希隔离防串番）、纯 Dart OpenCC 本地繁转简（`ChineseScriptConverter`）、`canvas_danmaku` 渲染层（支持描边宽度与字重调节，以及快退 / 跳转 / 暂停跳转 / 偏移调整与断点续播时零额外内存二分回填在屏弹幕横向位置、防同轨重叠与高能弹幕雨抽样）、预编译屏蔽引擎（`DanmakuFilter`）与设置持久化（`danmaku_settings.json`）。
  - `settings/`：5 组横向滑动分类 Tab（`Bangumi / 弹幕 / 播放与画质 / 快捷键 / 关于与更新`），涵盖 API 代理地址、Bangumi `v0 / p1` 模式开关、密钥安全存储（macOS 0600 私有凭据文件 + 内存缓存免重复读盘）、Anime4K 超分与硬件解码策略、截图根目录与可视化自定义命名模板（含参数插槽与实时预览）/连播/细进度条/大小跳与长按倍速偏好（`playback_preferences.json`）、内嵌快捷键总览与自定义录制（`shortcuts_settings.json`）及应用更新卡片入口。
  - `update/`：纯 Dart 跨平台自更新模块（领域模型与 SemVer/校验和解析、零限流下载校验安装引擎、Riverpod 状态机控制器与更新进度弹窗，偏好持久化至 `update_preferences.json`）。

## 追番与本地关联

首页使用匿名客户端按收藏状态分页读取 Bangumi 动画收藏。公开用户名以 UTF-8 保存在应用支持目录的 `bangumi_public_username.txt`，收藏列表仅在内存中缓存；无缓存首次/报错重载时居中展示加载态，有缓存手动刷新时在右上角静默展示刷新指示，避免空状态报错与加载指示冲突。播放同步的令牌仍由安全存储管理。

`localAnimeIndexProvider` 订阅 Drift 中已关联的媒体文件，按 `bgmSubjectId` 与收藏条目精确匹配。打开首页不会启动媒体库控制器的离线同步。进入媒体库后沿用已有的扫描、刮削和同步流程。

数据库第 2 版新增 `folder_bindings`，以实际目录和文件组标识区分作品与季度；第 3 版为 `local_media_files` 新增可空 `episode_type` 字段（`0 = 本篇 / 1 = SP / 2+ = 其它`），用于区分正片与 SP 的分类计数、详情匹配与连播排序（存量记录自动按文件名特征兜底回退）。首次扫描只登记文件，匿名检索候选作品和正片列表。用户确认后，目录规则、番剧信息和单集关联在同一事务内写入。再次扫描仅对未绑定文件复用规则，移除媒体目录时级联移除对应规则，保留已有文件记录。弹幕匹配不能替代已入库文件的 Bangumi 关联确认。

## 自动更新与发布流水线

应用内置零原生框架依赖的纯 Dart 自更新引擎（`lib/features/update/`）：

1. **零限流版本检测**：请求 `https://github.com/SumilerJR/bangumi-player/releases/latest` 且禁用自动重定向，直接从 `302 Location` 头解析最新正式 Tag 并与编译期版本号做 SemVer 比较，绕开 `api.github.com` 匿名 60 次/小时限流。
2. **断点续传与后台校验**：通过 `Dio`（自动继承 `SystemProxyResolver` 全局系统代理）流式下载至 `.part` 临时文件并支持 HTTP `Range` 续传；下载完成后在独立 `Isolate` 校验远端 `sha256sums.txt` 指纹，校验通过后原子重命名并复用本地缓存。
3. **双端原地安装与安全降级**：
   - 安装前自动调用播放器 `pauseForNavigationExit()` 保存播放进度并释放 `libmpv` 句柄；
   - **macOS (`.dmg`)**：可写 `.app` 且非 `/AppTranslocation/`、`/Volumes/` 时，后台静默挂载 `.dmg` 并启动脱离父进程的 `sh` 脚本（等待旧 PID 退出 → `.old` 备份 → `ditto` 替换并在失败时回滚 → 清理隔离属性 → 卸载并 `open` 重启）；不可写或调试态自动降级为 `open <dmg>`；
   - **Windows 便携版 (`.zip`)**：先通过 `tar`（或 `Expand-Archive` 回退）解压至临时目录；安装目录可写时启动脱离父进程的 PowerShell 脚本，仅备份并覆盖新包包含的条目（完整保留用户自放的 `vapoursynth64/` 等目录，异常自动回滚）并重启新版；只读目录或调试态安全降级为打开解压目录；同时预留 `.exe` 安装器 `/SILENT` 分支。
4. **CI 自动发版**：`.github/workflows/build.yml` 在推送 `v*` Tag 时自动为 macOS / Windows 注入 `--build-name`、`APP_VERSION` 与 `APP_ASSET_SUFFIX`，生成版本化安装包与 `sha256sums.txt`，并通过 `softprops/action-gh-release@v2` 自动发布 GitHub Release。

## 平台与权限说明

- **macOS**：通过 GitHub Actions 打包为自包含 VapourSynth `libmpv` 的版本化 `.dmg` 直接分发（非 Mac App Store 渠道），原生菜单栏全中文化并通过 `MethodChannel('bangumi_player/macos_menu')` 接入 `设置… (⌘,)`，`MainFlutterWindow.swift` 开启 `mouseTrackingMode = .always` 以统一聚焦与失焦窗口悬停体验。在 `DebugProfile.entitlements` 与 `Release.entitlements` 中关闭 `com.apple.security.app-sandbox` 并开启 `com.apple.security.network.client`，以便 `libmpv` 无障碍读取用户拖拽的任意本地视频与外挂字幕，并正常请求外部 API。
- **Windows**：通过 GitHub Actions 构建为 x64 版本化便携 `.zip` 产物，并在发布流水线统一生成 `sha256sums.txt`。
