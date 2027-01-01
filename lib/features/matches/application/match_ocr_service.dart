import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show Offset, Rect;

import 'package:flutter/foundation.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image/image.dart' as image;
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:lifehub/l10n/app_localizations.dart';

abstract interface class MatchOcrService {
  Future<String> recognize(File imageFile);
}

class MlKitMatchOcrService implements MatchOcrService {
  MlKitMatchOcrService({TextRecognizer? recognizer})
    : _recognizer =
          recognizer ?? TextRecognizer(script: TextRecognitionScript.chinese);

  static const maxImageDimension = 2400;
  static const maxDecodedPixels = 32 * 1024 * 1024;

  final TextRecognizer _recognizer;

  @override
  Future<String> recognize(File imageFile) async {
    final parts = await compute(prepareMatchScreenshotParts, imageFile.path);
    final directory = parts.isEmpty ? null : await getTemporaryDirectory();
    final lines = <_OcrLine>[];
    final fallbackText = <int, String>{};
    for (var index = 0; index < (parts.isEmpty ? 1 : parts.length); index++) {
      File? temporaryFile;
      try {
        var inputFile = imageFile;
        if (parts.isNotEmpty) {
          temporaryFile = File(
            path.join(
              directory!.path,
              'lifehub_match_${DateTime.now().microsecondsSinceEpoch}_$index.jpg',
            ),
          );
          await temporaryFile.writeAsBytes(parts[index].bytes, flush: true);
          inputFile = temporaryFile;
        }
        final result = await _recognizer.processImage(
          InputImage.fromFilePath(inputFile.path),
        );
        final part = parts.isEmpty ? null : parts[index];
        final nativeLines = result.blocks
            .expand((block) => block.lines)
            .where(
              (line) =>
                  line.text.trim().isNotEmpty && line.boundingBox.height > 0,
            )
            .toList();
        if (nativeLines.isEmpty && result.text.trim().isNotEmpty) {
          fallbackText[index] = result.text;
        }
        for (final line in nativeLines) {
          final positioned = _OcrLine(
            line.text.trim(),
            line.boundingBox.shift(Offset(0, (part?.top ?? 0).toDouble())),
            index,
            part != null &&
                (line.boundingBox.top <= 2 ||
                    line.boundingBox.bottom >= part.height - 2),
          );
          final duplicates = lines
              .where(
                (existing) =>
                    existing.part != index && existing.overlaps(positioned),
              )
              .toList();
          if (duplicates.isEmpty) {
            lines.add(positioned);
          } else {
            final best = duplicates.reduce(
              (a, b) =>
                  (a.atEdge && !b.atEdge) ||
                      (a.atEdge == b.atEdge && b.text.length > a.text.length)
                  ? b
                  : a,
            );
            if ((best.atEdge && !positioned.atEdge) ||
                (best.atEdge == positioned.atEdge &&
                    positioned.text.length > best.text.length)) {
              lines.removeWhere(duplicates.contains);
              lines.add(positioned);
            }
          }
        }
      } finally {
        if (temporaryFile != null && await temporaryFile.exists()) {
          await temporaryFile.delete();
        }
      }
    }
    if (fallbackText.isEmpty) return _recognizedRows(lines);
    return [
      for (var index = 0; index < (parts.isEmpty ? 1 : parts.length); index++)
        fallbackText[index] ??
            _recognizedRows(lines.where((line) => line.part == index).toList()),
    ].where((text) => text.isNotEmpty).join('\n');
  }

  Future<void> dispose() => _recognizer.close();
}

Uint8List? prepareMatchScreenshot(String filePath) {
  return _resizeScreenshot(_decodeScreenshot(filePath));
}

List<({Uint8List bytes, int top, int height})> prepareMatchScreenshotParts(
  String filePath,
) {
  var decoded = _decodeScreenshot(filePath);
  if (decoded.height > MlKitMatchOcrService.maxImageDimension &&
      decoded.height >= decoded.width * 3) {
    if (decoded.width > MlKitMatchOcrService.maxImageDimension) {
      decoded = image.copyResize(
        decoded,
        width: MlKitMatchOcrService.maxImageDimension,
      );
    }
    final parts = <({Uint8List bytes, int top, int height})>[];
    final overlapPixels = math.max(192, math.min(480, decoded.width ~/ 4));
    for (
      var top = 0;
      top < decoded.height;
      top += MlKitMatchOcrService.maxImageDimension - overlapPixels
    ) {
      final height = math.min(
        MlKitMatchOcrService.maxImageDimension,
        decoded.height - top,
      );
      parts.add((
        bytes: image.encodeJpg(
          image.copyCrop(
            decoded,
            x: 0,
            y: top,
            width: decoded.width,
            height: height,
          ),
          quality: 88,
        ),
        top: top,
        height: height,
      ));
      if (top + height == decoded.height) break;
    }
    return parts;
  }
  final resized = _resizeScreenshot(decoded);
  return resized == null
      ? []
      : [
          (
            bytes: resized,
            top: 0,
            height: math.max(
              1,
              (decoded.height *
                      MlKitMatchOcrService.maxImageDimension /
                      math.max(decoded.width, decoded.height))
                  .round(),
            ),
          ),
        ];
}

image.Image _decodeScreenshot(String filePath) {
  try {
    final bytes = File(filePath).readAsBytesSync();
    final decoder = image.findDecoderForData(bytes);
    final info = decoder?.startDecode(bytes);
    if (info == null || info.width <= 0 || info.height <= 0) {
      throw FormatException(tr('无法读取截图。'));
    }
    if (info.width * info.height > MlKitMatchOcrService.maxDecodedPixels) {
      throw FormatException(tr('图片像素过大，请裁剪后再识别。'));
    }
    final decoded = decoder!.decodeFrame(0);
    if (decoded == null) throw FormatException(tr('无法读取截图。'));
    return decoded;
  } on FormatException {
    rethrow;
  } on image.ImageException {
    throw FormatException(tr('无法读取截图。'));
  } on RangeError {
    throw FormatException(tr('无法读取截图。'));
  }
}

Uint8List? _resizeScreenshot(image.Image decoded) {
  if (decoded.width <= MlKitMatchOcrService.maxImageDimension &&
      decoded.height <= MlKitMatchOcrService.maxImageDimension) {
    return null;
  }
  final scale =
      MlKitMatchOcrService.maxImageDimension /
      math.max(decoded.width, decoded.height);
  return image.encodeJpg(
    image.copyResize(
      decoded,
      width: math.max(1, (decoded.width * scale).round()),
      height: math.max(1, (decoded.height * scale).round()),
    ),
    quality: 88,
  );
}

class _OcrLine {
  const _OcrLine(this.text, this.boundingBox, this.part, this.atEdge);
  final String text;
  final Rect boundingBox;
  final int part;
  final bool atEdge;

  bool overlaps(_OcrLine other) {
    final intersection = boundingBox.intersect(other.boundingBox);
    return intersection.height >
            math.min(boundingBox.height, other.boundingBox.height) * 0.5 &&
        intersection.width >
            math.min(boundingBox.width, other.boundingBox.width) * 0.5;
  }
}

final _cardDatePattern = RegExp(r'^\d{4}[/.-]\d{1,2}[/.-]\d{1,2}$');
final _cardTimePattern = RegExp(r'^\d{1,2}[:：]\d{2}$');
final _monthDividerPattern = RegExp(r'^\d{4}[/.-]\d{1,2}$');
final _scoreTokenPattern = RegExp(r'^(\d{1,2})\s*[WDLwdl胜平负]?$');
final _trailingTeamScorePattern = RegExp(
  r'^(.*?)\s+(\d{1,2})\s*[WDLwdl胜平负]?$',
);
final _footerMarkerPattern = RegExp(r'^(?:首发全场|首发|替补)');
final _uiChromeTokenPattern = RegExp(
  r'^(?:动态|资料|积分|比赛|阵容|数据|最新?|主场|客场|全部|专业|当前|更多数据|赛前|聊天|指数|情报|会员|关注|未|VS|vs|-|—|－|[WDLwdl]|\d{4}\s*[vV▼▾]?|\d{1,2}\.\d|\d+\s*台|\d{1,3}%?)$',
);
final _stageOnlyPattern = RegExp(
  r'^(?:小组赛|第\s*\d+\s*轮|1/\d+\s*决赛|[半四]?分之一决赛|决赛|附加赛|预选赛|常规赛|季后赛)',
);

String _recognizedRows(List<_OcrLine> lines) {
  if (lines.isEmpty) return '';
  final stacked = _tryExtractStackedCards(lines);
  if (stacked != null) return stacked;
  return _groupStandardRows(lines);
}

String _groupStandardRows(List<_OcrLine> lines) {
  final sorted = List.of(lines)
    ..sort((a, b) => a.boundingBox.top.compareTo(b.boundingBox.top));
  final rows = <List<_OcrLine>>[];
  for (final line in sorted) {
    final sameRow = rows
        .where(
          (row) =>
              (row.first.boundingBox.center.dy - line.boundingBox.center.dy)
                  .abs() <=
              math.min(row.first.boundingBox.height, line.boundingBox.height) *
                  0.6,
        )
        .firstOrNull;
    if (sameRow == null) {
      rows.add([line]);
    } else {
      sameRow.add(line);
    }
  }
  rows.sort(
    (a, b) => a.first.boundingBox.top.compareTo(b.first.boundingBox.top),
  );
  return rows
      .map((row) {
        row.sort((a, b) => a.boundingBox.left.compareTo(b.boundingBox.left));
        return row.map((line) => line.text.trim()).join('\t');
      })
      .join('\n');
}

/// 识别雷速体育等 App 的双栏竖排赛程/赛果列表布局：
/// - 左栏：赛事/轮次（可折行）+ YYYY/MM/DD + HH:mm
/// - 中栏：上下两行主客队名（紧邻右侧可选为 `-` 或比分/胜负标记）
/// - 最右栏（可选）：球员头像/姓名/评分/首发全场等辅助信息，按 X 坐标天然隔离不混入队名。
String? _tryExtractStackedCards(List<_OcrLine> lines) {
  final maxRight = lines.fold<double>(
    0,
    (acc, line) => math.max(acc, line.boundingBox.right),
  );
  if (maxRight <= 0) return null;

  final dateAnchors =
      lines
          .where(
            (line) =>
                _cardDatePattern.hasMatch(line.text.trim()) &&
                line.boundingBox.left < maxRight * 0.36,
          )
          .toList()
        ..sort((a, b) => a.boundingBox.top.compareTo(b.boundingBox.top));

  if (dateAnchors.isEmpty) return null;

  final firstDate = dateAnchors.first;
  final medianDateHeight =
      (dateAnchors.map((d) => d.boundingBox.height).toList()..sort())[
          dateAnchors.length ~/ 2];
  final medianDateRight =
      (dateAnchors.map((d) => d.boundingBox.right).toList()..sort())[
          dateAnchors.length ~/ 2];
  // 左栏右边界：覆盖日期与左侧折行赛事名，但不越入中栏队名起始 X。
  final leftColLimit = math.max(medianDateRight + 10.0, maxRight * 0.27);
  // 中栏队名起始与右界：排除最右侧球员名/评分/胜负徽章区。
  final teamMinLeft = math.max(medianDateRight - 6.0, maxRight * 0.24);
  final teamMaxLeft = maxRight * 0.64;

  // 扫描首场比赛上方的筛选条，识别唯一选中的赛事胶囊（如雷速“U20亚洲杯 主场 客场”）。
  final headerCompetition = _extractHeaderCompetition(
    lines,
    aboveTop: firstDate.boundingBox.top - medianDateHeight * 2.0,
    pageWidth: maxRight,
  );

  final separators =
      lines
          .where(
            (line) =>
                _monthDividerPattern.hasMatch(line.text.trim()) ||
                _footerMarkerPattern.hasMatch(line.text.trim()),
          )
          .toList()
        ..sort((a, b) => a.boundingBox.top.compareTo(b.boundingBox.top));

  final emitted = <String>[];
  var matchedCards = 0;

  for (var i = 0; i < dateAnchors.length; i++) {
    final anchor = dateAnchors[i];
    final h = math.max(anchor.boundingBox.height, medianDateHeight);

    var bandTop = anchor.boundingBox.top - h * 3.6;
    if (i > 0) {
      final prevAnchor = dateAnchors[i - 1];
      bandTop = math.max(
        bandTop,
        (prevAnchor.boundingBox.bottom + anchor.boundingBox.top) / 2,
      );
      bandTop = math.max(bandTop, prevAnchor.boundingBox.bottom + h * 1.3);
    }
    for (final sep in separators) {
      if (sep.boundingBox.bottom <= anchor.boundingBox.top &&
          sep.boundingBox.bottom > bandTop) {
        bandTop = sep.boundingBox.bottom + 1.0;
      }
    }

    var bandBottom = anchor.boundingBox.bottom + h * 2.4;
    if (i + 1 < dateAnchors.length) {
      final nextAnchor = dateAnchors[i + 1];
      bandBottom = math.min(
        bandBottom,
        (anchor.boundingBox.bottom + nextAnchor.boundingBox.top) / 2,
      );
      bandBottom = math.min(bandBottom, nextAnchor.boundingBox.top - h * 1.8);
    }
    for (final sep in separators) {
      if (sep.boundingBox.top >= anchor.boundingBox.bottom &&
          sep.boundingBox.top < bandBottom) {
        bandBottom = sep.boundingBox.top - 1.0;
      }
    }

    final cardLines =
        lines
            .where(
              (line) =>
                  line.boundingBox.center.dy >= bandTop &&
                  line.boundingBox.center.dy <= bandBottom,
            )
            .toList()
          ..sort((a, b) => a.boundingBox.top.compareTo(b.boundingBox.top));

    // 1. 左栏：时间与赛事/轮次文字
    String? timeText;
    final leftLabelLines = <_OcrLine>[];
    for (final item in cardLines) {
      if (item == anchor) continue;
      final t = item.text.trim();
      if (item.boundingBox.left < leftColLimit &&
          item.boundingBox.center.dx < leftColLimit + 18) {
        if (_cardTimePattern.hasMatch(t)) {
          timeText ??= t.replaceAll('：', ':');
        } else if (!_cardDatePattern.hasMatch(t) &&
            !_monthDividerPattern.hasMatch(t) &&
            !_uiChromeTokenPattern.hasMatch(t)) {
          leftLabelLines.add(item);
        }
      }
    }

    // 2. 中栏：提取上下两行参赛方及其对应比分
    final middleCandidates = <_OcrLine>[];
    for (final item in cardLines) {
      final t = item.text.trim();
      if (item.boundingBox.left >= teamMinLeft &&
          item.boundingBox.left < teamMaxLeft &&
          !_cardDatePattern.hasMatch(t) &&
          !_cardTimePattern.hasMatch(t) &&
          !_monthDividerPattern.hasMatch(t) &&
          !_footerMarkerPattern.hasMatch(t) &&
          !_uiChromeTokenPattern.hasMatch(t) &&
          !_scoreTokenPattern.hasMatch(t) &&
          RegExp(r'[A-Za-z\u4e00-\u9fff]').hasMatch(t)) {
        middleCandidates.add(item);
      }
    }

    // 同一场的两支队伍在 X 轴左对齐（误差 <= 3.5*h）且上下竖排（非左右同排）
    final stackedPair = _selectStackedTeamPair(middleCandidates, h);
    if (stackedPair == null) continue;

    final (teamLineA, teamLineB) = stackedPair;
    final (nameA, inlineScoreA) = _stripTrailingScore(teamLineA.text.trim());
    final (nameB, inlineScoreB) = _stripTrailingScore(teamLineB.text.trim());
    if (nameA.isEmpty || nameB.isEmpty) continue;

    final scoreA = inlineScoreA ?? _findAdjacentScore(teamLineA, cardLines, maxRight);
    final scoreB = inlineScoreB ?? _findAdjacentScore(teamLineB, cardLines, maxRight);

    final leftLabel = _joinWrappedChineseFragments(
      leftLabelLines.map((e) => e.text.trim()).toList(),
    );
    final competitionHeader = _composeCompetitionLine(
      leftLabel: leftLabel,
      headerCompetition: headerCompetition,
    );

    if (competitionHeader.isNotEmpty) {
      emitted.add(competitionHeader);
    }
    final scoreTag = (scoreA != null && scoreB != null)
        ? tr(' [比分 {0}:{1}]', [scoreA, scoreB])
        : '';
    final timePart = timeText == null ? '' : ' $timeText';
    emitted.add('${anchor.text.trim()}$timePart $nameA vs $nameB$scoreTag');
    matchedCards++;
  }

  if (matchedCards == 0) return null;
  return emitted.join('\n');
}

(_OcrLine, _OcrLine)? _selectStackedTeamPair(
  List<_OcrLine> candidates,
  double lineHeight,
) {
  if (candidates.length < 2) return null;
  final sorted = List.of(candidates)
    ..sort((a, b) => a.boundingBox.top.compareTo(b.boundingBox.top));
  for (var i = 0; i < sorted.length; i++) {
    for (var j = i + 1; j < sorted.length; j++) {
      final topLine = sorted[i];
      final bottomLine = sorted[j];
      final dy = bottomLine.boundingBox.center.dy - topLine.boundingBox.center.dy;
      final dx = (bottomLine.boundingBox.left - topLine.boundingBox.left).abs();
      if (dy >= lineHeight * 0.7 &&
          dy <= lineHeight * 4.5 &&
          dx <= math.max(56.0, lineHeight * 3.0)) {
        return (topLine, bottomLine);
      }
    }
  }
  return null;
}

int? _findAdjacentScore(
  _OcrLine teamLine,
  List<_OcrLine> cardLines,
  double pageWidth,
) {
  final minX = teamLine.boundingBox.right - 4.0;
  final maxX = pageWidth * 0.78;
  final candidates = cardLines.where((item) {
    if (item == teamLine) return false;
    final t = item.text.trim();
    if (!_scoreTokenPattern.hasMatch(t)) return false;
    final dy = (item.boundingBox.center.dy - teamLine.boundingBox.center.dy).abs();
    return item.boundingBox.left >= minX &&
        item.boundingBox.left <= maxX &&
        dy <= math.max(teamLine.boundingBox.height, item.boundingBox.height) * 0.9;
  }).toList()
    ..sort((a, b) => a.boundingBox.left.compareTo(b.boundingBox.left));

  if (candidates.isEmpty) return null;
  final match = _scoreTokenPattern.firstMatch(candidates.first.text.trim());
  return match == null ? null : int.tryParse(match.group(1)!);
}

(String, int?) _stripTrailingScore(String raw) {
  var cleaned = raw
      .replaceAll(RegExp(r'\s*[-—－]\s*$'), '')
      .trim();
  final match = _trailingTeamScorePattern.firstMatch(cleaned);
  if (match != null) {
    final team = match.group(1)!.trim();
    if (RegExp(r'[A-Za-z\u4e00-\u9fff]').hasMatch(team)) {
      return (team, int.tryParse(match.group(2)!));
    }
  }
  cleaned = cleaned.replaceAll(RegExp(r'\s+[WDLwdl]\s*$'), '').trim();
  return (cleaned, null);
}

String _joinWrappedChineseFragments(List<String> parts) {
  if (parts.isEmpty) return '';
  var result = parts.first;
  for (var i = 1; i < parts.length; i++) {
    final next = parts[i];
    if (next.isEmpty) continue;
    // 中文折行碎片直接拼接（如“小组赛 A组 第1”+“轮”、“U17世界杯 小组”+“赛”、“U17世界杯 1/16”+“决赛”）
    if (next.length <= 2 ||
        RegExp(r'^[轮赛组杯甲乙丙丁决赛]$').hasMatch(next) ||
        result.endsWith('小组') ||
        result.endsWith('1/16') ||
        result.endsWith('1/8') ||
        result.endsWith('1/4')) {
      result = '$result$next';
    } else {
      result = '$result $next';
    }
  }
  return result.replaceAll(RegExp(r'\s+'), ' ').trim();
}

String _composeCompetitionLine({
  required String leftLabel,
  required String? headerCompetition,
}) {
  if (leftLabel.isEmpty) return headerCompetition ?? '';
  if (headerCompetition != null &&
      _stageOnlyPattern.hasMatch(leftLabel) &&
      !leftLabel.contains(headerCompetition)) {
    return '$headerCompetition $leftLabel';
  }
  return leftLabel;
}

/// 在首场比赛上方寻找雷速“赛事筛选胶囊行”（含 `主场`/`客场` 的那一行）：
/// - 若存在 `全部`，说明混合展示多项赛事，返回 null（由各场左栏自带赛事名）；
/// - 否则若该行左侧存在单一赛事胶囊（如 `U20亚洲杯`），返回该赛事名供只写了轮次的卡片补全。
String? _extractHeaderCompetition(
  List<_OcrLine> lines, {
  required double aboveTop,
  required double pageWidth,
}) {
  final above = lines
      .where((line) => line.boundingBox.bottom <= aboveTop)
      .toList();
  if (above.isEmpty) return null;

  final homePill = above
      .where((line) => line.text.trim() == '主场' || line.text.trim() == '客场')
      .firstOrNull;
  if (homePill == null) return null;

  final sameFilterRow = above.where((line) {
    final dy = (line.boundingBox.center.dy - homePill.boundingBox.center.dy).abs();
    return dy <= math.max(line.boundingBox.height, homePill.boundingBox.height) * 1.1;
  }).toList()
    ..sort((a, b) => a.boundingBox.left.compareTo(b.boundingBox.left));

  if (sameFilterRow.any((line) => line.text.trim() == '全部')) {
    return null;
  }

  final pills = sameFilterRow
      .map((e) => e.text.trim())
      .where(
        (t) =>
            t.isNotEmpty &&
            t != '主场' &&
            t != '客场' &&
            !_uiChromeTokenPattern.hasMatch(t) &&
            RegExp(r'[A-Za-z\u4e00-\u9fff]').hasMatch(t),
      )
      .toList();

  return pills.length == 1 ? pills.first : null;
}
