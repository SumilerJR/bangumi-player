import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/network/dandan_auth_interceptor.dart';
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

  bool _skipSignatureOnProxy = true;
  bool _obscureSecret = true;
  bool _initialized = false;

  @override
  void dispose() {
    _appIdController.dispose();
    _appSecretController.dispose();
    _proxyUrlController.dispose();
    super.dispose();
  }

  void _syncFromConfig(DandanAuthConfig config) {
    if (_initialized) return;
    _appIdController.text = config.appId;
    _appSecretController.text = config.appSecret;
    _proxyUrlController.text = config.customProxyUrl;
    _skipSignatureOnProxy = config.skipSignatureWhenUsingProxy;
    _initialized = true;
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

  @override
  Widget build(BuildContext context) {
    final configAsync = ref.watch(dandanAuthConfigProvider);
    configAsync.whenData(_syncFromConfig);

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
                          configAsync.isLoading ? null : _saveDandanConfig,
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
            leading: Icon(Icons.sync_rounded),
            title: Text('Bangumi 开放 API v0'),
            subtitle: Text('将在 M3 接入 Personal Access Token 与自动点格子阈值（默认 85%）'),
          ),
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
