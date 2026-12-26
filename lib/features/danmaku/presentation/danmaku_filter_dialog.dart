import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/bangumi_theme.dart';
import '../domain/danmaku_filter.dart';
import 'danmaku_controller.dart';

/// 弹幕屏蔽词与正则表达式规则管理弹窗（播放页与设置页共用）：
/// - 支持普通关键词（忽略大小写）与正则表达式双模式；
/// - 输入时实时校验正则语法并预览当前剧集命中条数；
/// - 增删改立即无损作用于在屏弹幕并持久化。
class DanmakuFilterDialog extends ConsumerStatefulWidget {
  const DanmakuFilterDialog({super.key});

  @override
  ConsumerState<DanmakuFilterDialog> createState() =>
      _DanmakuFilterDialogState();
}

class _DanmakuFilterDialogState extends ConsumerState<DanmakuFilterDialog> {
  final TextEditingController _patternCtrl = TextEditingController();
  bool _isRegex = false;
  String? _submitError;

  @override
  void dispose() {
    _patternCtrl.dispose();
    super.dispose();
  }

  void _addRule() {
    final err = ref.read(danmakuControllerProvider.notifier).addBlockRule(
          pattern: _patternCtrl.text,
          isRegex: _isRegex,
        );
    if (err != null) {
      setState(() => _submitError = err);
      return;
    }
    _patternCtrl.clear();
    setState(() => _submitError = null);
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(danmakuControllerProvider);
    final notifier = ref.read(danmakuControllerProvider.notifier);
    final cfg = state.config;
    final rules = cfg.blockRules;
    final rawText = _patternCtrl.text.trim();
    final regexError =
        (_isRegex && rawText.isNotEmpty)
            ? CompiledDanmakuFilter.validateRegex(rawText)
            : null;
    final effectiveError = _submitError ?? regexError;
    final previewMatches = (rawText.isNotEmpty && regexError == null)
        ? CompiledDanmakuFilter.countMatchesForPattern(
            state.rawComments,
            pattern: rawText,
            isRegex: _isRegex,
            convertToSimplified: cfg.convertToSimplified,
          )
        : null;

    return AlertDialog(
      title: Row(
        children: [
          const Icon(
            Icons.filter_alt_rounded,
            size: 22,
            color: BangumiTheme.primaryPink,
          ),
          const SizedBox(width: 8),
          const Expanded(
            child: Text('弹幕过滤与剧透屏蔽'),
          ),
          if (state.blockedCommentCount > 0)
            DecoratedBox(
              decoration: BoxDecoration(
                color: BangumiTheme.sakuraSoft,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: BangumiTheme.sakuraBorder),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                child: Text(
                  '本集已过滤 ${state.blockedCommentCount} 条',
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: BangumiTheme.onSakuraDark,
                  ),
                ),
              ),
            ),
        ],
      ),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 类型快捷开关行
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilterChip(
                  label: const Text('屏蔽滚动'),
                  selected: cfg.hideScroll,
                  onSelected: (v) =>
                      notifier.updateConfig(cfg.copyWith(hideScroll: v)),
                ),
                FilterChip(
                  label: const Text('屏蔽顶部'),
                  selected: cfg.hideTop,
                  onSelected: (v) =>
                      notifier.updateConfig(cfg.copyWith(hideTop: v)),
                ),
                FilterChip(
                  label: const Text('屏蔽底部'),
                  selected: cfg.hideBottom,
                  onSelected: (v) =>
                      notifier.updateConfig(cfg.copyWith(hideBottom: v)),
                ),
                FilterChip(
                  label: const Text('屏蔽彩色'),
                  selected: cfg.hideColor,
                  onSelected: (_) => notifier.toggleHideColor(),
                ),
              ],
            ),
            const SizedBox(height: 14),
            // 新增关键词 / 正则输入区
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: TextField(
                    controller: _patternCtrl,
                    onChanged: (_) => setState(() => _submitError = null),
                    onSubmitted: (_) => _addRule(),
                    decoration: InputDecoration(
                      labelText: _isRegex ? '添加正则表达式屏蔽规则' : '添加关键词屏蔽（忽略大小写）',
                      hintText: _isRegex ? r'例如：剧透|死了|(?i)spoiler' : '例如：剧透、打卡、前方高能',
                      errorText: effectiveError,
                      helperText: (effectiveError == null &&
                              previewMatches != null &&
                              state.rawComments.isNotEmpty)
                          ? '当前剧集将匹配并屏蔽 $previewMatches 条弹幕'
                          : null,
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Tooltip(
                  message: _isRegex ? '当前为正则模式，点击切回普通关键词' : '点击切换为正则表达式模式',
                  child: FilterChip(
                    label: const Text('正则'),
                    selected: _isRegex,
                    onSelected: (v) => setState(() {
                      _isRegex = v;
                      _submitError = null;
                    }),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed:
                      (rawText.isEmpty || regexError != null) ? null : _addRule,
                  child: const Text('添加'),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Text(
                  '已保存规则（${cfg.activeBlockRuleCount}/${rules.length} 启用）',
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                ),
                const Spacer(),
                if (rules.isNotEmpty)
                  TextButton(
                    onPressed: notifier.clearBlockRules,
                    child: const Text('全部清空'),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 260, minHeight: 88),
              child: rules.isEmpty
                  ? DecoratedBox(
                      decoration: BoxDecoration(
                        color: BangumiTheme.mutedCardBg,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: BangumiTheme.divider),
                      ),
                      child: Center(
                        child: Padding(
                          padding: const EdgeInsets.all(20),
                          child: Text(
                            '暂无关键词或正则屏蔽规则\n在上方输入剧透词或正则表达式后点击「添加」即可实时生效并持久保存',
                            textAlign: TextAlign.center,
                            style: Theme.of(context)
                                .textTheme
                                .bodySmall
                                ?.copyWith(height: 1.5),
                          ),
                        ),
                      ),
                    )
                  : ListView.separated(
                      shrinkWrap: true,
                      itemCount: rules.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 6),
                      itemBuilder: (context, index) {
                        final rule = rules[index];
                        final matchCount = state.rawComments.isNotEmpty
                            ? CompiledDanmakuFilter.countMatchesForPattern(
                                state.rawComments,
                                pattern: rule.pattern,
                                isRegex: rule.isRegex,
                              )
                            : null;
                        return DecoratedBox(
                          decoration: BoxDecoration(
                            color: rule.enabled
                                ? BangumiTheme.cardBg
                                : BangumiTheme.mutedCardBg,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: rule.enabled
                                  ? BangumiTheme.sakuraBorder
                                  : BangumiTheme.divider,
                            ),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(10, 4, 4, 4),
                            child: Row(
                              children: [
                                DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: rule.isRegex
                                        ? const Color(0xFFEBE4F7)
                                        : BangumiTheme.sakuraSoft,
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 2,
                                    ),
                                    child: Text(
                                      rule.isRegex ? '正则' : '关键词',
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w700,
                                        color: rule.isRegex
                                            ? const Color(0xFF4F2B8C)
                                            : BangumiTheme.onSakuraDark,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    rule.pattern,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontFamily:
                                          rule.isRegex ? 'monospace' : null,
                                      decoration: rule.enabled
                                          ? null
                                          : TextDecoration.lineThrough,
                                      color: rule.enabled
                                          ? null
                                          : Theme.of(context)
                                              .colorScheme
                                              .onSurfaceVariant,
                                    ),
                                  ),
                                ),
                                if (matchCount != null && matchCount > 0)
                                  Padding(
                                    padding: const EdgeInsets.only(right: 6),
                                    child: Text(
                                      '命中 $matchCount',
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall
                                          ?.copyWith(fontSize: 11),
                                    ),
                                  ),
                                Transform.scale(
                                  scale: 0.78,
                                  child: Switch(
                                    value: rule.enabled,
                                    onChanged: (v) =>
                                        notifier.toggleBlockRule(rule.id, v),
                                  ),
                                ),
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  tooltip: '删除规则',
                                  icon: const Icon(
                                    Icons.delete_outline_rounded,
                                    size: 18,
                                  ),
                                  onPressed: () =>
                                      notifier.removeBlockRule(rule.id),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
        ),
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('完成'),
        ),
      ],
    );
  }
}
