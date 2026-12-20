import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/bangumi_theme.dart';
import '../../../app/bangumi_toast.dart';
import '../../../core/network/bangumi_image_cache.dart';
import '../../../core/utils/external_url_launcher.dart';
import '../data/bangumi_comments_repository.dart';
import '../domain/bangumi_comment_models.dart';

/// Bangumi 评论用户圆角头像（带首字符樱花粉占位）。
class BangumiCommentAvatar extends StatelessWidget {
  const BangumiCommentAvatar({
    super.key,
    required this.user,
    this.size = 34,
  });

  final BangumiCommentUser user;
  final double size;

  @override
  Widget build(BuildContext context) {
    final name = user.displayName;
    final initial = name.isNotEmpty ? name.characters.first.toUpperCase() : 'B';

    final fallback = ColoredBox(
      color: BangumiTheme.posterFallbackBg,
      child: Center(
        child: Text(
          initial,
          style: TextStyle(
            fontSize: size * 0.42,
            fontWeight: FontWeight.w700,
            color: BangumiTheme.primaryPink,
          ),
        ),
      ),
    );

    return ClipRRect(
      borderRadius: BorderRadius.circular(size * 0.3),
      child: SizedBox.square(
        dimension: size,
        child: BangumiCachedImage(
          url: user.avatarUrl,
          fallback: fallback,
        ),
      ),
    );
  }
}

/// Bangumi BBCode 富文本渲染组件：
/// 支持 `[quote]` 引用框、`[mask]` 悬停/点击防剧透黑幕、`(bgm38)` 表情、`[b/i/s/u]` 样式、`[url]` 链接与 `[img]` 折叠插图。
class BangumiBbcodeView extends StatelessWidget {
  const BangumiBbcodeView({
    super.key,
    required this.rawText,
    this.fontSize = 13,
    this.textColor = const Color(0xFF2B2023),
  });

  final String rawText;
  final double fontSize;
  final Color textColor;

  @override
  Widget build(BuildContext context) {
    final nodes = BangumiBbcodeParser.parse(rawText);
    if (nodes.isEmpty) {
      return const SizedBox.shrink();
    }
    return _BbNodeListRenderer(
      nodes: nodes,
      fontSize: fontSize,
      textColor: textColor,
    );
  }
}

class _BbNodeListRenderer extends StatelessWidget {
  const _BbNodeListRenderer({
    required this.nodes,
    required this.fontSize,
    required this.textColor,
  });

  final List<BangumiBbNode> nodes;
  final double fontSize;
  final Color textColor;

  @override
  Widget build(BuildContext context) {
    final blocks = <Widget>[];
    final inlineBuffer = <BangumiBbNode>[];

    final baseStyle = TextStyle(
      fontSize: fontSize,
      height: 1.55,
      color: textColor,
    );

    void flushInline() {
      if (inlineBuffer.isEmpty) return;
      final spans = _buildInlineSpans(
        context,
        List<BangumiBbNode>.of(inlineBuffer),
        baseStyle,
      );
      inlineBuffer.clear();
      if (spans.isNotEmpty) {
        blocks.add(
          Text.rich(
            TextSpan(style: baseStyle, children: spans),
          ),
        );
      }
    }

    for (final node in nodes) {
      switch (node) {
        case BangumiBbQuote(:final children):
          flushInline();
          blocks.add(
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: DecoratedBox(
                decoration: const BoxDecoration(
                  color: Color(0xFFFAF2F4),
                  borderRadius: BorderRadius.only(
                    topRight: Radius.circular(8),
                    bottomRight: Radius.circular(8),
                  ),
                  border: Border(
                    left: BorderSide(
                      color: BangumiTheme.brandPink,
                      width: 3,
                    ),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
                  child: _BbNodeListRenderer(
                    nodes: children,
                    fontSize: (fontSize - 1).clamp(11.0, 14.0),
                    textColor: const Color(0xFF6E5B5F),
                  ),
                ),
              ),
            ),
          );
        case BangumiBbImage(:final url):
          flushInline();
          blocks.add(
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: _CollapsibleCommentImage(url: url),
            ),
          );
        default:
          inlineBuffer.add(node);
      }
    }
    flushInline();

    if (blocks.length == 1) return blocks.first;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: blocks,
    );
  }

  static List<InlineSpan> _buildInlineSpans(
    BuildContext context,
    List<BangumiBbNode> nodes,
    TextStyle currentStyle,
  ) {
    final spans = <InlineSpan>[];
    for (final node in nodes) {
      switch (node) {
        case BangumiBbText(:final text):
          if (text.isNotEmpty) {
            spans.add(TextSpan(text: text, style: currentStyle));
          }
        case BangumiBbEmoji(:final code, :final imageUrl):
          spans.add(
            WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 1.5),
                child: Image.network(
                  imageUrl,
                  width: 20,
                  height: 20,
                  excludeFromSemantics: true,
                  errorBuilder: (_, _, _) => Text(
                    '(bgm$code)',
                    style: currentStyle.copyWith(
                      fontSize: (currentStyle.fontSize ?? 13) - 1,
                      color: BangumiTheme.primaryPink,
                    ),
                  ),
                ),
              ),
            ),
          );
        case BangumiBbMask(:final children):
          final plainMaskText = _extractPlainText(children);
          if (plainMaskText.isNotEmpty) {
            spans.add(
              WidgetSpan(
                alignment: PlaceholderAlignment.middle,
                child: _SpoilerMaskInline(
                  text: plainMaskText,
                  fontSize: currentStyle.fontSize ?? 13,
                ),
              ),
            );
          }
        case BangumiBbStyle(:final kind, :final children):
          final nextStyle = switch (kind) {
            BangumiBbStyleKind.bold =>
              currentStyle.copyWith(fontWeight: FontWeight.w700),
            BangumiBbStyleKind.italic =>
              currentStyle.copyWith(fontStyle: FontStyle.italic),
            BangumiBbStyleKind.strike => currentStyle.copyWith(
                decoration: TextDecoration.lineThrough,
              ),
            BangumiBbStyleKind.underline => currentStyle.copyWith(
                decoration: TextDecoration.underline,
              ),
          };
          spans.addAll(_buildInlineSpans(context, children, nextStyle));
        case BangumiBbLink(:final url, :final children):
          final label = _extractPlainText(children);
          spans.add(
            WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: InkWell(
                borderRadius: BorderRadius.circular(4),
                onTap: () async {
                  final ok = await ExternalUrlLauncher.openUrl(url);
                  if (!ok && context.mounted) {
                    BangumiToast.show(
                      context,
                      '无法直接打开链接：$url',
                      type: BangumiToastType.warning,
                    );
                  }
                },
                child: Text(
                  label.isNotEmpty ? label : url,
                  style: currentStyle.copyWith(
                    color: BangumiTheme.primaryPink,
                    decoration: TextDecoration.underline,
                    decorationColor: BangumiTheme.brandPink,
                  ),
                ),
              ),
            ),
          );
        case BangumiBbQuote(:final children):
          spans.addAll(_buildInlineSpans(context, children, currentStyle));
        case BangumiBbImage(:final url):
          spans.add(
            TextSpan(
              text: ' [图片] ',
              style: currentStyle.copyWith(color: BangumiTheme.primaryPink),
            ),
          );
          if (url.isEmpty) break;
      }
    }
    return spans;
  }

  static String _extractPlainText(List<BangumiBbNode> nodes) {
    final buf = StringBuffer();
    for (final node in nodes) {
      switch (node) {
        case BangumiBbText(:final text):
          buf.write(text);
        case BangumiBbEmoji(:final code):
          buf.write('(bgm$code)');
        case BangumiBbMask(:final children):
          buf.write(_extractPlainText(children));
        case BangumiBbStyle(:final children):
          buf.write(_extractPlainText(children));
        case BangumiBbLink(:final children):
          buf.write(_extractPlainText(children));
        case BangumiBbQuote(:final children):
          buf.write(_extractPlainText(children));
        case BangumiBbImage():
          buf.write('[图片]');
      }
    }
    return buf.toString();
  }
}

/// Bangumi 特色 `[mask]` 防剧透黑幕：默认深炭黑遮蔽，鼠标悬停或点击即可刮开查看。
class _SpoilerMaskInline extends StatefulWidget {
  const _SpoilerMaskInline({
    required this.text,
    required this.fontSize,
  });

  final String text;
  final double fontSize;

  @override
  State<_SpoilerMaskInline> createState() => _SpoilerMaskInlineState();
}

class _SpoilerMaskInlineState extends State<_SpoilerMaskInline> {
  bool _hovered = false;
  bool _pinnedOpen = false;

  bool get _revealed => _hovered || _pinnedOpen;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) {
        if (!_hovered) setState(() => _hovered = true);
      },
      onExit: (_) {
        if (_hovered) setState(() => _hovered = false);
      },
      child: GestureDetector(
        onTap: () => setState(() => _pinnedOpen = !_pinnedOpen),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: _revealed
                ? BangumiTheme.sakuraSoft
                : const Color(0xFF322528),
            borderRadius: BorderRadius.circular(4),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
            child: Text(
              widget.text,
              style: TextStyle(
                fontSize: widget.fontSize,
                height: 1.35,
                color: _revealed
                    ? BangumiTheme.onSakuraDark
                    : Colors.transparent,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 评论内嵌插图默认收起为轻量胶囊（防大图刷屏与剧透），点击后原位展开预览。
class _CollapsibleCommentImage extends StatefulWidget {
  const _CollapsibleCommentImage({required this.url});

  final String url;

  @override
  State<_CollapsibleCommentImage> createState() =>
      _CollapsibleCommentImageState();
}

class _CollapsibleCommentImageState extends State<_CollapsibleCommentImage> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    if (!_expanded) {
      return OutlinedButton.icon(
        style: OutlinedButton.styleFrom(
          visualDensity: VisualDensity.compact,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          textStyle: const TextStyle(fontSize: 12),
        ),
        onPressed: () => setState(() => _expanded = true),
        icon: const Icon(Icons.image_outlined, size: 15),
        label: const Text('展开评论插图'),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 220, maxWidth: 360),
            child: Image.network(
              widget.url,
              fit: BoxFit.contain,
              excludeFromSemantics: true,
              errorBuilder: (_, _, _) => const Padding(
                padding: EdgeInsets.all(8),
                child: Text(
                  '插图加载失败',
                  style: TextStyle(fontSize: 12, color: Color(0xFF8C787C)),
                ),
              ),
            ),
          ),
        ),
        TextButton.icon(
          style: TextButton.styleFrom(
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.symmetric(horizontal: 6),
          ),
          onPressed: () => setState(() => _expanded = false),
          icon: const Icon(Icons.visibility_off_outlined, size: 14),
          label: const Text('收起插图', style: TextStyle(fontSize: 11.5)),
        ),
      ],
    );
  }
}

/// 可复用的单集讨论（含楼中楼）面板：同时用于「番剧详情单集弹窗」与「播放页右侧吐槽工作台」。
class BangumiEpisodeCommentsPanel extends ConsumerWidget {
  const BangumiEpisodeCommentsPanel({
    super.key,
    required this.episodeId,
    this.headerTitle,
    this.compact = false,
    this.shrinkWrap = false,
  });

  final int episodeId;
  final String? headerTitle;
  final bool compact;
  final bool shrinkWrap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final asyncComments = ref.watch(episodeCommentsProvider(episodeId));
    final epWebUrl = 'https://bgm.tv/ep/$episodeId';

    return Column(
      mainAxisSize: shrinkWrap ? MainAxisSize.min : MainAxisSize.max,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(
            compact ? 12 : 0,
            compact ? 8 : 0,
            compact ? 8 : 0,
            6,
          ),
          child: Row(
            children: [
              const Icon(
                Icons.forum_outlined,
                size: 16.5,
                color: BangumiTheme.primaryPink,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  asyncComments.when(
                    data: (list) =>
                        '${headerTitle ?? '本集吐槽'}（${list.length} 楼）',
                    loading: () => '${headerTitle ?? '本集吐槽'}（加载中…）',
                    error: (_, _) => headerTitle ?? '本集吐槽',
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: compact ? 12.5 : 13.5,
                    fontWeight: FontWeight.w700,
                    color: BangumiTheme.onSakuraDark,
                  ),
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: '刷新本集吐槽',
                onPressed: asyncComments.isLoading
                    ? null
                    : () => ref.invalidate(episodeCommentsProvider(episodeId)),
                icon: const Icon(Icons.refresh_rounded, size: 17),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: '在浏览器打开 Bangumi 本集讨论页',
                onPressed: () => ExternalUrlLauncher.openUrl(epWebUrl),
                icon: const Icon(Icons.open_in_new_rounded, size: 16),
              ),
            ],
          ),
        ),
        if (shrinkWrap)
          _buildBody(context, ref, asyncComments, shrinkWrap: true)
        else
          Expanded(
            child: _buildBody(context, ref, asyncComments, shrinkWrap: false),
          ),
      ],
    );
  }

  Widget _buildBody(
    BuildContext context,
    WidgetRef ref,
    AsyncValue<List<BangumiEpisodeComment>> asyncComments, {
    required bool shrinkWrap,
  }) {
    return asyncComments.when(
      loading: () => const Padding(
        padding: EdgeInsets.symmetric(vertical: 28),
        child: Center(
          child: SizedBox.square(
            dimension: 22,
            child: CircularProgressIndicator(strokeWidth: 2.2),
          ),
        ),
      ),
      error: (err, _) => Padding(
        padding: const EdgeInsets.all(16),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                '暂时无法读取 Bangumi 本集吐槽',
                style: TextStyle(fontSize: 12.5, color: Color(0xFF6E5B5F)),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
                onPressed: () =>
                    ref.invalidate(episodeCommentsProvider(episodeId)),
                icon: const Icon(Icons.refresh_rounded, size: 15),
                label: const Text('重试'),
              ),
            ],
          ),
        ),
      ),
      data: (comments) {
        if (comments.isEmpty) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 24, horizontal: 16),
            child: Center(
              child: Text(
                '本集暂无 Bangumi 吐槽记录',
                style: TextStyle(fontSize: 12.5, color: Color(0xFF7B676B)),
              ),
            ),
          );
        }

        return ListView.separated(
          shrinkWrap: shrinkWrap,
          padding: EdgeInsets.fromLTRB(
            compact ? 10 : 0,
            2,
            compact ? 10 : 2,
            12,
          ),
          itemCount: comments.length,
          separatorBuilder: (_, _) => const SizedBox(height: 8),
          itemBuilder: (context, index) => _EpisodeFloorCard(
            comment: comments[index],
            compact: compact,
          ),
        );
      },
    );
  }
}

class _EpisodeFloorCard extends StatefulWidget {
  const _EpisodeFloorCard({
    required this.comment,
    required this.compact,
  });

  final BangumiEpisodeComment comment;
  final bool compact;

  @override
  State<_EpisodeFloorCard> createState() => _EpisodeFloorCardState();
}

class _EpisodeFloorCardState extends State<_EpisodeFloorCard> {
  bool _showAllReplies = false;

  @override
  Widget build(BuildContext context) {
    final c = widget.comment;
    final replies = c.replies;
    final visibleReplies =
        (_showAllReplies || replies.length <= 3) ? replies : replies.take(3);

    return DecoratedBox(
      decoration: BoxDecoration(
        color: BangumiTheme.cardBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: BangumiTheme.divider),
      ),
      child: Padding(
        padding: EdgeInsets.all(widget.compact ? 10 : 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                BangumiCommentAvatar(
                  user: c.user,
                  size: widget.compact ? 26 : 30,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        c.user.displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: widget.compact ? 12.2 : 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (c.createdAt > 0)
                        Text(
                          formatBangumiUnixSeconds(c.createdAt),
                          style: const TextStyle(
                            fontSize: 10.5,
                            color: Color(0xFF8B767A),
                          ),
                        ),
                    ],
                  ),
                ),
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: BangumiTheme.sakuraSoft,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    child: Text(
                      c.floorLabel,
                      style: const TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: BangumiTheme.primaryPink,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (c.isNormal && c.content.isNotEmpty)
              BangumiBbcodeView(
                rawText: c.content,
                fontSize: widget.compact ? 12.5 : 13,
              )
            else
              const Text(
                '（该楼层已被折叠或删除）',
                style: TextStyle(
                  fontSize: 12,
                  fontStyle: FontStyle.italic,
                  color: Color(0xFF9C898D),
                ),
              ),
            if (replies.isNotEmpty) ...[
              const SizedBox(height: 8),
              DecoratedBox(
                decoration: const BoxDecoration(
                  color: Color(0xFFFCF8F9),
                  borderRadius: BorderRadius.all(Radius.circular(8)),
                  border: Border(
                    left: BorderSide(
                      color: BangumiTheme.sakuraBorder,
                      width: 2.5,
                    ),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(9, 7, 8, 7),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (var i = 0; i < visibleReplies.length; i++) ...[
                        if (i > 0)
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 5),
                            child: Divider(height: 1),
                          ),
                        _ReplyRow(
                          reply: visibleReplies.elementAt(i),
                          compact: widget.compact,
                        ),
                      ],
                      if (replies.length > 3)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(4),
                            onTap: () => setState(
                              () => _showAllReplies = !_showAllReplies,
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 2,
                                vertical: 2,
                              ),
                              child: Text(
                                _showAllReplies
                                    ? '收起回复'
                                    : '展开全部 ${replies.length} 条楼中楼回复',
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: BangumiTheme.primaryPink,
                                ),
                              ),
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
    );
  }
}

class _ReplyRow extends StatelessWidget {
  const _ReplyRow({
    required this.reply,
    required this.compact,
  });

  final BangumiEpisodeReply reply;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            BangumiCommentAvatar(user: reply.user, size: 20),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                reply.user.displayName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF4A363A),
                ),
              ),
            ),
            if (reply.createdAt > 0)
              Text(
                formatBangumiUnixSeconds(reply.createdAt),
                style: const TextStyle(
                  fontSize: 10,
                  color: Color(0xFF9A868A),
                ),
              ),
          ],
        ),
        const SizedBox(height: 4),
        if (reply.isNormal && reply.content.isNotEmpty)
          BangumiBbcodeView(
            rawText: reply.content,
            fontSize: compact ? 12 : 12.5,
          )
        else
          const Text(
            '（该回复已折叠或删除）',
            style: TextStyle(fontSize: 11.5, color: Color(0xFF9C898D)),
          ),
      ],
    );
  }
}
