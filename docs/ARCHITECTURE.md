# 架构说明文档

`bangumi-player` 采用 **Feature-First（按业务特性垂直分层）+ `core/` 共享基础设施层** 的 Flutter 主流跨端架构。

## 目录结构

- `lib/app/`：应用根组件、Material 3 暗色主题以及 `GoRouter` 路由配置（`/library`、`/player`、`/settings`）。
- `lib/core/`：
  - `constants/`：默认 API 域名、Bangumi `User-Agent` 模板、自动点格子阈值等全局常量。
  - `database/`：基于 `drift` + `drift_flutter` 的本地 SQLite 数据库主类与 5 张核心表（`library_folders`、`anime_subjects`、`local_media_files`、`danmaku_cache`、`sync_queue`）。
  - `network/`：Dio 客户端与弹弹play v2、Bangumi v0 鉴权拦截器（M2/M3 接入）。
  - `player/`：`PlayerEngine` 抽象接口、`MpvPlayerEngine`（`media_kit`）实现与 GLSL 着色器预设管理器。
  - `utils/`：运行在 Dart `Isolate` 中的前 16MB MD5 指纹计算器（`FileHashUtil`）与文件名话数兜底解析器（`EpisodeParser`）。
- `lib/features/`：
  - `library/`：本地文件夹管理、目录扫描刮削与番剧聚合海报墙。
  - `player/`：播放视口、拖拽即播、OSD 控条、快捷键与超分/补帧切换。
  - `danmaku/`：弹弹play 匹配、弹幕池缓存与 `canvas_danmaku` 渲染控制。
  - `bangumi/`：PAT 鉴权、条目/单集映射、自动点格子监听与离线重试队列。
  - `settings/`：API 代理地址、密钥安全存储（`flutter_secure_storage`）与播放偏好配置。

## 平台与权限说明

- **macOS**：通过 GitHub Actions 打包为 `.dmg` 直接分发（非 Mac App Store 渠道）。在 `DebugProfile.entitlements` 与 `Release.entitlements` 中关闭 `com.apple.security.app-sandbox` 并开启 `com.apple.security.network.client`，以便 `libmpv` 无障碍读取用户拖拽的任意本地视频与外挂字幕，并正常请求外部 API。
- **Windows**：通过 GitHub Actions 构建为 x64 便携版 `.zip` 产物。
