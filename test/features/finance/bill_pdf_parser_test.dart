import 'dart:io';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:lifehub/features/finance/application/bill_csv_parser.dart';
import 'package:lifehub/features/finance/application/pdf_bill_parser.dart';
import 'package:lifehub/features/finance/domain/finance_models.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';

void main() {
  group('PdfBillParser unit tests', () {
    test('identifies PDF signature', () {
      expect(PdfBillParser.isPdf([0x25, 0x50, 0x44, 0x46]), isTrue);
      expect(PdfBillParser.isPdf([0x50, 0x4B, 0x03, 0x04]), isFalse);
      expect(PdfBillParser.isPdf([]), isFalse);
    });

    test('parses CMB text and treats 李小辉 as transfer', () {
      const mockText = '''
招商银行交易流水
Transaction Statement of China Merchants Bank
户  名：
李小辉
账号：5342********1612
记账日期 货币 交易金额 联机余额 交易摘要 对手信息
2026-07-03
CNY
102.00
102.00
网联收款
李小辉
2026-07-03
CNY
-100.00
1.98
享定存开户起息
李小辉
2026-07-20
CNY
-15.18
470.82
快捷支付
上海拉扎斯信息科技有限公司
2026-07-20
CNY
0.85
471.67
一网通支付鼓励金
其它应收款-零售客户移动支付
2026-07-23
CNY
-50.00
394.47
快捷支付
昆明理工大学
2026-09-21
CNY
0.03
109.81
账户结息
应付利息
''';

      final items = PdfBillParser.parseText(mockText);
      expect(items.length, 6);

      // 1. 李小辉收款 -> TRANSFER
      final item1 = items[0];
      expect(item1.direction, FinanceDirection.transfer);
      expect(item1.category, 'TRANSFER');
      expect(item1.amountMinor, 10200);
      expect(item1.counterparty, '李小辉');
      expect(item1.subCategory, '账户转入');

      // 2. 李小辉享定存 -> TRANSFER
      final item2 = items[1];
      expect(item2.direction, FinanceDirection.transfer);
      expect(item2.category, 'TRANSFER');
      expect(item2.amountMinor, 10000);
      expect(item2.counterparty, '李小辉');
      expect(item2.subCategory, '定存理财');

      // 3. 拉扎斯 -> 支出 / 餐饮
      final item3 = items[2];
      expect(item3.direction, FinanceDirection.expense);
      expect(item3.category, 'FOOD');
      expect(item3.amountMinor, 1518);
      expect(item3.counterparty, '上海拉扎斯信息科技有限公司');

      // 4. 鼓励金 -> 收入
      final item4 = items[3];
      expect(item4.direction, FinanceDirection.income);
      expect(item4.category, 'SIDE_INCOME');
      expect(item4.amountMinor, 85);

      // 5. 昆明理工大学 -> 支出 / 教育
      final item5 = items[4];
      expect(item5.direction, FinanceDirection.expense);
      expect(item5.category, 'EDUCATION');
      expect(item5.amountMinor, 5000);

      // 6. 账户结息 -> 收入 / 理财利息
      final item6 = items[5];
      expect(item6.direction, FinanceDirection.income);
      expect(item6.category, 'INVESTMENT_INCOME');
      expect(item6.amountMinor, 3);
    });

    test('extracts synthetic bank statement transactions from PDF bytes', () {
      final document = PdfDocument();
      addTearDown(document.dispose);
      final page = document.pages.add();
      final font = PdfStandardFont(PdfFontFamily.helvetica, 12);
      const lines = [
        'China Merchants Bank',
        '2026-09-15',
        'CNY',
        '-12.34',
        '87.66',
        'Debit',
        'Sample store',
        '2026-09-16',
        'CNY',
        '0.03',
        '87.69',
        'Interest',
        'Sample bank',
      ];
      for (var i = 0; i < lines.length; i++) {
        page.graphics.drawString(
          lines[i],
          font,
          bounds: Rect.fromLTWH(0, i * 18, 300, 16),
        );
      }
      final items = BillCsvParser.parseBytes(
        document.saveSync(),
        fileName: 'synthetic_statement.pdf',
      );
      expect(items, hasLength(2));
      expect(items.map((item) => item.sourceType),
          everyElement(BillSourceType.bank));
      expect(items.first.transactionTime, DateTime(2026, 9, 15));
      expect(items.first.direction, FinanceDirection.expense);
      expect(items.first.amountMinor, 1234);
      expect(items.first.counterparty, 'Sample store');
      expect(items.last.direction, FinanceDirection.income);
      expect(items.last.amountMinor, 3);
      expect(items.last.counterparty, 'Sample bank');
    });

    final path = Platform.environment['LIFEHUB_TEST_BANK_PDF'];
    final sample = path == null || path.isEmpty ? null : File(path);
    test(
      'parses an optional de-identified bank PDF',
      () async {
        final bytes = await sample!.readAsBytes();
        final items = BillCsvParser.parseBytes(bytes, fileName: 'statement.pdf');
        expect(items, isNotEmpty);
        expect(items.map((item) => item.sourceType),
            everyElement(BillSourceType.bank));
      },
      skip: sample?.existsSync() == true
          ? false
          : 'Set LIFEHUB_TEST_BANK_PDF to an existing de-identified fixture.',
    );
  });
}
