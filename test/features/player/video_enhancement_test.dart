import 'dart:io';

import 'package:bangumi_player/app/bangumi_toast.dart';
import 'package:bangumi_player/core/player/mpv_player_engine.dart';
import 'package:bangumi_player/core/player/player_engine.dart';
import 'package:bangumi_player/features/player/presentation/player_controller.dart';
import 'package:bangumi_player/features/player/presentation/player_controls_overlay.dart';
import 'package:bangumi_player/features/settings/data/settings_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _InMemoryStorage extends Fake implements FlutterSecureStorage {
  final Map<String, String> _store = {};

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async =>
      _store[key];

  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (value == null) {
      _store.remove(key);
    } else {
      _store[key] = value;
    }
  }
}

class _MemorySettingsRepository extends SettingsRepository {
  VideoEnhancementConfig config = const VideoEnhancementConfig();

  @override
  Future<VideoEnhancementConfig> loadVideoEnhancementConfig() async => config;

  @override
  Future<void> saveVideoEnhancementConfig(VideoEnhancementConfig next) async {
    config = next;
  }
}

class _SpyEngine extends Fake implements MpvPlayerEngine {
  @override
  bool isPlaying = true;
  int pauses = 0;
  final List<ShaderPreset> appliedShaders = [];
  final List<InterpolationMode> appliedInterpolations = [];
  final List<HardwareDecodeMode> appliedHwdecs = [];
  final List<double> appliedRates = [];
  double _rate = 1.0;

  @override
  Future<void> setRate(double rate) async {
    _rate = rate;
    appliedRates.add(rate);
  }

  @override
  Future<void> applyShaderPreset(ShaderPreset preset) async {
    appliedShaders.add(preset);
  }

  @override
  Future<void> applyInterpolation(
    InterpolationMode mode, {
    String? customVfScript,
  }) async {
    appliedInterpolations.add(mode);
  }

  @override
  Future<void> applyHardwareDecode(HardwareDecodeMode mode) async {
    appliedHwdecs.add(mode);
  }

  @override
  Future<PlayerDiagnosticStats?> readDiagnosticStats() async => null;

  @override
  Future<void> pause() async {
    pauses++;
    isPlaying = false;
  }

  @override
  Duration get currentDuration => const Duration(minutes: 24);
  @override
  Duration get currentPosition => const Duration(minutes: 3);
  @override
  double get currentRate => _rate;
  @override
  double get currentVolume => 100.0;
  @override
  Stream<Duration> get durationStream => const Stream.empty();
  @override
  Stream<Duration> get positionStream => const Stream.empty();
  @override
  Stream<bool> get playingStream => const Stream.empty();
  @override
  Stream<double> get rateStream => const Stream.empty();
  @override
  Stream<double> get volumeStream => const Stream.empty();
}

void main() {
  test('SettingsRepository 画质配置默认全部关闭且支持持久化读写', () async {
    final tempDir = await Directory.systemTemp.createTemp('video_cfg_test_');
    addTearDown(() async {
      if (tempDir.existsSync()) {
        await tempDir.delete(recursive: true);
      }
    });

    final repo = SettingsRepository(
      storage: _InMemoryStorage(),
      supportDirProvider: () async => tempDir,
    );

    final initial = await repo.loadVideoEnhancementConfig();
    expect(initial.shaderPreset, ShaderPreset.off);
    expect(initial.interpolationMode, InterpolationMode.off);
    expect(initial.hardwareDecodeMode, HardwareDecodeMode.autoSafe);
    expect(initial.vapourSynthScriptPath, isEmpty);

    await repo.saveVideoEnhancementConfig(
      const VideoEnhancementConfig(
        shaderPreset: ShaderPreset.anime4kQuality,
        interpolationMode: InterpolationMode.mvtoolsOpticalFlow,
        hardwareDecodeMode: HardwareDecodeMode.autoCopy,
        vapourSynthScriptPath: '/opt/rife.vpy',
      ),
    );

    final saved = await repo.loadVideoEnhancementConfig();
    expect(saved.shaderPreset, ShaderPreset.anime4kQuality);
    expect(saved.interpolationMode, InterpolationMode.mvtoolsOpticalFlow);
    expect(saved.hardwareDecodeMode, HardwareDecodeMode.autoCopy);
    expect(saved.vapourSynthScriptPath, '/opt/rife.vpy');
  });

  testWidgets('播放器底部控制栏默认显示关闭态「画质」，支持手动零中断热切换超分与补帧', (
    tester,
  ) async {
    final repo = _MemorySettingsRepository();
    final engine = _SpyEngine();
    addTearDown(BangumiToast.dismiss);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsRepositoryProvider.overrideWithValue(repo),
          playerEngineProvider.overrideWithValue(engine),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: PlayerControlsOverlay(
              visible: true,
              showTopBar: false,
              onBack: () {},
              onUserInteraction: () {},
              onOpenDanmakuSearch: () {},
              onOpenDanmakuSettings: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 默认未开启任何增强，显示「画质」
    expect(find.text('画质'), findsOneWidget);
    expect(engine.appliedShaders, isEmpty);
    expect(engine.appliedInterpolations, isEmpty);

    // 点击「画质」菜单，手动启用 Anime4K 均衡超分 (Mode A · 2x)
    await tester.tap(find.byTooltip('画质增强（Anime4K 超分 / 平滑补帧）'));
    await tester.pumpAndSettle();
    expect(find.text('超分清晰度 · Anime4K'), findsOneWidget);

    await tester.tap(find.text(ShaderPreset.anime4kFast.label));
    await tester.pumpAndSettle();

    expect(engine.appliedShaders, [ShaderPreset.anime4kFast]);
    expect(engine.isPlaying, isTrue);
    expect(engine.pauses, 0);
    expect(find.text('4K'), findsOneWidget);
    // 切换清晰度后浮层保持开启，无需重新点击触发器即可继续开启平滑补帧
    expect(find.text('超分清晰度 · Anime4K'), findsOneWidget);

    await tester.tap(
      find.text(InterpolationMode.mvtoolsOpticalFlow.label),
    );
    await tester.pumpAndSettle();

    expect(
      engine.appliedInterpolations,
      [InterpolationMode.mvtoolsOpticalFlow],
    );
    expect(engine.pauses, 0);
    expect(find.text('4K+60帧'), findsOneWidget);
    // 切换补帧后浮层仍然保持开启
    expect(
      find.text('跨平台真运动补帧 · VapourSynth (音频主时钟锁定)'),
      findsOneWidget,
    );

    // 点击外部空白处收起浮层
    await tester.tapAt(const Offset(16, 16));
    await tester.pumpAndSettle();
    expect(find.text('超分清晰度 · Anime4K'), findsNothing);

    // 持久化也已同步更新
    final persisted = await repo.loadVideoEnhancementConfig();
    expect(persisted.shaderPreset, ShaderPreset.anime4kFast);
    expect(
      persisted.interpolationMode,
      InterpolationMode.mvtoolsOpticalFlow,
    );

    // 打开「倍速播放」浮层：连续切换 1.25x 与 1.5x 均保持开启，点空白处收起
    await tester.tap(find.text('1.0x'));
    await tester.pumpAndSettle();
    expect(find.text('播放速度'), findsOneWidget);

    await tester.tap(find.text('1.25x'));
    await tester.pumpAndSettle();
    expect(engine.appliedRates, [1.25]);
    expect(find.text('播放速度'), findsOneWidget);

    await tester.tap(find.text('1.5x'));
    await tester.pumpAndSettle();
    expect(engine.appliedRates, [1.25, 1.5]);
    expect(find.text('播放速度'), findsOneWidget);

    await tester.tapAt(const Offset(16, 16));
    await tester.pumpAndSettle();
    expect(find.text('播放速度'), findsNothing);

    // 打开「弹幕样式设置」浮层：连续点击屏蔽标签与时间偏移均保持开启，点空白处收起
    await tester.tap(find.byTooltip('弹幕样式设置'));
    await tester.pumpAndSettle();
    expect(find.textContaining('弹幕设置'), findsOneWidget);

    await tester.tap(find.text('屏蔽顶部'));
    await tester.pumpAndSettle();
    expect(find.textContaining('弹幕设置'), findsOneWidget);

    await tester.tap(find.text('+0.5s'));
    await tester.pumpAndSettle();
    expect(find.text('+0.5s'), findsWidgets);
    expect(find.textContaining('弹幕设置'), findsOneWidget);

    await tester.tapAt(const Offset(16, 16));
    await tester.pumpAndSettle();
    expect(find.textContaining('弹幕设置'), findsNothing);
  });
}
