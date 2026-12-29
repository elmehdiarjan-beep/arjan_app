import 'dart:io';
import 'package:excel/excel.dart' hide Border;
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import '../services/student_mobility_store.dart';

/// مجلد "حركية التلاميذ" المتكامل
/// مستوحى من الواجهات المرفقة مع الحفاظ الكامل على هوية منظومة Arjan.
class StudentMobilityPage extends StatefulWidget {
  final String schoolCode;
  final String schoolName;
  final String regionInfo;
  final String academy;

  const StudentMobilityPage({
    super.key,
    required this.schoolCode,
    required this.schoolName,
    required this.regionInfo,
    required this.academy,
  });

  @override
  State<StudentMobilityPage> createState() => _StudentMobilityPageState();
}

class _StudentMobilityPageState extends State<StudentMobilityPage>
    with SingleTickerProviderStateMixin {
  late TabController _tabCtrl;
  String _searchIncoming = '';
  String _searchOutgoing = '';
  String _filterIncSchool = 'الكل';
  String _filterOutSchool = 'الكل';
  String _selectedReqSchool = '';
  String _selectedSendSchool = '';
  final _refNumCtrl = TextEditingController();
  final _reqDateCtrl = TextEditingController(
    text: DateFormat('yyyy-MM-dd').format(DateTime.now()),
  );
  bool _isBusy = false;

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 6, vsync: this);
    StudentMobilityStore.load(widget.schoolCode).then((_) {
      if ((StudentMobilityStore.headerSettings['school_name'] ?? '').toString().isEmpty) {
        StudentMobilityStore.headerSettings['school_name'] = widget.schoolName;
      }
      if ((StudentMobilityStore.headerSettings['directorate'] ?? '').toString().isEmpty) {
        StudentMobilityStore.headerSettings['directorate'] = widget.regionInfo;
      }
      if ((StudentMobilityStore.headerSettings['academy'] ?? '').toString().isEmpty) {
        StudentMobilityStore.headerSettings['academy'] = widget.academy;
      }
      if (mounted) {
        setState(() {
          final incSchools = _uniqueSchools(StudentMobilityStore.incomingStudents);
          final outSchools = _uniqueSchools(StudentMobilityStore.outgoingStudents);
          if (incSchools.isNotEmpty) _selectedReqSchool = incSchools.first;
          if (outSchools.isNotEmpty) _selectedSendSchool = outSchools.first;
        });
      }
    });
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    _refNumCtrl.dispose();
    _reqDateCtrl.dispose();
    super.dispose();
  }

  List<String> _uniqueSchools(List<Map<String, dynamic>> list) {
    final s = list
        .map((e) => (e['partner_school'] ?? '').toString().trim())
        .where((e) => e.isNotEmpty)
        .toSet()
        .toList()
      ..sort();
    return s;
  }

  Future<void> _importFiles(bool? forceIncoming) async {
    setState(() => _isBusy = true);
    try {
      final res = await StudentMobilityStore.importMassarFiles(
        schoolCode: widget.schoolCode,
        forceIncoming: forceIncoming,
      );
      if (!res.cancelled && mounted) {
        final incSchools = _uniqueSchools(StudentMobilityStore.incomingStudents);
        final outSchools = _uniqueSchools(StudentMobilityStore.outgoingStudents);
        if (_selectedReqSchool.isEmpty && incSchools.isNotEmpty) _selectedReqSchool = incSchools.first;
        if (_selectedSendSchool.isEmpty && outSchools.isNotEmpty) _selectedSendSchool = outSchools.first;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('✅ تم الاستيراد: ${res.incomingAdded} وافد | ${res.outgoingAdded} مغادر'),
            backgroundColor: Colors.green,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('❌ خطأ أثناء الاستيراد: $e'), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  void _showAddManualDialog(bool isIncoming) {
    final codeCtrl = TextEditingController();
    final lastCtrl = TextEditingController();
    final firstCtrl = TextEditingController();
    final levelCtrl = TextEditingController();
    final schoolCtrl = TextEditingController();
    final dirCtrl = TextEditingController();
    final dateCtrl = TextEditingController(text: DateFormat('dd-MM-yyyy').format(DateTime.now()));

    showDialog(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: const Color(0xFF1F2937),
          title: Text(
            isIncoming ? '➕ إضافة تلميذ وافد' : '➕ إضافة تلميذ مغادر',
            style: const TextStyle(color: Color(0xFFFDE047), fontSize: 15, fontWeight: FontWeight.bold),
          ),
          content: SizedBox(
            width: 380,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _field(codeCtrl, 'رقم مسار (مثال: K171009172)'),
                  _field(lastCtrl, 'النسب'),
                  _field(firstCtrl, 'الاسم'),
                  _field(levelCtrl, 'المستوى الدراسي'),
                  _field(schoolCtrl, isIncoming ? 'المؤسسة الأصلية' : 'مؤسسة الاستقبال'),
                  _field(dirCtrl, 'المديرية الإقليمية'),
                  _field(dateCtrl, 'تاريخ التحويل'),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء', style: TextStyle(color: Colors.grey))),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF15803D)),
              onPressed: () async {
                final rec = {
                  'code': codeCtrl.text.trim().toUpperCase(),
                  'last_name': lastCtrl.text.trim(),
                  'first_name': firstCtrl.text.trim(),
                  'full_name': '${lastCtrl.text.trim()} ${firstCtrl.text.trim()}'.trim(),
                  'level': levelCtrl.text.trim(),
                  'partner_school': schoolCtrl.text.trim(),
                  'partner_directorate': dirCtrl.text.trim(),
                  'partner_academy': '',
                  'transfer_date': dateCtrl.text.trim(),
                  'transfer_type': 'تحويل فردي',
                  'status': isIncoming ? 'في انتظار طلب الملف' : 'لم يُطلب بعد',
                  'updated_at': DateTime.now().toIso8601String(),
                };
                if ((rec['code'] as String).isEmpty || (rec['full_name'] as String).isEmpty) return;
                setState(() {
                  if (isIncoming) {
                    StudentMobilityStore.incomingStudents.add(rec);
                  } else {
                    StudentMobilityStore.outgoingStudents.add(rec);
                  }
                });
                await StudentMobilityStore.save(widget.schoolCode);
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: const Text('حفظ وإضافة', style: TextStyle(color: Colors.white)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _field(TextEditingController ctrl, String label) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: TextField(
        controller: ctrl,
        style: const TextStyle(color: Colors.white, fontSize: 12.5),
        decoration: InputDecoration(
          labelText: label,
          filled: true,
          fillColor: const Color(0xFF111827),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
          isDense: true,
        ),
      ),
    );
  }

  Future<void> _printUnifiedLetters({
    required bool isRequest, // true = طلب ملف مدرسي, false = ورقة إرسال ملف مدرسي
    required List<String> schools,
  }) async {
    final source = isRequest
        ? StudentMobilityStore.incomingStudents
        : StudentMobilityStore.outgoingStudents;
    final targetSchools = schools.where((s) => s.trim().isNotEmpty).toList();
    if (targetSchools.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('⚠️ لا توجد مؤسسات للطباعة'), backgroundColor: Colors.orange),
      );
      return;
    }

    setState(() => _isBusy = true);
    try {
      final fontData = await rootBundle.load('assets/fonts/Amiri-Regular.ttf');
      final boldData = await rootBundle.load('assets/fonts/Amiri-Bold.ttf');
      final ttf = pw.Font.ttf(fontData);
      final ttfBold = pw.Font.ttf(boldData);

      final doc = pw.Document();
      final cfg = StudentMobilityStore.headerSettings;
      final schoolName = (cfg['school_name'] ?? widget.schoolName).toString();
      final directorate = (cfg['directorate'] ?? widget.regionInfo).toString();
      final academy = (cfg['academy'] ?? widget.academy).toString();
      final dateFont = (cfg['date_font_size'] as num?)?.toDouble() ?? 12.5;
      final bodyFont = (cfg['body_font_size'] as num?)?.toDouble() ?? 12.0;
      final tableFont = (cfg['table_font_size'] as num?)?.toDouble() ?? 10.5;
      final refNum = _refNumCtrl.text.trim().isEmpty ? '...............' : _refNumCtrl.text.trim();
      final letterDate = _reqDateCtrl.text.trim();

      for (final partner in targetSchools) {
        final studs = source
            .where((s) => (s['partner_school'] ?? '').toString().trim() == partner)
            .toList();
        if (studs.isEmpty) continue;
        final partnerDir = (studs.first['partner_directorate'] ?? '').toString();

        doc.addPage(
          pw.Page(
            pageFormat: PdfPageFormat.a4,
            margin: const pw.EdgeInsets.fromLTRB(32, 28, 32, 48),
            textDirection: pw.TextDirection.rtl,
            theme: pw.ThemeData.withFont(base: ttf, bold: ttfBold),
            build: (ctx) => pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.stretch,
              children: [
                pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text(academy, style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold)),
                        pw.Text('المديرية الإقليمية: $directorate', style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold)),
                        pw.Text(schoolName, style: pw.TextStyle(fontSize: 10.5, fontWeight: pw.FontWeight.bold)),
                      ],
                    ),
                    pw.Text('بتاريخ: $letterDate', style: pw.TextStyle(fontSize: dateFont, fontWeight: pw.FontWeight.bold)),
                  ],
                ),
                pw.Divider(thickness: 1.2),
                pw.SizedBox(height: 8),
                pw.Center(
                  child: pw.Text(
                    isRequest ? 'إلى السيد(ة) مدير(ة) المؤسسة: $partner' : 'ورقة إرسال ملف مدرسي إلى: $partner',
                    style: pw.TextStyle(fontSize: 13.5, fontWeight: pw.FontWeight.bold),
                  ),
                ),
                if (partnerDir.isNotEmpty)
                  pw.Center(child: pw.Text('المديرية الإقليمية: $partnerDir', style: const pw.TextStyle(fontSize: 11))),
                pw.SizedBox(height: 8),
                pw.Text('رقم الإرسال: $refNum', style: pw.TextStyle(fontSize: bodyFont, fontWeight: pw.FontWeight.bold)),
                pw.Text(
                  'الموضوع: ${isRequest ? "طلب ملفات مدرسية موحد" : "إرسال ملفات مدرسية"}',
                  style: pw.TextStyle(fontSize: bodyFont + 0.5, fontWeight: pw.FontWeight.bold, decoration: pw.TextDecoration.underline),
                ),
                pw.SizedBox(height: 10),
                pw.Center(
                  child: pw.Text('سلام تام بوجود مولانا الإمام دام له النصر والتأييد',
                      style: pw.TextStyle(fontSize: bodyFont, fontWeight: pw.FontWeight.bold)),
                ),
                pw.SizedBox(height: 8),
                pw.Text(
                  isRequest
                      ? 'تحية طيبة وبعد، يشرفني أن أطلب منكم موافاتنا بالملفات المدرسية الخاصة بالتلاميذ الوافدين على مؤسستنا والواردة أسماؤهم في الجدول أسفله:'
                      : 'تحية طيبة وبعد، يشرفني أن أبعث إليكم صحبة هذه الورقة الملفات المدرسية الخاصة بالتلاميذ المنتقلين إلى مؤسستكم والواردة أسماؤهم أسفله:',
                  style: pw.TextStyle(fontSize: bodyFont),
                ),
                pw.SizedBox(height: 10),
                pw.TableHelper.fromTextArray(
                  headerStyle: pw.TextStyle(fontSize: tableFont, fontWeight: pw.FontWeight.bold),
                  cellStyle: pw.TextStyle(fontSize: tableFont),
                  headerDecoration: const pw.BoxDecoration(color: PdfColors.grey300),
                  headers: ['ملاحظات', 'تاريخ التحويل', 'المستوى الدراسي', 'الاسم الكامل', 'رقم مسار', 'ر.ت'],
                  data: List.generate(studs.length, (i) {
                    final s = studs[i];
                    return [
                      '${s['notes'] ?? ''}',
                      '${s['transfer_date'] ?? ''}',
                      '${s['level'] ?? ''}',
                      '${s['full_name'] ?? ''}',
                      '${s['code'] ?? ''}',
                      '${i + 1}',
                    ];
                  }),
                ),
                pw.SizedBox(height: 16),
                pw.Text('وتقبلوا فائق عبارات التقدير والاحترام، والسلام.', style: pw.TextStyle(fontSize: bodyFont)),
                pw.Spacer(),
                pw.Padding(
                  padding: const pw.EdgeInsets.only(bottom: 24),
                  child: pw.Row(
                    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                    children: [
                      pw.Text('الحارس العام للخارجية', style: pw.TextStyle(fontSize: bodyFont, fontWeight: pw.FontWeight.bold)),
                      pw.Text('رئيس المؤسسة', style: pw.TextStyle(fontSize: bodyFont, fontWeight: pw.FontWeight.bold)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );

        StudentMobilityStore.correspondenceLog.insert(0, {
          'type': isRequest ? 'صادر (طلب ملف)' : 'صادر (إرسال ملف)',
          'partner_school': partner,
          'ref': refNum,
          'date': letterDate,
          'count': studs.length,
        });
      }

      await StudentMobilityStore.save(widget.schoolCode);
      await Printing.layoutPdf(onLayout: (format) async => doc.save());
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('❌ تعذر توليد الوثائق: $e'), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _exportRegistryExcel() async {
    final excel = Excel.createExcel();
    final incSheet = excel['الوافدون'];
    excel.delete('Sheet1');
    incSheet.appendRow([TextCellValue('رقم مسار'), TextCellValue('الاسم الكامل'), TextCellValue('المستوى'), TextCellValue('المؤسسة الأصلية'), TextCellValue('تاريخ التحويل'), TextCellValue('الحالة')]);
    for (final s in StudentMobilityStore.incomingStudents) {
      incSheet.appendRow([TextCellValue('${s['code']}'), TextCellValue('${s['full_name']}'), TextCellValue('${s['level']}'), TextCellValue('${s['partner_school']}'), TextCellValue('${s['transfer_date']}'), TextCellValue('${s['status']}')]);
    }
    final outSheet = excel['المغادرون'];
    outSheet.appendRow([TextCellValue('رقم مسار'), TextCellValue('الاسم الكامل'), TextCellValue('المستوى'), TextCellValue('مؤسسة الاستقبال'), TextCellValue('تاريخ التحويل'), TextCellValue('الحالة')]);
    for (final s in StudentMobilityStore.outgoingStudents) {
      outSheet.appendRow([TextCellValue('${s['code']}'), TextCellValue('${s['full_name']}'), TextCellValue('${s['level']}'), TextCellValue('${s['partner_school']}'), TextCellValue('${s['transfer_date']}'), TextCellValue('${s['status']}')]);
    }
    final logSheet = excel['سجل المراسلات'];
    logSheet.appendRow([TextCellValue('النوع'), TextCellValue('المؤسسة'), TextCellValue('المرجع'), TextCellValue('التاريخ'), TextCellValue('العدد')]);
    for (final l in StudentMobilityStore.correspondenceLog) {
      logSheet.appendRow([TextCellValue('${l['type']}'), TextCellValue('${l['partner_school']}'), TextCellValue('${l['ref']}'), TextCellValue('${l['date']}'), IntCellValue((l['count'] as num?)?.toInt() ?? 0)]);
    }
    final bytes = excel.encode();
    if (bytes == null) return;
    final loc = await getSaveLocation(suggestedName: 'arjan_student_mobility.xlsx');
    if (loc != null) {
      await File(loc.path).writeAsBytes(bytes, flush: true);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('✅ تم تصدير الملف المرجعي: ${loc.path}'), backgroundColor: Colors.green),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final incCount = StudentMobilityStore.incomingStudents.length;
    final outCount = StudentMobilityStore.outgoingStudents.length;
    final logCount = StudentMobilityStore.correspondenceLog.length;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: const Color(0xFF0F766E),
          title: const Text('حركية التلاميذ والملفات المدرسية',
              style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.bold, color: Colors.white)),
          centerTitle: true,
          actions: [
            IconButton(
              tooltip: 'استيراد مسار (Excel / JSON)',
              icon: const Icon(Icons.upload_file, color: Color(0xFFFDE047)),
              onPressed: _isBusy ? null : () => _importFiles(null),
            ),
            IconButton(
              tooltip: 'تصدير Excel',
              icon: const Icon(Icons.table_view, color: Colors.white),
              onPressed: _exportRegistryExcel,
            ),
          ],
          bottom: TabBar(
            controller: _tabCtrl,
            isScrollable: true,
            labelColor: const Color(0xFFFDE047),
            unselectedLabelColor: Colors.white70,
            indicatorColor: const Color(0xFFFDE047),
            tabs: [
              const Tab(text: 'لوحة القيادة'),
              Tab(text: 'الوافدون ($incCount)'),
              Tab(text: 'المغادرون ($outCount)'),
              const Tab(text: 'طلب ملف مدرسي'),
              const Tab(text: 'إرسال ملف مدرسي'),
              Tab(text: 'الأرشيف ($logCount)'),
            ],
          ),
        ),
        body: Container(
          color: Theme.of(context).brightness == Brightness.light
              ? const Color(0xFFF3F4F6)
              : const Color(0xFF111827),
          child: TabBarView(
            controller: _tabCtrl,
            children: [
              _buildDashboardTab(incCount, outCount, logCount),
              _buildListTab(true),
              _buildListTab(false),
              _buildLetterTab(true),
              _buildLetterTab(false),
              _buildArchiveTab(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDashboardTab(int incCount, int outCount, int logCount) {
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Row(
          children: [
            Expanded(child: _kpi('التلاميذ الوافدون', '$incCount', const Color(0xFF38BDF8))),
            const SizedBox(width: 8),
            Expanded(child: _kpi('التلاميذ المغادرون', '$outCount', const Color(0xFFF59E0B))),
            const SizedBox(width: 8),
            Expanded(child: _kpi('المراسلات المنجزة', '$logCount', const Color(0xFF34D399))),
          ],
        ),
        const SizedBox(height: 14),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF0284C7)),
              onPressed: () => _importFiles(true),
              icon: const Icon(Icons.login, color: Colors.white, size: 18),
              label: const Text('استيراد الوافدين (ListEleveRecus)', style: TextStyle(color: Colors.white)),
            ),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFD97706)),
              onPressed: () => _importFiles(false),
              icon: const Icon(Icons.logout, color: Colors.white, size: 18),
              label: const Text('استيراد المغادرين (ListElevePartant)', style: TextStyle(color: Colors.white)),
            ),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF15803D)),
              onPressed: () => _printUnifiedLetters(
                isRequest: true,
                schools: _uniqueSchools(StudentMobilityStore.incomingStudents),
              ),
              icon: const Icon(Icons.print, color: Colors.white, size: 18),
              label: const Text('طباعة طلبات جميع المؤسسات', style: TextStyle(color: Colors.white)),
            ),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF7C3AED)),
              onPressed: () => _printUnifiedLetters(
                isRequest: false,
                schools: _uniqueSchools(StudentMobilityStore.outgoingStudents),
              ),
              icon: const Icon(Icons.send, color: Colors.white, size: 18),
              label: const Text('طباعة أوراق الإرسال للجميع', style: TextStyle(color: Colors.white)),
            ),
            OutlinedButton.icon(
              onPressed: () async {
                final path = await StudentMobilityStore.exportBackupJson();
                if (path != null && mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('✅ تم حفظ النسخة الاحتياطية: $path'), backgroundColor: Colors.green),
                  );
                }
              },
              icon: const Icon(Icons.backup, color: Color(0xFF38BDF8), size: 18),
              label: const Text('نسخ احتياطي (JSON)', style: TextStyle(color: Color(0xFF38BDF8))),
            ),
          ],
        ),
        const SizedBox(height: 16),
        _buildFontControlsCard(),
      ],
    );
  }

  Widget _kpi(String label, String val, Color color) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF1F2937),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.5)),
      ),
      child: Column(
        children: [
          Text(val, style: TextStyle(color: color, fontSize: 22, fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          Text(label, style: const TextStyle(color: Colors.white70, fontSize: 11.5), textAlign: TextAlign.center),
        ],
      ),
    );
  }

  Widget _buildFontControlsCard() {
    final cfg = StudentMobilityStore.headerSettings;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF1F2937),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFFDE047).withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('🎨 تنسيق الخطوط وحجم الشعار للمراسلات الموحدة:',
              style: TextStyle(color: Color(0xFFFDE047), fontWeight: FontWeight.bold, fontSize: 13)),
          _sliderRow('حجم الشعار (px)', (cfg['logo_height'] as num?)?.toDouble() ?? 75, 40, 120,
              (v) => setState(() => cfg['logo_height'] = v)),
          _sliderRow('خط التاريخ', (cfg['date_font_size'] as num?)?.toDouble() ?? 12.5, 9, 18,
              (v) => setState(() => cfg['date_font_size'] = v)),
          _sliderRow('خط المراسلة', (cfg['body_font_size'] as num?)?.toDouble() ?? 12.0, 9, 17,
              (v) => setState(() => cfg['body_font_size'] = v)),
          _sliderRow('خط الجدول', (cfg['table_font_size'] as num?)?.toDouble() ?? 10.5, 8, 15,
              (v) => setState(() => cfg['table_font_size'] = v)),
        ],
      ),
    );
  }

  Widget _sliderRow(String label, double val, double min, double max, ValueChanged<double> onCh) {
    return Row(
      children: [
        SizedBox(width: 110, child: Text(label, style: const TextStyle(color: Colors.white70, fontSize: 11.5))),
        Expanded(
          child: Slider(
            value: val.clamp(min, max),
            min: min,
            max: max,
            activeColor: const Color(0xFF14B8A6),
            onChanged: onCh,
            onChangeEnd: (_) => StudentMobilityStore.save(widget.schoolCode),
          ),
        ),
        SizedBox(width: 46, child: Text(val.toStringAsFixed(1), style: const TextStyle(color: Color(0xFFFDE047), fontSize: 11))),
      ],
    );
  }

  Widget _buildListTab(bool isIncoming) {
    final full = isIncoming ? StudentMobilityStore.incomingStudents : StudentMobilityStore.outgoingStudents;
    final schools = ['الكل', ..._uniqueSchools(full)];
    final q = (isIncoming ? _searchIncoming : _searchOutgoing).toLowerCase();
    final filterSch = isIncoming ? _filterIncSchool : _filterOutSchool;

    final filtered = full.where((s) {
      if (filterSch != 'الكل' && (s['partner_school'] ?? '').toString().trim() != filterSch) return false;
      if (q.isNotEmpty) {
        final hay = '${s['code']} ${s['full_name']} ${s['partner_school']} ${s['level']}'.toLowerCase();
        if (!hay.contains(q)) return false;
      }
      return true;
    }).toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              Expanded(
                flex: 2,
                child: TextField(
                  style: const TextStyle(color: Colors.white, fontSize: 12),
                  decoration: InputDecoration(
                    hintText: 'بحث برقم مسار أو الاسم أو المؤسسة...',
                    prefixIcon: const Icon(Icons.search, color: Color(0xFF38BDF8), size: 18),
                    filled: true,
                    fillColor: const Color(0xFF1F2937),
                    isDense: true,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  onChanged: (v) => setState(() {
                    if (isIncoming) {
                      _searchIncoming = v;
                    } else {
                      _searchOutgoing = v;
                    }
                  }),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: schools.contains(filterSch) ? filterSch : 'الكل',
                  isExpanded: true,
                  dropdownColor: const Color(0xFF1F2937),
                  style: const TextStyle(color: Colors.white, fontSize: 11),
                  decoration: const InputDecoration(isDense: true, border: OutlineInputBorder()),
                  items: schools.map((s) => DropdownMenuItem(value: s, child: Text(s, overflow: TextOverflow.ellipsis))).toList(),
                  onChanged: (v) => setState(() {
                    if (isIncoming) {
                      _filterIncSchool = v ?? 'الكل';
                    } else {
                      _filterOutSchool = v ?? 'الكل';
                    }
                  }),
                ),
              ),
              const SizedBox(width: 6),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF15803D)),
                onPressed: () => _showAddManualDialog(isIncoming),
                icon: const Icon(Icons.add, size: 16, color: Colors.white),
                label: Text(isIncoming ? 'وافد' : 'مغادر', style: const TextStyle(color: Colors.white, fontSize: 11)),
              ),
            ],
          ),
        ),
        Expanded(
          child: filtered.isEmpty
              ? const Center(child: Text('لا توجد سجلات مطابقة. استورد ملفات مسار أو أضف يدوياً.', style: TextStyle(color: Colors.white54)))
              : ListView.builder(
                  itemCount: filtered.length,
                  itemBuilder: (ctx, i) {
                    final s = filtered[i];
                    return Card(
                      color: const Color(0xFF1F2937),
                      margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      child: ListTile(
                        title: Text('${s['full_name']} (${s['code']})',
                            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13)),
                        subtitle: Text(
                          '${s['level']} | ${s['partner_school']} | ${s['transfer_date']}',
                          style: const TextStyle(color: Colors.white70, fontSize: 11),
                        ),
                        trailing: Chip(
                          backgroundColor: const Color(0xFF111827),
                          label: Text('${s['status']}', style: const TextStyle(color: Color(0xFF34D399), fontSize: 10)),
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildLetterTab(bool isRequest) {
    final source = isRequest ? StudentMobilityStore.incomingStudents : StudentMobilityStore.outgoingStudents;
    final schools = _uniqueSchools(source);
    final selected = isRequest ? _selectedReqSchool : _selectedSendSchool;
    final activeSchool = schools.contains(selected) ? selected : (schools.isNotEmpty ? schools.first : '');
    final matching = source.where((s) => (s['partner_school'] ?? '').toString().trim() == activeSchool).toList();

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: const Color(0xFF1F2937),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: activeSchool.isNotEmpty ? activeSchool : null,
                  isExpanded: true,
                  dropdownColor: const Color(0xFF1F2937),
                  style: const TextStyle(color: Colors.white, fontSize: 12),
                  decoration: InputDecoration(
                    labelText: isRequest ? 'المؤسسة الأصلية' : 'مؤسسة الاستقبال',
                    labelStyle: const TextStyle(color: Color(0xFFFDE047), fontSize: 11),
                    filled: true,
                    fillColor: const Color(0xFF111827),
                    border: const OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: schools.map((s) => DropdownMenuItem(value: s, child: Text(s, overflow: TextOverflow.ellipsis))).toList(),
                  onChanged: (v) => setState(() {
                    if (isRequest) {
                      _selectedReqSchool = v ?? '';
                    } else {
                      _selectedSendSchool = v ?? '';
                    }
                  }),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 140,
                child: TextField(
                  controller: _refNumCtrl,
                  style: const TextStyle(color: Colors.white, fontSize: 12),
                  decoration: const InputDecoration(
                    labelText: 'رقم الإرسال',
                    labelStyle: TextStyle(color: Color(0xFFFDE047), fontSize: 11),
                    filled: true,
                    fillColor: Color(0xFF111827),
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 130,
                child: TextField(
                  controller: _reqDateCtrl,
                  style: const TextStyle(color: Colors.white, fontSize: 12),
                  decoration: const InputDecoration(
                    labelText: 'التاريخ',
                    labelStyle: TextStyle(color: Color(0xFFFDE047), fontSize: 11),
                    filled: true,
                    fillColor: Color(0xFF111827),
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          children: [
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF15803D)),
              onPressed: activeSchool.isEmpty ? null : () => _printUnifiedLetters(isRequest: isRequest, schools: [activeSchool]),
              icon: const Icon(Icons.print, color: Colors.white, size: 17),
              label: const Text('طباعة المؤسسة الحالية', style: TextStyle(color: Colors.white)),
            ),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFD97706)),
              onPressed: schools.isEmpty ? null : () => _printUnifiedLetters(isRequest: isRequest, schools: schools),
              icon: const Icon(Icons.library_books, color: Colors.white, size: 17),
              label: Text('طباعة جميع المؤسسات (${schools.length})', style: const TextStyle(color: Colors.white)),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Text('التلاميذ المدرجون في هذه المراسلة (${matching.length}):',
            style: const TextStyle(color: Color(0xFFFDE047), fontWeight: FontWeight.bold, fontSize: 13)),
        const SizedBox(height: 6),
        ...matching.asMap().entries.map((e) => Card(
              color: const Color(0xFF1F2937),
              child: ListTile(
                dense: true,
                leading: Text('${e.key + 1}', style: const TextStyle(color: Color(0xFF38BDF8), fontWeight: FontWeight.bold)),
                title: Text('${e.value['full_name']} (${e.value['code']})', style: const TextStyle(color: Colors.white, fontSize: 12.5)),
                subtitle: Text('${e.value['level']} | ${e.value['transfer_date']}', style: const TextStyle(color: Colors.white60, fontSize: 11)),
              ),
            )),
      ],
    );
  }

  Widget _buildArchiveTab() {
    final logs = StudentMobilityStore.correspondenceLog;
    if (logs.isEmpty) {
      return const Center(child: Text('لا توجد مراسلات مؤرشفة بعد.', style: TextStyle(color: Colors.white54)));
    }
    return ListView.builder(
      padding: const EdgeInsets.all(10),
      itemCount: logs.length,
      itemBuilder: (ctx, i) {
        final l = logs[i];
        return Card(
          color: const Color(0xFF1F2937),
          child: ListTile(
            leading: Icon(
              (l['type'] ?? '').toString().contains('طلب') ? Icons.call_made : Icons.mark_email_read,
              color: const Color(0xFF34D399),
            ),
            title: Text('${l['type']} — ${l['partner_school']}',
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 12.5)),
            subtitle: Text('المرجع: ${l['ref']} | التاريخ: ${l['date']} | عدد الملفات: ${l['count']}',
                style: const TextStyle(color: Colors.white70, fontSize: 11)),
          ),
        );
      },
    );
  }
}
