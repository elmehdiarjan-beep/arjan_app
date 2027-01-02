import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'package:url_launcher/url_launcher.dart';
import '../services/teacher_absence_sync.dart';
import '../services/teacher_cloud_service.dart';
import 'teacher_theme_helper.dart';

/// بوابة الغياب الخاصة بالأستاذ:
/// - نفس منطق الإدخال السريع لبوابة الغياب في التدبير الإداري (Space)
/// - مقتصرة حصراً على الأقسام المسندة للأستاذ وحصصه اليومية فقط
/// - مزامنة تلقائية مع `schools/{schoolCode}/absence_daily/{class}_{date}`
class TeacherAbsenceScreen extends StatefulWidget {
  final String teacherName;
  final String subjectName;
  final List<String> assignedClasses;
  final List<dynamic> allStudents;
  final Map<String, Map<String, String>> tuteursDb;
  final List<dynamic> timetableRows;
  final bool Function(String, String) teacherMatches;

  const TeacherAbsenceScreen({
    super.key,
    required this.teacherName,
    required this.subjectName,
    required this.assignedClasses,
    required this.allStudents,
    required this.tuteursDb,
    required this.timetableRows,
    required this.teacherMatches,
  });

  @override
  State<TeacherAbsenceScreen> createState() => _TeacherAbsenceScreenState();
}

class _TeacherAbsenceScreenState extends State<TeacherAbsenceScreen> {
  static const List<String> _hourLabels = [
    '8-9',
    '9-10',
    '10-11',
    '11-12',
    '14-15',
    '15-16',
    '16-17',
    '17-18',
  ];
  static const List<String> _dayEngOrder = [
    'lundi',
    'mardi',
    'mercredi',
    'jeudi',
    'vendredi',
    'samedi',
  ];

  String _selectedClass = '';
  DateTime _selectedDate = DateTime.now();
  List<int> _teacherDaySlots = const [];
  int _activeHourSlot = 0;
  List<Map<String, dynamic>> _rows = [];
  bool _loading = true;
  bool _saving = false;
  String _schoolName = 'المؤسسة التعليمية';
  String _statusMsg = '';

  final TextEditingController _quickCtrl = TextEditingController();
  final FocusNode _quickFocus = FocusNode();

  @override
  void initState() {
    super.initState();
    _selectedClass =
        widget.assignedClasses.isNotEmpty ? widget.assignedClasses.first : '';
    _loadSession();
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

  int? _hourToSlot(String raw) {
    final clean = raw.replaceAll(' ', '').replaceAll('h', ':');
    if (clean.startsWith('08') || clean.startsWith('8')) return 0;
    if (clean.startsWith('09') || clean.startsWith('9')) return 1;
    if (clean.startsWith('10')) return 2;
    if (clean.startsWith('11')) return 3;
    if (clean.startsWith('14') || clean.startsWith('2')) return 4;
    if (clean.startsWith('15') || clean.startsWith('3')) return 5;
    if (clean.startsWith('16') || clean.startsWith('4')) return 6;
    if (clean.startsWith('17') || clean.startsWith('5')) return 7;
    return null;
  }

  bool _dayMatches(String rawDay, int weekday) {
    if (weekday < DateTime.monday || weekday > DateTime.saturday) return false;
    final eng = _dayEngOrder[weekday - 1];
    final norm = _norm(rawDay);
    const arMap = {
      'lundi': ['اثنين', 'إثنين', 'lundi', 'monday', 'lun'],
      'mardi': ['ثلاثاء', 'mardi', 'tuesday', 'mar'],
      'mercredi': ['اربعاء', 'أربعاء', 'mercredi', 'wednesday', 'mer'],
      'jeudi': ['خميس', 'jeudi', 'thursday', 'jeu'],
      'vendredi': ['جمعه', 'جمعة', 'vendredi', 'friday', 'ven'],
      'samedi': ['سبت', 'samedi', 'saturday', 'sam'],
    };
    return (arMap[eng] ?? const []).any((k) => norm.contains(k));
  }

  List<int> _computeTeacherSlotsForClassAndDay(String cls, DateTime dt) {
    final slots = <int>{};
    for (final raw in widget.timetableRows.whereType<Map>()) {
      final tName = (raw['teacher'] ??
              raw['Teachers'] ??
              raw['Prof'] ??
              raw['الأستاذ'] ??
              '')
          .toString();
      final rCls = (raw['class'] ??
              raw['Students Sets'] ??
              raw['Class'] ??
              raw['القسم'] ??
              '')
          .toString()
          .trim();
      final rDay = (raw['day'] ?? raw['Day'] ?? raw['اليوم'] ?? '').toString();
      final rHour =
          (raw['hour'] ?? raw['Hour'] ?? raw['الحصة'] ?? '').toString();
      if (rCls == cls &&
          widget.teacherMatches(tName, widget.teacherName) &&
          _dayMatches(rDay, dt.weekday)) {
        final s = _hourToSlot(rHour);
        if (s != null) slots.add(s);
      }
    }
    final list = slots.toList()..sort();
    return list;
  }

  Future<void> _loadSession() async {
    setState(() => _loading = true);
    final ctx = await TeacherCloudService.loadTeacherContext();
    _schoolName = ctx['school_name'] ?? 'المؤسسة التعليمية';

    if (_selectedClass.isEmpty) {
      setState(() => _loading = false);
      return;
    }

    _teacherDaySlots =
        _computeTeacherSlotsForClassAndDay(_selectedClass, _selectedDate);
    final validSlots = _teacherDaySlots.isNotEmpty
        ? _teacherDaySlots
        : const [0, 1, 2, 3, 4, 5, 6, 7];
    if (!validSlots.contains(_activeHourSlot)) {
      _activeHourSlot = validSlots.first;
    }

    final savedMap = await TeacherAbsenceSync.loadDailyClassSession(
      className: _selectedClass,
      date: _selectedDate,
    );

    final students = widget.allStudents
        .whereType<Map>()
        .where((s) =>
            (s['class'] ?? s['classe'] ?? '').toString().trim() ==
            _selectedClass)
        .toList()
      ..sort((a, b) => (a['name'] ?? a['full_name'] ?? '')
          .toString()
          .compareTo((b['name'] ?? b['full_name'] ?? '').toString()));

    _rows = students.asMap().entries.map((entry) {
      final idx = entry.key;
      final st = entry.value;
      final code = (st['code'] ?? st['massar'] ?? '').toString().trim();
      final name = (st['name'] ?? st['full_name'] ?? '').toString().trim();
      final tut = widget.tuteursDb[code] ?? const {};
      final phone = (tut['tuteur_phone'] ??
              st['tuteur_phone'] ??
              tut['father_phone'] ??
              st['father_phone'] ??
              '')
          .toString()
          .trim();

      final saved = savedMap[code] ?? savedMap[code.toUpperCase()];
      final rawH = saved?['hours'] is List ? saved!['hours'] as List : const [];
      final hours = List<bool>.generate(
        8,
        (i) => i < rawH.length && rawH[i] == true,
      );

      return <String, dynamic>{
        'rt': idx + 1,
        'code': code,
        'name': name,
        'phone': phone,
        'hours': hours,
        'justifie': saved?['justifie'] == true,
      };
    }).toList();

    if (mounted) setState(() => _loading = false);
  }

  Future<void> _save({bool silent = false}) async {
    if (_selectedClass.isEmpty || _saving) return;
    setState(() => _saving = true);
    try {
      await TeacherAbsenceSync.saveDailyClassSession(
        className: _selectedClass,
        date: _selectedDate,
        rows: _rows,
        teacherName: widget.teacherName,
      );
      if (!silent && mounted) {
        final cnt = _rows
            .where((r) => (r['hours'] as List<bool>).any((e) => e))
            .length;
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(
              '✅ تم حفظ ومزامنة غياب $_selectedClass مع التدبير الإداري ($cnt تلميذ)'),
          backgroundColor: const Color(0xFF15803D),
        ));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _toggleSlot(Map<String, dynamic> row, int slot) {
    final hours = row['hours'] as List<bool>;
    setState(() {
      hours[slot] = !hours[slot];
      _statusMsg = hours[slot]
          ? '🔴 تسجيل غياب: ${row['name']} (${_hourLabels[slot]})'
          : '↩️ إلغاء غياب: ${row['name']} (${_hourLabels[slot]})';
    });
    _save(silent: true);
  }

  void _handleQuick(String val) {
    if (val.endsWith(' ')) {
      final q = _norm(val);
      if (q.isNotEmpty) {
        Map<String, dynamic>? found;
        if (RegExp(r'^\d+$').hasMatch(q)) {
          final n = int.tryParse(q);
          for (final r in _rows) {
            if (r['rt'] == n) {
              found = r;
              break;
            }
          }
        }
        found ??= _rows.cast<Map<String, dynamic>?>().firstWhere(
              (r) =>
                  r != null &&
                  (_norm(r['name'].toString()).contains(q) ||
                      _norm(r['code'].toString()).startsWith(q)),
              orElse: () => null,
            );
        if (found != null) {
          _toggleSlot(found, _activeHourSlot);
          _quickCtrl.clear();
          _quickFocus.requestFocus();
        }
      }
    }
  }

  Future<void> _sendSmsToAbsentees() async {
    final absentees = _rows
        .where((r) => (r['hours'] as List<bool>)[_activeHourSlot])
        .toList();
    if (absentees.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('لا يوجد غياب مسجل في هذه الحصة.'),
      ));
      return;
    }
    final dtStr = DateFormat('yyyy/MM/dd').format(_selectedDate);
    final phones = <String>[];
    for (final st in absentees) {
      final code = st['code'].toString();
      final name = st['name'].toString();
      final phone = st['phone'].toString();
      if (phone.isNotEmpty && !phones.contains(phone)) phones.add(phone);
      final msg =
          '$_schoolName: نخبركم بغياب التلميذ(ة) $name ($_selectedClass) يوم $dtStr خلال الحصة ${_hourLabels[_activeHourSlot]}. المرجو الحرص على المواظبة.';
      await TeacherCloudService.logTeacherArchiveEntry(
        portal: 'بوابة الغياب',
        type: 'absence',
        title: 'إشعار غياب — $_selectedClass',
        message: msg,
        recipientName: name,
        recipientPhone: phone,
        className: _selectedClass,
        massarCode: code,
        channel: 'SMS',
        category: 'ملف الغياب و التاخر المتكرر',
      );
    }

    if (phones.isNotEmpty) {
      final sep = (!kIsWeb && Platform.isIOS) ? ',' : ';';
      final uri = Uri(
        scheme: 'sms',
        path: phones.join(sep),
        queryParameters: {
          'body':
              '$_schoolName: نخبركم بتسجيل غياب ابنكم/ابنتكم يوم $dtStr خلال الحصة ${_hourLabels[_activeHourSlot]}.',
        },
      );
      try {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      } catch (_) {}
    }

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(
            '✅ تم أرشفة ${absentees.length} إشعار غياب في سجل الأستاذ وفي التدبير الإداري'),
        backgroundColor: const Color(0xFF15803D),
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    final visibleSlots = _teacherDaySlots.isNotEmpty
        ? _teacherDaySlots
        : const [0, 1, 2, 3, 4, 5, 6, 7];
    final absentCount = _rows
        .where((r) => (r['hours'] as List<bool>).any((e) => e))
        .length;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: const Color(0xFFDC2626),
          foregroundColor: Colors.white,
          title: const Text('بوابة الغياب (حصصي فقط)',
              style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.bold)),
          actions: [
            IconButton(
              tooltip: 'إشعار المتغيبين SMS وأرشفة',
              icon: const Icon(Icons.sms),
              onPressed: _sendSmsToAbsentees,
            ),
            IconButton(
              tooltip: 'حفظ ومزامنة مع التدبير الإداري',
              icon: _saving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Colors.white),
                    )
                  : const Icon(Icons.cloud_upload),
              onPressed: () => _save(),
            ),
          ],
        ),
        body: Container(
          decoration:
              BoxDecoration(gradient: TeacherThemeHelper.pageGradient(context)),
          child: widget.assignedClasses.isEmpty
              ? Center(
                  child: Text(
                    'لا توجد أقسام مسندة لك بعد. تأكد من استيراد استعمال الزمن.',
                    style: TextStyle(
                        color: TeacherThemeHelper.textSecondary(context)),
                  ),
                )
              : Column(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      color: TeacherThemeHelper.surface(context),
                      child: Column(
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: DropdownButtonFormField<String>(
                                  initialValue: _selectedClass,
                                  decoration: const InputDecoration(
                                    labelText: 'القسم المسند',
                                    isDense: true,
                                    border: OutlineInputBorder(),
                                  ),
                                  items: widget.assignedClasses
                                      .map((c) => DropdownMenuItem(
                                          value: c, child: Text(c)))
                                      .toList(),
                                  onChanged: (v) {
                                    if (v != null) {
                                      setState(() => _selectedClass = v);
                                      _loadSession();
                                    }
                                  },
                                ),
                              ),
                              const SizedBox(width: 8),
                              OutlinedButton.icon(
                                icon: const Icon(Icons.calendar_today, size: 16),
                                label: Text(
                                    DateFormat('MM/dd').format(_selectedDate)),
                                onPressed: () async {
                                  final picked = await showDatePicker(
                                    context: context,
                                    initialDate: _selectedDate,
                                    firstDate: DateTime(2024),
                                    lastDate: DateTime(2030),
                                  );
                                  if (picked != null) {
                                    setState(() => _selectedDate = picked);
                                    _loadSession();
                                  }
                                },
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Align(
                            alignment: Alignment.centerRight,
                            child: Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              children: [
                                Text(
                                  _teacherDaySlots.isNotEmpty
                                      ? 'حصصي اليوم:'
                                      : 'الحصص (لم يُستورد استعمال الزمن لهذا اليوم):',
                                  style: TextStyle(
                                      color: TeacherThemeHelper.textSecondary(
                                          context),
                                      fontSize: 11.5),
                                ),
                                ...visibleSlots.map(
                                  (slot) => ChoiceChip(
                                    label: Text(_hourLabels[slot],
                                        style: const TextStyle(fontSize: 11)),
                                    selected: _activeHourSlot == slot,
                                    onSelected: (_) =>
                                        setState(() => _activeHourSlot = slot),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 8),
                          TextField(
                            controller: _quickCtrl,
                            focusNode: _quickFocus,
                            onChanged: _handleQuick,
                            decoration: InputDecoration(
                              hintText:
                                  'رقم الترتيب أو الاسم + Space لتسجيل الغياب في ${_hourLabels[_activeHourSlot]}...',
                              prefixIcon: const Icon(Icons.flash_on,
                                  color: Colors.orange),
                              filled: true,
                              fillColor: TeacherThemeHelper.surfaceAlt(context),
                              isDense: true,
                              border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(10)),
                            ),
                          ),
                          if (_statusMsg.isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text(_statusMsg,
                                style: TextStyle(
                                    color:
                                        TeacherThemeHelper.accentLink(context),
                                    fontSize: 11.5)),
                          ],
                          const SizedBox(height: 4),
                          Text(
                            'المتغيبون اليوم في هذا القسم: $absentCount / ${_rows.length} (مزامنة تلقائية مع الإدارة)',
                            style: TextStyle(
                                color: TeacherThemeHelper.textSecondary(context),
                                fontSize: 11),
                          ),
                        ],
                      ),
                    ),
                    const Divider(height: 1),
                    Expanded(
                      child: _loading
                          ? const Center(child: CircularProgressIndicator())
                          : ListView.builder(
                              padding: const EdgeInsets.all(8),
                              itemCount: _rows.length,
                              itemBuilder: (_, idx) {
                                final r = _rows[idx];
                                final hours = r['hours'] as List<bool>;
                                final isAbsNow = hours[_activeHourSlot];
                                return Card(
                                  color: isAbsNow
                                      ? (TeacherThemeHelper.isLight(context)
                                          ? const Color(0xFFFEE2E2)
                                          : const Color(0xFF450A0A))
                                      : TeacherThemeHelper.surface(context),
                                  margin:
                                      const EdgeInsets.symmetric(vertical: 3),
                                  child: ListTile(
                                    dense: true,
                                    leading: CircleAvatar(
                                      radius: 15,
                                      backgroundColor: isAbsNow
                                          ? Colors.red
                                          : const Color(0xFF0F766E),
                                      child: Text('${r['rt']}',
                                          style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 11)),
                                    ),
                                    title: Text(
                                      '${r['name']}',
                                      style: TextStyle(
                                          color: TeacherThemeHelper.textPrimary(
                                              context),
                                          fontWeight: FontWeight.bold,
                                          fontSize: 13),
                                    ),
                                    subtitle: Wrap(
                                      spacing: 4,
                                      children: visibleSlots
                                          .map(
                                            (slot) => FilterChip(
                                              visualDensity:
                                                  VisualDensity.compact,
                                              label: Text(_hourLabels[slot],
                                                  style: const TextStyle(
                                                      fontSize: 9.5)),
                                              selected: hours[slot],
                                              selectedColor:
                                                  Colors.red.shade300,
                                              onSelected: (_) =>
                                                  _toggleSlot(r, slot),
                                            ),
                                          )
                                          .toList(),
                                    ),
                                    trailing: IconButton(
                                      icon: Icon(
                                        isAbsNow
                                            ? Icons.person_off
                                            : Icons.check_circle_outline,
                                        color: isAbsNow
                                            ? Colors.red
                                            : Colors.green,
                                      ),
                                      onPressed: () =>
                                          _toggleSlot(r, _activeHourSlot),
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
