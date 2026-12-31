import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image/image.dart' as image;
import 'package:lifehub/core/database/app_database.dart';
import 'package:lifehub/core/providers.dart';
import 'package:lifehub/features/matches/application/match_import_service.dart';
import 'package:lifehub/features/matches/application/match_ocr_service.dart';
import 'package:lifehub/features/matches/data/match_repository.dart';
import 'package:lifehub/features/matches/domain/match_models.dart';
import 'package:lifehub/features/matches/domain/match_text_parser.dart';
import 'package:lifehub/features/matches/presentation/match_import_preview_page.dart';
import 'package:lifehub/features/matches/presentation/match_schedule_page.dart';
import 'package:lifehub/shared/ui/lifehub_theme.dart';

class _StubRecognizer extends TextRecognizer {
  _StubRecognizer(this.result);
  final RecognizedText result;

  @override
  Future<RecognizedText> processImage(InputImage inputImage) async => result;
}

TextLine _box(String text, double left, double top, double width, [double height = 28]) {
  return TextLine(
    text: text,
    elements: const [],
    boundingBox: Rect.fromLTWH(left, top, width, height),
    recognizedLanguages: const [],
    cornerPoints: const [],
    confidence: 0.99,
    angle: 0,
  );
}

RecognizedText _recognized(List<TextLine> lines) => RecognizedText(
  text: lines.map((l) => l.text).join('\n'),
  blocks: [
    TextBlock(
      text: '',
      lines: lines,
      boundingBox: Rect.zero,
      recognizedLanguages: const [],
      cornerPoints: const [],
    ),
  ],
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('lifehub-leisu-');
  });
  tearDown(() => tempDir.delete(recursive: true));

  Future<File> writeDummyScreenshot(String name) async {
    return File(
      '${tempDir.path}/$name',
    ).writeAsBytes(image.encodePng(image.Image(width: 1080, height: 2200)));
  }

  test('雷速体育截图1（球队赛程表）：精准提取上下两支球队、U20亚洲杯赛事与轮次', () async {
    final file = await writeDummyScreenshot('leisu_schedule.png');
    final ocrResult = _recognized([
      // 状态栏与头部
      _box('11:59', 50, 20, 90, 26),
      _box('中国U20', 440, 260, 180, 36),
      _box('China U20', 450, 305, 160, 24),
      // 导航栏与筛选胶囊（无“全部”，唯一赛事胶囊为 U20亚洲杯）
      _box('动态', 30, 390, 70),
      _box('比赛', 410, 390, 70),
      _box('2026', 900, 390, 90),
      _box('U20亚洲杯', 60, 460, 190),
      _box('主场', 790, 460, 80),
      _box('客场', 920, 460, 80),
      // 月份分隔
      _box('2027/03', 460, 540, 140),
      // 第1场
      _box('小组赛 A组 第1', 45, 620, 230),
      _box('轮', 45, 654, 34),
      _box('中国U20', 410, 640, 160),
      _box('-', 690, 640, 24),
      _box('2027/03/24', 45, 688, 170),
      _box('马来西亚U20', 410, 698, 210),
      _box('-', 690, 698, 24),
      _box('19:30', 45, 722, 95),
      // 第2场
      _box('小组赛 A组 第2', 45, 810, 230),
      _box('轮', 45, 844, 34),
      _box('塔吉克斯坦U20', 410, 830, 230),
      _box('-', 690, 830, 24),
      _box('2027/03/27', 45, 878, 170),
      _box('中国U20', 410, 888, 160),
      _box('-', 690, 888, 24),
      _box('19:30', 45, 912, 95),
      // 第3场
      _box('小组赛 A组 第3', 45, 1000, 230),
      _box('轮', 45, 1034, 34),
      _box('中国U20', 410, 1020, 160),
      _box('-', 690, 1020, 24),
      _box('2027/03/30', 45, 1068, 170),
      _box('伊朗U20', 410, 1078, 160),
      _box('-', 690, 1078, 24),
      _box('19:30', 45, 1102, 95),
      // 右下角悬浮按钮
      _box('专业', 940, 1720, 70),
      _box('当前', 940, 1840, 70),
    ]);

    final text = await MlKitMatchOcrService(
      recognizer: _StubRecognizer(ocrResult),
    ).recognize(file);
    final parsed = MatchTextParser.parse(
      text,
      referenceDate: DateTime(2026, 12, 17),
    );

    expect(parsed.drafts, hasLength(3));
    expect(parsed.warnings, isEmpty);

    expect(parsed.drafts[0].sportType, '足球');
    expect(parsed.drafts[0].competition, 'U20亚洲杯');
    expect(parsed.drafts[0].stageOrRound, '小组赛 A组 第1轮');
    expect(parsed.drafts[0].participantA, '中国U20');
    expect(parsed.drafts[0].participantB, '马来西亚U20');
    expect(parsed.drafts[0].matchDate, DateTime(2027, 3, 24));
    expect(parsed.drafts[0].startAt, DateTime.utc(2027, 3, 24, 11, 30));
    expect(parsed.drafts[0].status, MatchStatuses.scheduled);

    expect(parsed.drafts[1].participantA, '塔吉克斯坦U20');
    expect(parsed.drafts[1].participantB, '中国U20');
    expect(parsed.drafts[1].stageOrRound, '小组赛 A组 第2轮');
    expect(parsed.drafts[1].matchDate, DateTime(2027, 3, 27));

    expect(parsed.drafts[2].participantA, '中国U20');
    expect(parsed.drafts[2].participantB, '伊朗U20');
    expect(parsed.drafts[2].stageOrRound, '小组赛 A组 第3轮');
    expect(parsed.drafts[2].matchDate, DateTime(2027, 3, 30));
  });

  test('雷速体育截图2（赛前对阵页）：过滤身价/数据对比/近期状态，仅保留1场精确赛程', () async {
    final file = await writeDummyScreenshot('leisu_prematch.png');
    final ocrResult = _recognized([
      _box('11:59', 50, 20, 90, 26),
      _box('U20亚洲杯 小组赛 A组 第1轮', 280, 120, 520),
      _box('2027/03/24 19:30 星期三', 320, 158, 440),
      _box('未', 520, 240, 40),
      _box('VS', 490, 310, 100, 48),
      _box('中国U20(中)', 100, 420, 220),
      _box('马来西亚U20', 740, 420, 220),
      _box('身价 897.5万欧', 100, 465, 220),
      _box('身价 17.5万欧', 750, 465, 210),
      _box('100%', 60, 560, 90),
      _box('关注', 500, 560, 90),
      _box('0%', 920, 560, 70),
      _box('赛前', 40, 660, 80),
      _box('聊天', 200, 660, 80),
      _box('指数', 360, 660, 80),
      _box('情报', 520, 660, 80),
      _box('数据', 680, 660, 80),
      _box('会员', 840, 660, 80),
      _box('数据对比', 45, 760, 160),
      _box('中国U20', 160, 850, 160),
      _box('VS', 510, 850, 60),
      _box('马来西亚U20', 700, 850, 210),
      _box('小组赛A组4', 160, 892, 160),
      _box('小组赛A组3', 750, 892, 160),
      _box('近期状态', 45, 1460, 160),
      _box('中国U20', 160, 1560, 160),
      _box('VS', 510, 1560, 60),
      _box('马来西亚U20', 700, 1560, 210),
    ]);

    final text = await MlKitMatchOcrService(
      recognizer: _StubRecognizer(ocrResult),
    ).recognize(file);
    final parsed = MatchTextParser.parse(
      text,
      referenceDate: DateTime(2026, 12, 17),
    );

    expect(parsed.drafts, hasLength(1));
    expect(parsed.warnings, isEmpty);
    final draft = parsed.drafts.single;
    expect(draft.sportType, '足球');
    expect(draft.competition, 'U20亚洲杯');
    expect(draft.stageOrRound, '小组赛 A组 第1轮');
    expect(draft.participantA, '中国U20');
    expect(draft.participantB, '马来西亚U20');
    expect(draft.matchDate, DateTime(2027, 3, 24));
    expect(draft.startAt, DateTime.utc(2027, 3, 24, 11, 30));
    expect(draft.status, MatchStatuses.scheduled);
  });

  test('雷速体育截图3（历史赛果页）：精准提取5场完赛比分、跳过残缺首行并屏蔽右侧球员评分', () async {
    final file = await writeDummyScreenshot('leisu_results.png');
    final ocrResult = _recognized([
      _box('11:59', 50, 20, 90, 26),
      _box('中国U17', 230, 110, 160),
      _box('全部', 45, 310, 90),
      _box('明日之星冠军杯', 180, 310, 240),
      _box('主场', 790, 310, 80),
      _box('客场', 920, 310, 80),
      _box('2026/11', 470, 390, 140),
      // 顶部被截断的残缺场次（仅露出下方客队 新西兰U17）
      _box('2026/11/12', 45, 455, 170),
      _box('新西兰U17', 410, 465, 180),
      _box('1', 690, 465, 30),
      _box('D', 920, 455, 40),
      _box('22:00', 45, 490, 95),
      // 第2场：国际友谊 中国U17 1:2 洪都拉斯U17
      _box('国际友谊', 45, 585, 150),
      _box('中国U17', 410, 585, 160),
      _box('1', 690, 585, 30),
      _box('2026/11/15', 45, 622, 170),
      _box('L', 920, 622, 40),
      _box('洪都拉斯U17', 410, 640, 200),
      _box('2', 690, 640, 30),
      _box('22:00', 45, 658, 95),
      // 第3场：U17世界杯 小组赛 西班牙U17 5:0 中国U17（右侧含球员名江宇涵与评分6.7）
      _box('U17世界杯 小组', 45, 760, 220),
      _box('赛', 45, 792, 34),
      _box('西班牙U17', 410, 780, 180),
      _box('5', 685, 780, 30),
      _box('6.7', 960, 795, 60),
      _box('2026/11/20', 45, 828, 170),
      _box('中国U17', 410, 838, 160),
      _box('0L', 685, 838, 55),
      _box('江宇涵', 810, 840, 100),
      _box('22:00', 45, 862, 95),
      _box('首发全场', 850, 910, 150),
      // 第4场：U17世界杯 小组赛 摩洛哥U17 2:2 中国U17
      _box('U17世界杯 小组', 45, 980, 220),
      _box('赛', 45, 1012, 34),
      _box('摩洛哥U17', 410, 1000, 180),
      _box('2', 685, 1000, 30),
      _box('9.6', 960, 1015, 60),
      _box('2026/11/23', 45, 1048, 170),
      _box('中国U17', 410, 1058, 160),
      _box('2D', 685, 1058, 55),
      _box('赵松源', 810, 1060, 100),
      _box('23:00', 45, 1082, 95),
      _box("首发 76'", 850, 1130, 150),
      // 第5场：U17世界杯 小组赛 中国U17 8:0 斐济U17
      _box('U17世界杯 小组', 45, 1200, 220),
      _box('赛', 45, 1232, 34),
      _box('中国U17', 410, 1220, 160),
      _box('8W', 685, 1220, 60),
      _box('10.0', 950, 1235, 70),
      _box('2026/11/26', 45, 1268, 170),
      _box('斐济U17', 410, 1278, 160),
      _box('0', 685, 1278, 30),
      _box('万项', 815, 1280, 90),
      _box('23:00', 45, 1302, 95),
      _box('首发全场', 850, 1350, 150),
      // 跨月分隔 2026/12
      _box('2026/12', 470, 1410, 140),
      // 第6场：U17世界杯 1/16决赛 塞尔维亚U17 4:2 中国U17
      _box('U17世界杯 1/16', 45, 1490, 230),
      _box('决赛', 45, 1522, 65),
      _box('塞尔维亚U17', 410, 1510, 200),
      _box('4', 685, 1510, 30),
      _box('2026/12/01', 45, 1558, 170),
      _box('中国U17', 410, 1568, 160),
      _box('2L', 685, 1568, 55),
      _box('赵松源', 810, 1570, 100),
      _box('专业', 940, 1580, 70),
      _box('21:30', 45, 1592, 95),
      _box('首发全场', 850, 1640, 150),
    ]);

    final text = await MlKitMatchOcrService(
      recognizer: _StubRecognizer(ocrResult),
    ).recognize(file);
    final parsed = MatchTextParser.parse(
      text,
      referenceDate: DateTime(2026, 12, 17),
    );

    expect(parsed.drafts, hasLength(5));
    expect(parsed.warnings, isEmpty);

    expect(parsed.drafts[0].competition, '国际友谊');
    expect(parsed.drafts[0].participantA, '中国U17');
    expect(parsed.drafts[0].participantB, '洪都拉斯U17');
    expect((parsed.drafts[0].scoreA, parsed.drafts[0].scoreB), (1, 2));
    expect(parsed.drafts[0].status, MatchStatuses.finished);

    expect(parsed.drafts[1].competition, 'U17世界杯');
    expect(parsed.drafts[1].stageOrRound, '小组赛');
    expect(parsed.drafts[1].participantA, '西班牙U17');
    expect(parsed.drafts[1].participantB, '中国U17');
    expect((parsed.drafts[1].scoreA, parsed.drafts[1].scoreB), (5, 0));

    expect(parsed.drafts[2].participantA, '摩洛哥U17');
    expect(parsed.drafts[2].participantB, '中国U17');
    expect((parsed.drafts[2].scoreA, parsed.drafts[2].scoreB), (2, 2));

    expect(parsed.drafts[3].participantA, '中国U17');
    expect(parsed.drafts[3].participantB, '斐济U17');
    expect((parsed.drafts[3].scoreA, parsed.drafts[3].scoreB), (8, 0));

    expect(parsed.drafts[4].competition, 'U17世界杯');
    expect(parsed.drafts[4].stageOrRound, '1/16决赛');
    expect(parsed.drafts[4].participantA, '塞尔维亚U17');
    expect(parsed.drafts[4].participantB, '中国U17');
    expect((parsed.drafts[4].scoreA, parsed.drafts[4].scoreB), (4, 2));
    expect(parsed.drafts[4].matchDate, DateTime(2026, 12, 1));
  });

  testWidgets(
    'match schedule page dark-mode visual polish, actionable empty state, active search bar, and preview finished score edit',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(340, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final database = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(database.close);
      final repository = MatchRepository(database);

      // 1. 空状态展示引导 CTA
      await tester.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(database)],
          child: MaterialApp(
            theme: LifeHubTheme.dark(),
            home: const MatchSchedulePage(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('还没有比赛记录'), findsOneWidget);
      expect(find.text('添加或导入比赛'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // 2. 写入一条已完赛记录并验证档案搜索与窄屏战绩看板不溢出
      await repository.create(
        MatchDraft(
          sportType: '足球',
          competition: 'U17世界杯',
          stageOrRound: '小组赛',
          participantA: '中国U17',
          participantB: '斐济U17',
          matchDate: DateTime(2026, 11, 26),
          scoreA: 8,
          scoreB: 0,
          status: MatchStatuses.finished,
        ),
      );
      final container = ProviderScope.containerOf(
        tester.element(find.byType(MatchSchedulePage)),
      );
      container.read(refreshProvider.notifier).state++;
      await tester.pumpAndSettle();

      await tester.tap(find.text('赛事档案'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('搜索比赛'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '中国U17');
      await tester.tap(find.widgetWithText(FilledButton, '搜索'));
      await tester.pumpAndSettle();

      expect(find.text('搜索：中国U17'), findsOneWidget);
      expect(find.textContaining('胜率 100.0%'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // 3. 导入预览页对已完赛带比分草稿展示比分并支持编辑比分字段
      final preview = await MatchImportService().previewDraftsWithRepository(
        [
          MatchDraft(
            sportType: '足球',
            competition: 'U17世界杯',
            stageOrRound: '1/16决赛',
            participantA: '塞尔维亚U17',
            participantB: '中国U17',
            matchDate: DateTime(2026, 12, 1),
            startAt: DateTime.utc(2026, 12, 1, 13, 30),
            timezoneId: 'Asia/Shanghai',
            scoreA: 4,
            scoreB: 2,
            status: MatchStatuses.finished,
          ),
        ],
        const [],
        repository,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(database)],
          child: MaterialApp(
            theme: LifeHubTheme.dark(),
            home: MatchImportPreviewPage(preview: preview),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('塞尔维亚U17 4 : 2 中国U17'), findsOneWidget);
      expect(find.text('已完赛'), findsOneWidget);
      await tester.tap(find.text('编辑'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextField, '比分 A'), findsOneWidget);
      expect(find.widgetWithText(TextField, '比分 B'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
