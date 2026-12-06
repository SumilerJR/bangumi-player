# bangumi-player

基于 Flutter 与 `libmpv` 开发的开源、轻量级本地番剧播放器，面向高码率本地番剧（10-bit HEVC MKV、内封/外挂 ASS 特效字幕），并规划深度打通弹弹play 开放 API v2、Bangumi 开放 API v0 以及实时 Anime4K GLSL 超分辨率画质增强。

## 开发路线图

- **M1（已完成）**：工程架构搭建、Drift 五表本地数据库、`media_kit`（`libmpv`）播放内核封装、拖拽本地视频即播、基础 OSD 控条、全屏与快捷键、Isolate 异步前 16MB MD5 计算器、文件名话数解析器、核心单元测试与 macOS/Windows 双端 GitHub Actions CI。
- **M2（已完成）**：弹弹play 开放 API v2 鉴权（直连签名与自定义反向代理切换）、文件指纹自动匹配、手动搜索重绑弹窗、弹幕缓存与 `canvas_danmaku` 渲染层。
- **M3（已完成）**：Bangumi 风格双端应用图标、Bangumi 开放 API v0 个人令牌安全存储与连通性测试、**Bangumi 优先只读少写状态机**（仅对「在看」状态番剧达到阈值自动点亮单集，不改动整部番剧收藏状态，含离线补偿队列）、本地媒体库 Isolate 扫描、海报墙与断点续播。
- **M4**：Anime4K GLSL 超分预设资产释放与热切换、mpv 平滑补帧模式、Windows 外部 VapourSynth/RIFE 脚本挂载与 macOS 沉浸式窗口打磨。

## 本地开发与验证

```bash
flutter pub get
dart run build_runner build
dart analyze --fatal-infos
flutter test
flutter run -d macos # 或 -d windows
```

## 快捷键说明（M1）

- `Space`：播放 / 暂停
- `←` / `→`：快退 / 快进 5 秒
- `↑` / `↓`：音量增减
- `F` / 双击画面：切换全屏
- `Esc`：退出全屏

## 开源协议

本项目基于 [MIT License](LICENSE) 开源。
