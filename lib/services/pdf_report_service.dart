import 'dart:typed_data';

import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Builds Arabic PDF reports for sharing and printing.
/// Arabic font data is obtained through PdfGoogleFonts and cached in memory
/// for the current app session. A network connection may be needed to fetch it.
class PdfReportService {
  PdfReportService._();
  static final PdfReportService instance = PdfReportService._();

  static Future<pw.Font>? _regularFontFuture;
  static Future<pw.Font>? _boldFontFuture;

  static const PdfColor _green = PdfColor(0.204, 0.463, 0.361);
  static const PdfColor _greenSoft = PdfColor(0.918, 0.953, 0.929);
  static const PdfColor _ink = PdfColor(0.141, 0.200, 0.169);
  static const PdfColor _muted = PdfColor(0.40, 0.45, 0.42);
  static const PdfColor _line = PdfColor(0.87, 0.90, 0.88);
  static const PdfColor _zebra = PdfColor(0.97, 0.98, 0.97);

  Future<pw.Font> _regularFont() async {
    try {
      return await (_regularFontFuture ??= PdfGoogleFonts.amiriRegular());
    } catch (_) {
      _regularFontFuture = null;
      rethrow;
    }
  }

  Future<pw.Font> _boldFont() async {
    try {
      return await (_boldFontFuture ??= PdfGoogleFonts.amiriBold());
    } catch (_) {
      _boldFontFuture = null;
      rethrow;
    }
  }

  Future<Map<String, String>> _profile() async {
    final prefs = await SharedPreferences.getInstance();
    return {
      'name': prefs.getString('store_name') ?? 'بن ثابت',
      'phone': prefs.getString('store_phone') ?? '',
      'address': prefs.getString('store_address') ?? '',
      'activity': prefs.getString('store_activity') ?? '',
    };
  }

  pw.PageTheme _pageTheme(pw.ThemeData theme) => pw.PageTheme(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.fromLTRB(30, 32, 30, 34),
        theme: theme,
        textDirection: pw.TextDirection.rtl,
      );

  pw.Widget _header(Map<String, String> profile) => pw.Directionality(
        textDirection: pw.TextDirection.rtl,
        child: pw.Container(
          padding: const pw.EdgeInsets.only(bottom: 9),
          decoration: const pw.BoxDecoration(
            border: pw.Border(
              bottom: pw.BorderSide(color: _green, width: 1.5),
            ),
          ),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            crossAxisAlignment: pw.CrossAxisAlignment.center,
            children: [
              pw.Expanded(
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(
                      profile['name'] ?? 'بن ثابت',
                      style: pw.TextStyle(
                        fontSize: 18,
                        fontWeight: pw.FontWeight.bold,
                        color: _green,
                      ),
                    ),
                    if ((profile['activity'] ?? '').isNotEmpty)
                      pw.Text(
                        profile['activity']!,
                        style: const pw.TextStyle(
                          fontSize: 8,
                          color: _muted,
                        ),
                        maxLines: 2,
                      ),
                  ],
                ),
              ),
              pw.SizedBox(width: 12),
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.end,
                children: [
                  if ((profile['phone'] ?? '').isNotEmpty)
                    pw.Text(
                      'هاتف: ${profile['phone']}',
                      style: const pw.TextStyle(
                        fontSize: 8,
                        color: _muted,
                      ),
                    ),
                  if ((profile['address'] ?? '').isNotEmpty)
                    pw.Text(
                      profile['address']!,
                      style: const pw.TextStyle(
                        fontSize: 8,
                        color: _muted,
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      );

  pw.Widget _footer(pw.Context context) => pw.Directionality(
        textDirection: pw.TextDirection.rtl,
        child: pw.Container(
          padding: const pw.EdgeInsets.only(top: 7),
          decoration: const pw.BoxDecoration(
            border: pw.Border(
              top: pw.BorderSide(color: _line, width: .6),
            ),
          ),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text(
                'بن ثابت • تقرير صادر من التطبيق',
                style: const pw.TextStyle(fontSize: 8, color: _muted),
              ),
              pw.Text(
                'صفحة ${context.pageNumber} من ${context.pagesCount}',
                style: const pw.TextStyle(fontSize: 8, color: _muted),
              ),
            ],
          ),
        ),
      );

  pw.Widget _title(String title, {String? subtitle}) => pw.Directionality(
        textDirection: pw.TextDirection.rtl,
        child: pw.Container(
          margin: const pw.EdgeInsets.only(top: 14, bottom: 10),
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(
                title,
                style: pw.TextStyle(
                  fontSize: 16,
                  fontWeight: pw.FontWeight.bold,
                  color: _ink,
                ),
              ),
              if (subtitle != null && subtitle.isNotEmpty) ...[
                pw.SizedBox(height: 3),
                pw.Text(
                  subtitle,
                  style: const pw.TextStyle(fontSize: 8, color: _muted),
                ),
              ],
            ],
          ),
        ),
      );

  pw.Widget _infoCard(List<(String, String)> entries) => pw.Directionality(
        textDirection: pw.TextDirection.rtl,
        child: pw.Container(
          width: double.infinity,
          padding: const pw.EdgeInsets.all(10),
          decoration: pw.BoxDecoration(
            color: _greenSoft,
            borderRadius: pw.BorderRadius.circular(7),
            border: pw.Border.all(color: _line, width: .5),
          ),
          child: pw.Column(
            children: entries
                .map(
                  (entry) => pw.Padding(
                    padding: const pw.EdgeInsets.symmetric(vertical: 3),
                    child: pw.Row(
                      children: [
                        pw.Expanded(
                          child: pw.Text(
                            entry.$1,
                            style: const pw.TextStyle(
                              fontSize: 8,
                              color: _muted,
                            ),
                          ),
                        ),
                        pw.SizedBox(width: 10),
                        pw.Expanded(
                          child: pw.Text(
                            entry.$2,
                            textAlign: pw.TextAlign.left,
                            style: pw.TextStyle(
                              fontSize: 9,
                              fontWeight: pw.FontWeight.bold,
                              color: _ink,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                )
                .toList(),
          ),
        ),
      );

  pw.Widget _table(List<List<String>> rows, {List<double>? widths}) =>
      pw.Table(
        border: pw.TableBorder.all(color: _line, width: .45),
        columnWidths: widths == null
            ? null
            : {
                for (var i = 0; i < widths.length; i++)
                  i: pw.FlexColumnWidth(widths[i]),
              },
        children: [
          if (rows.isNotEmpty)
            pw.TableRow(
              decoration: const pw.BoxDecoration(color: _green),
              children:
                  rows.first.map((cell) => _tableCell(cell, header: true)).toList(),
            ),
          ...rows.skip(1).toList().asMap().entries.map(
                (entry) => pw.TableRow(
                  decoration: pw.BoxDecoration(
                    color: entry.key.isEven ? PdfColors.white : _zebra,
                  ),
                  children: entry.value.map((cell) => _tableCell(cell)).toList(),
                ),
              ),
        ],
      );

  pw.Widget _tableCell(String value, {bool header = false}) => pw.Container(
        padding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 6),
        alignment: pw.Alignment.centerRight,
        child: pw.Text(
          value,
          style: pw.TextStyle(
            fontSize: header ? 8 : 7.5,
            fontWeight: header ? pw.FontWeight.bold : pw.FontWeight.normal,
            color: header ? PdfColors.white : _ink,
          ),
        ),
      );

  String _money(Object? value, String currency) {
    final minor = value is num ? value.toInt() : 0;
    final absolute = minor.abs();
    final whole = NumberFormat('#,##0', 'en_US').format(absolute ~/ 100);
    final fraction = (absolute % 100).toString().padLeft(2, '0');
    final symbol = currency == 'SAR' ? 'ر.س' : 'ر.ي';
    return '${minor < 0 ? '−' : ''}$whole.$fraction $symbol';
  }

  String _date(Object? value) {
    final parsed = value is String ? DateTime.tryParse(value)?.toLocal() : null;
    return parsed == null ? '—' : DateFormat('yyyy-MM-dd').format(parsed);
  }

  String _partyTypeLabel(Object? type, Object? kind) {
    if (type == 'charge') {
      return kind == 'supplier' ? 'مستحق للمورد' : 'دين على العميل';
    }
    if (type == 'payment') {
      return kind == 'supplier' ? 'سداد للمورد' : 'دفعة مستلمة';
    }
    if (type == 'expense') return 'مصروف';
    if (type == 'income') return 'إيراد';
    return 'عملية';
  }

  String _currencyLabel(String value) => switch (value) {
        'SAR' => 'ريال سعودي',
        'YER' => 'ريال يمني',
        _ => 'كل العملات',
      };

  String _safeFilePart(String value) => value
      .replaceAll(RegExp(r'[^A-Za-z0-9_-]+'), '_')
      .replaceAll(RegExp(r'_+'), '_')
      .replaceAll(RegExp(r'^_|_$'), '');

  Future<void> _share(Uint8List bytes, String filename, String subject) async {
    await Printing.sharePdf(
      bytes: bytes,
      filename: filename,
      subject: subject,
    );
  }

  Future<void> sharePartyStatement({
    required Map<String, Object?> party,
    required Map<String, int> balances,
    required List<Map<String, Object?>> transactions,
  }) async {
    final profile = await _profile();
    final regular = await _regularFont();
    final bold = await _boldFont();
    final theme = pw.ThemeData.withFont(base: regular, bold: bold);
    final customer = party['kind'] == 'customer';
    final partyKind = customer ? 'customer' : 'supplier';
    final title = customer ? 'كشف حساب عميل' : 'كشف حساب مورد';
    final rows = transactions.take(1000).toList();
    final tableRows = <List<String>>[
      ['التاريخ', 'البيان', 'نوع العملية', 'المبلغ'],
      ...rows.map(
        (row) => [
          _date(row['occurred_at']),
          ((row['note'] as String?) ?? '').trim().isEmpty
              ? '—'
              : (row['note'] as String).trim(),
          _partyTypeLabel(row['type'], partyKind),
          _money(row['amount_minor'], row['currency'] as String? ?? 'YER'),
        ],
      ),
    ];

    final doc = pw.Document(
      title: title,
      author: profile['name'] ?? 'بن ثابت',
      creator: 'بن ثابت',
    );
    doc.addPage(
      pw.MultiPage(
        maxPages: 100,
        pageTheme: _pageTheme(theme),
        header: (_) => _header(profile),
        footer: _footer,
        build: (_) => [
          _title(
            title,
            subtitle:
                'تاريخ إصدار الكشف: ${DateFormat('yyyy-MM-dd').format(DateTime.now())}',
          ),
          _infoCard([
            ('اسم الحساب', (party['name'] ?? '').toString()),
            ('رقم الحساب', (party['account_no'] ?? '').toString()),
            ('نوع الحساب', customer ? 'عميل' : 'مورد'),
            if (((party['phone'] ?? '') as String).isNotEmpty)
              ('رقم الهاتف', (party['phone'] ?? '').toString()),
            if (((party['address'] ?? '') as String).isNotEmpty)
              ('العنوان', (party['address'] ?? '').toString()),
            ('الرصيد بالريال السعودي', _money(balances['SAR'] ?? 0, 'SAR')),
            ('الرصيد بالريال اليمني', _money(balances['YER'] ?? 0, 'YER')),
          ]),
          pw.SizedBox(height: 12),
          pw.Text(
            'تفاصيل الحركات (${transactions.length})',
            style: pw.TextStyle(
              fontSize: 11,
              fontWeight: pw.FontWeight.bold,
              color: _green,
            ),
          ),
          pw.SizedBox(height: 6),
          if (transactions.isEmpty)
            pw.Container(
              padding: const pw.EdgeInsets.all(12),
              child: pw.Text(
                'لا توجد حركات مسجلة لهذا الحساب',
                style: const pw.TextStyle(fontSize: 9, color: _muted),
              ),
            )
          else
            _table(tableRows, widths: [1.05, 2.5, 1.35, 1.3]),
          if (transactions.length > rows.length)
            pw.Padding(
              padding: const pw.EdgeInsets.only(top: 6),
              child: pw.Text(
                'تم تضمين أحدث ${rows.length} حركة فقط من أصل ${transactions.length}.',
                style: const pw.TextStyle(fontSize: 8, color: _muted),
              ),
            ),
        ],
      ),
    );

    final bytes = await doc.save();
    final accountNo =
        _safeFilePart((party['account_no'] ?? 'account').toString());
    final date = DateFormat('yyyyMMdd_HHmm').format(DateTime.now());
    await _share(
      bytes,
      'bin_thabit_statement_${accountNo}_$date.pdf',
      '$title - ${party['name']}',
    );
  }

  Future<void> shareTransactionsReport({
    required List<Map<String, Object?>> transactions,
    required String currency,
    DateTime? from,
    DateTime? to,
    String search = '',
  }) async {
    final profile = await _profile();
    final regular = await _regularFont();
    final bold = await _boldFont();
    final theme = pw.ThemeData.withFont(base: regular, bold: bold);
    final rows = transactions.take(1000).toList();
    final period = from == null && to == null
        ? 'كل الفترات'
        : '${from == null ? 'البداية' : DateFormat('yyyy-MM-dd').format(from)} — ${to == null ? 'حتى الآن' : DateFormat('yyyy-MM-dd').format(to)}';
    final totals = <String, Map<String, int>>{
      for (final type in ['charge', 'payment', 'expense', 'income'])
        type: {'SAR': 0, 'YER': 0},
    };
    for (final row in rows) {
      final type = row['type'] as String?;
      final curr = row['currency'] as String?;

      // Ignore rows with an unknown operation type or currency.
      if (type == null || curr == null || (curr != 'SAR' && curr != 'YER')) {
        continue;
      }

      final typeTotals = totals[type];
      if (typeTotals == null) {
        continue;
      }

      typeTotals[curr] =
          (typeTotals[curr] ?? 0) + ((row['amount_minor'] as num?)?.toInt() ?? 0);
    }
    final types = <String, String>{
      'charge': 'ديون / مستحقات',
      'payment': 'دفعات / سداد',
      'expense': 'مصروفات',
      'income': 'إيرادات',
    };
    final summaryRows = <List<String>>[
      ['نوع العملية', 'ريال سعودي', 'ريال يمني'],
      ...types.entries.map(
        (entry) => [
          entry.value,
          _money(totals[entry.key]!['SAR'], 'SAR'),
          _money(totals[entry.key]!['YER'], 'YER'),
        ],
      ),
    ];
    final detailRows = <List<String>>[
      ['التاريخ', 'الحساب / البيان', 'النوع', 'المبلغ'],
      ...rows.map(
        (row) => [
          _date(row['occurred_at']),
          [
            if ((row['party_name'] as String?)?.trim().isNotEmpty == true)
              '${row['party_name']}${row['account_no'] == null ? '' : ' • ${row['account_no']}'}',
            if ((row['note'] as String?)?.trim().isNotEmpty == true)
              (row['note'] as String).trim(),
            if ((row['party_name'] as String?)?.trim().isNotEmpty != true &&
                (row['note'] as String?)?.trim().isNotEmpty != true)
              'عملية عامة',
          ].join('\n'),
          _partyTypeLabel(row['type'], row['party_kind']),
          _money(row['amount_minor'], row['currency'] as String? ?? 'YER'),
        ],
      ),
    ];

    final doc = pw.Document(
      title: 'تقرير العمليات المالية',
      author: profile['name'] ?? 'بن ثابت',
      creator: 'بن ثابت',
    );
    doc.addPage(
      pw.MultiPage(
        maxPages: 100,
        pageTheme: _pageTheme(theme),
        header: (_) => _header(profile),
        footer: _footer,
        build: (_) => [
          _title(
            'تقرير العمليات المالية',
            subtitle: 'الفترة: $period • العملة: ${_currencyLabel(currency)}',
          ),
          if (search.trim().isNotEmpty)
            _infoCard([('عبارة البحث', search.trim())]),
          pw.Text(
            'ملخص العمليات (${transactions.length})',
            style: pw.TextStyle(
              fontSize: 11,
              fontWeight: pw.FontWeight.bold,
              color: _green,
            ),
          ),
          pw.SizedBox(height: 6),
          _table(summaryRows, widths: [1.4, 1.3, 1.3]),
          pw.SizedBox(height: 14),
          pw.Text(
            'تفاصيل العمليات',
            style: pw.TextStyle(
              fontSize: 11,
              fontWeight: pw.FontWeight.bold,
              color: _green,
            ),
          ),
          pw.SizedBox(height: 6),
          _table(detailRows, widths: [1.05, 2.5, 1.35, 1.3]),
          if (transactions.length > rows.length)
            pw.Padding(
              padding: const pw.EdgeInsets.only(top: 6),
              child: pw.Text(
                'تم تضمين أحدث ${rows.length} حركة فقط من أصل ${transactions.length}.',
                style: const pw.TextStyle(fontSize: 8, color: _muted),
              ),
            ),
          pw.SizedBox(height: 10),
          pw.Text(
            'ملاحظة: لا يتم دمج الريال السعودي والريال اليمني في إجمالي واحد.',
            style: const pw.TextStyle(fontSize: 8, color: _muted),
          ),
        ],
      ),
    );

    final bytes = await doc.save();
    final date = DateFormat('yyyyMMdd_HHmm').format(DateTime.now());
    await _share(
      bytes,
      'bin_thabit_report_$date.pdf',
      'تقرير العمليات المالية - بن ثابت',
    );
  }
}
