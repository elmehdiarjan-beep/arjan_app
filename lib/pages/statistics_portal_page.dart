import 'dart:io';
import 'dart:math' as math;
import 'package:excel/excel.dart' hide Border;
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import '../services/student_mobility_store.dart';

/// بوابة الإحصاءات المتكاملة
/// تجمع: الغياب الشهري (مسار) + الغياب اليومي + نقط المراقبة المستمرة (ف1 / ف2) + حركية التلاميذ
/// وتعرض مبيانات بالأعمدة والدائرية ولائحة المهددين بالانقطاع مع تصدير PDF و Excel.
class StatisticsPortalPage extends StatefulWidget {
  final List<dynamic> students;
  final List<dynamic> notesRows;
  final List<dynamic> monthlyAbsenceRows;
  final Map<String, Map<String, dynamic>> conductRecords;
  final String schoolName;
  final String schoolCode;

  const StatisticsPortalPage({
    super.key,
    required this.students,
    required this.notesRows,
    required this.monthlyAbsenceRows,
    required this.conductRecords,
    required this.schoolName,
    required this.schoolCode,
  });

  @override
  State<StatisticsPortalPage> createState() => _StatisticsPortalPageState();
}

class _StatisticsPortalPageState extends State<StatisticsPortalPage>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  String _selectedLevel = 'الكل';
  String _selectedClass = 'الكل';
  bool _isExporting = false;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
    StudentMobilityStore.ensureLoaded(widget.schoolCode).then((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  String _extractLevel(String cls) {
    final up = cls.toUpperCase().replaceAll(' ', '');
    if (up.startsWith('2BAC')) return 'الثانية بكالوريا';
    if (up.startsWith('1BAC')) return 'الأولى بكالوريا';
    if (up.startsWith('TC')) return 'الجذع المشترك';
    if (up.contains('3')) return 'الثالثة إعدادي';
    if (up.contains('2')) return 'الثانية إعدادي';
    if (up.contains('1')) return 'الأولى إعدادي';
    return cls.isEmpty ? 'غير محدد' : cls;
  }

  bool _isFemale(Map st) {
    final g = (st['gender'] ?? '').toString().trim();
    return g.contains('أنثى') || g.contains('انثى') || g.toUpperCase() == 'F';
  }

  List<String> get _levels {
    final set = <String>{'الكل'};
    for (final s in widget.students) {
      if (s is Map) set.add(_extractLevel((s['class'] ?? '').toString()));
    }
    return set.toList();
  }

  List<String> get _classes {
    final set = <String>{'الكل'};
    for (final s in widget.students) {
      if (s is Map) {
        final cls = (s['class'] ?? '').toString().trim();
        if (cls.isEmpty) continue;
        if (_selectedLevel == 'الكل' || _extractLevel(cls) == _selectedLevel) {
          set.add(cls);
        }
      }
    }
    final list = set.toList();
    list.sort();
    return list;
  }

  List<Map<String, dynamic>> get _filteredStudents {
    return widget.students.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).where((s) {
      final cls = (s['class'] ?? '').toString().trim();
      if (_selectedLevel != 'الكل' && _extractLevel(cls) != _selectedLevel) return false;
      if (_selectedClass != 'الكل' && cls != _selectedClass) return false;
      return true;
    }).toList();
  }

  double _studentUnjustifiedHours(String code) {
    double hours = 0.0;
    final rec = widget.conductRecords[code];
    if (rec != null) {
      hours = double.tryParse('${rec['unjustified_hours'] ?? 0}') ?? 0.0;
    }
    double monthly = 0.0;
    for (final m in widget.monthlyAbsenceRows) {
      if (m is Map && (m['code'] ?? '').toString().trim() == code) {
        monthly += double.tryParse('${m['unjustified_hours'] ?? m['hours'] ?? 0}') ?? 0.0;
      }
    }
    return math.max(hours, monthly);
  }

  int _studentConsecutiveDays(String code) {
    final rec = widget.conductRecords[code];
    return int.tryParse('${rec?['consecutive_days'] ?? 0}') ?? 0;
  }

  /// إحصائيات شاملة محسوبة من البيانات الحالية
  _StatsSnapshot _computeStats() {
    final sts = _filteredStudents;
    final total = sts.length;
    int males = 0;
    int females = 0;
    double totalUnj = 0;
    double maleUnj = 0;
    double femaleUnj = 0;

    final Map<String, double> absByClass = {};
    final Map<String, int> countByClass = {};
    final Map<String, double> absByLevel = {};
    final List<Map<String, dynamic>> atRisk = [];

    for (final s in sts) {
      final code = (s['code'] ?? '').toString().trim();
      final cls = (s['class'] ?? '').toString().trim();
      final lvl = _extractLevel(cls);
      final fem = _isFemale(s);
      if (fem) {
        females++;
      } else {
        males++;
      }
      final unj = _studentUnjustifiedHours(code);
      final consec = _studentConsecutiveDays(code);
      totalUnj += unj;
      if (fem) {
        femaleUnj += unj;
      } else {
        maleUnj += unj;
      }
      absByClass[cls] = (absByClass[cls] ?? 0) + unj;
      countByClass[cls] = (countByClass[cls] ?? 0) + 1;
      absByLevel[lvl] = (absByLevel[lvl] ?? 0) + unj;

      if (unj >= 20 || consec >= 5) {
        atRisk.add({
          'code': code,
          'name': (s['name'] ?? '').toString(),
          'class': cls,
          'unjustified_hours': unj,
          'consecutive_days': consec,
          'risk_level': (consec >= 15 || unj >= 60)
              ? 'خطر مرتفع جداً'
              : (consec >= 7 || unj >= 35 ? 'خطر مرتفع' : 'تنبيه مبكر'),
        });
      }
    }
    atRisk.sort((a, b) =>
        (b['unjustified_hours'] as double).compareTo(a['unjustified_hours'] as double));

    // إحصائيات النقط ومقارنة الفرض 1 و الفرض 2
    final filteredCodes = sts.map((e) => (e['code'] ?? '').toString().trim()).toSet();
    double sumCc1 = 0, sumCc2 = 0;
    int countCc1 = 0, countCc2 = 0;
    int passCount = 0, struggleCount = 0, zeroCount = 0;
    final Map<String, List<double>> subjCc1 = {};
    final Map<String, List<double>> subjCc2 = {};

    for (final raw in widget.notesRows) {
      if (raw is! Map) continue;
      final code = (raw['code'] ?? '').toString().trim();
      if (!filteredCodes.contains(code)) continue;
      final subj = (raw['subject'] ?? '').toString().trim();
      final examNum = int.tryParse('${raw['exam_number'] ?? 1}') ?? 1;
      final noteStr = (raw['note'] ?? '').toString().replaceAll(',', '.').trim();
      final val = double.tryParse(noteStr);
      if (val == null) continue;

      if (examNum == 2) {
        sumCc2 += val;
        countCc2++;
        subjCc2.putIfAbsent(subj, () => []).add(val);
      } else {
        sumCc1 += val;
        countCc1++;
        subjCc1.putIfAbsent(subj, () => []).add(val);
      }
      if (val >= 10) {
        passCount++;
      } else {
        struggleCount++;
      }
      if (val == 0) zeroCount++;
    }

    final totalGrades = passCount + struggleCount;
    final passRate = totalGrades == 0 ? 0.0 : (passCount / totalGrades) * 100.0;

    return _StatsSnapshot(
      totalStudents: total,
      males: males,
      females: females,
      totalUnjustifiedHours: totalUnj,
      maleHours: maleUnj,
      femaleHours: femaleUnj,
      absByClass: absByClass,
      countByClass: countByClass,
      absByLevel: absByLevel,
      atRiskStudents: atRisk,
      avgCc1: countCc1 == 0 ? 0 : sumCc1 / countCc1,
      avgCc2: countCc2 == 0 ? 0 : sumCc2 / countCc2,
      countCc1: countCc1,
      countCc2: countCc2,
      passCount: passCount,
      struggleCount: struggleCount,
      zeroCount: zeroCount,
      passRate: passRate,
      subjCc1: subjCc1,
      subjCc2: subjCc2,
      incomingCount: StudentMobilityStore.incomingStudents.length,
      outgoingCount: StudentMobilityStore.outgoingStudents.length,
    );
  }

  Future<void> _exportExcel(_StatsSnapshot st) async {
    setState(() => _isExporting = true);
    try {
      final excel = Excel.createExcel();
      final summary = excel['ملخص الإحصاءات'];
      excel.delete('Sheet1');

      summary.appendRow([TextCellValue('المؤشر'), TextCellValue('القيمة')]);
      summary.appendRow([TextCellValue('المؤسسة'), TextCellValue(widget.schoolName)]);
      summary.appendRow([TextCellValue('إجمالي التلاميذ'), IntCellValue(st.totalStudents)]);
      summary.appendRow([TextCellValue('الذكور'), IntCellValue(st.males)]);
      summary.appendRow([TextCellValue('الإناث'), IntCellValue(st.females)]);
      summary.appendRow([TextCellValue('ساعات الغياب غير المبررة'), DoubleCellValue(st.totalUnjustifiedHours)]);
      summary.appendRow([TextCellValue('نسبة النجاح %'), DoubleCellValue(double.parse(st.passRate.toStringAsFixed(1)))]);
      summary.appendRow([TextCellValue('معدل الفرض 1'), DoubleCellValue(double.parse(st.avgCc1.toStringAsFixed(2)))]);
      summary.appendRow([TextCellValue('معدل الفرض 2'), DoubleCellValue(double.parse(st.avgCc2.toStringAsFixed(2)))]);
      summary.appendRow([TextCellValue('الوافدون'), IntCellValue(st.incomingCount)]);
      summary.appendRow([TextCellValue('المغادرون'), IntCellValue(st.outgoingCount)]);

      final riskSheet = excel['المهددون بالانقطاع'];
      riskSheet.appendRow([
        TextCellValue('رقم مسار'),
        TextCellValue('الاسم الكامل'),
        TextCellValue('القسم'),
        TextCellValue('ساعات الغياب غير المبرر'),
        TextCellValue('أيام الانقطاع المتصل'),
        TextCellValue('مستوى الخطر'),
      ]);
      for (final r in st.atRiskStudents) {
        riskSheet.appendRow([
          TextCellValue('${r['code']}'),
          TextCellValue('${r['name']}'),
          TextCellValue('${r['class']}'),
          DoubleCellValue((r['unjustified_hours'] as double)),
          IntCellValue((r['consecutive_days'] as int)),
          TextCellValue('${r['risk_level']}'),
        ]);
      }

      final bytes = excel.encode();
      if (bytes == null) return;
      final loc = await getSaveLocation(suggestedName: 'arjan_statistics_report.xlsx');
      if (loc != null) {
        await File(loc.path).writeAsBytes(bytes, flush: true);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('✅ تم تصدير تقرير Excel إلى: ${loc.path}'), backgroundColor: Colors.green),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('❌ تعذر التصدير: $e'), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _isExporting = false);
    }
  }

  Future<void> _exportPdf(_StatsSnapshot st) async {
    setState(() => _isExporting = true);
    try {
      final fontData = await rootBundle.load('assets/fonts/Amiri-Regular.ttf');
      final boldData = await rootBundle.load('assets/fonts/Amiri-Bold.ttf');
      final ttf = pw.Font.ttf(fontData);
      final ttfBold = pw.Font.ttf(boldData);

      final doc = pw.Document();
      final today = DateFormat('yyyy-MM-dd').format(DateTime.now());

      doc.addPage(
        pw.MultiPage(
          pageFormat: PdfPageFormat.a4,
          textDirection: pw.TextDirection.rtl,
          theme: pw.ThemeData.withFont(base: ttf, bold: ttfBold),
          build: (context) => [
            pw.Center(
              child: pw.Text(
                'التقرير الإحصائي المتكامل — ${widget.schoolName}',
                style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold),
              ),
            ),
            pw.Center(
              child: pw.Text('تاريخ الإصدار: $today | المستوى: $_selectedLevel | القسم: $_selectedClass',
                  style: const pw.TextStyle(fontSize: 11)),
            ),
            pw.SizedBox(height: 16),
            pw.TableHelper.fromTextArray(
              headers: ['القيمة', 'المؤشر'],
              data: [
                ['${st.totalStudents}', 'إجمالي التلاميذ'],
                ['${st.males} / ${st.females}', 'الذكور / الإناث'],
                ['${st.totalUnjustifiedHours.toStringAsFixed(1)} س', 'ساعات الغياب غير المبررة'],
                ['${st.passRate.toStringAsFixed(1)}%', 'نسبة النجاح الإجمالية'],
                ['${st.avgCc1.toStringAsFixed(2)} / 20', 'معدل الفرض الأول'],
                ['${st.avgCc2.toStringAsFixed(2)} / 20', 'معدل الفرض الثاني'],
                ['${st.incomingCount} / ${st.outgoingCount}', 'الوافدون / المغادرون'],
              ],
            ),
            pw.SizedBox(height: 18),
            pw.Text('لائحة التلاميذ المهددين بالانقطاع (${st.atRiskStudents.length}):',
                style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold)),
            pw.SizedBox(height: 8),
            if (st.atRiskStudents.isEmpty)
              pw.Text('لا يوجد تلاميذ في خانة الخطر حالياً.')
            else
              pw.TableHelper.fromTextArray(
                headers: ['مستوى الخطر', 'أيام متصلة', 'ساعات غ.م', 'القسم', 'الاسم الكامل'],
                data: st.atRiskStudents
                    .take(40)
                    .map((r) => [
                          '${r['risk_level']}',
                          '${r['consecutive_days']}',
                          (r['unjustified_hours'] as double).toStringAsFixed(0),
                          '${r['class']}',
                          '${r['name']}',
                        ])
                    .toList(),
              ),
          ],
        ),
      );

      await Printing.layoutPdf(onLayout: (format) async => doc.save());
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('❌ تعذر إنشاء PDF: $e'), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _isExporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final stats = _computeStats();

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: const Color(0xFF0F766E),
          title: const Text('بوابة الإحصاءات المتكاملة',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.white)),
          centerTitle: true,
          actions: [
            IconButton(
              tooltip: 'تصدير Excel',
              icon: const Icon(Icons.table_view, color: Colors.white),
              onPressed: _isExporting ? null : () => _exportExcel(stats),
            ),
            IconButton(
              tooltip: 'تصدير PDF',
              icon: const Icon(Icons.picture_as_pdf, color: Colors.white),
              onPressed: _isExporting ? null : () => _exportPdf(stats),
            ),
          ],
          bottom: TabBar(
            controller: _tabController,
            isScrollable: true,
            labelColor: const Color(0xFFFDE047),
            unselectedLabelColor: Colors.white70,
            indicatorColor: const Color(0xFFFDE047),
            tabs: const [
              Tab(text: 'نظرة عامة'),
              Tab(text: 'الغياب والمواظبة'),
              Tab(text: 'النتائج (ف1 / ف2)'),
              Tab(text: 'المهددون بالانقطاع'),
            ],
          ),
        ),
        body: Container(
          decoration: BoxDecoration(
            gradient: Theme.of(context).brightness == Brightness.light
                ? const LinearGradient(
              colors: [Color(0xFFE0F2FE), Color(0xFFF3F4F6)],
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
            )
                : const LinearGradient(
              colors: [Color(0xFF0F172A), Color(0xFF111827)],
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
            ),
          ),
          child: Column(
            children: [
              // شريط التصفية حسب المستوى والقسم
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                color: const Color(0xFF1F2937),
                child: Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: _levels.contains(_selectedLevel) ? _selectedLevel : 'الكل',
                        dropdownColor: const Color(0xFF111827),
                        style: const TextStyle(color: Colors.white, fontSize: 12),
                        decoration: const InputDecoration(
                          labelText: 'المستوى',
                          labelStyle: TextStyle(color: Color(0xFF38BDF8), fontSize: 11),
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                        items: _levels.map((l) => DropdownMenuItem(value: l, child: Text(l))).toList(),
                        onChanged: (v) => setState(() {
                          _selectedLevel = v ?? 'الكل';
                          _selectedClass = 'الكل';
                        }),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: _classes.contains(_selectedClass) ? _selectedClass : 'الكل',
                        dropdownColor: const Color(0xFF111827),
                        style: const TextStyle(color: Colors.white, fontSize: 12),
                        decoration: const InputDecoration(
                          labelText: 'القسم',
                          labelStyle: TextStyle(color: Color(0xFF38BDF8), fontSize: 11),
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                        items: _classes.map((c) => DropdownMenuItem(value: c, child: Text(c))).toList(),
                        onChanged: (v) => setState(() => _selectedClass = v ?? 'الكل'),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: TabBarView(
                  controller: _tabController,
                  children: [
                    _buildOverviewTab(stats),
                    _buildAbsenceTab(stats),
                    _buildGradesTab(stats),
                    _buildAtRiskTab(stats),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildKpiCard(String title, String value, IconData icon, Color color) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF1F2937),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Row(
            children: [
              Icon(icon, color: color, size: 20),
              const SizedBox(width: 6),
              Expanded(
                child: Text(title,
                    style: const TextStyle(color: Colors.white70, fontSize: 11),
                    overflow: TextOverflow.ellipsis),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(value,
              style: TextStyle(color: color, fontSize: 19, fontWeight: FontWeight.bold)),
        ],
      ),
    );
  }

  Widget _buildOverviewTab(_StatsSnapshot st) {
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        GridView.count(
          crossAxisCount: MediaQuery.of(context).size.width > 700 ? 4 : 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          crossAxisSpacing: 10,
          mainAxisSpacing: 10,
          childAspectRatio: 1.9,
          children: [
            _buildKpiCard('إجمالي التلاميذ', '${st.totalStudents}', Icons.groups, const Color(0xFF38BDF8)),
            _buildKpiCard('الغياب غير المبرر', '${st.totalUnjustifiedHours.toStringAsFixed(0)} س', Icons.schedule, const Color(0xFFEF4444)),
            _buildKpiCard('نسبة النجاح', '${st.passRate.toStringAsFixed(1)}%', Icons.trending_up, const Color(0xFF10B981)),
            _buildKpiCard('مهددون بالانقطاع', '${st.atRiskStudents.length}', Icons.warning_amber, const Color(0xFFF59E0B)),
            _buildKpiCard('معدل الفرض 1', st.avgCc1.toStringAsFixed(2), Icons.looks_one, const Color(0xFF818CF8)),
            _buildKpiCard('معدل الفرض 2', st.avgCc2.toStringAsFixed(2), Icons.looks_two, const Color(0xFFA78BFA)),
            _buildKpiCard('الوافدون', '${st.incomingCount}', Icons.login, const Color(0xFF2DD4BF)),
            _buildKpiCard('المغادرون', '${st.outgoingCount}', Icons.logout, const Color(0xFFFB7185)),
          ],
        ),
        const SizedBox(height: 16),
        // مبيان دائري: توزيع التلاميذ حسب الجنس
        _buildChartCard(
          title: 'توزيع التلاميذ حسب الجنس',
          child: Row(
            children: [
              SizedBox(
                width: 120,
                height: 120,
                child: CustomPaint(
                  painter: _PieChartPainter(
                    values: [st.males.toDouble(), st.females.toDouble()],
                    colors: const [Color(0xFF38BDF8), Color(0xFFF472B6)],
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _legendRow(const Color(0xFF38BDF8), 'الذكور: ${st.males} (${st.totalStudents == 0 ? 0 : (st.males / st.totalStudents * 100).toStringAsFixed(1)}%)'),
                    const SizedBox(height: 6),
                    _legendRow(const Color(0xFFF472B6), 'الإناث: ${st.females} (${st.totalStudents == 0 ? 0 : (st.females / st.totalStudents * 100).toStringAsFixed(1)}%)'),
                    const Divider(color: Color(0xFF374151)),
                    Text('ساعات غياب الذكور: ${st.maleHours.toStringAsFixed(0)} س', style: const TextStyle(color: Colors.white70, fontSize: 12)),
                    Text('ساعات غياب الإناث: ${st.femaleHours.toStringAsFixed(0)} س', style: const TextStyle(color: Colors.white70, fontSize: 12)),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        // مبيان دائري: نسبة النجاح مقابل التعثر
        _buildChartCard(
          title: 'مؤشر النجاح والتعثر (النقط المسجلة)',
          child: Row(
            children: [
              SizedBox(
                width: 120,
                height: 120,
                child: CustomPaint(
                  painter: _PieChartPainter(
                    values: [st.passCount.toDouble(), st.struggleCount.toDouble()],
                    colors: const [Color(0xFF10B981), Color(0xFFEF4444)],
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _legendRow(const Color(0xFF10B981), 'متحكمون (≥ 10): ${st.passCount}'),
                    const SizedBox(height: 6),
                    _legendRow(const Color(0xFFEF4444), 'متعثرون (< 10): ${st.struggleCount}'),
                    const SizedBox(height: 6),
                    _legendRow(const Color(0xFFFDE047), 'نقط الصفر (0): ${st.zeroCount}'),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildAbsenceTab(_StatsSnapshot st) {
    final sortedClasses = st.absByClass.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final maxVal = sortedClasses.isEmpty ? 1.0 : math.max(1.0, sortedClasses.first.value);

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        _buildChartCard(
          title: 'مبيان ساعات الغياب غير المبرر حسب القسم',
          child: sortedClasses.isEmpty
              ? const Text('لا توجد بيانات غياب مسجلة بعد.', style: TextStyle(color: Colors.white54))
              : Column(
                  children: sortedClasses.take(15).map((e) {
                    final ratio = (e.value / maxVal).clamp(0.0, 1.0);
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 90,
                            child: Text(e.key,
                                style: const TextStyle(color: Colors.white, fontSize: 11),
                                overflow: TextOverflow.ellipsis),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(6),
                              child: LinearProgressIndicator(
                                value: ratio,
                                minHeight: 16,
                                backgroundColor: const Color(0xFF111827),
                                valueColor: AlwaysStoppedAnimation<Color>(
                                  ratio > 0.7 ? const Color(0xFFEF4444) : const Color(0xFF38BDF8),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          SizedBox(
                            width: 48,
                            child: Text('${e.value.toStringAsFixed(0)} س',
                                style: const TextStyle(color: Color(0xFFFDE047), fontSize: 11, fontWeight: FontWeight.bold)),
                          ),
                        ],
                      ),
                    );
                  }).toList(),
                ),
        ),
        const SizedBox(height: 12),
        _buildChartCard(
          title: 'الغياب حسب المستوى',
          child: Column(
            children: st.absByLevel.entries.map((e) {
              return ListTile(
                dense: true,
                title: Text(e.key, style: const TextStyle(color: Colors.white, fontSize: 12.5)),
                trailing: Text('${e.value.toStringAsFixed(0)} ساعة',
                    style: const TextStyle(color: Color(0xFF38BDF8), fontWeight: FontWeight.bold)),
              );
            }).toList(),
          ),
        ),
      ],
    );
  }

  Widget _buildGradesTab(_StatsSnapshot st) {
    final subjects = {...st.subjCc1.keys, ...st.subjCc2.keys}.toList()..sort();

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        _buildChartCard(
          title: 'مقارنة عامة: الفرض الأول مقابل الفرض الثاني',
          child: Row(
            children: [
              Expanded(
                child: Column(
                  children: [
                    Text(st.avgCc1.toStringAsFixed(2),
                        style: const TextStyle(color: Color(0xFF818CF8), fontSize: 24, fontWeight: FontWeight.bold)),
                    const Text('معدل الفرض 1', style: TextStyle(color: Colors.white70, fontSize: 12)),
                    Text('(${st.countCc1} نقطة)', style: const TextStyle(color: Colors.grey, fontSize: 10)),
                  ],
                ),
              ),
              const Icon(Icons.compare_arrows, color: Color(0xFFFDE047), size: 28),
              Expanded(
                child: Column(
                  children: [
                    Text(st.avgCc2.toStringAsFixed(2),
                        style: const TextStyle(color: Color(0xFF34D399), fontSize: 24, fontWeight: FontWeight.bold)),
                    const Text('معدل الفرض 2', style: TextStyle(color: Colors.white70, fontSize: 12)),
                    Text('(${st.countCc2} نقطة)', style: const TextStyle(color: Colors.grey, fontSize: 10)),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _buildChartCard(
          title: 'المعدلات حسب المادة (ف1 / ف2)',
          child: subjects.isEmpty
              ? const Text('لم يتم استيراد نقط فروض المراقبة المستمرة بعد.',
                  style: TextStyle(color: Colors.white54))
              : Column(
                  children: subjects.map((subj) {
                    final l1 = st.subjCc1[subj] ?? [];
                    final l2 = st.subjCc2[subj] ?? [];
                    final avg1 = l1.isEmpty ? null : l1.reduce((a, b) => a + b) / l1.length;
                    final avg2 = l2.isEmpty ? null : l2.reduce((a, b) => a + b) / l2.length;
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(subj, style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold)),
                          const SizedBox(height: 3),
                          if (avg1 != null)
                            _miniBar('ف1', avg1 / 20.0, avg1.toStringAsFixed(2), const Color(0xFF818CF8)),
                          if (avg2 != null)
                            _miniBar('ف2', avg2 / 20.0, avg2.toStringAsFixed(2), const Color(0xFF34D399)),
                        ],
                      ),
                    );
                  }).toList(),
                ),
        ),
      ],
    );
  }

  Widget _miniBar(String label, double ratio, String text, Color color) {
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Row(
        children: [
          SizedBox(width: 28, child: Text(label, style: TextStyle(color: color, fontSize: 10.5))),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: ratio.clamp(0.0, 1.0),
                minHeight: 10,
                backgroundColor: const Color(0xFF111827),
                valueColor: AlwaysStoppedAnimation<Color>(color),
              ),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(width: 40, child: Text(text, style: const TextStyle(color: Colors.white70, fontSize: 10.5))),
        ],
      ),
    );
  }

  Widget _buildAtRiskTab(_StatsSnapshot st) {
    if (st.atRiskStudents.isEmpty) {
      return Center(
        child: Text(
          '✅ لا يوجد تلاميذ مهددون بالانقطاع حالياً حسب المعايير المسجلة.',
          style: TextStyle(
            color: Theme.of(context).brightness == Brightness.light
                ? const Color(0xFF047857)
                : const Color(0xFF34D399),
            fontSize: 13,
            fontWeight: FontWeight.bold,
          ),
        ),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.all(12),
      itemCount: st.atRiskStudents.length,
      itemBuilder: (ctx, i) {
        final r = st.atRiskStudents[i];
        final risk = r['risk_level'].toString();
        final color = risk.contains('جداً')
            ? const Color(0xFFEF4444)
            : (risk.contains('مرتفع') ? const Color(0xFFF97316) : const Color(0xFFFDE047));
        return Card(
          color: const Color(0xFF1F2937),
          margin: const EdgeInsets.only(bottom: 8),
          child: ListTile(
            leading: CircleAvatar(
              backgroundColor: color.withValues(alpha: 0.2),
              child: Icon(Icons.warning_amber, color: color, size: 20),
            ),
            title: Text('${r['name']} (${r['class']})',
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13)),
            subtitle: Text(
              'مسار: ${r['code']} | غياب غ.م: ${(r['unjustified_hours'] as double).toStringAsFixed(0)} س | انقطاع متصل: ${r['consecutive_days']} أيام',
              style: const TextStyle(color: Colors.white70, fontSize: 11),
            ),
            trailing: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.2),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: color),
              ),
              child: Text(risk, style: TextStyle(color: color, fontSize: 10, fontWeight: FontWeight.bold)),
            ),
          ),
        );
      },
    );
  }

  Widget _buildChartCard({required String title, required Widget child}) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF1F2937),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFF374151)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title,
              style: const TextStyle(color: Color(0xFFFDE047), fontSize: 13.5, fontWeight: FontWeight.bold)),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }

  Widget _legendRow(Color color, String text) {
    return Row(
      children: [
        Container(width: 12, height: 12, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3))),
        const SizedBox(width: 8),
        Expanded(child: Text(text, style: const TextStyle(color: Colors.white, fontSize: 12))),
      ],
    );
  }
}

class _StatsSnapshot {
  final int totalStudents;
  final int males;
  final int females;
  final double totalUnjustifiedHours;
  final double maleHours;
  final double femaleHours;
  final Map<String, double> absByClass;
  final Map<String, int> countByClass;
  final Map<String, double> absByLevel;
  final List<Map<String, dynamic>> atRiskStudents;
  final double avgCc1;
  final double avgCc2;
  final int countCc1;
  final int countCc2;
  final int passCount;
  final int struggleCount;
  final int zeroCount;
  final double passRate;
  final Map<String, List<double>> subjCc1;
  final Map<String, List<double>> subjCc2;
  final int incomingCount;
  final int outgoingCount;

  const _StatsSnapshot({
    required this.totalStudents,
    required this.males,
    required this.females,
    required this.totalUnjustifiedHours,
    required this.maleHours,
    required this.femaleHours,
    required this.absByClass,
    required this.countByClass,
    required this.absByLevel,
    required this.atRiskStudents,
    required this.avgCc1,
    required this.avgCc2,
    required this.countCc1,
    required this.countCc2,
    required this.passCount,
    required this.struggleCount,
    required this.zeroCount,
    required this.passRate,
    required this.subjCc1,
    required this.subjCc2,
    required this.incomingCount,
    required this.outgoingCount,
  });
}

class _PieChartPainter extends CustomPainter {
  final List<double> values;
  final List<Color> colors;
  const _PieChartPainter({required this.values, required this.colors});

  @override
  void paint(Canvas canvas, Size size) {
    final total = values.fold<double>(0, (a, b) => a + b);
    final rect = Rect.fromLTWH(0, 0, size.width, size.height);
    if (total <= 0) {
      canvas.drawArc(
        rect,
        0,
        2 * math.pi,
        true,
        Paint()..color = const Color(0xFF374151),
      );
      return;
    }
    double start = -math.pi / 2;
    for (int i = 0; i < values.length; i++) {
      final sweep = (values[i] / total) * 2 * math.pi;
      canvas.drawArc(rect, start, sweep, true, Paint()..color = colors[i]);
      start += sweep;
    }
    canvas.drawCircle(
      Offset(size.width / 2, size.height / 2),
      size.width * 0.28,
      Paint()..color = const Color(0xFF1F2937),
    );
  }

  @override
  bool shouldRepaint(covariant _PieChartPainter oldDelegate) => true;
}
