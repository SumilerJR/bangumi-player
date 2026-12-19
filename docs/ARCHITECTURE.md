# 架构说明文档

`bangumi-player` 采用 **Feature-First（按业务特性垂直分层）+ `core/` 共享基础设施层** 的 Flutter 主流跨端架构。

## 目录结构

- `lib/app/` 使用 `GoRouter`，追番首页 `/`、新番放送与季度索引 `/season`、本地媒体库 `/library`、播放工作台 `/player` 和设置 `/settings` 共用左侧常驻自适应导航（全屏播放时自动隐藏）。
- `lib/core/`：
  - `constants/`：默认 API 域名、Bangumi `User-Agent` 模板、自动点格子阈值等全局常量。
  - `database/` 使用 Drift 管理媒体目录、目录绑定、番剧条目、本地文件、弹幕缓存和同步队列六张表。
  - `network/`：Dio 客户端、系统代理自动解析器（`SystemProxyResolver`）与弹弹play v2、Bangumi v0 鉴权拦截器。
  - `player/`：`PlayerEngine` 抽象接口、`MpvPlayerEngine`（`media_kit`）实现、同目录外挂字幕/弹幕扫描器与 GLSL 着色器预设管理器。
  - `utils/`：运行在 Dart `Isolate` 中的前 16MB MD5 指纹计算器（`FileHashUtil`）与文件名话数兜底解析器（`EpisodeParser`）。
- `lib/features/`：
  - `season/`：当季每日放送表（`GET /calendar`）与历年 1/4/7/10 月季度新番索引（`POST /v0/search/subjects`），按 `domain`（季度日期窗口与先行首播边界推算）、`data`（匿名只读 `SeasonRepository`）与 `presentation`（请求代数防竞态分页控制器与海报墙）三层解耦。
  - `library/`：本地文件夹管理、目录扫描刮削与番剧聚合海报墙。
  - `player/`：播放视口、拖拽即播、OSD 控条、快捷键与超分/补帧切换。
  - `danmaku/`：弹弹play 匹配、弹幕池缓存与 `canvas_danmaku` 渲染控制。
  - `bangumi/`：公开追番、番剧全维度详情页与章节「点格子」进度管理、PAT 鉴权及离线重试队列。
  - `settings/`：API 代理地址、密钥安全存储（`flutter_secure_storage`）与播放偏好配置。

## 追番与本地关联

首页使用匿名客户端按收藏状态分页读取 Bangumi 动画收藏。公开用户名以 UTF-8 保存在应用支持目录的 `bangumi_public_username.txt`，收藏列表仅在内存中缓存。播放同步的令牌仍由安全存储管理。

`localAnimeIndexProvider` 订阅 Drift 中已关联的媒体文件，按 `bgmSubjectId` 与收藏条目精确匹配。打开首页不会启动媒体库控制器的离线同步。进入媒体库后沿用已有的扫描、刮削和同步流程。

数据库第 2 版新增 `folder_bindings`，以实际目录和文件组标识区分作品与季度。首次扫描只登记文件，匿名检索候选作品和正片列表。用户确认后，目录规则、番剧信息和单集关联在同一事务内写入。再次扫描仅对未绑定文件复用规则，移除媒体目录时级联移除对应规则，保留已有文件记录。弹幕匹配不能替代已入库文件的 Bangumi 关联确认。

## 平台与权限说明

- **macOS**：通过 GitHub Actions 打包为 `.dmg` 直接分发（非 Mac App Store 渠道）。在 `DebugProfile.entitlements` 与 `Release.entitlements` 中关闭 `com.apple.security.app-sandbox` 并开启 `com.apple.security.network.client`，以便 `libmpv` 无障碍读取用户拖拽的任意本地视频与外挂字幕，并正常请求外部 API。
- **Windows**：通过 GitHub Actions 构建为 x64 便携版 `.zip` 产物。
