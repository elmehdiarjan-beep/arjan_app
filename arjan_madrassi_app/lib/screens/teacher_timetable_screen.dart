import 'package:flutter/material.dart';
import '../services/teacher_cloud_service.dart';
import '../services/teacher_export_service.dart';
import 'teacher_theme_helper.dart';

/// بوابة استعمال الزمن الخاصة بالأستاذ:
/// - التبويب 1: استعمال الزمن الشخصي للأستاذ فقط
/// - التبويب 2: استعمال الزمن للأقسام المسندة له فقط
class TeacherTimetableScreen extends StatefulWidget {
  final String teacherName;
  final String subjectName;
  final List<String> assignedClasses;
  final List<dynamic> timetableRows;
  final bool Function(String, String) teacherMatches;

  const TeacherTimetableScreen({
    super.key,
    required this.teacherName,
    required this.subjectName,
    required this.assignedClasses,
    required this.timetableRows,
    required this.teacherMatches,
  });

  @override
  State<TeacherTimetableScreen> createState() => _TeacherTimetableScreenState();
}

class _TeacherTimetableScreenState extends State<TeacherTimetableScreen>
    with SingleTickerProviderStateMixin {
  static const List<String> _days = [
    'الإثنين',
    'الثلاثاء',
    'الأربعاء',
    'الخميس',
    'الجمعة',
    'السبت',
  ];
  static const List<String> _hours = [
    '08-09',
    '09-10',
    '10-11',
    '11-12',
    '14-15',
    '15-16',
    '16-17',
    '17-18',
  ];

  late TabController _tabCtrl;
  String _selectedClass = '';
  String _schoolName = 'المؤسسة التعليمية';
  String _regionInfo = '';

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 2, vsync: this);
    _selectedClass =
        widget.assignedClasses.isNotEmpty ? widget.assignedClasses.first : '';
    TeacherCloudService.loadTeacherContext().then((ctx) {
      if (mounted) {
        setState(() {
          _schoolName = ctx['school_name'] ?? _schoolName;
          _regionInfo = ctx['region_info'] ?? '';
        });
      }
    });
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    super.dispose();
  }

  String _norm(String s) => s
      .trim()
      .toLowerCase()
      .replaceAll(RegExp(r'[أإآ]'), 'ا')
      .replaceAll('ة', 'ه')
      .replaceAll('ى', 'ي');

  int? _dayIndex(String raw) {
    final n = _norm(raw);
    if (n.contains('اثنين') || n.contains('إثنين') || n.contains('lun') || n.contains('mon')) return 0;
    if (n.contains('ثلاثاء') || n.contains('mar') || n.contains('tue')) return 1;
    if (n.contains('اربعاء') || n.contains('أربعاء') || n.contains('mer') || n.contains('wed')) return 2;
    if (n.contains('خميس') || n.contains('jeu') || n.contains('thu')) return 3;
    if (n.contains('جمعه') || n.contains('جمعة') || n.contains('ven') || n.contains('fri')) return 4;
    if (n.contains('سبت') || n.contains('sam') || n.contains('sat')) return 5;
    return null;
  }

  int? _hourIndex(String raw) {
    final c = raw.replaceAll(' ', '');
    if (c.startsWith('08') || c.startsWith('8')) return 0;
    if (c.startsWith('09') || c.startsWith('9')) return 1;
    if (c.startsWith('10')) return 2;
    if (c.startsWith('11')) return 3;
    if (c.startsWith('14') || c.startsWith('2')) return 4;
    if (c.startsWith('15') || c.startsWith('3')) return 5;
    if (c.startsWith('16') || c.startsWith('4')) return 6;
    if (c.startsWith('17') || c.startsWith('5')) return 7;
    return null;
  }

  Map<String, String> _buildGrid({required bool forTeacher}) {
    final grid = <String, String>{};
    for (final raw in widget.timetableRows.whereType<Map>()) {
      final tName = (raw['teacher'] ??
              raw['Teachers'] ??
              raw['Prof'] ??
              raw['الأستاذ'] ??
              '')
          .toString()
          .trim();
      final cls = (raw['class'] ??
              raw['Students Sets'] ??
              raw['Class'] ??
              raw['القسم'] ??
              '')
          .toString()
          .trim();
      final subj = (raw['subject'] ??
              raw['Subject'] ??
              raw['المادة'] ??
              '')
          .toString()
          .trim();
      final room =
          (raw['room'] ?? raw['Room'] ?? raw['القاعة'] ?? '').toString().trim();
      final dIdx = _dayIndex(
          (raw['day'] ?? raw['Day'] ?? raw['اليوم'] ?? '').toString());
      final hIdx = _hourIndex(
          (raw['hour'] ?? raw['Hour'] ?? raw['الحصة'] ?? '').toString());
      if (dIdx == null || hIdx == null) continue;

      if (forTeacher) {
        if (!widget.teacherMatches(tName, widget.teacherName)) continue;
        grid['$dIdx-$hIdx'] =
            room.isNotEmpty ? '$cls\n($room)' : cls;
      } else {
        if (cls != _selectedClass) continue;
        grid['$dIdx-$hIdx'] =
            room.isNotEmpty ? '$subj\n($room)' : subj;
      }
    }
    return grid;
  }

  Future<void> _exportPdf({required bool forTeacher}) async {
    final grid = _buildGrid(forTeacher: forTeacher);
    final rows = <List<String>>[
      ['اليوم', ..._hours],
      ...List.generate(
        _days.length,
        (d) => [
          _days[d],
          ...List.generate(
            _hours.length,
            (h) => (grid['$d-$h'] ?? '').replaceAll('\n', ' '),
          ),
        ],
      ),
    ];
    await TeacherExportService.printOfficialDocumentPdf(
      schoolName: _schoolName,
      regionInfo: _regionInfo,
      title: forTeacher
          ? 'استعمال الزمن للأستاذ(ة): ${widget.teacherName}'
          : 'استعمال الزمن للقسم: $_selectedClass',
      teacherName: widget.teacherName,
      subjectName: widget.subjectName,
      className: forTeacher ? 'أقسام الأستاذ' : _selectedClass,
      bodyText: '',
      tableHeadersAndRows: rows,
      landscape: true,
    );
  }

  Widget _gridWidget(Map<String, String> grid) {
    final light = TeacherThemeHelper.isLight(context);
    if (grid.isEmpty) {
      return Center(
        child: Text(
          'لا توجد حصص مسجلة حالياً.',
          style: TextStyle(color: TeacherThemeHelper.textSecondary(context)),
        ),
      );
    }
    return Scrollbar(
      thumbVisibility: true,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(10),
          child: DataTable(
            headingRowColor: WidgetStatePropertyAll(
              light ? const Color(0xFFD1FAE5) : const Color(0xFF065F46),
            ),
            border: TableBorder.all(
              color: TeacherThemeHelper.border(context),
              width: 0.7,
            ),
            columnSpacing: 12,
            dataRowMinHeight: 48,
            dataRowMaxHeight: 60,
            columns: [
              const DataColumn(
                label: Text('اليوم', style: TextStyle(fontWeight: FontWeight.bold)),
              ),
              ..._hours.map(
                (h) => DataColumn(
                  label: Text(h, style: const TextStyle(fontWeight: FontWeight.bold)),
                ),
              ),
            ],
            rows: List.generate(
              _days.length,
              (d) => DataRow(
                cells: [
                  DataCell(
                    Text(_days[d],
                        style: const TextStyle(fontWeight: FontWeight.bold)),
                  ),
                  ...List.generate(
                    _hours.length,
                    (h) {
                      final txt = grid['$d-$h'] ?? '';
                      return DataCell(
                        Container(
                          width: 96,
                          alignment: Alignment.center,
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          color: txt.isEmpty
                              ? null
                              : (light
                                  ? const Color(0xFFE0F2FE)
                                  : const Color(0xFF0C4A6E)),
                          child: Text(
                            txt,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                              color: TeacherThemeHelper.textPrimary(context),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: const Color(0xFF10B981),
          foregroundColor: Colors.white,
          title: const Text('استعمال الزمن',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          actions: [
            IconButton(
              tooltip: 'طباعة PDF',
              icon: const Icon(Icons.picture_as_pdf),
              onPressed: () => _exportPdf(forTeacher: _tabCtrl.index == 0),
            ),
          ],
          bottom: TabBar(
            controller: _tabCtrl,
            labelColor: const Color(0xFFFDE047),
            unselectedLabelColor: Colors.white70,
            indicatorColor: const Color(0xFFFDE047),
            tabs: const [
              Tab(text: 'استعمال الزمن الخاص بي'),
              Tab(text: 'أقسامي فقط'),
            ],
          ),
        ),
        body: Container(
          decoration:
              BoxDecoration(gradient: TeacherThemeHelper.pageGradient(context)),
          child: TabBarView(
            controller: _tabCtrl,
            children: [
              _gridWidget(_buildGrid(forTeacher: true)),
              Column(
                children: [
                  if (widget.assignedClasses.isNotEmpty)
                    Container(
                      padding: const EdgeInsets.all(10),
                      color: TeacherThemeHelper.surface(context),
                      child: DropdownButtonFormField<String>(
                        initialValue: _selectedClass,
                        decoration: const InputDecoration(
                          labelText: 'اختر القسم (من أقسامك فقط)',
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
                  Expanded(child: _gridWidget(_buildGrid(forTeacher: false))),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
