import 'dart:typed_data';
import 'dart:ui' show Size;

/// Anime4K v4.0.1 GLSL 实时超分与线条复原预设（默认关闭，由用户按需开启）。
enum ShaderPreset {
  off(
    label: '关闭（原画直出）',
    shortBadge: null,
    subtitle: '不加载 GLSL 着色器，保持最低功耗与原始画质',
    requires2xFbo: false,
  ),
  anime4kRestore(
    label: '线条复原 (1x 省电)',
    shortBadge: '复原',
    subtitle: '消除流媒体压制涂抹与振铃伪影，不放大分辨率，轻薄本零压力',
    requires2xFbo: false,
  ),
  anime4kFast(
    label: 'Anime4K 均衡超分 (Mode A · 2x)',
    shortBadge: '4K',
    subtitle: '锐化线条并 2 倍超分渲染至 4K，适合绝大多数 1080p 现代新番',
    requires2xFbo: true,
  ),
  anime4kSoft(
    label: 'Anime4K 柔和超分 (Mode B · 2x)',
    shortBadge: '4K 柔',
    subtitle: '柔和修复锯齿与噪点并 2 倍超分，适合年代较久的老番或低码率片源',
    requires2xFbo: true,
  ),
  anime4kQuality(
    label: 'Anime4K 极清超分 (HQ · 2x)',
    shortBadge: '4K HQ',
    subtitle: '启用 VL 大卷积核神经网络 2 倍超分，适合独显或 Apple M Pro/Max 设备',
    requires2xFbo: true,
  );

  const ShaderPreset({
    required this.label,
    required this.shortBadge,
    required this.subtitle,
    required this.requires2xFbo,
  });

  final String label;
  final String? shortBadge;
  final String subtitle;

  /// 是否需要将 `≤1080p` 片源的离屏输出 FBO 扩容至 2x，以触发 `Anime4K_Upscale_CNN_x2` 的 `OUTPUT.w > 1.2 * LUMA.w` 条件。
  final bool requires2xFbo;

  static ShaderPreset fromName(String? raw) {
    if (raw == null || raw.isEmpty) return ShaderPreset.off;
    for (final preset in ShaderPreset.values) {
      if (preset.name == raw) return preset;
    }
    return ShaderPreset.off;
  }
}

/// 跨平台（macOS + Windows）帧率补帧模式（路线 1：统一走 `vf=vapoursynth` 滤镜层 + `video-sync=audio`，默认关闭）。
enum InterpolationMode {
  off(
    label: '关闭（原始帧率）',
    shortBadge: null,
    subtitle: '保持片源原生 23.976fps 节奏与零拷贝硬解最低功耗',
  ),
  mvtoolsOpticalFlow(
    label: '动漫光流补帧 (MVTools · 60fps)',
    shortBadge: '60帧',
    subtitle: '跨平台 VapourSynth 多核光流运动造帧，字幕零果冻伪影，严格锁定音频主时钟',
  ),
  rifeVulkanAi(
    label: 'AI 补帧 (RIFE Vulkan · 60fps)',
    shortBadge: 'RIFE',
    subtitle: '跨平台 Vulkan / MoltenVK 动漫 RIFE 模型插帧（需安装 vs-rife 插件）',
  ),
  vapourSynthRife(
    label: '自定义 VapourSynth 脚本 (.vpy)',
    shortBadge: 'VS',
    subtitle: '挂载外部自定义 SVP / MVTools / RIFE .vpy 滤镜脚本',
  );

  const InterpolationMode({
    required this.label,
    required this.shortBadge,
    required this.subtitle,
  });

  final String label;
  final String? shortBadge;
  final String subtitle;

  static InterpolationMode fromName(String? raw) {
    if (raw == null || raw.isEmpty) return InterpolationMode.off;
    for (final mode in InterpolationMode.values) {
      if (mode.name == raw) return mode;
    }
    // 旧版实验性 display-* 时间混合枚举自动回退至关闭，避免残留不同步配置
    return InterpolationMode.off;
  }
}

/// 显卡硬件解码策略。
enum HardwareDecodeMode {
  autoSafe(
    mpvValue: 'auto-safe',
    label: '自动硬解（推荐）',
    subtitle: 'macOS VideoToolbox / Windows D3D11VA 安全硬解，兼顾低功耗与超分着色器兼容',
  ),
  autoCopy(
    mpvValue: 'auto-copy',
    label: '兼容拷贝硬解',
    subtitle: '硬解后拷回显存纹理，适合个别显卡驱动开启 GLSL 超分异常时排障',
  ),
  software(
    mpvValue: 'no',
    label: '纯 CPU 软解',
    subtitle: '关闭显卡硬件加速，仅在硬解花屏或特殊编码兼容问题时使用',
  );

  const HardwareDecodeMode({
    required this.mpvValue,
    required this.label,
    required this.subtitle,
  });

  final String mpvValue;
  final String label;
  final String subtitle;

  static HardwareDecodeMode fromName(String? raw) {
    if (raw == null || raw.isEmpty) return HardwareDecodeMode.autoSafe;
    for (final mode in HardwareDecodeMode.values) {
      if (mode.name == raw) return mode;
    }
    return HardwareDecodeMode.autoSafe;
  }
}

class PlayerSubtitleOption {
  const PlayerSubtitleOption({
    required this.id,
    required this.label,
    this.language,
    this.isExternal = false,
    this.externalPath,
    this.isOff = false,
  });

  static const PlayerSubtitleOption off = PlayerSubtitleOption(
    id: 'no',
    label: '关闭字幕',
    isOff: true,
  );

  final String id;
  final String label;
  final String? language;
  final bool isExternal;
  final String? externalPath;
  final bool isOff;
}

/// 按番剧目录记忆的字幕偏好模式。
enum SubtitlePreferenceMode { off, external, embedded }

/// 单个番剧目录的字幕开关与轨道选择记忆（切集与重启应用后自动延续）。
class SubtitleTrackPreference {
  const SubtitleTrackPreference({
    required this.mode,
    this.language,
    this.title,
    this.trackIndex,
  });

  const SubtitleTrackPreference.off()
      : mode = SubtitlePreferenceMode.off,
        language = null,
        title = null,
        trackIndex = null;

  final SubtitlePreferenceMode mode;
  final String? language;
  final String? title;
  final int? trackIndex;

  Map<String, Object?> toJson() => {
        'mode': mode.name,
        if (language != null && language!.isNotEmpty) 'language': language,
        if (title != null && title!.isNotEmpty) 'title': title,
        if (trackIndex != null) 'trackIndex': trackIndex,
      };

  static SubtitleTrackPreference? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final modeRaw = raw['mode'] as String?;
    SubtitlePreferenceMode? mode;
    for (final candidate in SubtitlePreferenceMode.values) {
      if (candidate.name == modeRaw) {
        mode = candidate;
        break;
      }
    }
    if (mode == null) return null;
    return SubtitleTrackPreference(
      mode: mode,
      language: raw['language'] as String?,
      title: raw['title'] as String?,
      trackIndex: (raw['trackIndex'] as num?)?.toInt(),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SubtitleTrackPreference &&
          mode == other.mode &&
          language == other.language &&
          title == other.title &&
          trackIndex == other.trackIndex;

  @override
  int get hashCode => Object.hash(mode, language, title, trackIndex);
}

/// `libmpv` 实时渲染帧率与音画同步遥测快照（用于在画质面板与日志中直观核验帧率、FBO 尺寸与丢帧速率）。
class PlayerDiagnosticStats {
  const PlayerDiagnosticStats({
    required this.videoSync,
    required this.interpolation,
    required this.tscale,
    this.containerFps,
    this.estimatedVfFps,
    this.displayFps,
    this.avSyncSeconds,
    this.voDropCount = 0,
    this.decoderDropCount = 0,
    this.voDelayedCount = 0,
    this.outputWidth,
    this.outputHeight,
    this.logFilePath,
  });

  final String videoSync;
  final bool interpolation;
  final String tscale;
  final double? containerFps;
  final double? estimatedVfFps;
  final double? displayFps;
  final double? avSyncSeconds;
  final int voDropCount;
  final int decoderDropCount;
  final int voDelayedCount;
  final int? outputWidth;
  final int? outputHeight;
  final String? logFilePath;

  int get avSyncMs => ((avSyncSeconds ?? 0.0) * 1000).round();

  String? get outputResolutionLabel {
    final h = outputHeight;
    if (h == null || h <= 0) return null;
    if (h >= 2100) return '4K';
    if (h >= 1400) return '2K';
    if (h >= 1000) return '1080p';
    return '${h}p';
  }
}

abstract class PlayerEngine {
  Stream<Duration> get positionStream;
  Stream<Duration> get durationStream;
  Stream<bool> get playingStream;
  Stream<bool> get completedStream;
  Stream<double> get rateStream;
  Stream<double> get volumeStream;
  Stream<List<PlayerSubtitleOption>> get subtitleTracksStream;
  Stream<String> get activeSubtitleIdStream;

  Duration get currentPosition;
  Duration get currentDuration;
  bool get isPlaying;
  double get currentVolume;
  double get currentRate;
  List<PlayerSubtitleOption> get currentSubtitleTracks;
  String get activeSubtitleId;

  /// 当前已解复用出的片源原始画面尺寸（考虑旋转元数据），未知时返回 `null`。
  Size? get sourceVideoSize;

  /// 当前 GPU 渲染目标 FBO 输出尺寸（开启 Anime4K 2x 时为 4K/2K，关闭时回落为片源原始尺寸）。
  Size? get currentRenderOutputSize;

  /// 当前生效的 Anime4K 超分预设。
  ShaderPreset get activeShaderPreset;

  /// 通过 `libmpv` 原生 `screenshot-raw` 抓取未经过 GLSL 着色器的解码帧 PNG（供原画或驱动兜底使用）。
  Future<Uint8List?> captureNativeRawScreenshot({bool includeSubtitles = true});

  Future<void> open(
    String filePath, {
    Duration? startPosition,
    bool autoPlay = true,
  });
  Future<void> play();
  Future<void> pause();
  Future<void> playOrPause();
  Future<void> seek(Duration position);
  Future<void> setVolume(double volume);
  Future<void> setRate(double rate);

  /// 选择内封或已挂载的外挂字幕轨道（传 `'no'` 可关闭字幕）。
  Future<void> selectSubtitleTrack(String trackId);

  /// 手动拖入或追加挂载外部 `.ass / .ssa / .srt / .vtt` 字幕文件并立即激活。
  Future<PlayerSubtitleOption?> loadExternalSubtitleFile(String subtitlePath);

  /// 注入已持久化的目录级字幕偏好（切集或重启打开同目录剧集前调用）。
  void setPreferredSubtitleForDirectory(
    String directoryPath,
    SubtitleTrackPreference? preference,
  );

  /// 读取当前目录最近一次记录的字幕偏好（供上层持久化保存）。
  SubtitleTrackPreference? preferredSubtitleForDirectory(String directoryPath);

  /// 解压内置 `assets/shaders/*.glsl` 至应用支持目录，并动态更新 `libmpv` 的 `glsl-shaders` 与离屏 FBO 目标尺寸。
  Future<void> applyShaderPreset(ShaderPreset preset);

  /// 切换平滑补帧（Interpolation）模式，自动注入屏幕刷新率供 `vo=libmpv` 时间重采样使用。
  Future<void> applyInterpolation(
    InterpolationMode mode, {
    String? customVfScript,
  });

  /// 动态切换显卡硬件解码策略（`auto-safe` / `auto-copy` / `no`）。
  Future<void> applyHardwareDecode(HardwareDecodeMode mode);

  /// 离开播放页浏览番剧列表时进入低内存休眠态：保留当前续播时间点与轨道偏好，
  /// 销毁底层 `mpv` 与 4K/1080p `IOSurface` / `CVOpenGLTextureCache` 显存缓冲；下次点播时自动无缝唤醒。
  Future<void> hibernate();

  Future<void> dispose();
}
