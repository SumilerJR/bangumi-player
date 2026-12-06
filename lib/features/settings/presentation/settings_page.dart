import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/network/dandan_auth_interceptor.dart';
import '../../bangumi/data/bangumi_api_service.dart';
import '../../bangumi/data/bangumi_repository.dart';
import '../data/settings_repository.dart';
import 'settings_controller.dart';

class SettingsPage extends ConsumerStatefulWidget {
  const SettingsPage({super.key});

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage> {
  final _appIdController = TextEditingController();
  final _appSecretController = TextEditingController();
  final _proxyUrlController = TextEditingController();
  final _bangumiPatController = TextEditingController();

  bool _skipSignatureOnProxy = true;
  bool _obscureSecret = true;
  bool _obscurePat = true;
  bool _dandanInitialized = false;
  bool _bangumiInitialized = false;
  double _syncThreshold = AppConstants.defaultSyncThreshold;

  bool _isTestingBangumi = false;
  String? _bangumiTestResult;

  @override
  void dispose() {
    _appIdController.dispose();
    _appSecretController.dispose();
    _proxyUrlController.dispose();
    _bangumiPatController.dispose();
    super.dispose();
  }

  void _syncDandanConfig(DandanAuthConfig config) {
    if (_dandanInitialized) return;
    _appIdController.text = config.appId;
    _appSecretController.text = config.appSecret;
    _proxyUrlController.text = config.customProxyUrl;
    _skipSignatureOnProxy = config.skipSignatureWhenUsingProxy;
    _dandanInitialized = true;
  }

  void _syncBangumiConfig(BangumiSettingsConfig config) {
    if (_bangumiInitialized) return;
    _bangumiPatController.text = config.personalAccessToken;
    _syncThreshold = config.syncThreshold;
    _bangumiInitialized = true;
  }

  Future<void> _saveDandanConfig() async {
    final config = DandanAuthConfig(
      appId: _appIdController.text.trim(),
      appSecret: _appSecretController.text.trim(),
      customProxyUrl: _proxyUrlController.text.trim(),
      skipSignatureWhenUsingProxy: _skipSignatureOnProxy,
    );
    await ref.read(dandanAuthConfigProvider.notifier).save(config);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('弹弹play 配置已安全保存')),
      );
    }
  }

  Future<void> _saveBangumiConfig() async {
    final config = BangumiSettingsConfig(
      personalAccessToken: _bangumiPatController.text.trim(),
      syncThreshold: _syncThreshold,
    );
    await ref.read(bangumiSettingsProvider.notifier).save(config);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Bangumi 配置已安全保存')),
      );
    }
  }

  Future<void> _testBangumiConnection() async {
    await _saveBangumiConfig();
    setState(() {
      _isTestingBangumi = true;
      _bangumiTestResult = null;
    });
    try {
      final me = await ref.read(bangumiApiServiceProvider).getMe();
      if (!mounted) return;
      setState(() {
        _isTestingBangumi = false;
        _bangumiTestResult = '已连接：${me.nickname} (@${me.username})';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isTestingBangumi = false;
        _bangumiTestResult = '连接失败：$e';
      });
    }
  }

  Future<void> _replaySyncQueue() async {
    final syncedCount =
        await ref.read(bangumiRepositoryProvider).replaySyncQueue();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('离线队列重放完成，本次补点 $syncedCount 集')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final dandanAsync = ref.watch(dandanAuthConfigProvider);
    final bangumiAsync = ref.watch(bangumiSettingsProvider);
    dandanAsync.whenData(_syncDandanConfig);
    bangumiAsync.whenData(_syncBangumiConfig);

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () => context.go('/library'),
        ),
        title: const Text('设置'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.sync_rounded),
                      const SizedBox(width: 10),
                      Text(
                        'Bangumi 开放 API v0（只读少写模式）',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '策略：Bangumi 优先。仅当番剧在 Bangumi 处于「在看」状态且观看进度达到阈值时，才自动点亮该单集为「看过」；绝不自动修改整部番剧的收藏状态。',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _bangumiPatController,
                    obscureText: _obscurePat,
                    decoration: InputDecoration(
                      labelText: 'Personal Access Token (PAT)',
                      hintText: '在 next.bgm.tv/demo/access-token 生成',
                      border: const OutlineInputBorder(),
                      suffixIcon: IconButton(
                        icon: Icon(
                          _obscurePat
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                        ),
                        onPressed: () =>
                            setState(() => _obscurePat = !_obscurePat),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      const Text('自动点格子进度阈值'),
                      Expanded(
                        child: Slider(
                          value: _syncThreshold,
                          min: 0.5,
                          max: 0.98,
                          divisions: 48,
                          label: '${(_syncThreshold * 100).round()}%',
                          onChanged: (v) => setState(() => _syncThreshold = v),
                        ),
                      ),
                      SizedBox(
                        width: 48,
                        child: Text(
                          '${(_syncThreshold * 100).round()}%',
                          textAlign: TextAlign.end,
                        ),
                      ),
                    ],
                  ),
                  if (_bangumiTestResult != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      _bangumiTestResult!,
                      style: TextStyle(
                        fontSize: 12,
                        color: _bangumiTestResult!.startsWith('已连接')
                            ? Colors.greenAccent
                            : Colors.redAccent,
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    alignment: WrapAlignment.end,
                    children: [
                      OutlinedButton.icon(
                        onPressed: _replaySyncQueue,
                        icon: const Icon(Icons.replay_rounded, size: 18),
                        label: const Text('重试离线点格子队列'),
                      ),
                      OutlinedButton.icon(
                        onPressed:
                            _isTestingBangumi ? null : _testBangumiConnection,
                        icon: const Icon(Icons.verified_user_outlined, size: 18),
                        label: Text(_isTestingBangumi ? '测试中…' : '测试连通性'),
                      ),
                      FilledButton.icon(
                        onPressed:
                            bangumiAsync.isLoading ? null : _saveBangumiConfig,
                        icon: const Icon(Icons.save_outlined),
                        label: const Text('保存 Bangumi 配置'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.subtitles_outlined),
                      const SizedBox(width: 10),
                      Text(
                        '弹弹play 开放 API v2',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '密钥使用系统级安全存储（flutter_secure_storage）加密保存，不会以明文写入代码或数据库。',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _proxyUrlController,
                    decoration: const InputDecoration(
                      labelText: '自定义反向代理地址（可选）',
                      hintText: '留空默认直连 ${AppConstants.dandanDefaultBaseUrl}',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('使用反向代理时跳过本地 AppSecret 签名'),
                    subtitle: const Text('若代理服务已在服务端完成鉴权签名，建议保持开启'),
                    value: _skipSignatureOnProxy,
                    onChanged: (v) => setState(() => _skipSignatureOnProxy = v),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _appIdController,
                    decoration: const InputDecoration(
                      labelText: 'AppId（官方直连必填）',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _appSecretController,
                    obscureText: _obscureSecret,
                    decoration: InputDecoration(
                      labelText: 'AppSecret（官方直连必填）',
                      border: const OutlineInputBorder(),
                      suffixIcon: IconButton(
                        icon: Icon(
                          _obscureSecret
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                        ),
                        onPressed: () =>
                            setState(() => _obscureSecret = !_obscureSecret),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Align(
                    alignment: Alignment.centerRight,
                    child: FilledButton.icon(
                      onPressed:
                          dandanAsync.isLoading ? null : _saveDandanConfig,
                      icon: const Icon(Icons.save_outlined),
                      label: const Text('保存弹弹play 配置'),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          const ListTile(
            leading: Icon(Icons.auto_fix_high_outlined),
            title: Text('画质增强（Anime4K / 补帧）'),
            subtitle: Text('将在 M4 接入 GLSL 超分预设与 mpv 平滑模式'),
          ),
          const ListTile(
            leading: Icon(Icons.info_outline_rounded),
            title: Text('${AppConstants.appName} v${AppConstants.appVersion}'),
            subtitle: Text(AppConstants.bangumiUserAgent),
          ),
        ],
      ),
    );
  }
}
