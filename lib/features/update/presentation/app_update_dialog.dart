import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/bangumi_theme.dart';
import '../../../app/bangumi_toast.dart';
import '../../../core/utils/external_url_launcher.dart';
import '../data/app_updater_service.dart';
import '../domain/app_update_models.dart';
import 'app_update_controller.dart';

/// 弹出应用自动更新详情与进度弹窗。
Future<void> showAppUpdateDialog(BuildContext context) {
  return showDialog<void>(
    context: context,
    barrierDismissible: true,
    builder: (_) => const AppUpdateDialog(),
  );
}

class AppUpdateDialog extends ConsumerWidget {
  const AppUpdateDialog({super.key});

  Future<void> _openReleasePage(BuildContext context, String url) async {
    final launched = await ExternalUrlLauncher.openUrl(url);
    if (!context.mounted) return;
    if (!launched) {
      await Clipboard.setData(ClipboardData(text: url));
      if (!context.mounted) return;
      BangumiToast.show(
        context,
        '未能直接打开浏览器，已复制 Release 链接：$url',
        type: BangumiToastType.warning,
      );
    }
  }

  Future<void> _handleInstall(BuildContext context, WidgetRef ref) async {
    final outcome =
        await ref.read(appUpdateControllerProvider.notifier).installReadyUpdate();
    if (!context.mounted) return;
    if (outcome == AppInstallOutcome.openedInstallerFallback) {
      Navigator.of(context).pop();
      BangumiToast.show(
        context,
        '已打开更新包所在位置（当前为调试模式或无写权限目录，请手动替换应用）',
        type: BangumiToastType.info,
        duration: const Duration(seconds: 4),
      );
    } else if (outcome == AppInstallOutcome.failed) {
      BangumiToast.show(
        context,
        '启动更新安装失败，请前往 GitHub Releases 手动下载',
        type: BangumiToastType.error,
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(appUpdateControllerProvider);
    final notifier = ref.read(appUpdateControllerProvider.notifier);
    final service = ref.read(appUpdaterServiceProvider);
    final release = state.release;

    final title = switch (state.status) {
      AppUpdateStatus.checking => '正在检查更新…',
      AppUpdateStatus.upToDate => '当前已是最新版本',
      AppUpdateStatus.downloading => '正在下载新版本',
      AppUpdateStatus.verifying => '正在校验安装包完整性',
      AppUpdateStatus.ready => '更新包已就绪',
      AppUpdateStatus.installing => '正在启动更新安装…',
      AppUpdateStatus.error => '更新遇到问题',
      AppUpdateStatus.idle || AppUpdateStatus.available => '发现新版本',
    };

    final platformHint = service.isMacOsPlatform
        ? '下载并通过 SHA-256 校验后将自动挂载 .dmg 原地替换应用并重启；若当前位于只读卷或安全隔离路径则自动打开 .dmg。'
        : service.isWindowsPlatform
            ? '支持 Windows 便携版原地安全替换与失败自动回滚，并保留你自行放置的 vapoursynth64 插件目录；若目录只读则打开解压目录。'
            : '请前往 GitHub Releases 页面下载适合当前系统的安装包。';

    final releaseUrl = service.releasePageUrl(release?.tagName);

    return AlertDialog(
      titlePadding: const EdgeInsets.fromLTRB(22, 20, 22, 8),
      contentPadding: const EdgeInsets.fromLTRB(22, 8, 22, 16),
      actionsPadding: const EdgeInsets.fromLTRB(18, 0, 18, 16),
      title: Row(
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              color: BangumiTheme.sakuraSoft,
              borderRadius: BorderRadius.circular(11),
              border: Border.all(color: BangumiTheme.sakuraBorder),
            ),
            child: const Padding(
              padding: EdgeInsets.all(8),
              child: Icon(
                Icons.system_update_alt_rounded,
                size: 20,
                color: BangumiTheme.primaryPink,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              title,
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 380, maxWidth: 460),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (release != null) ...[
              DecoratedBox(
                decoration: BoxDecoration(
                  color: BangumiTheme.sakuraSoft,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: BangumiTheme.sakuraBorder),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'v${service.currentVersion}  →  ${release.tagName}',
                              style: const TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w700,
                                color: BangumiTheme.onSakuraDark,
                              ),
                            ),
                            if (release.assetFileName != null) ...[
                              const SizedBox(height: 3),
                              Text(
                                release.assetFileName!,
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  color: Color(0xFF7B5159),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      TextButton.icon(
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                        ),
                        onPressed: () => _openReleasePage(context, releaseUrl),
                        icon: const Icon(Icons.open_in_new_rounded, size: 15),
                        label: const Text('更新日志'),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
            ],
            if (state.status == AppUpdateStatus.checking) ...[
              const LinearProgressIndicator(),
              const SizedBox(height: 10),
              Text(
                '正在检查 GitHub Releases 最新正式版本…',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ] else if (state.status == AppUpdateStatus.upToDate) ...[
              Text(
                '当前版本 v${service.currentVersion} 已经是最新正式版。',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ] else if (state.status == AppUpdateStatus.available) ...[
              Text(
                platformHint,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      height: 1.5,
                    ),
              ),
            ] else if (state.status == AppUpdateStatus.downloading) ...[
              ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(
                  minHeight: 7,
                  value: state.progress > 0 ? state.progress : null,
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      state.totalBytes > 0
                          ? '${formatByteSize(state.receivedBytes)} / ${formatByteSize(state.totalBytes)}'
                          : '已下载 ${formatByteSize(state.receivedBytes)}…',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                  Text(
                    state.totalBytes > 0
                        ? '${(state.progress * 100).toStringAsFixed(0)}%'
                        : '连接中…',
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: BangumiTheme.primaryPink,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                '支持 HTTP 断点续传，你也可以点击「后台下载」继续追番。',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ] else if (state.status == AppUpdateStatus.verifying) ...[
              const ClipRRect(
                borderRadius: BorderRadius.all(Radius.circular(999)),
                child: LinearProgressIndicator(minHeight: 7),
              ),
              const SizedBox(height: 10),
              Text(
                '正在独立线程校验 sha256sums.txt 文件指纹，确保安装包未被篡改或损坏…',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ] else if (state.status == AppUpdateStatus.ready) ...[
              DecoratedBox(
                decoration: BoxDecoration(
                  color: const Color(0xFFF1F9F5),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFC5E5D7)),
                ),
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  child: Row(
                    children: [
                      Icon(
                        Icons.verified_rounded,
                        size: 18,
                        color: BangumiTheme.successText,
                      ),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '安装包 SHA-256 校验已通过，点击下方按钮将自动保存播放进度、完成替换并重启。',
                          style: TextStyle(
                            fontSize: 12.5,
                            height: 1.45,
                            color: BangumiTheme.successText,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ] else if (state.status == AppUpdateStatus.installing) ...[
              const ClipRRect(
                borderRadius: BorderRadius.all(Radius.circular(999)),
                child: LinearProgressIndicator(minHeight: 7),
              ),
              const SizedBox(height: 10),
              Text(
                '正在保存播放进度并准备替换安装，应用将很快自动重启…',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ] else if (state.status == AppUpdateStatus.error) ...[
              DecoratedBox(
                decoration: BoxDecoration(
                  color: const Color(0xFFFDF2F3),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFF0C4CA)),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.error_outline_rounded,
                        size: 18,
                        color: Colors.red.shade700,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          state.errorMessage ?? '更新过程中发生未知错误',
                          style: TextStyle(
                            fontSize: 12.5,
                            height: 1.45,
                            color: Colors.red.shade800,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
      actions: _buildActions(
        context,
        ref,
        state: state,
        notifier: notifier,
        service: service,
        releaseUrl: releaseUrl,
      ),
    );
  }

  List<Widget> _buildActions(
    BuildContext context,
    WidgetRef ref, {
    required AppUpdateState state,
    required AppUpdateNotifier notifier,
    required AppUpdaterService service,
    required String releaseUrl,
  }) {
    switch (state.status) {
      case AppUpdateStatus.available:
        return [
          TextButton(
            onPressed: () async {
              await notifier.ignoreCurrentRelease();
              if (context.mounted) Navigator.of(context).pop();
            },
            child: const Text('跳过此版本'),
          ),
          OutlinedButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('稍后提醒'),
          ),
          if (service.isInAppDownloadSupported)
            FilledButton.icon(
              onPressed: () => notifier.downloadUpdate(),
              icon: const Icon(Icons.download_rounded, size: 18),
              label: const Text('立即下载'),
            )
          else
            FilledButton.icon(
              onPressed: () => _openReleasePage(context, releaseUrl),
              icon: const Icon(Icons.open_in_new_rounded, size: 17),
              label: const Text('前往 Releases'),
            ),
        ];

      case AppUpdateStatus.downloading:
        return [
          TextButton(
            onPressed: notifier.cancelDownload,
            child: const Text('取消下载'),
          ),
          FilledButton.tonal(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('后台下载'),
          ),
        ];

      case AppUpdateStatus.verifying:
        return [
          FilledButton.tonal(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('后台等待'),
          ),
        ];

      case AppUpdateStatus.ready:
        return [
          OutlinedButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('稍后安装'),
          ),
          FilledButton.icon(
            onPressed: () => _handleInstall(context, ref),
            icon: const Icon(Icons.restart_alt_rounded, size: 18),
            label: const Text('立即安装并重启'),
          ),
        ];

      case AppUpdateStatus.installing:
        return const [];

      case AppUpdateStatus.error:
        return [
          TextButton.icon(
            onPressed: () => _openReleasePage(context, releaseUrl),
            icon: const Icon(Icons.open_in_new_rounded, size: 15),
            label: const Text('前往 Releases'),
          ),
          OutlinedButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('关闭'),
          ),
          FilledButton.icon(
            onPressed: () {
              if (state.release != null && service.isInAppDownloadSupported) {
                notifier.downloadUpdate();
              } else {
                notifier.checkForUpdate(manual: true);
              }
            },
            icon: const Icon(Icons.refresh_rounded, size: 17),
            label: const Text('重试'),
          ),
        ];

      case AppUpdateStatus.checking:
        return [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('后台检查'),
          ),
        ];

      case AppUpdateStatus.idle:
      case AppUpdateStatus.upToDate:
        return [
          TextButton.icon(
            onPressed: () => _openReleasePage(context, releaseUrl),
            icon: const Icon(Icons.open_in_new_rounded, size: 15),
            label: const Text('GitHub Releases'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('知道了'),
          ),
        ];
    }
  }
}
