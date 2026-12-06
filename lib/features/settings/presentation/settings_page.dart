import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_constants.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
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
        children: const [
          ListTile(
            leading: Icon(Icons.subtitles_outlined),
            title: Text('弹弹play 开放 API v2'),
            subtitle: Text('将在 M2 接入 AppId / AppSecret 安全存储与自定义反向代理地址'),
          ),
          ListTile(
            leading: Icon(Icons.sync_rounded),
            title: Text('Bangumi 开放 API v0'),
            subtitle: Text('将在 M3 接入 Personal Access Token 与自动点格子阈值（默认 85%）'),
          ),
          ListTile(
            leading: Icon(Icons.auto_fix_high_outlined),
            title: Text('画质增强（Anime4K / 补帧）'),
            subtitle: Text('将在 M4 接入 GLSL 超分预设与 mpv 平滑模式'),
          ),
          ListTile(
            leading: Icon(Icons.info_outline_rounded),
            title: Text('${AppConstants.appName} v${AppConstants.appVersion}'),
            subtitle: Text(AppConstants.bangumiUserAgent),
          ),
        ],
      ),
    );
  }
}
