part of 'main.dart';

// --- grade_entry_tool_page.dart ---
class GradeEntryToolPage extends StatefulWidget {
  final String schoolName;
  const GradeEntryToolPage({super.key, this.schoolName = ''});

  @override
  State<GradeEntryToolPage> createState() => _GradeEntryToolPageState();
}

class _GradeEntryToolPageState extends State<GradeEntryToolPage> {
  final List<Map<String, dynamic>> _students = [];
  String _className = '';
  String _subject = '';
  String _semester = 'الدورة الأولى';
  double _maxScale = 20.0;
  int _selectedIndex = 0;
  int _selectedExamIndex = 0; // 0 = ف1, 1 = ف2
  bool _isBusy = false;
  final TextEditingController _gradeCtrl = TextEditingController();
  final TextEditingController _voiceTextCtrl = TextEditingController();

  @override
  void dispose() {
    _gradeCtrl.dispose();
    _voiceTextCtrl.dispose();
    super.dispose();
  }

  Future<void> _importMassarExcel() async {
    const group =
        XTypeGroup(label: 'Massar Grade Excel', extensions: ['xlsx', 'xls']);
    final file = await openFile(acceptedTypeGroups: [group]);
    if (file == null) return;

    setState(() => _isBusy = true);
    try {
      final bytes = await file.readAsBytes();
      final xl = Excel.decodeBytes(bytes);
      final sheetName = xl.tables.keys.firstWhere(
        (k) => k.toLowerCase().contains('note'),
        orElse: () => xl.tables.keys.first,
      );
      final sheet = xl.tables[sheetName];
      if (sheet == null) return;

      String cls = '';
      String subj = '';
      String sem = 'الدورة الأولى';
      int headerRow = -1;

      for (int r = 0; r < sheet.rows.length && r < 20; r++) {
        final vals = sheet.rows[r]
            .map((c) => (c?.value?.toString() ?? '').trim())
            .toList();
        for (int c = 0; c < vals.length; c++) {
          final v = vals[c];
          if (v.contains('القسم')) {
            final next = vals
                .skip(c + 1)
                .firstWhere((x) => x.isNotEmpty && x != ':', orElse: () => '');
            if (next.isNotEmpty) cls = next;
          }
          if (v.contains('المادة')) {
            final next = vals
                .skip(c + 1)
                .firstWhere((x) => x.isNotEmpty && x != ':', orElse: () => '');
            if (next.isNotEmpty) subj = next;
          }
          if (v.contains('الدورة')) {
            final next = vals
                .skip(c + 1)
                .firstWhere((x) => x.isNotEmpty && x != ':', orElse: () => '');
            if (next.isNotEmpty) sem = next;
          }
        }
        if (vals.any((v) =>
            v.contains('رقم التلميذ') ||
            v.contains('إسم التلميذ') ||
            v.contains('اسم التلميذ'))) {
          headerRow = r;
          break;
        }
      }

      final loaded = <Map<String, dynamic>>[];
      if (headerRow >= 0) {
        for (int r = headerRow + 1; r < sheet.rows.length; r++) {
          final row = sheet.rows[r];
          if (row.length < 3) continue;
          String getC(int i) =>
              (i < row.length) ? (row[i]?.value?.toString() ?? '').trim() : '';
          String code = '';
          String name = '';
          for (int c = 0; c < row.length && c < 5; c++) {
            final v = getC(c);
            if (code.isEmpty && RegExp(r'^[A-Za-z]\d{6,12}$').hasMatch(v))
              code = v;
          }
          name = getC(3).isNotEmpty ? getC(3) : getC(2);
          if (code.isEmpty && name.isEmpty) continue;
          loaded.add({'code': code, 'name': name, 'cc1': '', 'cc2': ''});
        }
      }

      setState(() {
        _className = cls;
        _subject = subj;
        _semester = sem;
        _students
          ..clear()
          ..addAll(loaded);
        _selectedIndex = 0;
        _syncControllerFromSelected();
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text('❌ تعذر قراءة ملف مسار: $e'),
              backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  void _syncControllerFromSelected() {
    if (_students.isEmpty ||
        _selectedIndex < 0 ||
        _selectedIndex >= _students.length) {
      _gradeCtrl.clear();
      return;
    }
    final key = _selectedExamIndex == 0 ? 'cc1' : 'cc2';
    _gradeCtrl.text = (_students[_selectedIndex][key] ?? '').toString();
  }

  void _saveCurrentGrade({bool advanceNext = true}) {
    if (_students.isEmpty) return;
    final raw = _gradeCtrl.text.trim().replaceAll(',', '.');
    final val = double.tryParse(raw);
    if (val == null || val < 0 || val > _maxScale) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text('⚠️ أدخل نقطة صحيحة بين 0 و $_maxScale'),
            backgroundColor: Colors.orange),
      );
      return;
    }
    final formatted = val.toStringAsFixed(2);
    final key = _selectedExamIndex == 0 ? 'cc1' : 'cc2';
    setState(() {
      _students[_selectedIndex][key] = formatted;
      if (advanceNext) {
        final nextEmpty = _students.indexWhere(
          (s) => (s[key] ?? '').toString().isEmpty,
          _selectedIndex + 1,
        );
        if (nextEmpty != -1) {
          _selectedIndex = nextEmpty;
        } else if (_selectedIndex < _students.length - 1) {
          _selectedIndex++;
        }
      }
      _syncControllerFromSelected();
    });
  }

  void _adjustQuarter(double delta) {
    final current =
        double.tryParse(_gradeCtrl.text.trim().replaceAll(',', '.')) ?? 0.0;
    final next = (current + delta).clamp(0.0, _maxScale);
    setState(() => _gradeCtrl.text = next.toStringAsFixed(2));
  }

  void _setFraction(String frac) {
    final current =
        double.tryParse(_gradeCtrl.text.trim().replaceAll(',', '.')) ?? 0.0;
    final baseInt = current.floor();
    setState(() => _gradeCtrl.text = '$baseInt$frac');
  }

  /// الكاميرا الذكية لقراءة النقطة المكتوبة بخط اليد عبر CloudAiService
  Future<void> _scanGradeWithCamera() async {
    if (_students.isEmpty) return;
    final picker = ImagePicker();
    final XFile? photo =
        await picker.pickImage(source: ImageSource.camera, imageQuality: 85);
    if (photo == null) return;

    setState(() => _isBusy = true);
    try {
      final bytes = await photo.readAsBytes();
      final res = await CloudAiService.generateFromVision(
        prompt:
            'اقرأ فقط النقطة العددية المكتوبة بخط اليد في هذه الصورة (على سلم $_maxScale). أرجع JSON فقط: {"grade": 14.5}',
        imageBytes: bytes,
        mimeType: 'image/jpeg',
        jsonMode: true,
      );
      final cleaned =
          res.replaceAll('```json', '').replaceAll('```', '').trim();
      final map = jsonDecode(cleaned) as Map<String, dynamic>;
      final g = double.tryParse('${map['grade']}');
      if (g != null && g >= 0 && g <= _maxScale) {
        setState(() => _gradeCtrl.text = g.toStringAsFixed(2));
        _saveCurrentGrade(advanceNext: true);
      } else {
        throw Exception('تعذر استخراج نقطة صالحة');
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text('⚠️ تعذرت قراءة النقطة بالكاميرا: $e'),
              backgroundColor: Colors.orange),
        );
      }
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  /// تحليل النص المنطوق بالعربية/الدارجة/الفرنسية إلى رقم
  void _parseSpokenGrade() {
    final txt = _voiceTextCtrl.text.trim().toLowerCase().replaceAll(',', '.');
    final m = RegExp(r'\d+(\.\d+)?').firstMatch(txt);
    if (m != null) {
      double val = double.tryParse(m.group(0)!) ?? 0.0;
      if (txt.contains('ونص') ||
          txt.contains('ونصف') ||
          txt.contains('et demi')) val += 0.5;
      if (txt.contains('وربع') || txt.contains('quart')) val += 0.25;
      if (val <= _maxScale) {
        setState(() => _gradeCtrl.text = val.toStringAsFixed(2));
        _voiceTextCtrl.clear();
        _saveCurrentGrade(advanceNext: true);
      }
    }
  }

  Future<void> _exportPdf() async {
    final fontData = await rootBundle.load('assets/fonts/Amiri-Regular.ttf');
    final boldData = await rootBundle.load('assets/fonts/Amiri-Bold.ttf');
    final ttf = pw.Font.ttf(fontData);
    final ttfBold = pw.Font.ttf(boldData);

    final doc = pw.Document();
    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        textDirection: pw.TextDirection.rtl,
        theme: pw.ThemeData.withFont(base: ttf, bold: ttfBold),
        build: (ctx) => [
          pw.Center(
            child: pw.Text(
              'ورقة تنقيط المراقبة المستمرة — $_subject ($_className)',
              style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold),
            ),
          ),
          pw.Center(
            child: pw.Text(
                '$_semester | السلم: $_maxScale | التاريخ: ${DateFormat('yyyy-MM-dd').format(DateTime.now())}',
                style: const pw.TextStyle(fontSize: 11)),
          ),
          pw.SizedBox(height: 12),
          pw.TableHelper.fromTextArray(
            headers: ['الفرض 2', 'الفرض 1', 'الاسم الكامل', 'رقم مسار', 'ر.ت'],
            data: List.generate(_students.length, (i) {
              final s = _students[i];
              return [
                '${s['cc2']}',
                '${s['cc1']}',
                '${s['name']}',
                '${s['code']}',
                '${i + 1}'
              ];
            }),
          ),
        ],
      ),
    );
    await Printing.layoutPdf(onLayout: (format) async => doc.save());
  }

  Future<void> _exportExcel() async {
    final excel = Excel.createExcel();
    final sh = excel['NotesCC'];
    excel.delete('Sheet1');
    sh.appendRow([
      TextCellValue('ر.ت'),
      TextCellValue('رقم مسار'),
      TextCellValue('الاسم الكامل'),
      TextCellValue('الفرض 1'),
      TextCellValue('الفرض 2')
    ]);
    for (int i = 0; i < _students.length; i++) {
      final s = _students[i];
      sh.appendRow([
        IntCellValue(i + 1),
        TextCellValue('${s['code']}'),
        TextCellValue('${s['name']}'),
        TextCellValue('${s['cc1']}'),
        TextCellValue('${s['cc2']}')
      ]);
    }
    final bytes = excel.encode();
    if (bytes == null) return;
    final loc = await getSaveLocation(
        suggestedName:
            'fiche_notes_${_className.isEmpty ? "massar" : _className}.xlsx');
    if (loc != null) {
      await File(loc.path).writeAsBytes(bytes, flush: true);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text('✅ تم تصدير ملف مسار Excel إلى: ${loc.path}'),
              backgroundColor: Colors.green),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final current = (_students.isNotEmpty && _selectedIndex < _students.length)
        ? _students[_selectedIndex]
        : null;
    final filledCount = _students
        .where((s) => (s[_selectedExamIndex == 0 ? 'cc1' : 'cc2'] ?? '')
            .toString()
            .isNotEmpty)
        .length;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: const Color(0xFF1D4ED8),
          title: const Text('مسك النقط الذكي (مسار)',
              style: TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.bold,
                  color: Colors.white)),
          centerTitle: true,
          actions: [
            IconButton(
                tooltip: 'استيراد Excel مسار',
                icon: const Icon(Icons.upload_file, color: Color(0xFFFDE047)),
                onPressed: _importMassarExcel),
            IconButton(
                tooltip: 'تصدير PDF',
                icon: const Icon(Icons.picture_as_pdf, color: Colors.white),
                onPressed: _students.isEmpty ? null : _exportPdf),
            IconButton(
                tooltip: 'تصدير Excel',
                icon: const Icon(Icons.table_view, color: Colors.white),
                onPressed: _students.isEmpty ? null : _exportExcel),
          ],
        ),
        body: Container(
          color: Theme.of(context).brightness == Brightness.light
              ? const Color(0xFFF3F4F6)
              : const Color(0xFF111827),
          padding: const EdgeInsets.all(12),
          child: Column(
            children: [
              // شريط التحكم العلوي (السلم + الفرض) داخل حاوية واضحة في الوضعين
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFF1F2937),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        _students.isEmpty
                            ? 'اضغط زر الاستيراد بالأعلى لتحميل ملف مسار'
                            : '$_className | $_subject ($filledCount / ${_students.length})',
                        style: const TextStyle(
                            color: Color(0xFFFDE047),
                            fontWeight: FontWeight.bold,
                            fontSize: 12.5),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    DropdownButton<int>(
                      value: _selectedExamIndex,
                      dropdownColor: const Color(0xFF1F2937),
                      style: const TextStyle(color: Colors.white, fontSize: 12),
                      items: const [
                        DropdownMenuItem(value: 0, child: Text('الفرض 1')),
                        DropdownMenuItem(value: 1, child: Text('الفرض 2')),
                      ],
                      onChanged: (v) => setState(() {
                        _selectedExamIndex = v ?? 0;
                        _syncControllerFromSelected();
                      }),
                    ),
                    const SizedBox(width: 8),
                    DropdownButton<double>(
                      value: _maxScale,
                      dropdownColor: const Color(0xFF1F2937),
                      style: const TextStyle(
                          color: Color(0xFF38BDF8), fontSize: 12),
                      items: const [
                        DropdownMenuItem(value: 10.0, child: Text('سلم /10')),
                        DropdownMenuItem(value: 20.0, child: Text('سلم /20')),
                      ],
                      onChanged: (v) => setState(() => _maxScale = v ?? 20.0),
                    ),
                  ],
                ),
              ),
              if (current != null) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFF1F2937),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFF10B981)),
                  ),
                  child: Column(
                    children: [
                      Text(
                          '${_selectedIndex + 1}. ${current['name']} (${current['code']})',
                          style: const TextStyle(
                              color: Colors.white,
                              fontSize: 14,
                              fontWeight: FontWeight.bold)),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _gradeCtrl,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                      decimal: true),
                              style: const TextStyle(
                                  color: Color(0xFF34D399),
                                  fontSize: 20,
                                  fontWeight: FontWeight.bold),
                              textAlign: TextAlign.center,
                              decoration: InputDecoration(
                                hintText: '0.00',
                                filled: true,
                                fillColor: const Color(0xFF111827),
                                border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(8)),
                                isDense: true,
                              ),
                              onSubmitted: (_) => _saveCurrentGrade(),
                            ),
                          ),
                          const SizedBox(width: 8),
                          ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF15803D)),
                            onPressed: _saveCurrentGrade,
                            icon: const Icon(Icons.check, color: Colors.white),
                            label: const Text('حفظ والتالي',
                                style: TextStyle(color: Colors.white)),
                          ),
                          const SizedBox(width: 6),
                          IconButton(
                            tooltip: 'الكاميرا الذكية (إطار أخضر)',
                            onPressed: _isBusy ? null : _scanGradeWithCamera,
                            icon: const Icon(Icons.camera_alt,
                                color: Color(0xFF34D399), size: 28),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        children: [
                          for (final f in ['.00', '.25', '.50', '.75'])
                            ActionChip(
                              backgroundColor: const Color(0xFF111827),
                              label: Text(f,
                                  style: const TextStyle(
                                      color: Color(0xFF38BDF8),
                                      fontWeight: FontWeight.bold)),
                              onPressed: () => _setFraction(f),
                            ),
                          ActionChip(
                            backgroundColor: const Color(0xFF7F1D1D),
                            label: const Text('-0.25',
                                style: TextStyle(color: Colors.white)),
                            onPressed: () => _adjustQuarter(-0.25),
                          ),
                          ActionChip(
                            backgroundColor: const Color(0xFF14532D),
                            label: const Text('+0.25',
                                style: TextStyle(color: Colors.white)),
                            onPressed: () => _adjustQuarter(0.25),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _voiceTextCtrl,
                              style: const TextStyle(
                                  color: Colors.white, fontSize: 12),
                              decoration: const InputDecoration(
                                hintText:
                                    'الإملاء الصوتي (مثال: 14 ونص / 12 وربع)...',
                                prefixIcon: Icon(Icons.mic,
                                    color: Color(0xFFFDE047), size: 18),
                                isDense: true,
                                border: OutlineInputBorder(),
                              ),
                              onSubmitted: (_) => _parseSpokenGrade(),
                            ),
                          ),
                          const SizedBox(width: 6),
                          IconButton(
                            onPressed: _parseSpokenGrade,
                            icon: const Icon(Icons.arrow_circle_left,
                                color: Color(0xFFFDE047)),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 8),
              Expanded(
                child: _students.isEmpty
                    ? Center(
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF1D4ED8),
                              padding: const EdgeInsets.all(16)),
                          onPressed: _importMassarExcel,
                          icon: const Icon(Icons.upload_file,
                              color: Colors.white),
                          label: const Text(
                              'استيراد ملف مسار (Excel) لبدء المسك',
                              style: TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.bold)),
                        ),
                      )
                    : ListView.builder(
                        itemCount: _students.length,
                        itemBuilder: (ctx, i) {
                          final s = _students[i];
                          final active = i == _selectedIndex;
                          final val =
                              s[_selectedExamIndex == 0 ? 'cc1' : 'cc2'];
                          return Card(
                            color: active
                                ? const Color(0xFF1E3A8A)
                                : const Color(0xFF1F2937),
                            child: ListTile(
                              dense: true,
                              onTap: () => setState(() {
                                _selectedIndex = i;
                                _syncControllerFromSelected();
                              }),
                              leading: Text('${i + 1}',
                                  style: const TextStyle(
                                      color: Color(0xFFFDE047),
                                      fontWeight: FontWeight.bold)),
                              title: Text('${s['name']}',
                                  style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 12.5)),
                              subtitle: Text('${s['code']}',
                                  style: const TextStyle(
                                      color: Colors.white60, fontSize: 10.5)),
                              trailing: Text(
                                (val ?? '').toString().isEmpty
                                    ? '—'
                                    : '$val / ${_maxScale.toInt()}',
                                style: TextStyle(
                                  color: (val ?? '').toString().isEmpty
                                      ? Colors.grey
                                      : const Color(0xFF34D399),
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13,
                                ),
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
    );
  }
}

// --- statistics_portal_page.dart ---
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
    return widget.students
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .where((s) {
      final cls = (s['class'] ?? '').toString().trim();
      if (_selectedLevel != 'الكل' && _extractLevel(cls) != _selectedLevel)
        return false;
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
        monthly +=
            double.tryParse('${m['unjustified_hours'] ?? m['hours'] ?? 0}') ??
                0.0;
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
    atRisk.sort((a, b) => (b['unjustified_hours'] as double)
        .compareTo(a['unjustified_hours'] as double));

    // إحصائيات النقط ومقارنة الفرض 1 و الفرض 2
    final filteredCodes =
        sts.map((e) => (e['code'] ?? '').toString().trim()).toSet();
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
      final noteStr =
          (raw['note'] ?? '').toString().replaceAll(',', '.').trim();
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
      summary.appendRow(
          [TextCellValue('المؤسسة'), TextCellValue(widget.schoolName)]);
      summary.appendRow(
          [TextCellValue('إجمالي التلاميذ'), IntCellValue(st.totalStudents)]);
      summary.appendRow([TextCellValue('الذكور'), IntCellValue(st.males)]);
      summary.appendRow([TextCellValue('الإناث'), IntCellValue(st.females)]);
      summary.appendRow([
        TextCellValue('ساعات الغياب غير المبررة'),
        DoubleCellValue(st.totalUnjustifiedHours)
      ]);
      summary.appendRow([
        TextCellValue('نسبة النجاح %'),
        DoubleCellValue(double.parse(st.passRate.toStringAsFixed(1)))
      ]);
      summary.appendRow([
        TextCellValue('معدل الفرض 1'),
        DoubleCellValue(double.parse(st.avgCc1.toStringAsFixed(2)))
      ]);
      summary.appendRow([
        TextCellValue('معدل الفرض 2'),
        DoubleCellValue(double.parse(st.avgCc2.toStringAsFixed(2)))
      ]);
      summary.appendRow(
          [TextCellValue('الوافدون'), IntCellValue(st.incomingCount)]);
      summary.appendRow(
          [TextCellValue('المغادرون'), IntCellValue(st.outgoingCount)]);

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
      final loc =
          await getSaveLocation(suggestedName: 'arjan_statistics_report.xlsx');
      if (loc != null) {
        await File(loc.path).writeAsBytes(bytes, flush: true);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
                content: Text('✅ تم تصدير تقرير Excel إلى: ${loc.path}'),
                backgroundColor: Colors.green),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text('❌ تعذر التصدير: $e'), backgroundColor: Colors.red),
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
                style:
                    pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold),
              ),
            ),
            pw.Center(
              child: pw.Text(
                  'تاريخ الإصدار: $today | المستوى: $_selectedLevel | القسم: $_selectedClass',
                  style: const pw.TextStyle(fontSize: 11)),
            ),
            pw.SizedBox(height: 16),
            pw.TableHelper.fromTextArray(
              headers: ['القيمة', 'المؤشر'],
              data: [
                ['${st.totalStudents}', 'إجمالي التلاميذ'],
                ['${st.males} / ${st.females}', 'الذكور / الإناث'],
                [
                  '${st.totalUnjustifiedHours.toStringAsFixed(1)} س',
                  'ساعات الغياب غير المبررة'
                ],
                ['${st.passRate.toStringAsFixed(1)}%', 'نسبة النجاح الإجمالية'],
                ['${st.avgCc1.toStringAsFixed(2)} / 20', 'معدل الفرض الأول'],
                ['${st.avgCc2.toStringAsFixed(2)} / 20', 'معدل الفرض الثاني'],
                [
                  '${st.incomingCount} / ${st.outgoingCount}',
                  'الوافدون / المغادرون'
                ],
              ],
            ),
            pw.SizedBox(height: 18),
            pw.Text(
                'لائحة التلاميذ المهددين بالانقطاع (${st.atRiskStudents.length}):',
                style:
                    pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold)),
            pw.SizedBox(height: 8),
            if (st.atRiskStudents.isEmpty)
              pw.Text('لا يوجد تلاميذ في خانة الخطر حالياً.')
            else
              pw.TableHelper.fromTextArray(
                headers: [
                  'مستوى الخطر',
                  'أيام متصلة',
                  'ساعات غ.م',
                  'القسم',
                  'الاسم الكامل'
                ],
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
          SnackBar(
              content: Text('❌ تعذر إنشاء PDF: $e'),
              backgroundColor: Colors.red),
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
              style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: Colors.white)),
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
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                color: const Color(0xFF1F2937),
                child: Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: _levels.contains(_selectedLevel)
                            ? _selectedLevel
                            : 'الكل',
                        dropdownColor: const Color(0xFF111827),
                        style:
                            const TextStyle(color: Colors.white, fontSize: 12),
                        decoration: const InputDecoration(
                          labelText: 'المستوى',
                          labelStyle:
                              TextStyle(color: Color(0xFF38BDF8), fontSize: 11),
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                        items: _levels
                            .map((l) =>
                                DropdownMenuItem(value: l, child: Text(l)))
                            .toList(),
                        onChanged: (v) => setState(() {
                          _selectedLevel = v ?? 'الكل';
                          _selectedClass = 'الكل';
                        }),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: _classes.contains(_selectedClass)
                            ? _selectedClass
                            : 'الكل',
                        dropdownColor: const Color(0xFF111827),
                        style:
                            const TextStyle(color: Colors.white, fontSize: 12),
                        decoration: const InputDecoration(
                          labelText: 'القسم',
                          labelStyle:
                              TextStyle(color: Color(0xFF38BDF8), fontSize: 11),
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                        items: _classes
                            .map((c) =>
                                DropdownMenuItem(value: c, child: Text(c)))
                            .toList(),
                        onChanged: (v) =>
                            setState(() => _selectedClass = v ?? 'الكل'),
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
              style: TextStyle(
                  color: color, fontSize: 19, fontWeight: FontWeight.bold)),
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
            _buildKpiCard('إجمالي التلاميذ', '${st.totalStudents}',
                Icons.groups, const Color(0xFF38BDF8)),
            _buildKpiCard(
                'الغياب غير المبرر',
                '${st.totalUnjustifiedHours.toStringAsFixed(0)} س',
                Icons.schedule,
                const Color(0xFFEF4444)),
            _buildKpiCard('نسبة النجاح', '${st.passRate.toStringAsFixed(1)}%',
                Icons.trending_up, const Color(0xFF10B981)),
            _buildKpiCard('مهددون بالانقطاع', '${st.atRiskStudents.length}',
                Icons.warning_amber, const Color(0xFFF59E0B)),
            _buildKpiCard('معدل الفرض 1', st.avgCc1.toStringAsFixed(2),
                Icons.looks_one, const Color(0xFF818CF8)),
            _buildKpiCard('معدل الفرض 2', st.avgCc2.toStringAsFixed(2),
                Icons.looks_two, const Color(0xFFA78BFA)),
            _buildKpiCard('الوافدون', '${st.incomingCount}', Icons.login,
                const Color(0xFF2DD4BF)),
            _buildKpiCard('المغادرون', '${st.outgoingCount}', Icons.logout,
                const Color(0xFFFB7185)),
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
                    _legendRow(const Color(0xFF38BDF8),
                        'الذكور: ${st.males} (${st.totalStudents == 0 ? 0 : (st.males / st.totalStudents * 100).toStringAsFixed(1)}%)'),
                    const SizedBox(height: 6),
                    _legendRow(const Color(0xFFF472B6),
                        'الإناث: ${st.females} (${st.totalStudents == 0 ? 0 : (st.females / st.totalStudents * 100).toStringAsFixed(1)}%)'),
                    const Divider(color: Color(0xFF374151)),
                    Text(
                        'ساعات غياب الذكور: ${st.maleHours.toStringAsFixed(0)} س',
                        style: const TextStyle(
                            color: Colors.white70, fontSize: 12)),
                    Text(
                        'ساعات غياب الإناث: ${st.femaleHours.toStringAsFixed(0)} س',
                        style: const TextStyle(
                            color: Colors.white70, fontSize: 12)),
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
                    values: [
                      st.passCount.toDouble(),
                      st.struggleCount.toDouble()
                    ],
                    colors: const [Color(0xFF10B981), Color(0xFFEF4444)],
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _legendRow(const Color(0xFF10B981),
                        'متحكمون (≥ 10): ${st.passCount}'),
                    const SizedBox(height: 6),
                    _legendRow(const Color(0xFFEF4444),
                        'متعثرون (< 10): ${st.struggleCount}'),
                    const SizedBox(height: 6),
                    _legendRow(const Color(0xFFFDE047),
                        'نقط الصفر (0): ${st.zeroCount}'),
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
    final maxVal =
        sortedClasses.isEmpty ? 1.0 : math.max(1.0, sortedClasses.first.value);

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        _buildChartCard(
          title: 'مبيان ساعات الغياب غير المبرر حسب القسم',
          child: sortedClasses.isEmpty
              ? const Text('لا توجد بيانات غياب مسجلة بعد.',
                  style: TextStyle(color: Colors.white54))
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
                                style: const TextStyle(
                                    color: Colors.white, fontSize: 11),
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
                                  ratio > 0.7
                                      ? const Color(0xFFEF4444)
                                      : const Color(0xFF38BDF8),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          SizedBox(
                            width: 48,
                            child: Text('${e.value.toStringAsFixed(0)} س',
                                style: const TextStyle(
                                    color: Color(0xFFFDE047),
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold)),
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
                title: Text(e.key,
                    style:
                        const TextStyle(color: Colors.white, fontSize: 12.5)),
                trailing: Text('${e.value.toStringAsFixed(0)} ساعة',
                    style: const TextStyle(
                        color: Color(0xFF38BDF8), fontWeight: FontWeight.bold)),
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
                        style: const TextStyle(
                            color: Color(0xFF818CF8),
                            fontSize: 24,
                            fontWeight: FontWeight.bold)),
                    const Text('معدل الفرض 1',
                        style: TextStyle(color: Colors.white70, fontSize: 12)),
                    Text('(${st.countCc1} نقطة)',
                        style:
                            const TextStyle(color: Colors.grey, fontSize: 10)),
                  ],
                ),
              ),
              const Icon(Icons.compare_arrows,
                  color: Color(0xFFFDE047), size: 28),
              Expanded(
                child: Column(
                  children: [
                    Text(st.avgCc2.toStringAsFixed(2),
                        style: const TextStyle(
                            color: Color(0xFF34D399),
                            fontSize: 24,
                            fontWeight: FontWeight.bold)),
                    const Text('معدل الفرض 2',
                        style: TextStyle(color: Colors.white70, fontSize: 12)),
                    Text('(${st.countCc2} نقطة)',
                        style:
                            const TextStyle(color: Colors.grey, fontSize: 10)),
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
                    final avg1 = l1.isEmpty
                        ? null
                        : l1.reduce((a, b) => a + b) / l1.length;
                    final avg2 = l2.isEmpty
                        ? null
                        : l2.reduce((a, b) => a + b) / l2.length;
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(subj,
                              style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold)),
                          const SizedBox(height: 3),
                          if (avg1 != null)
                            _miniBar('ف1', avg1 / 20.0, avg1.toStringAsFixed(2),
                                const Color(0xFF818CF8)),
                          if (avg2 != null)
                            _miniBar('ف2', avg2 / 20.0, avg2.toStringAsFixed(2),
                                const Color(0xFF34D399)),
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
          SizedBox(
              width: 28,
              child:
                  Text(label, style: TextStyle(color: color, fontSize: 10.5))),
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
          SizedBox(
              width: 40,
              child: Text(text,
                  style:
                      const TextStyle(color: Colors.white70, fontSize: 10.5))),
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
            : (risk.contains('مرتفع')
                ? const Color(0xFFF97316)
                : const Color(0xFFFDE047));
        return Card(
          color: const Color(0xFF1F2937),
          margin: const EdgeInsets.only(bottom: 8),
          child: ListTile(
            leading: CircleAvatar(
              backgroundColor: color.withValues(alpha: 0.2),
              child: Icon(Icons.warning_amber, color: color, size: 20),
            ),
            title: Text('${r['name']} (${r['class']})',
                style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 13)),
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
              child: Text(risk,
                  style: TextStyle(
                      color: color, fontSize: 10, fontWeight: FontWeight.bold)),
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
              style: const TextStyle(
                  color: Color(0xFFFDE047),
                  fontSize: 13.5,
                  fontWeight: FontWeight.bold)),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }

  Widget _legendRow(Color color, String text) {
    return Row(
      children: [
        Container(
            width: 12,
            height: 12,
            decoration: BoxDecoration(
                color: color, borderRadius: BorderRadius.circular(3))),
        const SizedBox(width: 8),
        Expanded(
            child: Text(text,
                style: const TextStyle(color: Colors.white, fontSize: 12))),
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

// --- student_mobility_page.dart ---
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
      if ((StudentMobilityStore.headerSettings['school_name'] ?? '')
          .toString()
          .isEmpty) {
        StudentMobilityStore.headerSettings['school_name'] = widget.schoolName;
      }
      if ((StudentMobilityStore.headerSettings['directorate'] ?? '')
          .toString()
          .isEmpty) {
        StudentMobilityStore.headerSettings['directorate'] = widget.regionInfo;
      }
      if ((StudentMobilityStore.headerSettings['academy'] ?? '')
          .toString()
          .isEmpty) {
        StudentMobilityStore.headerSettings['academy'] = widget.academy;
      }
      if (mounted) {
        setState(() {
          final incSchools =
              _uniqueSchools(StudentMobilityStore.incomingStudents);
          final outSchools =
              _uniqueSchools(StudentMobilityStore.outgoingStudents);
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
        final incSchools =
            _uniqueSchools(StudentMobilityStore.incomingStudents);
        final outSchools =
            _uniqueSchools(StudentMobilityStore.outgoingStudents);
        if (_selectedReqSchool.isEmpty && incSchools.isNotEmpty)
          _selectedReqSchool = incSchools.first;
        if (_selectedSendSchool.isEmpty && outSchools.isNotEmpty)
          _selectedSendSchool = outSchools.first;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
                '✅ تم الاستيراد: ${res.incomingAdded} وافد | ${res.outgoingAdded} مغادر'),
            backgroundColor: Colors.green,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text('❌ خطأ أثناء الاستيراد: $e'),
              backgroundColor: Colors.red),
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
    final dateCtrl = TextEditingController(
        text: DateFormat('dd-MM-yyyy').format(DateTime.now()));

    showDialog(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: const Color(0xFF1F2937),
          title: Text(
            isIncoming ? '➕ إضافة تلميذ وافد' : '➕ إضافة تلميذ مغادر',
            style: const TextStyle(
                color: Color(0xFFFDE047),
                fontSize: 15,
                fontWeight: FontWeight.bold),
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
                  _field(schoolCtrl,
                      isIncoming ? 'المؤسسة الأصلية' : 'مؤسسة الاستقبال'),
                  _field(dirCtrl, 'المديرية الإقليمية'),
                  _field(dateCtrl, 'تاريخ التحويل'),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child:
                    const Text('إلغاء', style: TextStyle(color: Colors.grey))),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF15803D)),
              onPressed: () async {
                final rec = {
                  'code': codeCtrl.text.trim().toUpperCase(),
                  'last_name': lastCtrl.text.trim(),
                  'first_name': firstCtrl.text.trim(),
                  'full_name':
                      '${lastCtrl.text.trim()} ${firstCtrl.text.trim()}'.trim(),
                  'level': levelCtrl.text.trim(),
                  'partner_school': schoolCtrl.text.trim(),
                  'partner_directorate': dirCtrl.text.trim(),
                  'partner_academy': '',
                  'transfer_date': dateCtrl.text.trim(),
                  'transfer_type': 'تحويل فردي',
                  'status': isIncoming ? 'في انتظار طلب الملف' : 'لم يُطلب بعد',
                  'updated_at': DateTime.now().toIso8601String(),
                };
                if ((rec['code'] as String).isEmpty ||
                    (rec['full_name'] as String).isEmpty) return;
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
              child: const Text('حفظ وإضافة',
                  style: TextStyle(color: Colors.white)),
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
    required bool
        isRequest, // true = طلب ملف مدرسي, false = ورقة إرسال ملف مدرسي
    required List<String> schools,
  }) async {
    final source = isRequest
        ? StudentMobilityStore.incomingStudents
        : StudentMobilityStore.outgoingStudents;
    final targetSchools = schools.where((s) => s.trim().isNotEmpty).toList();
    if (targetSchools.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('⚠️ لا توجد مؤسسات للطباعة'),
            backgroundColor: Colors.orange),
      );
      return;
    }

    setState(() => _isBusy = true);
    try {
      final fontData = await rootBundle.load('assets/fonts/Amiri-Regular.ttf');
      final boldData = await rootBundle.load('assets/fonts/Amiri-Bold.ttf');
      final ttf = pw.Font.ttf(fontData);
      final ttfBold = pw.Font.ttf(boldData);
      final headerData =
      await TimetableHelper.loadSchoolHeaderData() as SchoolHeaderData;
      final pw.MemoryImage? minLogoImg = headerData.ministryLogoBytes != null
          ? pw.MemoryImage(headerData.ministryLogoBytes!)
          : null;
      final pw.MemoryImage? schLogoImg = headerData.schoolLogoBytes != null
          ? pw.MemoryImage(headerData.schoolLogoBytes!)
          : null;
      final doc = pw.Document();
      final cfg = StudentMobilityStore.headerSettings;
      final schoolName = (cfg['school_name'] ?? widget.schoolName).toString();
      final directorate = (cfg['directorate'] ?? widget.regionInfo).toString();
      final academy = (cfg['academy'] ?? widget.academy).toString();
      final dateFont = (cfg['date_font_size'] as num?)?.toDouble() ?? 12.5;
      final bodyFont = (cfg['body_font_size'] as num?)?.toDouble() ?? 12.0;
      final tableFont = (cfg['table_font_size'] as num?)?.toDouble() ?? 10.5;
      final refNum = _refNumCtrl.text.trim().isEmpty
          ? '...............'
          : _refNumCtrl.text.trim();
      final letterDate = _reqDateCtrl.text.trim();

      for (final partner in targetSchools) {
        final studs = source
            .where(
                (s) => (s['partner_school'] ?? '').toString().trim() == partner)
            .toList();
        if (studs.isEmpty) continue;
        final partnerDir =
            (studs.first['partner_directorate'] ?? '').toString();

        doc.addPage(
          pw.Page(
            pageFormat: PdfPageFormat.a4,
            margin: const pw.EdgeInsets.fromLTRB(32, 28, 32, 48),
            textDirection: pw.TextDirection.rtl,
            theme: pw.ThemeData.withFont(base: ttf, bold: ttfBold),
            build: (ctx) => pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.stretch,
              children: [
                if (minLogoImg != null && schLogoImg != null)
                  pw.Row(
                    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                    children: [
                      pw.Image(minLogoImg, height: 62, fit: pw.BoxFit.contain),
                      pw.Image(schLogoImg, height: 62, fit: pw.BoxFit.contain),
                    ],
                  )
                else if (minLogoImg != null)
                  pw.Center(
                    child: pw.Image(minLogoImg,
                        height: 62, fit: pw.BoxFit.contain),
                  ),
                if (minLogoImg != null || schLogoImg != null)
                  pw.SizedBox(height: 6),
                pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text(academy,
                            style: pw.TextStyle(
                                fontSize: 10, fontWeight: pw.FontWeight.bold)),
                        pw.Text('المديرية الإقليمية: $directorate',
                            style: pw.TextStyle(
                                fontSize: 10, fontWeight: pw.FontWeight.bold)),
                        pw.Text(schoolName,
                            style: pw.TextStyle(
                                fontSize: 10.5,
                                fontWeight: pw.FontWeight.bold)),
                      ],
                    ),
                    pw.Text('بتاريخ: $letterDate',
                        style: pw.TextStyle(
                            fontSize: dateFont,
                            fontWeight: pw.FontWeight.bold)),
                  ],
                ),
                pw.Divider(thickness: 1.2),
                pw.SizedBox(height: 8),
                pw.Center(
                  child: pw.Text(
                    isRequest
                        ? 'إلى السيد(ة) مدير(ة) المؤسسة: $partner'
                        : 'ورقة إرسال ملف مدرسي إلى: $partner',
                    style: pw.TextStyle(
                        fontSize: 13.5, fontWeight: pw.FontWeight.bold),
                  ),
                ),
                if (partnerDir.isNotEmpty)
                  pw.Center(
                      child: pw.Text('المديرية الإقليمية: $partnerDir',
                          style: const pw.TextStyle(fontSize: 11))),
                pw.SizedBox(height: 8),
                pw.Text('رقم الإرسال: $refNum',
                    style: pw.TextStyle(
                        fontSize: bodyFont, fontWeight: pw.FontWeight.bold)),
                pw.Text(
                  'الموضوع: ${isRequest ? "طلب ملفات مدرسية موحد" : "إرسال ملفات مدرسية"}',
                  style: pw.TextStyle(
                      fontSize: bodyFont + 0.5,
                      fontWeight: pw.FontWeight.bold,
                      decoration: pw.TextDecoration.underline),
                ),
                pw.SizedBox(height: 10),
                pw.Center(
                  child: pw.Text(
                      'سلام تام بوجود مولانا الإمام دام له النصر والتأييد',
                      style: pw.TextStyle(
                          fontSize: bodyFont, fontWeight: pw.FontWeight.bold)),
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
                  headerStyle: pw.TextStyle(
                      fontSize: tableFont, fontWeight: pw.FontWeight.bold),
                  cellStyle: pw.TextStyle(fontSize: tableFont),
                  headerDecoration:
                      const pw.BoxDecoration(color: PdfColors.grey300),
                  headers: [
                    'ملاحظات',
                    'تاريخ التحويل',
                    'المستوى الدراسي',
                    'الاسم الكامل',
                    'رقم مسار',
                    'ر.ت'
                  ],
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
                pw.Text('وتقبلوا فائق عبارات التقدير والاحترام، والسلام.',
                    style: pw.TextStyle(fontSize: bodyFont)),
                pw.Spacer(),
                pw.Padding(
                  padding: const pw.EdgeInsets.only(bottom: 24),
                  child: pw.Row(
                    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                    children: [
                      pw.Text('الحارس العام للخارجية',
                          style: pw.TextStyle(
                              fontSize: bodyFont,
                              fontWeight: pw.FontWeight.bold)),
                      pw.Text('رئيس المؤسسة',
                          style: pw.TextStyle(
                              fontSize: bodyFont,
                              fontWeight: pw.FontWeight.bold)),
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
          SnackBar(
              content: Text('❌ تعذر توليد الوثائق: $e'),
              backgroundColor: Colors.red),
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
    incSheet.appendRow([
      TextCellValue('رقم مسار'),
      TextCellValue('الاسم الكامل'),
      TextCellValue('المستوى'),
      TextCellValue('المؤسسة الأصلية'),
      TextCellValue('تاريخ التحويل'),
      TextCellValue('الحالة')
    ]);
    for (final s in StudentMobilityStore.incomingStudents) {
      incSheet.appendRow([
        TextCellValue('${s['code']}'),
        TextCellValue('${s['full_name']}'),
        TextCellValue('${s['level']}'),
        TextCellValue('${s['partner_school']}'),
        TextCellValue('${s['transfer_date']}'),
        TextCellValue('${s['status']}')
      ]);
    }
    final outSheet = excel['المغادرون'];
    outSheet.appendRow([
      TextCellValue('رقم مسار'),
      TextCellValue('الاسم الكامل'),
      TextCellValue('المستوى'),
      TextCellValue('مؤسسة الاستقبال'),
      TextCellValue('تاريخ التحويل'),
      TextCellValue('الحالة')
    ]);
    for (final s in StudentMobilityStore.outgoingStudents) {
      outSheet.appendRow([
        TextCellValue('${s['code']}'),
        TextCellValue('${s['full_name']}'),
        TextCellValue('${s['level']}'),
        TextCellValue('${s['partner_school']}'),
        TextCellValue('${s['transfer_date']}'),
        TextCellValue('${s['status']}')
      ]);
    }
    final logSheet = excel['سجل المراسلات'];
    logSheet.appendRow([
      TextCellValue('النوع'),
      TextCellValue('المؤسسة'),
      TextCellValue('المرجع'),
      TextCellValue('التاريخ'),
      TextCellValue('العدد')
    ]);
    for (final l in StudentMobilityStore.correspondenceLog) {
      logSheet.appendRow([
        TextCellValue('${l['type']}'),
        TextCellValue('${l['partner_school']}'),
        TextCellValue('${l['ref']}'),
        TextCellValue('${l['date']}'),
        IntCellValue((l['count'] as num?)?.toInt() ?? 0)
      ]);
    }
    final bytes = excel.encode();
    if (bytes == null) return;
    final loc =
        await getSaveLocation(suggestedName: 'arjan_student_mobility.xlsx');
    if (loc != null) {
      await File(loc.path).writeAsBytes(bytes, flush: true);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text('✅ تم تصدير الملف المرجعي: ${loc.path}'),
              backgroundColor: Colors.green),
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
              style: TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.bold,
                  color: Colors.white)),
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
            Expanded(
                child: _kpi(
                    'التلاميذ الوافدون', '$incCount', const Color(0xFF38BDF8))),
            const SizedBox(width: 8),
            Expanded(
                child: _kpi('التلاميذ المغادرون', '$outCount',
                    const Color(0xFFF59E0B))),
            const SizedBox(width: 8),
            Expanded(
                child: _kpi(
                    'المراسلات المنجزة', '$logCount', const Color(0xFF34D399))),
          ],
        ),
        const SizedBox(height: 14),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF0284C7)),
              onPressed: () => _importFiles(true),
              icon: const Icon(Icons.login, color: Colors.white, size: 18),
              label: const Text('استيراد الوافدين (ListEleveRecus)',
                  style: TextStyle(color: Colors.white)),
            ),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFD97706)),
              onPressed: () => _importFiles(false),
              icon: const Icon(Icons.logout, color: Colors.white, size: 18),
              label: const Text('استيراد المغادرين (ListElevePartant)',
                  style: TextStyle(color: Colors.white)),
            ),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF15803D)),
              onPressed: () => _printUnifiedLetters(
                isRequest: true,
                schools: _uniqueSchools(StudentMobilityStore.incomingStudents),
              ),
              icon: const Icon(Icons.print, color: Colors.white, size: 18),
              label: const Text('طباعة طلبات جميع المؤسسات',
                  style: TextStyle(color: Colors.white)),
            ),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF7C3AED)),
              onPressed: () => _printUnifiedLetters(
                isRequest: false,
                schools: _uniqueSchools(StudentMobilityStore.outgoingStudents),
              ),
              icon: const Icon(Icons.send, color: Colors.white, size: 18),
              label: const Text('طباعة أوراق الإرسال للجميع',
                  style: TextStyle(color: Colors.white)),
            ),
            OutlinedButton.icon(
              onPressed: () async {
                final path = await StudentMobilityStore.exportBackupJson();
                if (path != null && mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                        content: Text('✅ تم حفظ النسخة الاحتياطية: $path'),
                        backgroundColor: Colors.green),
                  );
                }
              },
              icon:
                  const Icon(Icons.backup, color: Color(0xFF38BDF8), size: 18),
              label: const Text('نسخ احتياطي (JSON)',
                  style: TextStyle(color: Color(0xFF38BDF8))),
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
          Text(val,
              style: TextStyle(
                  color: color, fontSize: 22, fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          Text(label,
              style: const TextStyle(color: Colors.white70, fontSize: 11.5),
              textAlign: TextAlign.center),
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
        border:
            Border.all(color: const Color(0xFFFDE047).withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('🎨 تنسيق الخطوط وحجم الشعار للمراسلات الموحدة:',
              style: TextStyle(
                  color: Color(0xFFFDE047),
                  fontWeight: FontWeight.bold,
                  fontSize: 13)),
          _sliderRow(
              'حجم الشعار (px)',
              (cfg['logo_height'] as num?)?.toDouble() ?? 75,
              40,
              120,
              (v) => setState(() => cfg['logo_height'] = v)),
          _sliderRow(
              'خط التاريخ',
              (cfg['date_font_size'] as num?)?.toDouble() ?? 12.5,
              9,
              18,
              (v) => setState(() => cfg['date_font_size'] = v)),
          _sliderRow(
              'خط المراسلة',
              (cfg['body_font_size'] as num?)?.toDouble() ?? 12.0,
              9,
              17,
              (v) => setState(() => cfg['body_font_size'] = v)),
          _sliderRow(
              'خط الجدول',
              (cfg['table_font_size'] as num?)?.toDouble() ?? 10.5,
              8,
              15,
              (v) => setState(() => cfg['table_font_size'] = v)),
        ],
      ),
    );
  }

  Widget _sliderRow(String label, double val, double min, double max,
      ValueChanged<double> onCh) {
    return Row(
      children: [
        SizedBox(
            width: 110,
            child: Text(label,
                style: const TextStyle(color: Colors.white70, fontSize: 11.5))),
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
        SizedBox(
            width: 46,
            child: Text(val.toStringAsFixed(1),
                style:
                    const TextStyle(color: Color(0xFFFDE047), fontSize: 11))),
      ],
    );
  }

  Widget _buildListTab(bool isIncoming) {
    final full = isIncoming
        ? StudentMobilityStore.incomingStudents
        : StudentMobilityStore.outgoingStudents;
    final schools = ['الكل', ..._uniqueSchools(full)];
    final q = (isIncoming ? _searchIncoming : _searchOutgoing).toLowerCase();
    final filterSch = isIncoming ? _filterIncSchool : _filterOutSchool;

    final filtered = full.where((s) {
      if (filterSch != 'الكل' &&
          (s['partner_school'] ?? '').toString().trim() != filterSch)
        return false;
      if (q.isNotEmpty) {
        final hay =
            '${s['code']} ${s['full_name']} ${s['partner_school']} ${s['level']}'
                .toLowerCase();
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
                    prefixIcon: const Icon(Icons.search,
                        color: Color(0xFF38BDF8), size: 18),
                    filled: true,
                    fillColor: const Color(0xFF1F2937),
                    isDense: true,
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8)),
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
                  initialValue:
                      schools.contains(filterSch) ? filterSch : 'الكل',
                  isExpanded: true,
                  dropdownColor: const Color(0xFF1F2937),
                  style: const TextStyle(color: Colors.white, fontSize: 11),
                  decoration: const InputDecoration(
                      isDense: true, border: OutlineInputBorder()),
                  items: schools
                      .map((s) => DropdownMenuItem(
                          value: s,
                          child: Text(s, overflow: TextOverflow.ellipsis)))
                      .toList(),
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
                style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF15803D)),
                onPressed: () => _showAddManualDialog(isIncoming),
                icon: const Icon(Icons.add, size: 16, color: Colors.white),
                label: Text(isIncoming ? 'وافد' : 'مغادر',
                    style: const TextStyle(color: Colors.white, fontSize: 11)),
              ),
            ],
          ),
        ),
        Expanded(
          child: filtered.isEmpty
              ? const Center(
                  child: Text(
                      'لا توجد سجلات مطابقة. استورد ملفات مسار أو أضف يدوياً.',
                      style: TextStyle(color: Colors.white54)))
              : ListView.builder(
                  itemCount: filtered.length,
                  itemBuilder: (ctx, i) {
                    final s = filtered[i];
                    return Card(
                      color: const Color(0xFF1F2937),
                      margin: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 4),
                      child: ListTile(
                        title: Text('${s['full_name']} (${s['code']})',
                            style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                                fontSize: 13)),
                        subtitle: Text(
                          '${s['level']} | ${s['partner_school']} | ${s['transfer_date']}',
                          style: const TextStyle(
                              color: Colors.white70, fontSize: 11),
                        ),
                        trailing: Chip(
                          backgroundColor: const Color(0xFF111827),
                          label: Text('${s['status']}',
                              style: const TextStyle(
                                  color: Color(0xFF34D399), fontSize: 10)),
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
    final source = isRequest
        ? StudentMobilityStore.incomingStudents
        : StudentMobilityStore.outgoingStudents;
    final schools = _uniqueSchools(source);
    final selected = isRequest ? _selectedReqSchool : _selectedSendSchool;
    final activeSchool = schools.contains(selected)
        ? selected
        : (schools.isNotEmpty ? schools.first : '');
    final matching = source
        .where((s) =>
            (s['partner_school'] ?? '').toString().trim() == activeSchool)
        .toList();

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
                    labelText:
                        isRequest ? 'المؤسسة الأصلية' : 'مؤسسة الاستقبال',
                    labelStyle:
                        const TextStyle(color: Color(0xFFFDE047), fontSize: 11),
                    filled: true,
                    fillColor: const Color(0xFF111827),
                    border: const OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: schools
                      .map((s) => DropdownMenuItem(
                          value: s,
                          child: Text(s, overflow: TextOverflow.ellipsis)))
                      .toList(),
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
                    labelStyle:
                        TextStyle(color: Color(0xFFFDE047), fontSize: 11),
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
                    labelStyle:
                        TextStyle(color: Color(0xFFFDE047), fontSize: 11),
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
              style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF15803D)),
              onPressed: activeSchool.isEmpty
                  ? null
                  : () => _printUnifiedLetters(
                      isRequest: isRequest, schools: [activeSchool]),
              icon: const Icon(Icons.print, color: Colors.white, size: 17),
              label: const Text('طباعة المؤسسة الحالية',
                  style: TextStyle(color: Colors.white)),
            ),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFD97706)),
              onPressed: schools.isEmpty
                  ? null
                  : () => _printUnifiedLetters(
                      isRequest: isRequest, schools: schools),
              icon: const Icon(Icons.library_books,
                  color: Colors.white, size: 17),
              label: Text('طباعة جميع المؤسسات (${schools.length})',
                  style: const TextStyle(color: Colors.white)),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Text('التلاميذ المدرجون في هذه المراسلة (${matching.length}):',
            style: const TextStyle(
                color: Color(0xFFFDE047),
                fontWeight: FontWeight.bold,
                fontSize: 13)),
        const SizedBox(height: 6),
        ...matching.asMap().entries.map((e) => Card(
              color: const Color(0xFF1F2937),
              child: ListTile(
                dense: true,
                leading: Text('${e.key + 1}',
                    style: const TextStyle(
                        color: Color(0xFF38BDF8), fontWeight: FontWeight.bold)),
                title: Text('${e.value['full_name']} (${e.value['code']})',
                    style:
                        const TextStyle(color: Colors.white, fontSize: 12.5)),
                subtitle: Text(
                    '${e.value['level']} | ${e.value['transfer_date']}',
                    style:
                        const TextStyle(color: Colors.white60, fontSize: 11)),
              ),
            )),
      ],
    );
  }

  Widget _buildArchiveTab() {
    final logs = StudentMobilityStore.correspondenceLog;
    if (logs.isEmpty) {
      return const Center(
          child: Text('لا توجد مراسلات مؤرشفة بعد.',
              style: TextStyle(color: Colors.white54)));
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
              (l['type'] ?? '').toString().contains('طلب')
                  ? Icons.call_made
                  : Icons.mark_email_read,
              color: const Color(0xFF34D399),
            ),
            title: Text('${l['type']} — ${l['partner_school']}',
                style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 12.5)),
            subtitle: Text(
                'المرجع: ${l['ref']} | التاريخ: ${l['date']} | عدد الملفات: ${l['count']}',
                style: const TextStyle(color: Colors.white70, fontSize: 11)),
          ),
        );
      },
    );
  }
}
