import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:lifehub/core/database/app_database.dart';
import 'package:lifehub/features/media/data/media_repository.dart';
import 'package:lifehub/features/media/domain/media_models.dart';
import 'package:lifehub/l10n/app_localizations.dart';

Color mediaCategoryColor(MediaCategory category) => switch (category) {
  MediaCategory.tv => const Color(0xFF2563EB),
  MediaCategory.anime => const Color(0xFFE11D48),
  MediaCategory.movie => const Color(0xFF0D9488),
};

Color mediaCategoryLightColor(
  MediaCategory category, [
  BuildContext? context,
]) {
  final isDark =
      context != null && Theme.of(context).brightness == Brightness.dark;
  if (isDark) {
    return mediaCategoryColor(category).withValues(alpha: 0.22);
  }
  return switch (category) {
    MediaCategory.tv => const Color(0xFFEFF6FF),
    MediaCategory.anime => const Color(0xFFFFF1F2),
    MediaCategory.movie => const Color(0xFFF0FDFA),
  };
}

List<Color> mediaCategoryGradient(MediaCategory category) => switch (category) {
  MediaCategory.tv => const [Color(0xFF3B82F6), Color(0xFF1D4ED8)],
  MediaCategory.anime => const [Color(0xFFFB7185), Color(0xFFE11D48)],
  MediaCategory.movie => const [Color(0xFF14B8A6), Color(0xFF0F766E)],
};

List<Color> mediaCategoryCardBackground(
  MediaCategory category,
  BuildContext context,
) {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  final base = mediaCategoryColor(category);
  if (isDark) {
    return [base.withValues(alpha: 0.24), base.withValues(alpha: 0.10)];
  }
  final light = mediaCategoryLightColor(category);
  return [light, light.withValues(alpha: 0.65)];
}

Color mediaCategoryTextColor(MediaCategory category, BuildContext context) {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  if (!isDark) return mediaCategoryColor(category);
  return switch (category) {
    MediaCategory.tv => const Color(0xFF93C5FD),
    MediaCategory.anime => const Color(0xFFFDA4AF),
    MediaCategory.movie => const Color(0xFF5EEAD4),
  };
}

IconData mediaCategoryIcon(MediaCategory category) => switch (category) {
  MediaCategory.tv => Icons.tv_rounded,
  MediaCategory.anime => Icons.animation_rounded,
  MediaCategory.movie => Icons.movie_filter_rounded,
};

String mediaEntryTypeBadgeLabel(MediaEntry entry) {
  final type = MediaEntryType.fromDb(entry.entryType);
  final category = MediaCategory.fromDb(entry.category);
  return switch (type) {
    MediaEntryType.season =>
      entry.seasonNumber != null ? tr('第{0}季', [entry.seasonNumber]) : tr('季'),
    MediaEntryType.movie => category == MediaCategory.anime ? tr('剧场版') : tr('电影'),
    _ => type.label,
  };
}

String mediaEntryDisplayTitle(MediaEntry entry) {
  final title = entry.title.trim();
  final subtitle = entry.subtitle?.trim();
  final type = MediaEntryType.fromDb(entry.entryType);
  if (type == MediaEntryType.season && entry.seasonNumber != null) {
    final hasSeasonLabel = RegExp(
      r'第\s*\d+\s*季|S\d+',
      caseSensitive: false,
    ).hasMatch(title);
    final base = hasSeasonLabel ? title : tr('第{0}季 · {1}', [entry.seasonNumber, title]);
    return subtitle == null || subtitle.isEmpty ? base : '$base · $subtitle';
  }
  return subtitle == null || subtitle.isEmpty ? title : '$title · $subtitle';
}

String mediaProgressText(MediaEntry entry) {
  final status = MediaWatchStatus.fromDb(entry.watchStatus).label;
  if (MediaEntryType.fromDb(entry.entryType).usesEpisodeProgress) {
    return entry.totalEpisodes == null
        ? tr('{0} · 已看 {1} 集', [status, entry.completedEpisodes])
        : tr('{0} · {1} / {2} 集', [status, entry.completedEpisodes, entry.totalEpisodes]);
  }
  final position = mediaFormatMinutes(entry.playbackPositionSeconds);
  final duration = entry.durationSeconds == null
      ? null
      : mediaFormatMinutes(entry.durationSeconds!);
  return duration == null
      ? '$status · $position'
      : '$status · $position / $duration';
}

String mediaProgressValueText(MediaEntry entry) {
  if (MediaEntryType.fromDb(entry.entryType).usesEpisodeProgress) {
    return entry.totalEpisodes == null
        ? tr('已看 {0} 集', [entry.completedEpisodes])
        : tr('已看 {0}/{1} 集', [entry.completedEpisodes, entry.totalEpisodes]);
  }
  final position = mediaFormatMinutes(entry.playbackPositionSeconds);
  final duration = entry.durationSeconds == null
      ? null
      : mediaFormatMinutes(entry.durationSeconds!);
  return duration == null ? tr('播放至 {0}', [position]) : tr('播放进度 {0} / {1}', [position, duration]);
}

double? mediaProgressFraction(MediaEntry entry) {
  if (MediaEntryType.fromDb(entry.entryType).usesEpisodeProgress) {
    final total = entry.totalEpisodes;
    if (total == null || total <= 0) return null;
    return (entry.completedEpisodes / total).clamp(0.0, 1.0);
  }
  final duration = entry.durationSeconds;
  if (duration == null || duration <= 0) return null;
  return (entry.playbackPositionSeconds / duration).clamp(0.0, 1.0);
}

String mediaFormatMinutes(int seconds) {
  final safeSeconds = seconds < 0 ? 0 : seconds;
  final hours = safeSeconds ~/ 3600;
  final minutes = (safeSeconds % 3600) ~/ 60;
  return hours == 0
      ? tr('{0} 分钟', [minutes])
      : '${hours.toString().padLeft(2, '0')}:${minutes.toString().padLeft(2, '0')}';
}

Color mediaStatusColor(MediaWatchStatus status) => switch (status) {
  MediaWatchStatus.plan => const Color(0xFF6366F1),
  MediaWatchStatus.watching => const Color(0xFFF59E0B),
  MediaWatchStatus.completed => const Color(0xFF10B981),
  MediaWatchStatus.paused => const Color(0xFF64748B),
  MediaWatchStatus.dropped => const Color(0xFF94A3B8),
};

Color mediaStatusLightColor(MediaWatchStatus status, [BuildContext? context]) {
  final isDark =
      context != null && Theme.of(context).brightness == Brightness.dark;
  if (isDark) {
    return mediaStatusColor(status).withValues(alpha: 0.22);
  }
  return switch (status) {
    MediaWatchStatus.plan => const Color(0xFFEEF2FF),
    MediaWatchStatus.watching => const Color(0xFFFFFBEB),
    MediaWatchStatus.completed => const Color(0xFFECFDF5),
    MediaWatchStatus.paused => const Color(0xFFF1F5F9),
    MediaWatchStatus.dropped => const Color(0xFFF8FAFC),
  };
}

String formatRelativeDate(DateTime? dateTime) {
  if (dateTime == null) return '';
  final now = DateTime.now();
  final difference = now.difference(dateTime);

  if (difference.inSeconds < 60) {
    return tr('刚刚');
  } else if (difference.inMinutes < 60) {
    return tr('{0}分钟前', [difference.inMinutes]);
  } else if (difference.inHours < 24) {
    return tr('{0}小时前', [difference.inHours]);
  } else if (difference.inDays == 1) {
    return tr('昨天 {0}', [DateFormat('HH:mm').format(dateTime)]);
  } else if (difference.inDays < 7) {
    return tr('{0}天前', [difference.inDays]);
  } else if (dateTime.year == now.year) {
    return DateFormat('MM-dd HH:mm').format(dateTime);
  } else {
    return DateFormat('yyyy-MM-dd').format(dateTime);
  }
}

/// 单行自适应跑马灯文本：文字能完整显示时保持静止，超出可用宽度时平滑左右循环滚动，避免出现省略号截断。
/// 基于自定义 [RenderShiftedBox] 视口实现，完整支持 dry layout 与固有尺寸查询，可安全嵌入
/// AppBar、ActionChip、DropdownButton、ListTile 等任意布局容器。
class MediaMarqueeText extends StatefulWidget {
  const MediaMarqueeText(
    this.text, {
    this.style,
    this.velocity = 36.0,
    this.startPause = const Duration(milliseconds: 1400),
    this.endPause = const Duration(milliseconds: 1200),
    super.key,
  });

  final String text;
  final TextStyle? style;
  final double velocity;
  final Duration startPause;
  final Duration endPause;

  @override
  State<MediaMarqueeText> createState() => _MediaMarqueeTextState();
}

class _MediaMarqueeTextState extends State<MediaMarqueeText>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  Timer? _pauseTimer;
  double _overflow = 0;
  double? _pendingOverflow;
  int _metricsEpoch = 0;
  bool _syncScheduled = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this)
      ..addStatusListener(_handleStatus);
  }

  @override
  void didUpdateWidget(covariant MediaMarqueeText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text ||
        oldWidget.style != widget.style ||
        oldWidget.velocity != widget.velocity) {
      _stopAndReset();
      _metricsEpoch++;
    }
  }

  @override
  void dispose() {
    _pauseTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _stopAndReset() {
    _pauseTimer?.cancel();
    _pauseTimer = null;
    _controller.stop();
    _controller.value = 0;
    _overflow = 0;
    _pendingOverflow = null;
  }

  void _handleStatus(AnimationStatus status) {
    if (!mounted || _overflow <= 0.5) return;
    if (status == AnimationStatus.completed) {
      _pauseTimer?.cancel();
      _pauseTimer = Timer(widget.endPause, () {
        if (!mounted || _overflow <= 0.5) return;
        _controller.animateBack(0, curve: Curves.easeInOut);
      });
    } else if (status == AnimationStatus.dismissed) {
      _pauseTimer?.cancel();
      _pauseTimer = Timer(widget.startPause, () {
        if (!mounted || _overflow <= 0.5) return;
        _controller.forward();
      });
    }
  }

  void _handleOverflowChanged(double overflow) {
    _pendingOverflow = overflow;
    if (_syncScheduled) return;
    _syncScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _syncScheduled = false;
      if (!mounted) return;
      final nextOverflow = _pendingOverflow ?? 0;
      final disableAnimations = MediaQuery.disableAnimationsOf(context);
      if (disableAnimations || nextOverflow <= 0.5) {
        _pauseTimer?.cancel();
        _pauseTimer = null;
        _controller.stop();
        _controller.value = 0;
        if (_overflow > 0) {
          setState(() => _overflow = 0);
        }
        return;
      }
      if ((nextOverflow - _overflow).abs() < 1.0 &&
          (_controller.isAnimating || _pauseTimer != null)) {
        return;
      }
      final maxOffset = nextOverflow + 8.0;
      final velocity = widget.velocity > 0 ? widget.velocity : 36.0;
      final forwardMs = ((maxOffset / velocity) * 1000).round().clamp(
        1200,
        12000,
      );
      final reverseMs = ((maxOffset / (velocity * 2)) * 1000).round().clamp(
        700,
        4000,
      );
      _pauseTimer?.cancel();
      _controller.stop();
      _controller.value = 0;
      _controller.duration = Duration(milliseconds: forwardMs);
      _controller.reverseDuration = Duration(milliseconds: reverseMs);
      setState(() => _overflow = nextOverflow);
      _pauseTimer = Timer(widget.startPause, () {
        if (!mounted || _overflow <= 0.5) return;
        _controller.forward();
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final textWidget = Text(
      widget.text,
      style: widget.style,
      maxLines: 1,
      softWrap: false,
    );

    if (disableAnimations || _overflow <= 0.5) {
      return _MarqueeViewport(
        scrollOffset: 0,
        metricsEpoch: _metricsEpoch,
        onOverflowChanged: _handleOverflowChanged,
        child: textWidget,
      );
    }

    final maxOffset = _overflow + 8.0;
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final offset = _controller.value * maxOffset;
        final showLeftFade = offset > 1.0;
        final showRightFade = offset < maxOffset - 1.0;
        final viewport = _MarqueeViewport(
          scrollOffset: offset,
          metricsEpoch: _metricsEpoch,
          onOverflowChanged: _handleOverflowChanged,
          child: child,
        );
        if (!showLeftFade && !showRightFade) return viewport;
        return ShaderMask(
          blendMode: BlendMode.dstIn,
          shaderCallback: (bounds) {
            final fadeRatio = bounds.width > 0
                ? (12.0 / bounds.width).clamp(0.0, 0.22)
                : 0.0;
            return LinearGradient(
              begin: Alignment.centerLeft,
              end: Alignment.centerRight,
              stops: [
                0.0,
                showLeftFade ? fadeRatio : 0.0,
                showRightFade ? 1.0 - fadeRatio : 1.0,
                1.0,
              ],
              colors: [
                showLeftFade ? Colors.transparent : Colors.white,
                Colors.white,
                Colors.white,
                showRightFade ? Colors.transparent : Colors.white,
              ],
            ).createShader(bounds);
          },
          child: viewport,
        );
      },
      child: textWidget,
    );
  }
}

class _MarqueeViewport extends SingleChildRenderObjectWidget {
  const _MarqueeViewport({
    required this.scrollOffset,
    required this.metricsEpoch,
    required this.onOverflowChanged,
    super.child,
  });

  final double scrollOffset;
  final int metricsEpoch;
  final ValueChanged<double> onOverflowChanged;

  @override
  _RenderMarqueeViewport createRenderObject(BuildContext context) =>
      _RenderMarqueeViewport(scrollOffset, metricsEpoch, onOverflowChanged);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderMarqueeViewport renderObject,
  ) {
    renderObject
      ..scrollOffset = scrollOffset
      ..metricsEpoch = metricsEpoch
      ..onOverflowChanged = onOverflowChanged;
  }
}

class _RenderMarqueeViewport extends RenderShiftedBox {
  _RenderMarqueeViewport(
    this._scrollOffset,
    this._metricsEpoch,
    this._onOverflowChanged,
  ) : super(null);

  double _scrollOffset;
  int _metricsEpoch;
  ValueChanged<double> _onOverflowChanged;
  double _overflow = 0;
  double _lastReportedOverflow = -1;
  final LayerHandle<ClipRectLayer> _clipRectLayer =
      LayerHandle<ClipRectLayer>();

  set scrollOffset(double value) {
    if (_scrollOffset == value) return;
    _scrollOffset = value;
    markNeedsPaint();
  }

  set metricsEpoch(int value) {
    if (_metricsEpoch == value) return;
    _metricsEpoch = value;
    _lastReportedOverflow = -1;
    markNeedsLayout();
  }

  set onOverflowChanged(ValueChanged<double> value) {
    _onOverflowChanged = value;
  }

  @override
  double computeMinIntrinsicWidth(double height) =>
      child?.getMinIntrinsicWidth(height) ?? 0.0;

  @override
  double computeMaxIntrinsicWidth(double height) =>
      child?.getMaxIntrinsicWidth(height) ?? 0.0;

  @override
  double computeMinIntrinsicHeight(double width) =>
      child?.getMinIntrinsicHeight(double.infinity) ?? 0.0;

  @override
  double computeMaxIntrinsicHeight(double width) =>
      child?.getMaxIntrinsicHeight(double.infinity) ?? 0.0;

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final child = this.child;
    if (child == null) return constraints.smallest;
    final childSize = child.getDryLayout(
      BoxConstraints(
        minWidth: 0,
        maxWidth: double.infinity,
        minHeight: 0,
        maxHeight: constraints.maxHeight,
      ),
    );
    return constraints.constrain(childSize);
  }

  @override
  void performLayout() {
    final child = this.child;
    if (child == null) {
      size = constraints.smallest;
      _overflow = 0;
      _reportOverflow(0);
      return;
    }
    child.layout(
      BoxConstraints(
        minWidth: 0,
        maxWidth: double.infinity,
        minHeight: 0,
        maxHeight: constraints.maxHeight,
      ),
      parentUsesSize: true,
    );
    size = constraints.constrain(child.size);
    _overflow = size.width > 0 ? math.max(0.0, child.size.width - size.width) : 0.0;
    final childParentData = child.parentData! as BoxParentData;
    childParentData.offset = Offset(0, (size.height - child.size.height) / 2);
    _reportOverflow(_overflow);
  }

  void _reportOverflow(double value) {
    if (_lastReportedOverflow >= 0 &&
        (value - _lastReportedOverflow).abs() < 0.5) {
      return;
    }
    _lastReportedOverflow = value;
    _onOverflowChanged(value);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final child = this.child;
    if (child == null) return;
    final childParentData = child.parentData! as BoxParentData;
    if (_overflow <= 0.5) {
      _clipRectLayer.layer = null;
      context.paintChild(child, offset + childParentData.offset);
      return;
    }
    _clipRectLayer.layer = context.pushClipRect(
      needsCompositing,
      offset,
      Offset.zero & size,
      (context, offset) {
        context.paintChild(
          child,
          offset + childParentData.offset - Offset(_scrollOffset, 0),
        );
      },
      oldLayer: _clipRectLayer.layer,
    );
  }

  @override
  void dispose() {
    _clipRectLayer.layer = null;
    super.dispose();
  }
}

/// 影视海报缩略图：有有效本地封面时显示圆角海报，否则优雅回退到分类图标。
class MediaCoverThumbnail extends StatelessWidget {
  const MediaCoverThumbnail({
    required this.category,
    this.coverPath,
    this.width = 40,
    this.height = 40,
    this.borderRadius = 10,
    this.iconSize = 22,
    this.fallbackIcon,
    this.onTap,
    super.key,
  });

  final MediaCategory category;
  final String? coverPath;
  final double width;
  final double height;
  final double borderRadius;
  final double iconSize;
  final IconData? fallbackIcon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final path = coverPath?.trim();
    final hasFile = path != null && path.isNotEmpty && File(path).existsSync();
    final placeholder = Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: mediaCategoryLightColor(category, context),
        borderRadius: BorderRadius.circular(borderRadius),
      ),
      child: Icon(
        fallbackIcon ?? mediaCategoryIcon(category),
        color: mediaCategoryTextColor(category, context),
        size: iconSize,
      ),
    );

    final dpr = MediaQuery.devicePixelRatioOf(context);
    final cacheW = width.isFinite ? (width * dpr).round().clamp(1, 1080) : null;
    final cacheH =
        height.isFinite ? (height * dpr).round().clamp(1, 1620) : null;
    final content = hasFile
        ? ClipRRect(
            borderRadius: BorderRadius.circular(borderRadius),
            child: Image.file(
              File(path),
              width: width,
              height: height,
              cacheWidth: cacheW,
              cacheHeight: cacheH,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => placeholder,
            ),
          )
        : placeholder;

    if (onTap == null) return content;
    return GestureDetector(onTap: onTap, child: content);
  }
}

void showMediaCoverPreview(
  BuildContext context, {
  required String coverPath,
  required String title,
}) {
  if (!File(coverPath).existsSync()) return;
  Navigator.push<void>(
    context,
    MaterialPageRoute(
      builder: (_) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
          titleSpacing: 0,
          title: MediaMarqueeText(title),
        ),
        body: Center(
          child: InteractiveViewer(
            minScale: 0.8,
            maxScale: 4,
            child: Image.file(
              File(coverPath),
              fit: BoxFit.contain,
              errorBuilder: (_, _, _) => const Icon(
                Icons.broken_image_outlined,
                color: Colors.white70,
                size: 56,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

Future<int?> showEpisodeProgressDialog(
  BuildContext context,
  MediaEntry entry,
) {
  return showDialog<int>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _EpisodeProgressDialog(entry: entry),
  );
}

class _EpisodeProgressDialog extends StatefulWidget {
  const _EpisodeProgressDialog({required this.entry});
  final MediaEntry entry;

  @override
  State<_EpisodeProgressDialog> createState() => _EpisodeProgressDialogState();
}

class _EpisodeProgressDialogState extends State<_EpisodeProgressDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(
      text: widget.entry.completedEpisodes.toString(),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _adjust(int delta) {
    final current =
        int.tryParse(_controller.text.trim()) ?? widget.entry.completedEpisodes;
    var newVal = current + delta;
    if (newVal < 0) newVal = 0;
    final total = widget.entry.totalEpisodes;
    if (total != null && newVal > total) newVal = total;
    _controller.text = newVal.toString();
    setState(() {});
  }

  void _setFixed(int target) {
    _controller.text = target.toString();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final entry = widget.entry;
    return AlertDialog(
      title: Text(tr('修改《{0}》进度', [entry.title])),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                IconButton.filledTonal(
                  tooltip: tr('后退 1 集'),
                  icon: const Icon(Icons.remove),
                  onPressed: () => _adjust(-1),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextFormField(
                    controller: _controller,
                    autofocus: true,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.bold,
                    ),
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: tr('已看集数'),
                      helperText: entry.totalEpisodes == null
                          ? null
                          : tr('共 {0} 集', [entry.totalEpisodes]),
                    ),
                    validator: (value) {
                      final parsed = int.tryParse(value?.trim() ?? '');
                      if (parsed == null || parsed < 0) {
                        return tr('请输入不小于 0 的整数');
                      }
                      if (entry.totalEpisodes != null &&
                          parsed > entry.totalEpisodes!) {
                        return tr('不能超过总集数');
                      }
                      return null;
                    },
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filledTonal(
                  tooltip: tr('前进 1 集'),
                  icon: const Icon(Icons.add),
                  onPressed: () => _adjust(1),
                ),
              ],
            ),
            if (entry.totalEpisodes != null && entry.totalEpisodes! > 1) ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  ActionChip(
                    avatar: const Icon(Icons.first_page, size: 16),
                    label: Text(tr('从头开始 (0)')),
                    onPressed: () => _setFixed(0),
                  ),
                  ActionChip(
                    avatar: const Icon(Icons.last_page, size: 16),
                    label: Text(tr('全部看完 ({0})', [entry.totalEpisodes])),
                    onPressed: () => _setFixed(entry.totalEpisodes!),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('取消')),
        ),
        FilledButton(
          onPressed: () {
            if (_formKey.currentState!.validate()) {
              Navigator.pop(context, int.parse(_controller.text.trim()));
            }
          },
          child: Text(tr('保存')),
        ),
      ],
    );
  }
}

/// 电影/纪录片按片长进度弹窗：支持滑块拖动、小时/分钟拆分输入及快捷步进，返回目标秒数。
Future<int?> showMovieProgressDialog(BuildContext context, MediaEntry entry) {
  return showDialog<int>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _MovieProgressDialog(entry: entry),
  );
}

class _MovieProgressDialog extends StatefulWidget {
  const _MovieProgressDialog({required this.entry});
  final MediaEntry entry;

  @override
  State<_MovieProgressDialog> createState() => _MovieProgressDialogState();
}

class _MovieProgressDialogState extends State<_MovieProgressDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _hoursController;
  late final TextEditingController _minutesController;
  String? _rangeError;

  int? get _durationMinutes => widget.entry.durationSeconds == null
      ? null
      : widget.entry.durationSeconds! ~/ 60;

  @override
  void initState() {
    super.initState();
    final totalMinutes = widget.entry.playbackPositionSeconds ~/ 60;
    _hoursController = TextEditingController(
      text: (totalMinutes ~/ 60).toString(),
    );
    _minutesController = TextEditingController(
      text: (totalMinutes % 60).toString(),
    );
  }

  @override
  void dispose() {
    _hoursController.dispose();
    _minutesController.dispose();
    super.dispose();
  }

  int _currentTotalMinutes() {
    final h = int.tryParse(_hoursController.text.trim()) ?? 0;
    final m = int.tryParse(_minutesController.text.trim()) ?? 0;
    final total = h * 60 + m;
    return total < 0 ? 0 : total;
  }

  void _setTotalMinutes(int minutes) {
    var clamped = minutes < 0 ? 0 : minutes;
    final maxMinutes = _durationMinutes;
    if (maxMinutes != null && maxMinutes > 0 && clamped > maxMinutes) {
      clamped = maxMinutes;
    }
    _hoursController.text = (clamped ~/ 60).toString();
    _minutesController.text = (clamped % 60).toString();
    setState(() => _rangeError = null);
  }

  void _adjustMinutes(int delta) {
    HapticFeedback.selectionClick();
    _setTotalMinutes(_currentTotalMinutes() + delta);
  }

  void _save() {
    if (!_formKey.currentState!.validate()) return;
    final h = int.tryParse(_hoursController.text.trim()) ?? 0;
    final m = int.tryParse(_minutesController.text.trim()) ?? 0;
    final seconds = (h * 60 + m) * 60;
    final duration = widget.entry.durationSeconds;
    if (duration != null && seconds > duration) {
      setState(
        () => _rangeError =
            tr('播放位置不能超过总时长（{0}）', [mediaFormatMinutes(duration)]),
      );
      return;
    }
    Navigator.pop(context, seconds);
  }

  @override
  Widget build(BuildContext context) {
    final entry = widget.entry;
    final maxMinutes = _durationMinutes;
    final currentMinutes = _currentTotalMinutes();
    final hasDuration = maxMinutes != null && maxMinutes > 0;
    final sliderValue = hasDuration
        ? currentMinutes.clamp(0, maxMinutes).toDouble()
        : 0.0;

    return AlertDialog(
      title: Text(tr('修改《{0}》进度', [entry.title])),
      content: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    tr('当前：{0}', [mediaFormatMinutes(currentMinutes * 60)]),
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (hasDuration)
                    Text(
                      tr('总时长：{0}', [mediaFormatMinutes(entry.durationSeconds!)]),
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
              if (hasDuration) ...[
                const SizedBox(height: 6),
                Slider(
                  key: const ValueKey('movie-progress-slider'),
                  value: sliderValue,
                  min: 0,
                  max: maxMinutes.toDouble(),
                  divisions: maxMinutes,
                  label: mediaFormatMinutes(sliderValue.round() * 60),
                  onChanged: (value) => _setTotalMinutes(value.round()),
                ),
              ] else
                const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      key: const ValueKey('movie-progress-hours'),
                      controller: _hoursController,
                      keyboardType: TextInputType.number,
                      textAlign: TextAlign.center,
                      decoration: InputDecoration(
                        labelText: tr('小时'),
                        suffixText: tr('时'),
                      ),
                      onChanged: (_) => setState(() => _rangeError = null),
                      validator: (value) {
                        final text = value?.trim() ?? '';
                        if (text.isEmpty) return null;
                        final parsed = int.tryParse(text);
                        return parsed == null || parsed < 0 ? tr('无效小时') : null;
                      },
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextFormField(
                      key: const ValueKey('movie-progress-minutes'),
                      controller: _minutesController,
                      autofocus: !hasDuration,
                      keyboardType: TextInputType.number,
                      textAlign: TextAlign.center,
                      decoration: InputDecoration(
                        labelText: tr('分钟'),
                        suffixText: tr('分'),
                      ),
                      onChanged: (_) => setState(() => _rangeError = null),
                      validator: (value) {
                        final text = value?.trim() ?? '';
                        if (text.isEmpty) return null;
                        final parsed = int.tryParse(text);
                        return parsed == null || parsed < 0 ? tr('无效分钟') : null;
                      },
                    ),
                  ),
                ],
              ),
              if (_rangeError != null) ...[
                const SizedBox(height: 8),
                Text(
                  _rangeError!,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.error,
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
              const SizedBox(height: 12),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  ActionChip(
                    label: Text(tr('-15分')),
                    onPressed: () => _adjustMinutes(-15),
                  ),
                  ActionChip(
                    label: Text(tr('+15分')),
                    onPressed: () => _adjustMinutes(15),
                  ),
                  ActionChip(
                    label: Text(tr('+30分')),
                    onPressed: () => _adjustMinutes(30),
                  ),
                  ActionChip(
                    label: Text(tr('从头开始')),
                    onPressed: () => _setTotalMinutes(0),
                  ),
                  if (hasDuration)
                    ActionChip(
                      label: Text(tr('全部看完')),
                      onPressed: () => _setTotalMinutes(maxMinutes),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('取消')),
        ),
        FilledButton(onPressed: _save, child: Text(tr('保存'))),
      ],
    );
  }
}

void showDeletedEntryUndo(
  BuildContext context,
  MediaRepository repository,
  MediaEntry entry, {
  required VoidCallback onRestored,
}) {
  final messenger = ScaffoldMessenger.of(context);
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(tr('已删除《{0}》', [entry.title])),
        action: SnackBarAction(
          label: tr('撤销'),
          onPressed: () async {
            await repository.restoreEntry(entry.id);
            onRestored();
          },
        ),
      ),
    );
}
