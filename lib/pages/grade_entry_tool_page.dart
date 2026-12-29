import 'dart:convert';
import 'dart:io';
import 'package:excel/excel.dart' hide Border;
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import '../services/cloud_ai_service.dart';

/// أداة "مسك النقط" الذكية داخل مجلد وثائق الأستاذ
/// - استيراد ملفات مسار (Excel) لجميع الأسلاك (سلم 10 أو 20)
/// - 3 طرق مسك: الكاميرا الذكية (CloudAiService)، الإدخال اليدوي السريع بأزرار الربع، والمسك النصي/الصوتي التلقائي
/// - تصدير fiche_notes بصيغة PDF و Excel جاهز لمسار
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
    const group = XTypeGroup(label: 'Massar Grade Excel', extensions: ['xlsx', 'xls']);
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
        final vals = sheet.rows[r].map((c) => (c?.value?.toString() ?? '').trim()).toList();
        for (int c = 0; c < vals.length; c++) {
          final v = vals[c];
          if (v.contains('القسم')) {
            final next = vals.skip(c + 1).firstWhere((x) => x.isNotEmpty && x != ':', orElse: () => '');
            if (next.isNotEmpty) cls = next;
          }
          if (v.contains('المادة')) {
            final next = vals.skip(c + 1).firstWhere((x) => x.isNotEmpty && x != ':', orElse: () => '');
            if (next.isNotEmpty) subj = next;
          }
          if (v.contains('الدورة')) {
            final next = vals.skip(c + 1).firstWhere((x) => x.isNotEmpty && x != ':', orElse: () => '');
            if (next.isNotEmpty) sem = next;
          }
        }
        if (vals.any((v) => v.contains('رقم التلميذ') || v.contains('إسم التلميذ') || v.contains('اسم التلميذ'))) {
          headerRow = r;
          break;
        }
      }

      final loaded = <Map<String, dynamic>>[];
      if (headerRow >= 0) {
        for (int r = headerRow + 1; r < sheet.rows.length; r++) {
          final row = sheet.rows[r];
          if (row.length < 3) continue;
          String getC(int i) => (i < row.length) ? (row[i]?.value?.toString() ?? '').trim() : '';
          String code = '';
          String name = '';
          for (int c = 0; c < row.length && c < 5; c++) {
            final v = getC(c);
            if (code.isEmpty && RegExp(r'^[A-Za-z]\d{6,12}$').hasMatch(v)) code = v;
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
          SnackBar(content: Text('❌ تعذر قراءة ملف مسار: $e'), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  void _syncControllerFromSelected() {
    if (_students.isEmpty || _selectedIndex < 0 || _selectedIndex >= _students.length) {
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
        SnackBar(content: Text('⚠️ أدخل نقطة صحيحة بين 0 و $_maxScale'), backgroundColor: Colors.orange),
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
    final current = double.tryParse(_gradeCtrl.text.trim().replaceAll(',', '.')) ?? 0.0;
    final next = (current + delta).clamp(0.0, _maxScale);
    setState(() => _gradeCtrl.text = next.toStringAsFixed(2));
  }

  void _setFraction(String frac) {
    final current = double.tryParse(_gradeCtrl.text.trim().replaceAll(',', '.')) ?? 0.0;
    final baseInt = current.floor();
    setState(() => _gradeCtrl.text = '$baseInt$frac');
  }

  /// الكاميرا الذكية لقراءة النقطة المكتوبة بخط اليد عبر CloudAiService
  Future<void> _scanGradeWithCamera() async {
    if (_students.isEmpty) return;
    final picker = ImagePicker();
    final XFile? photo = await picker.pickImage(source: ImageSource.camera, imageQuality: 85);
    if (photo == null) return;

    setState(() => _isBusy = true);
    try {
      final bytes = await photo.readAsBytes();
      final res = await CloudAiService.generateFromVision(
        prompt: 'اقرأ فقط النقطة العددية المكتوبة بخط اليد في هذه الصورة (على سلم $_maxScale). أرجع JSON فقط: {"grade": 14.5}',
        imageBytes: bytes,
        mimeType: 'image/jpeg',
        jsonMode: true,
      );
      final cleaned = res.replaceAll('```json', '').replaceAll('```', '').trim();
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
          SnackBar(content: Text('⚠️ تعذرت قراءة النقطة بالكاميرا: $e'), backgroundColor: Colors.orange),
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
      if (txt.contains('ونص') || txt.contains('ونصف') || txt.contains('et demi')) val += 0.5;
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
            child: pw.Text('$_semester | السلم: $_maxScale | التاريخ: ${DateFormat('yyyy-MM-dd').format(DateTime.now())}',
                style: const pw.TextStyle(fontSize: 11)),
          ),
          pw.SizedBox(height: 12),
          pw.TableHelper.fromTextArray(
            headers: ['الفرض 2', 'الفرض 1', 'الاسم الكامل', 'رقم مسار', 'ر.ت'],
            data: List.generate(_students.length, (i) {
              final s = _students[i];
              return ['${s['cc2']}', '${s['cc1']}', '${s['name']}', '${s['code']}', '${i + 1}'];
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
    sh.appendRow([TextCellValue('ر.ت'), TextCellValue('رقم مسار'), TextCellValue('الاسم الكامل'), TextCellValue('الفرض 1'), TextCellValue('الفرض 2')]);
    for (int i = 0; i < _students.length; i++) {
      final s = _students[i];
      sh.appendRow([IntCellValue(i + 1), TextCellValue('${s['code']}'), TextCellValue('${s['name']}'), TextCellValue('${s['cc1']}'), TextCellValue('${s['cc2']}')]);
    }
    final bytes = excel.encode();
    if (bytes == null) return;
    final loc = await getSaveLocation(suggestedName: 'fiche_notes_${_className.isEmpty ? "massar" : _className}.xlsx');
    if (loc != null) {
      await File(loc.path).writeAsBytes(bytes, flush: true);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('✅ تم تصدير ملف مسار Excel إلى: ${loc.path}'), backgroundColor: Colors.green),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final current = (_students.isNotEmpty && _selectedIndex < _students.length) ? _students[_selectedIndex] : null;
    final filledCount = _students.where((s) => (s[_selectedExamIndex == 0 ? 'cc1' : 'cc2'] ?? '').toString().isNotEmpty).length;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: const Color(0xFF1D4ED8),
          title: const Text('مسك النقط الذكي (مسار)',
              style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.bold, color: Colors.white)),
          centerTitle: true,
          actions: [
            IconButton(tooltip: 'استيراد Excel مسار', icon: const Icon(Icons.upload_file, color: Color(0xFFFDE047)), onPressed: _importMassarExcel),
            IconButton(tooltip: 'تصدير PDF', icon: const Icon(Icons.picture_as_pdf, color: Colors.white), onPressed: _students.isEmpty ? null : _exportPdf),
            IconButton(tooltip: 'تصدير Excel', icon: const Icon(Icons.table_view, color: Colors.white), onPressed: _students.isEmpty ? null : _exportExcel),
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
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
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
                        style: const TextStyle(color: Color(0xFFFDE047), fontWeight: FontWeight.bold, fontSize: 12.5),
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
                      style: const TextStyle(color: Color(0xFF38BDF8), fontSize: 12),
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
                      Text('${_selectedIndex + 1}. ${current['name']} (${current['code']})',
                          style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _gradeCtrl,
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              style: const TextStyle(color: Color(0xFF34D399), fontSize: 20, fontWeight: FontWeight.bold),
                              textAlign: TextAlign.center,
                              decoration: InputDecoration(
                                hintText: '0.00',
                                filled: true,
                                fillColor: const Color(0xFF111827),
                                border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                                isDense: true,
                              ),
                              onSubmitted: (_) => _saveCurrentGrade(),
                            ),
                          ),
                          const SizedBox(width: 8),
                          ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF15803D)),
                            onPressed: _saveCurrentGrade,
                            icon: const Icon(Icons.check, color: Colors.white),
                            label: const Text('حفظ والتالي', style: TextStyle(color: Colors.white)),
                          ),
                          const SizedBox(width: 6),
                          IconButton(
                            tooltip: 'الكاميرا الذكية (إطار أخضر)',
                            onPressed: _isBusy ? null : _scanGradeWithCamera,
                            icon: const Icon(Icons.camera_alt, color: Color(0xFF34D399), size: 28),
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
                              label: Text(f, style: const TextStyle(color: Color(0xFF38BDF8), fontWeight: FontWeight.bold)),
                              onPressed: () => _setFraction(f),
                            ),
                          ActionChip(
                            backgroundColor: const Color(0xFF7F1D1D),
                            label: const Text('-0.25', style: TextStyle(color: Colors.white)),
                            onPressed: () => _adjustQuarter(-0.25),
                          ),
                          ActionChip(
                            backgroundColor: const Color(0xFF14532D),
                            label: const Text('+0.25', style: TextStyle(color: Colors.white)),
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
                              style: const TextStyle(color: Colors.white, fontSize: 12),
                              decoration: const InputDecoration(
                                hintText: 'الإملاء الصوتي (مثال: 14 ونص / 12 وربع)...',
                                prefixIcon: Icon(Icons.mic, color: Color(0xFFFDE047), size: 18),
                                isDense: true,
                                border: OutlineInputBorder(),
                              ),
                              onSubmitted: (_) => _parseSpokenGrade(),
                            ),
                          ),
                          const SizedBox(width: 6),
                          IconButton(
                            onPressed: _parseSpokenGrade,
                            icon: const Icon(Icons.arrow_circle_left, color: Color(0xFFFDE047)),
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
                          style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF1D4ED8), padding: const EdgeInsets.all(16)),
                          onPressed: _importMassarExcel,
                          icon: const Icon(Icons.upload_file, color: Colors.white),
                          label: const Text('استيراد ملف مسار (Excel) لبدء المسك', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                        ),
                      )
                    : ListView.builder(
                        itemCount: _students.length,
                        itemBuilder: (ctx, i) {
                          final s = _students[i];
                          final active = i == _selectedIndex;
                          final val = s[_selectedExamIndex == 0 ? 'cc1' : 'cc2'];
                          return Card(
                            color: active ? const Color(0xFF1E3A8A) : const Color(0xFF1F2937),
                            child: ListTile(
                              dense: true,
                              onTap: () => setState(() {
                                _selectedIndex = i;
                                _syncControllerFromSelected();
                              }),
                              leading: Text('${i + 1}', style: const TextStyle(color: Color(0xFFFDE047), fontWeight: FontWeight.bold)),
                              title: Text('${s['name']}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 12.5)),
                              subtitle: Text('${s['code']}', style: const TextStyle(color: Colors.white60, fontSize: 10.5)),
                              trailing: Text(
                                (val ?? '').toString().isEmpty ? '—' : '$val / ${_maxScale.toInt()}',
                                style: TextStyle(
                                  color: (val ?? '').toString().isEmpty ? Colors.grey : const Color(0xFF34D399),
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
