import 'package:excel/excel.dart' hide Border;
import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../services/teacher_absence_sync.dart';
import '../services/teacher_cloud_service.dart';
import '../services/teacher_export_service.dart';
import 'teacher_theme_helper.dart';

/// نموذج صف واحد في ورقة التنقيط الإلكترونية
class MarkSheetEntry {
  int index;
  final String code;
  final String fullName;
  double? exam1;
  double? exam2;
  double? exam3;
  double participation; // /5
  double absenceScore; // /5 (المواظبة)
  double preparation; // /5 (التحضير وإنجاز الواجبات)
  double behavior; // /5 (السلوك والتحفيز)
  bool isAbsentToday;

  MarkSheetEntry({
    required this.index,
    required this.code,
    required this.fullName,
    this.exam1,
    this.exam2,
    this.exam3,
    this.participation = 5.0,
    this.absenceScore = 5.0,
    this.preparation = 5.0,
    this.behavior = 5.0,
    this.isAbsentToday = false,
  });

  double get activitiesTotal =>
      (participation + absenceScore + preparation + behavior).clamp(0, 20);

  double average(bool includeActivities) {
    final exams = <double>[
      if (exam1 != null) exam1!,
      if (exam2 != null) exam2!,
      if (exam3 != null) exam3!,
    ];
    final examAvg =
        exams.isEmpty ? 0.0 : exams.reduce((a, b) => a + b) / exams.length;
    if (!includeActivities) return examAvg;
    if (exams.isEmpty) return activitiesTotal;
    return (examAvg * 0.75) + (activitiesTotal * 0.25);
  }

  String remark(bool includeActivities) {
    if (isAbsentToday || absenceScore < 3.0) {
      return 'يحتاج إلى الالتزام بالمواظبة والحد من الغياب.';
    }
    final avg = average(includeActivities);
    if (avg >= 16) return 'عمل ممتاز ومستوى متميز، واصل الاجتهاد.';
    if (avg >= 14) return 'مستوى جيد جداً، بالتوفيق.';
    if (avg >= 12) return 'مستوى جيد، يمكن تحقيق الأفضل.';
    if (avg >= 10) return 'مستوى متوسط، يتطلب مزيداً من المجهود.';
    return 'مستوى غير كافٍ، يتوجب مضاعفة الجهد والمواكبة.';
  }

  Map<String, dynamic> toMap(bool includeActivities) => {
        'index': index,
        'code': code,
        'name': fullName,
        'exam1': exam1,
        'exam2': exam2,
        'exam3': exam3,
        'participation': participation,
        'absence_score': absenceScore,
        'preparation': preparation,
        'behavior': behavior,
        'activities_total': activitiesTotal,
        'average': double.parse(average(includeActivities).toStringAsFixed(2)),
        'remark': remark(includeActivities),
        'absent_today': isAbsentToday,
      };
}

/// ورقة التنقيط والأنشطة المندمجة الإلكترونية:
/// - استيراد مباشر لملف Excel من مسار مع اكتشاف تلقائي لعمود الأنشطة المندمجة
/// - عرض إلكتروني شبيه بجدول Excel + خيار بطاقات للهاتف الصغير
/// - بحث سريع بزر Space لتسجيل الغياب أو الوصول السريع للتلميذ
/// - مزامنة تلقائية للغياب مع بوابة الغياب في التدبير الإداري
/// - مزامنة تلقائية للنقط مع تطبيق أولياء الأمور
/// - تصدير فوري: Excel / PDF / Word
class TeacherMarkSheetScreen extends StatefulWidget {
  final String className;
  final String teacherName;
  final String subjectName;
  final List<dynamic> allStudents;
  final List<dynamic> allNotes;
  final bool Function(String, String) subjectsMatch;

  const TeacherMarkSheetScreen({
    super.key,
    required this.className,
    required this.teacherName,
    required this.subjectName,
    required this.allStudents,
    required this.allNotes,
    required this.subjectsMatch,
  });

  @override
  State<TeacherMarkSheetScreen> createState() => _TeacherMarkSheetScreenState();
}

class _TeacherMarkSheetScreenState extends State<TeacherMarkSheetScreen> {
  static const List<String> _hourLabels = [
    '08-09',
    '09-10',
    '10-11',
    '11-12',
    '14-15',
    '15-16',
    '16-17',
    '17-18',
  ];

  final TextEditingController _quickCtrl = TextEditingController();
  final FocusNode _quickFocus = FocusNode();

  List<MarkSheetEntry> _entries = [];
  bool _loading = true;
  bool _saving = false;
  bool _hasIntegratedActivities = true;
  bool _detectedMassarActivities = false;
  bool _tableView = true;
  int _selectedHourSlot = 0;
  String _searchQuery = '';
  String _schoolName = 'المؤسسة التعليمية';
  String _semesterLabel = 'الدورة 1';
  String _statusBanner = '';

  @override
  void initState() {
    super.initState();
    _initSheet();
  }

  @override
  void dispose() {
    _quickCtrl.dispose();
    _quickFocus.dispose();
    super.dispose();
  }

  String _norm(String s) => s
      .trim()
      .toLowerCase()
      .replaceAll(RegExp(r'[أإآ]'), 'ا')
      .replaceAll('ة', 'ه')
      .replaceAll('ى', 'ي')
      .replaceAll(RegExp(r'\s+'), ' ');

  Future<void> _initSheet() async {
    final ctx = await TeacherCloudService.loadTeacherContext();
    _schoolName = ctx['school_name'] ?? 'المؤسسة التعليمية';

    final saved = await TeacherCloudService.loadTeacherMarkSheet(
      className: widget.className,
      subjectName: widget.subjectName,
    );

    final dailyAbs = await TeacherAbsenceSync.loadDailyClassSession(
      className: widget.className,
      date: DateTime.now(),
    );

    final classStudents = widget.allStudents
        .whereType<Map>()
        .where((s) =>
            (s['class'] ?? s['classe'] ?? '').toString().trim() ==
            widget.className.trim())
        .toList()
      ..sort((a, b) => (a['name'] ?? a['full_name'] ?? '')
          .toString()
          .compareTo((b['name'] ?? b['full_name'] ?? '').toString()));

    final savedMap = <String, Map<String, dynamic>>{};
    if (saved != null && saved['rows'] is List) {
      _hasIntegratedActivities = saved['has_integrated_activities'] != false;
      _semesterLabel = (saved['semester'] ?? 'الدورة 1').toString();
      for (final r in saved['rows'] as List) {
        if (r is Map) {
          final c = (r['code'] ?? '').toString().trim().toUpperCase();
          if (c.isNotEmpty) savedMap[c] = Map<String, dynamic>.from(r);
        }
      }
    }

    int idx = 1;
    final list = <MarkSheetEntry>[];
    for (final st in classStudents) {
      final code = (st['code'] ?? st['massar'] ?? '').toString().trim();
      final name = (st['name'] ?? st['full_name'] ?? '').toString().trim();
      final codeUp = code.toUpperCase();

      final prev = savedMap[codeUp];
      double? e1 = (prev?['exam1'] as num?)?.toDouble();
      double? e2 = (prev?['exam2'] as num?)?.toDouble();
      double? e3 = (prev?['exam3'] as num?)?.toDouble();

      if (prev == null) {
        for (final n in widget.allNotes.whereType<Map>()) {
          final nc = (n['code'] ?? '').toString().trim().toUpperCase();
          final ns = (n['subject'] ?? '').toString().trim();
          if (nc == codeUp && widget.subjectsMatch(ns, widget.subjectName)) {
            final v = double.tryParse(
                (n['note'] ?? '').toString().replaceAll(',', '.'));
            final exNum = int.tryParse('${n['exam_number'] ?? 1}') ?? 1;
            if (exNum == 1) {
              e1 = v;
            } else if (exNum == 2) {
              e2 = v;
            } else if (exNum == 3) {
              e3 = v;
            } else {
              e1 ??= v;
            }
          }
        }
      }

      final absRec = dailyAbs[code] ?? dailyAbs[codeUp];
      bool absentNow = false;
      if (absRec != null && absRec['hours'] is List) {
        final hrs = absRec['hours'] as List;
        absentNow =
            _selectedHourSlot < hrs.length && hrs[_selectedHourSlot] == true;
      }

      list.add(MarkSheetEntry(
        index: idx++,
        code: code,
        fullName: name,
        exam1: e1,
        exam2: e2,
        exam3: e3,
        participation: (prev?['participation'] as num?)?.toDouble() ?? 5.0,
        absenceScore: (prev?['absence_score'] as num?)?.toDouble() ?? 5.0,
        preparation: (prev?['preparation'] as num?)?.toDouble() ?? 5.0,
        behavior: (prev?['behavior'] as num?)?.toDouble() ?? 5.0,
        isAbsentToday: absentNow,
      ));
    }

    if (mounted) {
      setState(() {
        _entries = list;
        _tableView = MediaQuery.of(context).size.width >= 680;
        _loading = false;
      });
    }
  }

  Future<void> _saveAndSyncMarks({bool silent = false}) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await TeacherCloudService.saveTeacherMarkSheet(
        className: widget.className,
        subjectName: widget.subjectName,
        teacherName: widget.teacherName,
        hasIntegratedActivities: _hasIntegratedActivities,
        semesterLabel: _semesterLabel,
        studentRows: _entries.map((e) => e.toMap(_hasIntegratedActivities)).toList(),
      );
      if (!silent && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text(
              '✅ تم حفظ ورقة التنقيط ومزامنتها تلقائياً مع تطبيق أولياء الأمور'),
          backgroundColor: Color(0xFF15803D),
        ));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// استيراد ملف Excel الخاص بمسار للتحقق من وجود عمود الأنشطة المندمجة واستخراج اللائحة النهائية
  Future<void> _importMassarExcel() async {
    try {
      const group = XTypeGroup(
        label: 'Excel',
        extensions: ['xlsx'],
      );
      final file = await openFile(acceptedTypeGroups: [group]);
      if (file == null) return;

      final bytes = await file.readAsBytes();
      final excel = Excel.decodeBytes(bytes);

      int codeCol = -1;
      int nameCol = -1;
      final examCols = <int, int>{}; // colIdx -> exam number (1/2/3)
      int actCol = -1;
      int headerRowIdx = -1;
      Sheet? targetSheet;

      for (final tableName in excel.tables.keys) {
        final sheet = excel.tables[tableName];
        if (sheet == null || sheet.maxRows < 3) continue;

        for (int r = 0; r < sheet.maxRows && r < 25; r++) {
          final row = sheet.rows[r];
          int tmpCode = -1;
          int tmpName = -1;
          int tmpAct = -1;
          final tmpExams = <int, int>{};

          for (int c = 0; c < row.length; c++) {
            final cellStr = _norm((row[c]?.value ?? '').toString());
            if (cellStr.isEmpty) continue;

            if (cellStr.contains('مسار') ||
                cellStr.contains('massar') ||
                cellStr.contains('cne') ||
                cellStr == 'code') {
              tmpCode = c;
            } else if (cellStr.contains('الاسم') ||
                cellStr.contains('النسب') ||
                cellStr.contains('nom') ||
                cellStr.contains('تلميذ')) {
              tmpName = c;
            } else if (cellStr.contains('الانشطه') ||
                cellStr.contains('انشطه') ||
                cellStr.contains('activit') ||
                cellStr.contains('مندمجه')) {
              tmpAct = c;
            } else if (cellStr.contains('فرض') ||
                cellStr.contains('نقطه') ||
                cellStr.contains('devoir') ||
                cellStr.contains('note') ||
                cellStr.contains('cc')) {
              if (cellStr.contains('1') || cellStr.contains('اول')) {
                tmpExams[c] = 1;
              } else if (cellStr.contains('2') || cellStr.contains('ثان')) {
                tmpExams[c] = 2;
              } else if (cellStr.contains('3') || cellStr.contains('ثالث')) {
                tmpExams[c] = 3;
              } else {
                tmpExams[c] = tmpExams.length + 1;
              }
            }
          }

          if (tmpCode != -1 && (tmpName != -1 || tmpExams.isNotEmpty)) {
            targetSheet = sheet;
            headerRowIdx = r;
            codeCol = tmpCode;
            nameCol = tmpName;
            actCol = tmpAct;
            examCols
              ..clear()
              ..addAll(tmpExams);
            break;
          }
        }
        if (targetSheet != null) break;
      }

      if (targetSheet == null || headerRowIdx == -1) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text(
                '⚠️ تعذر قراءة الأعمدة. تأكد أن الملف بصيغة .xlsx من مسار ويحتوي على عمود رمز مسار والنقط.'),
            backgroundColor: Colors.orange,
          ));
        }
        return;
      }

      final byCode = {
        for (final e in _entries) e.code.trim().toUpperCase(): e,
      };
      final List<MarkSheetEntry> importedList = [];
      int updated = 0;

      for (int r = headerRowIdx + 1; r < targetSheet.maxRows; r++) {
        final row = targetSheet.rows[r];
        if (codeCol >= row.length) continue;
        final code = (row[codeCol]?.value ?? '').toString().trim();
        if (code.isEmpty || code.length < 4) continue;
        final codeUp = code.toUpperCase();
        final name = (nameCol != -1 && nameCol < row.length)
            ? (row[nameCol]?.value ?? '').toString().trim()
            : '';

        double? readNum(int c) {
          if (c < 0 || c >= row.length) return null;
          final raw = (row[c]?.value ?? '')
              .toString()
              .trim()
              .replaceAll(',', '.');
          final v = double.tryParse(raw);
          if (v == null || v < 0 || v > 20) return null;
          return v;
        }

        final entry = byCode[codeUp] ??
            MarkSheetEntry(
              index: importedList.length + 1,
              code: code,
              fullName: name.isNotEmpty ? name : code,
            );

        examCols.forEach((colIdx, exNum) {
          final val = readNum(colIdx);
          if (val != null) {
            if (exNum == 1) entry.exam1 = val;
            if (exNum == 2) entry.exam2 = val;
            if (exNum == 3) entry.exam3 = val;
          }
        });

        if (actCol != -1) {
          final actVal = readNum(actCol);
          if (actVal != null) {
            final q = (actVal / 4).clamp(0.0, 5.0);
            entry.participation = q;
            entry.absenceScore = q;
            entry.preparation = q;
            entry.behavior = q;
          }
        }

        entry.index = importedList.length + 1;
        importedList.add(entry);
        updated++;
      }

      if (importedList.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('⚠️ لم يتم العثور على صفوف تلاميذ صالحة في الملف.'),
            backgroundColor: Colors.orange,
          ));
        }
        return;
      }

      final hasActInMassar = actCol != -1;
      bool enableAct = hasActInMassar;

      if (mounted && !hasActInMassar) {
        final choice = await showDialog<bool>(
          context: context,
          builder: (ctx) => Directionality(
            textDirection: TextDirection.rtl,
            child: AlertDialog(
              backgroundColor: TeacherThemeHelper.surface(ctx),
              title: Text(
                'تم استيراد $updated تلميذ بنجاح ✅',
                style: TextStyle(
                    color: TeacherThemeHelper.textPrimary(ctx),
                    fontSize: 15,
                    fontWeight: FontWeight.bold),
              ),
              content: Text(
                'لم يُكتشف عمود «الأنشطة المندمجة» في هذا الملف المستورد من مسار.\n\nهل ترغب في إضافة خانات الأنشطة المندمجة (المشاركة + المواظبة + التحضير + السلوك والتحفيز) داخل ورقة التنقيط الإلكترونية؟',
                style: TextStyle(
                    color: TeacherThemeHelper.textSecondary(ctx),
                    fontSize: 13,
                    height: 1.5),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('بدون أنشطة (الفروض فقط)'),
                ),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF0F766E)),
                  onPressed: () => Navigator.pop(ctx, true),
                  icon: const Icon(Icons.add_task, color: Colors.white, size: 18),
                  label: const Text('نعم، أضف الأنشطة',
                      style: TextStyle(color: Colors.white)),
                ),
              ],
            ),
          ),
        );
        enableAct = choice ?? true;
      }

      setState(() {
        _entries = importedList;
        _detectedMassarActivities = hasActInMassar;
        _hasIntegratedActivities = enableAct;
        _statusBanner = hasActInMassar
            ? '✅ تم استيراد $updated تلميذ — يحتوي الملف على الأنشطة المندمجة'
            : '✅ تم استيراد $updated تلميذ — ${enableAct ? "تمت إضافة الأنشطة المندمجة اختيارياً" : "وضع الفروض فقط"}';
      });

      await _saveAndSyncMarks(silent: true);

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(
              '$_statusBanner ومزامنة النقط تلقائياً مع تطبيق أولياء الأمور!'),
          backgroundColor: const Color(0xFF15803D),
        ));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('❌ خطأ أثناء قراءة ملف Excel: $e'),
          backgroundColor: Colors.red,
        ));
      }
    }
  }

  Future<void> _toggleAbsence(MarkSheetEntry st, bool absent) async {
    setState(() {
      st.isAbsentToday = absent;
      if (absent && st.absenceScore >= 0.5) {
        st.absenceScore = (st.absenceScore - 0.5).clamp(0.0, 5.0);
      }
      _statusBanner = absent
          ? '🔴 غياب مسجل ومُزامن إدارياً: ${st.fullName} (${_hourLabels[_selectedHourSlot]})'
          : '↩️ تم إلغاء غياب: ${st.fullName}';
    });

    await TeacherAbsenceSync.recordAbsenceFromMarkSheet(
      className: widget.className,
      studentCode: st.code,
      studentName: st.fullName,
      hourSlotIndex: _selectedHourSlot,
      isAbsent: absent,
      teacherName: widget.teacherName,
    );
    await _saveAndSyncMarks(silent: true);
  }

  void _handleQuickInputChanged(String val) {
    if (val.endsWith(' ')) {
      final q = _norm(val);
      if (q.isNotEmpty) {
        final match = _findFirstMatch(q);
        if (match != null) {
          _toggleAbsence(match, !match.isAbsentToday);
          _quickCtrl.clear();
          _searchQuery = '';
          _quickFocus.requestFocus();
          return;
        }
      }
    }
    setState(() => _searchQuery = _norm(val));
  }

  MarkSheetEntry? _findFirstMatch(String q) {
    if (RegExp(r'^\d+$').hasMatch(q)) {
      final n = int.tryParse(q);
      for (final e in _entries) {
        if (e.index == n) return e;
      }
    }
    for (final e in _entries) {
      if (_norm(e.code).startsWith(q) || _norm(e.fullName).contains(q)) {
        return e;
      }
    }
    return null;
  }

  Future<void> _editGradeDialog(
    MarkSheetEntry st,
    String label,
    double? current,
    double maxVal,
    ValueChanged<double?> onSave,
  ) async {
    final ctrl = TextEditingController(
      text: current == null ? '' : current.toString(),
    );
    final res = await showDialog<String>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: TeacherThemeHelper.surface(ctx),
          title: Text(
            '$label — ${st.fullName}',
            style: TextStyle(
                color: TeacherThemeHelper.textPrimary(ctx),
                fontSize: 14,
                fontWeight: FontWeight.bold),
          ),
          content: TextField(
            controller: ctrl,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            style: TextStyle(color: TeacherThemeHelper.textPrimary(ctx)),
            decoration: InputDecoration(
              labelText: 'أدخل قيمة بين 0 و ${maxVal.toStringAsFixed(0)}',
              filled: true,
              fillColor: TeacherThemeHelper.surfaceAlt(ctx),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
            ),
            onSubmitted: (v) => Navigator.pop(ctx, v),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('إلغاء'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF0F766E)),
              onPressed: () => Navigator.pop(ctx, ctrl.text),
              child: const Text('حفظ', style: TextStyle(color: Colors.white)),
            ),
          ],
        ),
      ),
    );
    if (res != null) {
      final clean = res.trim().replaceAll(',', '.');
      if (clean.isEmpty) {
        onSave(null);
      } else {
        final v = double.tryParse(clean);
        if (v != null && v >= 0 && v <= maxVal) {
          onSave(v);
        }
      }
      setState(() {});
      await _saveAndSyncMarks(silent: true);
    }
  }

  List<MarkSheetEntry> get _visibleEntries {
    if (_searchQuery.isEmpty) return _entries;
    if (RegExp(r'^\d+$').hasMatch(_searchQuery)) {
      final n = int.tryParse(_searchQuery);
      return _entries
          .where((e) => e.index == n || '${e.index}'.startsWith(_searchQuery))
          .toList();
    }
    return _entries
        .where((e) =>
            _norm(e.fullName).contains(_searchQuery) ||
            _norm(e.code).contains(_searchQuery))
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    final visible = _visibleEntries;
    final absentCount = _entries.where((e) => e.isAbsentToday).length;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: const Color(0xFF0F766E),
          foregroundColor: Colors.white,
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('ورقة التنقيط — ${widget.className}',
                  style: const TextStyle(
                      fontSize: 15, fontWeight: FontWeight.bold)),
              Text(
                '${widget.subjectName} • ${_entries.length} تلميذ • الغياب: $absentCount',
                style: const TextStyle(fontSize: 11, color: Colors.white70),
              ),
            ],
          ),
          actions: [
            IconButton(
              tooltip: _tableView ? 'عرض بطاقات' : 'عرض جدول إلكتروني',
              icon: Icon(_tableView ? Icons.view_agenda : Icons.table_chart),
              onPressed: () => setState(() => _tableView = !_tableView),
            ),
            IconButton(
              tooltip: 'استيراد ملف مسار Excel',
              icon: const Icon(Icons.upload_file),
              onPressed: _importMassarExcel,
            ),
            PopupMenuButton<String>(
              tooltip: 'تصدير ورقة التنقيط',
              icon: const Icon(Icons.download),
              onSelected: (kind) async {
                final messenger = ScaffoldMessenger.of(context);
                final maps = _entries
                    .map((e) => e.toMap(_hasIntegratedActivities))
                    .toList();
                if (kind == 'excel') {
                  final p = await TeacherExportService.exportMarkSheetExcel(
                    className: widget.className,
                    subjectName: widget.subjectName,
                    teacherName: widget.teacherName,
                    includeActivities: _hasIntegratedActivities,
                    rows: maps,
                  );
                  if (p != null) {
                    messenger.showSnackBar(SnackBar(
                      content: Text('✅ تم تصدير Excel: $p'),
                      backgroundColor: Colors.green,
                    ));
                  } else if (kIsWeb) {
                    messenger.showSnackBar(const SnackBar(
                      content: Text('التصدير إلى ملف مدعوم على الهاتف والحاسوب.'),
                    ));
                  }
                } else if (kind == 'word') {
                  final p = await TeacherExportService.exportMarkSheetWord(
                    schoolName: _schoolName,
                    className: widget.className,
                    subjectName: widget.subjectName,
                    teacherName: widget.teacherName,
                    includeActivities: _hasIntegratedActivities,
                    rows: maps,
                  );
                  if (p != null) {
                    messenger.showSnackBar(SnackBar(
                      content: Text('✅ تم تصدير Word (.doc): $p'),
                      backgroundColor: Colors.green,
                    ));
                  }
                } else if (kind == 'pdf') {
                  await TeacherExportService.printMarkSheetPdf(
                    schoolName: _schoolName,
                    className: widget.className,
                    subjectName: widget.subjectName,
                    teacherName: widget.teacherName,
                    includeActivities: _hasIntegratedActivities,
                    rows: maps,
                  );
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(
                  value: 'excel',
                  child: ListTile(
                    dense: true,
                    leading: Icon(Icons.grid_on, color: Color(0xFF15803D)),
                    title: Text('تصدير Excel (.xlsx)'),
                  ),
                ),
                PopupMenuItem(
                  value: 'pdf',
                  child: ListTile(
                    dense: true,
                    leading: Icon(Icons.picture_as_pdf, color: Colors.red),
                    title: Text('طباعة / تصدير PDF'),
                  ),
                ),
                PopupMenuItem(
                  value: 'word',
                  child: ListTile(
                    dense: true,
                    leading: Icon(Icons.description, color: Color(0xFF1D4ED8)),
                    title: Text('تصدير Word (.doc)'),
                  ),
                ),
              ],
            ),
            IconButton(
              tooltip: 'حفظ ومزامنة النقط مع تطبيق الأولياء',
              icon: _saving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Colors.white),
                    )
                  : const Icon(Icons.cloud_upload),
              onPressed: () => _saveAndSyncMarks(),
            ),
          ],
        ),
        body: Container(
          decoration: BoxDecoration(
            gradient: TeacherThemeHelper.pageGradient(context),
          ),
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : Column(
                  children: [
                    // شريط البحث السريع + الاستيراد + الأنشطة المندمجة
                    Container(
                      padding: const EdgeInsets.all(10),
                      color: TeacherThemeHelper.surface(context),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: _quickCtrl,
                                  focusNode: _quickFocus,
                                  onChanged: _handleQuickInputChanged,
                                  style: TextStyle(
                                      color: TeacherThemeHelper.textPrimary(
                                          context),
                                      fontSize: 12.5),
                                  decoration: InputDecoration(
                                    hintText:
                                        'بحث سريع برقم الترتيب أو الاسم + Space لتسجيل/إلغاء الغياب...',
                                    hintStyle: TextStyle(
                                        color:
                                            TeacherThemeHelper.textSecondary(
                                                context),
                                        fontSize: 11),
                                    prefixIcon: Icon(Icons.search,
                                        color: TeacherThemeHelper.accentLink(
                                            context),
                                        size: 18),
                                    filled: true,
                                    fillColor:
                                        TeacherThemeHelper.surfaceAlt(context),
                                    isDense: true,
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              DropdownButton<int>(
                                value: _selectedHourSlot,
                                dropdownColor:
                                    TeacherThemeHelper.surface(context),
                                style: TextStyle(
                                    color: TeacherThemeHelper.accentTitle(
                                        context),
                                    fontWeight: FontWeight.bold,
                                    fontSize: 12),
                                items: List.generate(
                                  _hourLabels.length,
                                  (i) => DropdownMenuItem(
                                    value: i,
                                    child: Text(_hourLabels[i]),
                                  ),
                                ),
                                onChanged: (v) {
                                  if (v != null) {
                                    setState(() => _selectedHourSlot = v);
                                    _initSheet();
                                  }
                                },
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              ActionChip(
                                avatar: const Icon(Icons.upload_file, size: 16),
                                label: const Text('استيراد Excel من مسار',
                                    style: TextStyle(fontSize: 11.5)),
                                onPressed: _importMassarExcel,
                              ),
                              FilterChip(
                                label: Text(
                                  _detectedMassarActivities
                                      ? 'الأنشطة المندمجة (مكتشفة من مسار)'
                                      : 'الأنشطة المندمجة (اختيارية)',
                                  style: const TextStyle(fontSize: 11),
                                ),
                                selected: _hasIntegratedActivities,
                                onSelected: (v) {
                                  setState(
                                      () => _hasIntegratedActivities = v);
                                  _saveAndSyncMarks(silent: true);
                                },
                              ),
                              IconButton(
                                tooltip: 'ما المقصود بالأنشطة المندمجة؟',
                                icon: Icon(Icons.help_outline,
                                    size: 19,
                                    color: TeacherThemeHelper.accentLink(
                                        context)),
                                onPressed: () => showDialog(
                                  context: context,
                                  builder: (ctx) => Directionality(
                                    textDirection: TextDirection.rtl,
                                    child: AlertDialog(
                                      backgroundColor:
                                          TeacherThemeHelper.surface(ctx),
                                      title: Text(
                                          'ما المقصود بالأنشطة المندمجة؟',
                                          style: TextStyle(
                                              color: TeacherThemeHelper
                                                  .textPrimary(ctx),
                                              fontSize: 15,
                                              fontWeight: FontWeight.bold)),
                                      content: Text(
                                        'تشمل الأنشطة المندمجة (مجموع 20 نقطة = 25% من معدل الدورة) أربع مكونات:\n'
                                        '• المشاركة والتفاعل داخل القسم (/5)\n'
                                        '• المواظبة والانضباط للغياب (/5)\n'
                                        '• التحضير وإنجاز الواجبات (/5)\n'
                                        '• السلوك والتحفيز التربوي (/5)\n\n'
                                        'عند استيراد ملف Excel من مسار يكشف التطبيق تلقائياً إن كان عمود الأنشطة موجوداً، كما يمكنك إضافتها أو تعطيلها بحرية.\n'
                                        'وعند تسجيل الغياب بزر Space أو زر «غياب»، يُرسل تلقائياً إلى بوابة الغياب في تطبيق التدبير الإداري.',
                                        style: TextStyle(
                                            color: TeacherThemeHelper
                                                .textSecondary(ctx),
                                            fontSize: 12.5,
                                            height: 1.55),
                                      ),
                                      actions: [
                                        TextButton(
                                          onPressed: () => Navigator.pop(ctx),
                                          child: const Text('فهمت'),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          if (_statusBanner.isNotEmpty) ...[
                            const SizedBox(height: 6),
                            Text(
                              _statusBanner,
                              style: TextStyle(
                                  color: TeacherThemeHelper.accentLink(context),
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const Divider(height: 1),
                    Expanded(
                      child: visible.isEmpty
                          ? Center(
                              child: Text(
                                'لا توجد نتائج مطابقة. اضغط «استيراد Excel من مسار» أو تحقق من التلاميذ.',
                                style: TextStyle(
                                    color: TeacherThemeHelper.textSecondary(
                                        context)),
                                textAlign: TextAlign.center,
                              ),
                            )
                          : _tableView
                              ? _buildElectronicTable(visible)
                              : _buildCardsList(visible),
                    ),
                  ],
                ),
        ),
      ),
    );
  }

  Widget _buildElectronicTable(List<MarkSheetEntry> rows) {
    final light = TeacherThemeHelper.isLight(context);
    return Scrollbar(
      thumbVisibility: true,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: SingleChildScrollView(
          child: DataTable(
            headingRowColor: WidgetStatePropertyAll(
              light ? const Color(0xFFDBEAFE) : const Color(0xFF1E3A8A),
            ),
            columnSpacing: 14,
            dataRowMinHeight: 42,
            dataRowMaxHeight: 50,
            border: TableBorder.all(
              color: TeacherThemeHelper.border(context),
              width: 0.6,
            ),
            columns: [
              const DataColumn(label: Text('ر.ت')),
              const DataColumn(label: Text('مسار')),
              const DataColumn(label: Text('الاسم الكامل')),
              const DataColumn(label: Text('غياب')),
              const DataColumn(label: Text('ف1')),
              const DataColumn(label: Text('ف2')),
              const DataColumn(label: Text('ف3')),
              if (_hasIntegratedActivities) ...[
                const DataColumn(label: Text('مشاركة/5')),
                const DataColumn(label: Text('مواظبة/5')),
                const DataColumn(label: Text('تحضير/5')),
                const DataColumn(label: Text('سلوك/5')),
              ],
              const DataColumn(label: Text('المعدل/20')),
              const DataColumn(label: Text('الملاحظة')),
            ],
            rows: rows.map((st) {
              final avg = st.average(_hasIntegratedActivities);
              return DataRow(
                color: WidgetStatePropertyAll(
                  st.isAbsentToday
                      ? (light
                          ? const Color(0xFFFEE2E2)
                          : const Color(0xFF450A0A))
                      : null,
                ),
                cells: [
                  DataCell(Text('${st.index}')),
                  DataCell(Text(st.code,
                      style: const TextStyle(fontSize: 11.5))),
                  DataCell(SizedBox(
                    width: 170,
                    child: Text(st.fullName,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.bold)),
                  )),
                  DataCell(
                    Checkbox(
                      value: st.isAbsentToday,
                      activeColor: Colors.red,
                      onChanged: (v) => _toggleAbsence(st, v == true),
                    ),
                  ),
                  DataCell(
                    InkWell(
                      onTap: () => _editGradeDialog(
                          st, 'الفرض 1', st.exam1, 20, (v) => st.exam1 = v),
                      child: Text(st.exam1?.toStringAsFixed(2) ?? '—'),
                    ),
                  ),
                  DataCell(
                    InkWell(
                      onTap: () => _editGradeDialog(
                          st, 'الفرض 2', st.exam2, 20, (v) => st.exam2 = v),
                      child: Text(st.exam2?.toStringAsFixed(2) ?? '—'),
                    ),
                  ),
                  DataCell(
                    InkWell(
                      onTap: () => _editGradeDialog(
                          st, 'الفرض 3', st.exam3, 20, (v) => st.exam3 = v),
                      child: Text(st.exam3?.toStringAsFixed(2) ?? '—'),
                    ),
                  ),
                  if (_hasIntegratedActivities) ...[
                    DataCell(
                      InkWell(
                        onTap: () => _editGradeDialog(
                            st,
                            'المشاركة',
                            st.participation,
                            5,
                            (v) => st.participation = v ?? 0),
                        child: Text(st.participation.toStringAsFixed(1)),
                      ),
                    ),
                    DataCell(
                      InkWell(
                        onTap: () => _editGradeDialog(
                            st,
                            'المواظبة',
                            st.absenceScore,
                            5,
                            (v) => st.absenceScore = v ?? 0),
                        child: Text(st.absenceScore.toStringAsFixed(1)),
                      ),
                    ),
                    DataCell(
                      InkWell(
                        onTap: () => _editGradeDialog(
                            st,
                            'التحضير',
                            st.preparation,
                            5,
                            (v) => st.preparation = v ?? 0),
                        child: Text(st.preparation.toStringAsFixed(1)),
                      ),
                    ),
                    DataCell(
                      InkWell(
                        onTap: () => _editGradeDialog(
                            st,
                            'السلوك والتحفيز',
                            st.behavior,
                            5,
                            (v) => st.behavior = v ?? 0),
                        child: Text(st.behavior.toStringAsFixed(1)),
                      ),
                    ),
                  ],
                  DataCell(
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: avg >= 10
                            ? const Color(0xFF15803D)
                            : const Color(0xFFDC2626),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        avg.toStringAsFixed(2),
                        style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 11.5),
                      ),
                    ),
                  ),
                  DataCell(SizedBox(
                    width: 210,
                    child: Text(st.remark(_hasIntegratedActivities),
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 11)),
                  )),
                ],
              );
            }).toList(),
          ),
        ),
      ),
    );
  }

  Widget _buildCardsList(List<MarkSheetEntry> rows) {
    final light = TeacherThemeHelper.isLight(context);
    return ListView.builder(
      padding: const EdgeInsets.all(10),
      itemCount: rows.length,
      itemBuilder: (_, idx) {
        final st = rows[idx];
        final avg = st.average(_hasIntegratedActivities);
        return Card(
          color: st.isAbsentToday
              ? (light ? const Color(0xFFFEE2E2) : const Color(0xFF450A0A))
              : TeacherThemeHelper.surface(context),
          margin: const EdgeInsets.symmetric(vertical: 5),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${st.index}. ${st.fullName}',
                        style: TextStyle(
                            color: TeacherThemeHelper.textPrimary(context),
                            fontWeight: FontWeight.bold,
                            fontSize: 13.5),
                      ),
                    ),
                    ActionChip(
                      backgroundColor: st.isAbsentToday
                          ? const Color(0xFFDC2626)
                          : TeacherThemeHelper.cardMuted(context),
                      label: Text(
                        st.isAbsentToday ? 'غائب ✓' : 'تسجيل غياب',
                        style: TextStyle(
                            color: st.isAbsentToday
                                ? Colors.white
                                : TeacherThemeHelper.textPrimary(context),
                            fontSize: 10.5,
                            fontWeight: FontWeight.bold),
                      ),
                      onPressed: () => _toggleAbsence(st, !st.isAbsentToday),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: avg >= 10
                            ? const Color(0xFF15803D)
                            : const Color(0xFFDC2626),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        avg.toStringAsFixed(2),
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11.5,
                            fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    _gradeChip(
                        'ف1', st.exam1, () => _editGradeDialog(st, 'الفرض 1', st.exam1, 20, (v) => st.exam1 = v)),
                    _gradeChip(
                        'ف2', st.exam2, () => _editGradeDialog(st, 'الفرض 2', st.exam2, 20, (v) => st.exam2 = v)),
                    _gradeChip(
                        'ف3', st.exam3, () => _editGradeDialog(st, 'الفرض 3', st.exam3, 20, (v) => st.exam3 = v)),
                  ],
                ),
                if (_hasIntegratedActivities) ...[
                  const Divider(),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      _counter('المشاركة', st.participation, (v) async {
                        setState(() => st.participation = v);
                        await _saveAndSyncMarks(silent: true);
                      }),
                      _counter('المواظبة', st.absenceScore, (v) async {
                        setState(() => st.absenceScore = v);
                        await _saveAndSyncMarks(silent: true);
                      }),
                      _counter('التحضير', st.preparation, (v) async {
                        setState(() => st.preparation = v);
                        await _saveAndSyncMarks(silent: true);
                      }),
                      _counter('السلوك', st.behavior, (v) async {
                        setState(() => st.behavior = v);
                        await _saveAndSyncMarks(silent: true);
                      }),
                    ],
                  ),
                ],
                const SizedBox(height: 6),
                Text(
                  st.remark(_hasIntegratedActivities),
                  style: TextStyle(
                      color: TeacherThemeHelper.accentTitle(context),
                      fontSize: 11),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _gradeChip(String label, double? val, VoidCallback onTap) {
    return ActionChip(
      label: Text('$label: ${val?.toStringAsFixed(2) ?? '—'}',
          style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold)),
      onPressed: onTap,
    );
  }

  Widget _counter(String title, double val, ValueChanged<double> onChanged) {
    return Column(
      children: [
        Text(title,
            style: TextStyle(
                color: TeacherThemeHelper.textSecondary(context),
                fontSize: 10.5)),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            InkWell(
              onTap: () {
                if (val > 0) onChanged((val - 1).clamp(0, 5));
              },
              child: const Icon(Icons.remove_circle_outline,
                  color: Colors.redAccent, size: 18),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 5),
              child: Text(
                val.toStringAsFixed(0),
                style: TextStyle(
                    color: TeacherThemeHelper.textPrimary(context),
                    fontWeight: FontWeight.bold,
                    fontSize: 12),
              ),
            ),
            InkWell(
              onTap: () {
                if (val < 5) onChanged((val + 1).clamp(0, 5));
              },
              child: const Icon(Icons.add_circle_outline,
                  color: Colors.green, size: 18),
            ),
          ],
        ),
      ],
    );
  }
}
