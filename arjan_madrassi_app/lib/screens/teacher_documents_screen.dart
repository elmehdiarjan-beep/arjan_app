import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart' hide TextDirection;
import '../services/cloud_ai_service.dart';
import '../services/teacher_cloud_service.dart';
import '../services/teacher_export_service.dart';
import 'teacher_mark_sheet_screen.dart';
import 'teacher_theme_helper.dart';

/// بوابة مولد الوثائق الخاصة بالأستاذ:
/// - تضم الأقسام المسندة للأستاذ فقط
/// - المجلدان المطلوبان حرفياً:
///   1) التقارير واللوائح: تقرير إداري ذكي، لائحة التلاميذ، تقرير سلوكي/تأديبي، تقرير تربوي جماعي
///   2) وثائق الأستاذ: دفتر التنقيط، مسك النقط، تقرير حول نقطة الصفر، محضر ساعات الدعم/التعويض
/// - سجل الوثائق يعرض وثائق هذا الأستاذ فقط (وليس السجل العام للإدارة)
class TeacherDocumentsScreen extends StatefulWidget {
  final String teacherName;
  final String subjectName;
  final List<String> assignedClasses;
  final List<dynamic> allStudents;
  final List<dynamic> allNotes;
  final bool Function(String, String) subjectsMatch;

  const TeacherDocumentsScreen({
    super.key,
    required this.teacherName,
    required this.subjectName,
    required this.assignedClasses,
    required this.allStudents,
    required this.allNotes,
    required this.subjectsMatch,
  });

  @override
  State<TeacherDocumentsScreen> createState() => _TeacherDocumentsScreenState();
}

class _TeacherDocumentsScreenState extends State<TeacherDocumentsScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabCtrl;
  String _selectedClass = '';
  String _schoolName = 'المؤسسة التعليمية';
  String _regionInfo = '';
  bool _generating = false;
  List<Map<String, dynamic>> _myDocsLog = [];

  static const Map<String, List<Map<String, dynamic>>> _folders = {
    'التقارير واللوائح': [
      {'id': 'ai_report', 'title': 'تقرير إداري ذكي', 'icon': Icons.auto_awesome},
      {'id': 'student_list', 'title': 'لائحة التلاميذ', 'icon': Icons.groups},
      {'id': 'disciplinary', 'title': 'تقرير سلوكي / تأديبي', 'icon': Icons.gavel},
      {'id': 'collective', 'title': 'تقرير تربوي جماعي', 'icon': Icons.forum},
    ],
    'وثائق الأستاذ': [
      {'id': 'mark_book', 'title': 'دفتر التنقيط', 'icon': Icons.menu_book},
      {'id': 'mark_entry', 'title': 'مسك النقط', 'icon': Icons.edit_note},
      {'id': 'zero_grade', 'title': 'تقرير حول نقطة الصفر', 'icon': Icons.exposure_zero},
      {'id': 'support_minutes', 'title': 'محضر ساعات الدعم / التعويض', 'icon': Icons.more_time},
    ],
  };

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 2, vsync: this);
    _selectedClass =
        widget.assignedClasses.isNotEmpty ? widget.assignedClasses.first : '';
    _loadMetaAndLog();
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadMetaAndLog() async {
    final ctx = await TeacherCloudService.loadTeacherContext();
    final logs = await TeacherCloudService.loadOwnArchive(onlyDocuments: true);
    if (mounted) {
      setState(() {
        _schoolName = ctx['school_name'] ?? _schoolName;
        _regionInfo = ctx['region_info'] ?? '';
        _myDocsLog = logs;
      });
    }
  }

  List<Map<String, dynamic>> _classStudents() {
    return widget.allStudents
        .whereType<Map>()
        .where((s) =>
            (s['class'] ?? s['classe'] ?? '').toString().trim() ==
            _selectedClass)
        .map((e) => Map<String, dynamic>.from(e))
        .toList()
      ..sort((a, b) => (a['name'] ?? a['full_name'] ?? '')
          .toString()
          .compareTo((b['name'] ?? b['full_name'] ?? '').toString()));
  }

  Future<void> _logDoc(String title, String summary) async {
    await TeacherCloudService.logTeacherArchiveEntry(
      portal: 'مولد الوثائق',
      type: 'document',
      title: title,
      message: summary,
      className: _selectedClass,
      channel: 'PDF',
      category: 'وثائق الأستاذ',
      mirrorToStudentArchive: false,
    );
    await _loadMetaAndLog();
  }

  Future<void> _openDocument(String id, String title) async {
    if (_selectedClass.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('المرجو اختيار قسم من أقسامك المسندة أولاً.'),
      ));
      return;
    }

    if (id == 'mark_entry') {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => TeacherMarkSheetScreen(
            className: _selectedClass,
            teacherName: widget.teacherName,
            subjectName: widget.subjectName,
            allStudents: widget.allStudents,
            allNotes: widget.allNotes,
            subjectsMatch: widget.subjectsMatch,
          ),
        ),
      );
      return;
    }

    if (id == 'student_list') {
      final sts = _classStudents();
      final rows = <List<String>>[
        ['الملاحظات', 'الاسم الكامل', 'رقم مسار', 'ر.ت'],
        ...sts.asMap().entries.map((e) => [
              '',
              (e.value['name'] ?? e.value['full_name'] ?? '').toString(),
              (e.value['code'] ?? '').toString(),
              '${e.key + 1}',
            ]),
      ];
      await _logDoc(title, 'توليد لائحة تلاميذ القسم $_selectedClass (${sts.length} تلميذ)');
      if (!kIsWeb && Platform.isWindows) {
        final okPy = await TeacherExportService.tryPrintViaPythonWindows(
          pdfJobName: 'لائحة_التلاميذ_$_selectedClass',
          payload: {
            'action': 'student_list_sheet',
            'school_name': _schoolName,
            'directorate': _regionInfo,
            'selected_class': _selectedClass,
            'teacher': widget.teacherName,
            'custom_list_title': 'لائحة التلاميذ — $_selectedClass',
            'notice_date': DateFormat('dd/MM/yyyy').format(DateTime.now()),
            'students': sts
                .map((s) => {
                      'full_name': (s['name'] ?? s['full_name'] ?? '').toString(),
                      'name': (s['name'] ?? s['full_name'] ?? '').toString(),
                      'code': (s['code'] ?? '').toString(),
                      'class': _selectedClass,
                    })
                .toList(),
          },
        );
        if (okPy) return;
      }
      await TeacherExportService.printOfficialDocumentPdf(
        schoolName: _schoolName,
        regionInfo: _regionInfo,
        title: 'لائحة التلاميذ — $_selectedClass',
        teacherName: widget.teacherName,
        subjectName: widget.subjectName,
        className: _selectedClass,
        bodyText: '',
        tableHeadersAndRows: rows,
      );
      return;
    }

    if (id == 'mark_book') {
      final sts = _classStudents();
      final rows = <List<String>>[
        ['الملاحظة', 'المعدل', 'الأنشطة', 'ف3', 'ف2', 'ف1', 'الاسم الكامل', 'مسار', 'ر.ت'],
        ...sts.asMap().entries.map((e) => [
              '',
              '',
              '',
              '',
              '',
              '',
              (e.value['name'] ?? e.value['full_name'] ?? '').toString(),
              (e.value['code'] ?? '').toString(),
              '${e.key + 1}',
            ]),
      ];
      await _logDoc(title, 'طباعة دفتر التنقيط للقسم $_selectedClass');
      if (!kIsWeb && Platform.isWindows) {
        final okPy = await TeacherExportService.tryPrintViaPythonWindows(
          pdfJobName: 'دفتر_التنقيط_$_selectedClass',
          payload: {
            'action': 'teacher_gradebook',
            'selected_class': _selectedClass,
            'teacher': widget.teacherName,
            'subject': widget.subjectName,
            'grade_sheets': [
              {
                'class_name': _selectedClass,
                'teacher': widget.teacherName,
                'subject': widget.subjectName,
                'semester': 'الأولى',
                'has_activities': true,
                'num_exams': 4,
                'students': sts
                    .map((s) => {
                          'name': (s['name'] ?? s['full_name'] ?? '').toString(),
                          'scores': ['', '', '', ''],
                          'avg': '',
                        })
                    .toList(),
              }
            ],
          },
        );
        if (okPy) return;
      }
      await TeacherExportService.printOfficialDocumentPdf(
        schoolName: _schoolName,
        regionInfo: _regionInfo,
        title: 'دفتر التنقيط — $_selectedClass',
        teacherName: widget.teacherName,
        subjectName: widget.subjectName,
        className: _selectedClass,
        bodyText: '',
        tableHeadersAndRows: rows,
        landscape: true,
      );
      return;
    }

    if (id == 'zero_grade') {
      final sts = _classStudents();
      final zeros = <List<String>>[];
      final zeroStudentsPayload = <Map<String, dynamic>>[];
      for (final n in widget.allNotes.whereType<Map>()) {
        final nc = (n['code'] ?? '').toString().trim().toUpperCase();
        final ns = (n['subject'] ?? '').toString().trim();
        final val =
            double.tryParse((n['note'] ?? '').toString().replaceAll(',', '.'));
        if (val == 0 && widget.subjectsMatch(ns, widget.subjectName)) {
          final st = sts.firstWhere(
            (s) => (s['code'] ?? '').toString().trim().toUpperCase() == nc,
            orElse: () => <String, dynamic>{},
          );
          if (st.isNotEmpty) {
            final fullName = (st['name'] ?? st['full_name'] ?? nc).toString();
            zeros.add([
              'فرض ${n['exam_number'] ?? 1}',
              '0 / 20',
              fullName,
              nc,
            ]);
            zeroStudentsPayload.add({
              'full_name': fullName,
              'name': fullName,
              'code': nc,
              'class': _selectedClass,
              'exam_number': n['exam_number'] ?? 1,
              'note': '0',
            });
          }
        }
      }
      final body = zeros.isEmpty
          ? 'يشهد الأستاذ(ة) ${widget.teacherName} أنه لم تُسجَّل أي نقطة صفر في مادة ${widget.subjectName} بالقسم $_selectedClass.'
          : 'تبعاً لنتائج المراقبة المستمرة في مادة ${widget.subjectName} بالقسم $_selectedClass، تم رصد ${zeros.length} حالة نقطة صفر (00/20) كما هو موضح في الجدول أسفله، قصد عرضها على الإدارة التربوية واتخاذ المتعين.';
      await _logDoc(title, 'تقرير حول نقطة الصفر — $_selectedClass (${zeros.length} حالة)');
      if (!kIsWeb && Platform.isWindows) {
        final okPy = await TeacherExportService.tryPrintViaPythonWindows(
          pdfJobName: 'تقرير_نقطة_الصفر_$_selectedClass',
          payload: {
            'action': 'zero_grade_report',
            'school_name': _schoolName,
            'directorate': _regionInfo,
            'selected_class': _selectedClass,
            'teacher': widget.teacherName,
            'semester': 'الأولى',
            'notice_date': DateFormat('dd/MM/yyyy').format(DateTime.now()),
            'is_blank': zeroStudentsPayload.isEmpty,
            'students': zeroStudentsPayload,
          },
        );
        if (okPy) return;
      }
      await TeacherExportService.printOfficialDocumentPdf(
        schoolName: _schoolName,
        regionInfo: _regionInfo,
        title: 'تقرير حول نقطة الصفر — $_selectedClass',
        teacherName: widget.teacherName,
        subjectName: widget.subjectName,
        className: _selectedClass,
        bodyText: body,
        tableHeadersAndRows: zeros.isEmpty
            ? const []
            : [
                ['الفرض', 'النقطة', 'الاسم الكامل', 'رقم مسار'],
                ...zeros,
              ],
      );
      return;
    }

    // باقي التقارير القابلة للصياغة بالذكاء الاصطناعي أو الإدخال اليدوي
    final notesCtrl = TextEditingController();
    final studentCtrl = TextEditingController();
    final extraCtrl = TextEditingController(
      text: id == 'support_minutes'
          ? 'عدد الساعات: 2 ساعات | التاريخ: ${DateFormat('yyyy/MM/dd').format(DateTime.now())}'
          : '',
    );

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: TeacherThemeHelper.surface(ctx),
          title: Text(title,
              style: TextStyle(
                  color: TeacherThemeHelper.textPrimary(ctx),
                  fontWeight: FontWeight.bold,
                  fontSize: 15)),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (id == 'disciplinary') ...[
                  TextField(
                    controller: studentCtrl,
                    decoration: const InputDecoration(
                      labelText: 'اسم التلميذ(ة) المعني (أو رقم مسار)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                if (id == 'support_minutes') ...[
                  TextField(
                    controller: extraCtrl,
                    decoration: const InputDecoration(
                      labelText: 'تفاصيل الحصة والتوقيت والقاعة',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                TextField(
                  controller: notesCtrl,
                  maxLines: 4,
                  decoration: InputDecoration(
                    labelText: id == 'ai_report'
                        ? 'اكتب معطيات التقرير (ولو بالدارجة) ليصوغه الذكاء الاصطناعي...'
                        : 'تفاصيل وملاحظات التقرير / المحضر...',
                    border: const OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء'),
            ),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF0EA5E9)),
              onPressed: () => Navigator.pop(ctx, true),
              icon: const Icon(Icons.picture_as_pdf, color: Colors.white, size: 18),
              label: Text(
                id == 'ai_report' ? 'صياغة ذكية وطباعة PDF' : 'توليد PDF',
                style: const TextStyle(color: Colors.white),
              ),
            ),
          ],
        ),
      ),
    );

    if (ok != true) return;

    setState(() => _generating = true);
    try {
      String bodyText = notesCtrl.text.trim();
      if (id == 'ai_report') {
        final prompt = '''
أنت كاتب إداري تربوي مغربي محترف. صُغ تقريراً إدارياً رسمياً موجزاً ورصيناً باللغة العربية الفصحى بناءً على المعطيات التالية:
- المؤسسة: $_schoolName
- الأستاذ(ة): ${widget.teacherName}
- المادة: ${widget.subjectName}
- القسم: $_selectedClass
- التاريخ: ${DateFormat('yyyy/MM/dd').format(DateTime.now())}
- المعطيات: ${bodyText.isEmpty ? 'تقرير عام حول السير التربوي والمواظبة بالقسم.' : bodyText}

اكتب نص التقرير مباشرة دون مقدمات أو رموز Markdown.
''';
        try {
          bodyText = await CloudAiService.generateText(prompt, temperature: 0.3);
        } catch (_) {
          bodyText =
              'في إطار التتبع التربوي والإداري لمادة ${widget.subjectName} بالقسم $_selectedClass بتاريخ ${DateFormat('yyyy/MM/dd').format(DateTime.now())}، تم تسجيل المعطيات التالية: ${bodyText.isEmpty ? "السير العادي للدروس مع توصية بمواصلة تتبع المواظبة والواجبات المنزلية." : bodyText}';
        }
      } else if (id == 'disciplinary') {
        bodyText =
            'التلميذ(ة): ${studentCtrl.text.trim().isEmpty ? "غير محدد" : studentCtrl.text.trim()} — القسم: $_selectedClass.\n\n'
            'الموضوع: تقرير سلوكي / تأديبي.\n\n'
            'التفاصيل:\n${bodyText.isEmpty ? "سجل إخلال بالنظام الداخلي داخل الحصة الدراسية." : bodyText}';
      } else if (id == 'collective') {
        bodyText =
            'تقرير تربوي جماعي بخصوص القسم $_selectedClass في مادة ${widget.subjectName}:\n\n'
            '${bodyText.isEmpty ? "ملاحظات عامة حول مستوى التحصيل والمشاركة والانضباط الجماعي داخل القسم." : bodyText}';
      } else if (id == 'support_minutes') {
        bodyText =
            'محضر إنجاز ساعات الدعم / التعويض\n'
            '${extraCtrl.text.trim()}\n\n'
            'المحاور والأهداف التربوية المنجزة:\n${bodyText.isEmpty ? "مراجعة وتثبيت التعلمات الأساسية ومعالجة التعثرات." : bodyText}';
      }

      await _logDoc(title, '$title — $_selectedClass');
      if (!kIsWeb && Platform.isWindows) {
        final sts = _classStudents();
        final noticeDate = DateFormat('dd/MM/yyyy').format(DateTime.now());
        Map<String, dynamic>? payload;

        if (id == 'ai_report') {
          payload = {
            'action': 'ai_smart_report',
            'school_name': _schoolName,
            'directorate': _regionInfo,
            'selected_class': _selectedClass,
            'teacher': widget.teacherName,
            'notice_date': noticeDate,
            'ai_report_title': '$title — $_selectedClass',
            'ai_recipient': 'السيد مدير المؤسسة',
            'ai_sender_role': 'الأستاذ(ة): ${widget.teacherName}',
            'ai_report_body': bodyText,
          };
        } else if (id == 'disciplinary') {
          final target = studentCtrl.text.trim();
          final matched = target.isEmpty
              ? <Map<String, dynamic>>[]
              : sts
                  .where((s) {
                    final nm = (s['name'] ?? s['full_name'] ?? '').toString();
                    final cd = (s['code'] ?? '').toString();
                    return nm.contains(target) ||
                        cd.toUpperCase() == target.toUpperCase();
                  })
                  .map((s) => {
                        'full_name': (s['name'] ?? s['full_name'] ?? '').toString(),
                        'name': (s['name'] ?? s['full_name'] ?? '').toString(),
                        'code': (s['code'] ?? '').toString(),
                        'class': _selectedClass,
                      })
                  .toList();
          payload = {
            'action': 'disciplinary_report',
            'school_name': _schoolName,
            'directorate': _regionInfo,
            'selected_class': _selectedClass,
            'teacher': widget.teacherName,
            'notice_date': noticeDate,
            'is_blank': matched.isEmpty && target.isEmpty,
            'students': matched.isNotEmpty
                ? matched
                : (target.isNotEmpty
                    ? [
                        {
                          'full_name': target,
                          'name': target,
                          'code': '',
                          'class': _selectedClass,
                        }
                      ]
                    : []),
          };
        } else if (id == 'collective') {
          payload = {
            'action': 'collective_educational_report',
            'school_name': _schoolName,
            'directorate': _regionInfo,
            'selected_class': _selectedClass,
            'teacher': widget.teacherName,
            'notice_date': noticeDate,
            'is_blank': sts.isEmpty,
            'students': sts
                .map((s) => {
                      'full_name': (s['name'] ?? s['full_name'] ?? '').toString(),
                      'name': (s['name'] ?? s['full_name'] ?? '').toString(),
                      'code': (s['code'] ?? '').toString(),
                      'class': _selectedClass,
                    })
                .toList(),
          };
        } else if (id == 'support_minutes') {
          payload = {
            'action': 'support_compensation_minutes',
            'school_name': _schoolName,
            'directorate': _regionInfo,
            'selected_class': _selectedClass,
            'teacher': widget.teacherName,
            'subject': widget.subjectName,
            'notice_date': noticeDate,
            'session_type': 'support',
            'lesson_title': notesCtrl.text.trim(),
            'time_range': extraCtrl.text.trim(),
            'is_blank': false,
            'support_pages': [
              {
                'class_name': _selectedClass,
                'teacher': widget.teacherName,
                'subject': widget.subjectName,
                'students': sts
                    .map((s) => {
                          'full_name': (s['name'] ?? s['full_name'] ?? '').toString(),
                          'name': (s['name'] ?? s['full_name'] ?? '').toString(),
                          'class': _selectedClass,
                        })
                    .toList(),
              }
            ],
          };
        }

        if (payload != null) {
          final okPy = await TeacherExportService.tryPrintViaPythonWindows(
            pdfJobName: '${title}_$_selectedClass',
            payload: payload,
          );
          if (okPy) return;
        }
      }
      await TeacherExportService.printOfficialDocumentPdf(
        schoolName: _schoolName,
        regionInfo: _regionInfo,
        title: '$title — $_selectedClass',
        teacherName: widget.teacherName,
        subjectName: widget.subjectName,
        className: _selectedClass,
        bodyText: bodyText,
      );
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: const Color(0xFF0EA5E9),
          foregroundColor: Colors.white,
          title: const Text('مولد الوثائق (أقسامي فقط)',
              style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.bold)),
          bottom: TabBar(
            controller: _tabCtrl,
            labelColor: const Color(0xFFFDE047),
            unselectedLabelColor: Colors.white70,
            indicatorColor: const Color(0xFFFDE047),
            tabs: [
              const Tab(text: 'المجلدات والوثائق'),
              Tab(text: 'سجل وثائقي (${_myDocsLog.length})'),
            ],
          ),
        ),
        body: Container(
          decoration:
              BoxDecoration(gradient: TeacherThemeHelper.pageGradient(context)),
          child: TabBarView(
            controller: _tabCtrl,
            children: [
              ListView(
                padding: const EdgeInsets.all(14),
                children: [
                  if (widget.assignedClasses.isNotEmpty)
                    Card(
                      color: TeacherThemeHelper.surface(context),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: DropdownButtonFormField<String>(
                          initialValue: _selectedClass,
                          decoration: const InputDecoration(
                            labelText: 'القسم المستهدف (من أقسامك فقط)',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                          items: widget.assignedClasses
                              .map((c) =>
                                  DropdownMenuItem(value: c, child: Text(c)))
                              .toList(),
                          onChanged: (v) {
                            if (v != null) setState(() => _selectedClass = v);
                          },
                        ),
                      ),
                    ),
                  if (_generating) ...[
                    const SizedBox(height: 8),
                    const LinearProgressIndicator(),
                  ],
                  const SizedBox(height: 10),
                  ..._folders.entries.map(
                    (folder) => Card(
                      color: TeacherThemeHelper.surface(context),
                      margin: const EdgeInsets.only(bottom: 12),
                      child: ExpansionTile(
                        initiallyExpanded: true,
                        leading: Icon(Icons.folder_open,
                            color: TeacherThemeHelper.accentTitle(context)),
                        title: Text(
                          folder.key,
                          style: TextStyle(
                              color: TeacherThemeHelper.textPrimary(context),
                              fontWeight: FontWeight.bold,
                              fontSize: 15),
                        ),
                        children: folder.value.map((doc) {
                          return ListTile(
                            leading: Icon(doc['icon'] as IconData,
                                color: TeacherThemeHelper.accentLink(context)),
                            title: Text(
                              doc['title'] as String,
                              style: TextStyle(
                                  color: TeacherThemeHelper.textPrimary(context),
                                  fontWeight: FontWeight.w600),
                            ),
                            trailing: Icon(Icons.chevron_left,
                                color: TeacherThemeHelper.textSecondary(context)),
                            onTap: () => _openDocument(
                                doc['id'] as String, doc['title'] as String),
                          );
                        }).toList(),
                      ),
                    ),
                  ),
                ],
              ),
              _myDocsLog.isEmpty
                  ? Center(
                      child: Text(
                        'لا توجد وثائق مستخرجة بعد.\nيظهر هنا سجل وثائقك الخاصة فقط.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            color: TeacherThemeHelper.textSecondary(context)),
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.all(12),
                      itemCount: _myDocsLog.length,
                      itemBuilder: (_, i) {
                        final item = _myDocsLog[i];
                        return Card(
                          color: TeacherThemeHelper.surface(context),
                          child: ListTile(
                            leading: const Icon(Icons.picture_as_pdf,
                                color: Colors.redAccent),
                            title: Text('${item['title'] ?? 'وثيقة'}',
                                style: TextStyle(
                                    color:
                                        TeacherThemeHelper.textPrimary(context),
                                    fontWeight: FontWeight.bold)),
                            subtitle: Text(
                              '${item['message'] ?? ''}\n${item['date'] ?? ''} ${item['time'] ?? ''}',
                              style: TextStyle(
                                  color:
                                      TeacherThemeHelper.textSecondary(context),
                                  fontSize: 11.5),
                            ),
                          ),
                        );
                      },
                    ),
            ],
          ),
        ),
      ),
    );
  }
}
