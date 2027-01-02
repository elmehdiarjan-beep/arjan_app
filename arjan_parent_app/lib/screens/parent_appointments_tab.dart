import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart' hide TextDirection;
import '../services/parent_data_service.dart';
import '../services/zero_cost_cloud_services.dart';

/// قسم «المواعيد الإدارية الذكية» في تطبيق ولي الأمر بقفل لحظي (Real-Time Slot Locking)
/// المسار الموحد: schools/{school_code}/appointments/{target_role}_{YYYY-MM-DD}_{slot_code}
class ParentAppointmentsTab extends StatefulWidget {
  final String schoolCode;
  final String schoolName;
  final String massarCode;
  final String studentName;
  final String className;
  final ChildDataBundle data;

  const ParentAppointmentsTab({
    super.key,
    required this.schoolCode,
    required this.schoolName,
    required this.massarCode,
    required this.studentName,
    required this.className,
    required this.data,
  });

  @override
  State<ParentAppointmentsTab> createState() => _ParentAppointmentsTabState();
}

class _SlotOption {
  final String code;
  final String label;
  final String periodLabel;

  const _SlotOption({
    required this.code,
    required this.label,
    required this.periodLabel,
  });
}

class _ParentAppointmentsTabState extends State<ParentAppointmentsTab> {
  static const List<String> _reasons = [
    'تسوية وضعية تلميذ موجه للإدارة',
    'استفسار عن الغياب والمواظبة',
    'استفسار عن النقط والنتائج الدراسية',
    'طلب وثيقة إدارية',
  ];

  String _targetRole = 'surveillance'; // 'surveillance' | 'administration'
  String _selectedReason = _reasons[0];
  DateTime _selectedDate = DateTime.now();
  bool _booking = false;
  Map<String, dynamic> _config = {
    'enabled': true,
    'reception_days': [1, 2, 3, 4, 5],
    'mode': 'interval_slots',
    'slot_duration_minutes': 30,
    'morning_start': '08:30',
    'morning_end': '12:00',
    'afternoon_start': '14:30',
    'afternoon_end': '18:00',
  };

  @override
  void initState() {
    super.initState();
    _loadConfig();
    if (widget.data.referredToAdmin) {
      _selectedReason = _reasons[0];
    } else if (widget.data.totalUnjustifiedDisplay >= 4) {
      _selectedReason = _reasons[1];
    }
  }

  Future<void> _loadConfig() async {
    try {
      final db = await MultiProjectFirestoreRouter.dbForSchool(widget.schoolCode);
      final snap = await db
          .collection('schools')
          .doc(widget.schoolCode.trim().toUpperCase())
          .collection('settings')
          .doc('appointments_config')
          .get();
      if (snap.exists && snap.data() != null && mounted) {
        setState(() => _config = {..._config, ...snap.data()!});
      }
    } catch (_) {}
    _ensureValidSelectedDate();
  }

  List<int> get _receptionDays {
    final raw = _config['reception_days'];
    if (raw is List && raw.isNotEmpty) {
      return raw.map((e) => (e as num).toInt()).toList();
    }
    return [1, 2, 3, 4, 5];
  }

  void _ensureValidSelectedDate() {
    final allowed = _receptionDays;
    var candidate = DateTime(_selectedDate.year, _selectedDate.month, _selectedDate.day);
    for (int i = 0; i < 14; i++) {
      if (allowed.contains(candidate.weekday)) {
        if (mounted) setState(() => _selectedDate = candidate);
        return;
      }
      candidate = candidate.add(const Duration(days: 1));
    }
  }

  List<DateTime> _nextAvailableDates() {
    final allowed = _receptionDays;
    final today = DateTime.now();
    final out = <DateTime>[];
    for (int i = 0; i < 21 && out.length < 7; i++) {
      final d = DateTime(today.year, today.month, today.day).add(Duration(days: i));
      if (allowed.contains(d.weekday)) out.add(d);
    }
    return out;
  }

  int _parseMinutes(String hhmm, int fallback) {
    final p = hhmm.split(':');
    if (p.length != 2) return fallback;
    final h = int.tryParse(p[0].trim());
    final m = int.tryParse(p[1].trim());
    if (h == null || m == null) return fallback;
    return h * 60 + m;
  }

  String _fmtMinutes(int mins) {
    final h = (mins ~/ 60).toString().padLeft(2, '0');
    final m = (mins % 60).toString().padLeft(2, '0');
    return '$h:$m';
  }

  List<_SlotOption> _buildAllSlots() {
    final mode = (_config['mode'] ?? 'interval_slots').toString();
    final dur = ((_config['slot_duration_minutes'] as num?)?.toInt() ?? 30)
        .clamp(15, 120);
    final mStart = _parseMinutes('${_config['morning_start'] ?? '08:30'}', 8 * 60 + 30);
    final mEnd = _parseMinutes('${_config['morning_end'] ?? '12:00'}', 12 * 60);
    final aStart = _parseMinutes('${_config['afternoon_start'] ?? '14:30'}', 14 * 60 + 30);
    final aEnd = _parseMinutes('${_config['afternoon_end'] ?? '18:00'}', 18 * 60);

    if (mode == 'single_per_half_day') {
      return [
        _SlotOption(
          code: 'MORNING',
          label: 'الفترة الصباحية (${_fmtMinutes(mStart)} - ${_fmtMinutes(mEnd)})',
          periodLabel: 'صباحاً',
        ),
        _SlotOption(
          code: 'AFTERNOON',
          label: 'الفترة المسائية (${_fmtMinutes(aStart)} - ${_fmtMinutes(aEnd)})',
          periodLabel: 'مساءً',
        ),
      ];
    }

    final slots = <_SlotOption>[];
    for (int t = mStart; t + dur <= mEnd; t += dur) {
      final s = _fmtMinutes(t);
      final e = _fmtMinutes(t + dur);
      slots.add(_SlotOption(
        code: 'M_${s.replaceAll(':', '')}',
        label: '$s - $e',
        periodLabel: 'صباحاً',
      ));
    }
    for (int t = aStart; t + dur <= aEnd; t += dur) {
      final s = _fmtMinutes(t);
      final e = _fmtMinutes(t + dur);
      slots.add(_SlotOption(
        code: 'A_${s.replaceAll(':', '')}',
        label: '$s - $e',
        periodLabel: 'مساءً',
      ));
    }
    return slots;
  }

  String _dayArabic(int weekday) {
    switch (weekday) {
      case DateTime.monday:
        return 'الاثنين';
      case DateTime.tuesday:
        return 'الثلاثاء';
      case DateTime.wednesday:
        return 'الأربعاء';
      case DateTime.thursday:
        return 'الخميس';
      case DateTime.friday:
        return 'الجمعة';
      case DateTime.saturday:
        return 'السبت';
      default:
        return 'الأحد';
    }
  }

  String _statusText(String s) {
    switch (s) {
      case 'confirmed':
        return 'مؤكد ✅';
      case 'completed':
        return 'تمت الزيارة 🏁';
      default:
        return 'في انتظار التأكيد ⏳';
    }
  }

  Color _statusColor(String s) {
    switch (s) {
      case 'confirmed':
        return const Color(0xFF10B981);
      case 'completed':
        return const Color(0xFF0EA5E9);
      default:
        return const Color(0xFFF59E0B);
    }
  }

  /// حجز موعد عبر Firestore Transaction لمنع الحجز المزدوج نهائياً
  Future<void> _bookSlot(_SlotOption slot) async {
    if (_booking) return;
    setState(() => _booking = true);

    final sc = widget.schoolCode.trim().toUpperCase();
    final mc = widget.massarCode.trim().toUpperCase();
    final dateStr = DateFormat('yyyy-MM-dd').format(_selectedDate);
    final slotId = '${_targetRole}_${dateStr}_${slot.code}';

    try {
      final db = await MultiProjectFirestoreRouter.dbForSchool(sc);
      final docRef = db
          .collection('schools')
          .doc(sc)
          .collection('appointments')
          .doc(slotId);

      await db.runTransaction((tx) async {
        final existing = await tx.get(docRef);
        if (existing.exists) {
          throw StateError('SLOT_TAKEN');
        }
        tx.set(docRef, {
          'slot_id': slotId,
          'school_code': sc,
          'target_role': _targetRole,
          'date': dateStr,
          'slot_code': slot.code,
          'slot_label': slot.label,
          'period_label': slot.periodLabel,
          'reason': _selectedReason,
          'massar_code': mc,
          'student_name': widget.studentName,
          'class_name': widget.className,
          'absence_hours': widget.data.totalUnjustifiedDisplay,
          'referred_to_admin': widget.data.referredToAdmin,
          'total_reports': widget.data.totalReports,
          'status': 'pending',
          'created_at': FieldValue.serverTimestamp(),
          'updated_at': FieldValue.serverTimestamp(),
        });
      });

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: const Color(0xFF0F766E),
            content: Text(
              '✅ تم تثبيت موعدك بنجاح يوم ${_dayArabic(_selectedDate.weekday)} $dateStr (${slot.label}) — في انتظار تأكيد الإدارة.',
            ),
          ),
        );
      }
    } on StateError catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: Colors.redAccent,
            content: Text(
              e.message == 'SLOT_TAKEN'
                  ? '⚠️ عذراً، حُجزت هذه الفترة للتو من طرف ولي أمر آخر! المرجو اختيار فترة شاغرة أخرى.'
                  : 'تعذر حجز الموعد حالياً.',
            ),
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            backgroundColor: Colors.redAccent,
            content: Text('تعذر حجز الموعد. تحقق من اتصال الأنترنت.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _booking = false);
    }
  }

  /// إلغاء الموعد وتحرير الفترة فوراً لباقي الأولياء
  Future<void> _cancelAppointment(String slotId) async {
    try {
      final sc = widget.schoolCode.trim().toUpperCase();
      final db = await MultiProjectFirestoreRouter.dbForSchool(sc);
      await db
          .collection('schools')
          .doc(sc)
          .collection('appointments')
          .doc(slotId)
          .delete();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            backgroundColor: Color(0xFF0F766E),
            content: Text('تم إلغاء الموعد وإتاحة الفترة لولي أمر آخر.'),
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            backgroundColor: Colors.redAccent,
            content: Text('تعذر إلغاء الموعد حالياً.'),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final sc = widget.schoolCode.trim().toUpperCase();
    final mc = widget.massarCode.trim().toUpperCase();
    final db = MultiProjectFirestoreRouter.dbForSchoolSync(sc);
    final dateStr = DateFormat('yyyy-MM-dd').format(_selectedDate);
    final dates = _nextAvailableDates();
    final allSlots = _buildAllSlots();

    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: db
          .collection('schools')
          .doc(sc)
          .collection('appointments')
          .snapshots(),
      builder: (context, snap) {
        final docs = snap.data?.docs ?? const [];
        final bookedIds = <String>{};
        final myAppointments = <Map<String, dynamic>>[];

        for (final doc in docs) {
          final d = doc.data();
          final st = (d['status'] ?? 'pending').toString();
          if (st != 'cancelled') {
            bookedIds.add(doc.id);
          }
          if ((d['massar_code'] ?? '').toString().trim().toUpperCase() == mc) {
            myAppointments.add({...d, 'slot_id': doc.id});
          }
        }
        myAppointments.sort((a, b) =>
            '${b['date']} ${b['slot_code']}'.compareTo('${a['date']} ${a['slot_code']}'));

        // إظهار الفترات الشاغرة فقط (أي فترة محجوزة تختفي فوراً!)
        final freeSlots = allSlots
            .where((slot) => !bookedIds.contains('${_targetRole}_${dateStr}_${slot.code}'))
            .toList();

        return ListView(
          padding: const EdgeInsets.all(14),
          children: [
            if (widget.data.needsAdminAppointment)
              Card(
                color: const Color(0xFFFEF3C7),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: const BorderSide(color: Color(0xFFF59E0B)),
                ),
                child: const ListTile(
                  leading: Icon(Icons.info_outline, color: Color(0xFFB45309)),
                  title: Text(
                    'ننصحكم بحجز موعد قريب مع الحراسة العامة أو الإدارة',
                    style: TextStyle(
                      color: Color(0xFF92400E),
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                    ),
                  ),
                  subtitle: Text(
                    'للاطلاع المباشر على وضعية المواظبة والسلوك وتسوية الملف التربوي لابنكم/ابنتكم.',
                    style: TextStyle(color: Color(0xFF78350F), fontSize: 11.5),
                  ),
                ),
              ),
            const SizedBox(height: 6),
            if (myAppointments.isNotEmpty) ...[
              const Text(
                'مواعيدي الحالية:',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 6),
              ...myAppointments.map((ap) {
                final status = (ap['status'] ?? 'pending').toString();
                final sColor = _statusColor(status);
                final roleTitle = ap['target_role'] == 'administration'
                    ? 'الإدارة التربوية'
                    : 'الحراسة العامة';
                return Card(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                    side: BorderSide(color: sColor.withValues(alpha: 0.6)),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              '$roleTitle • ${ap['date']}',
                              style: const TextStyle(
                                  fontWeight: FontWeight.bold, fontSize: 13.5),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: sColor.withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                _statusText(status),
                                style: TextStyle(
                                  color: sColor,
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text('الفترة: ${ap['slot_label'] ?? ap['slot_code']}'),
                        Text('السبب: ${ap['reason'] ?? ''}',
                            style: const TextStyle(
                                color: Colors.grey, fontSize: 12)),
                        if (status != 'completed') ...[
                          const SizedBox(height: 8),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                foregroundColor: Colors.redAccent,
                                side: const BorderSide(color: Colors.redAccent),
                              ),
                              onPressed: () =>
                                  _cancelAppointment(ap['slot_id'].toString()),
                              icon: const Icon(Icons.cancel_outlined, size: 17),
                              label: const Text('إلغاء الموعد'),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              }),
              const SizedBox(height: 14),
            ],
            Card(
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16)),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Row(
                      children: [
                        Icon(Icons.calendar_month, color: Color(0xFF0F766E)),
                        SizedBox(width: 8),
                        Text(
                          'طلب موعد مع الإدارة / الحراسة العامة',
                          style: TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 14.5),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    const Text('1) اختر الجهة:',
                        style: TextStyle(fontWeight: FontWeight.w600)),
                    const SizedBox(height: 6),
                    SegmentedButton<String>(
                      segments: const [
                        ButtonSegment(
                          value: 'surveillance',
                          icon: Icon(Icons.admin_panel_settings, size: 17),
                          label: Text('الحراسة العامة'),
                        ),
                        ButtonSegment(
                          value: 'administration',
                          icon: Icon(Icons.school, size: 17),
                          label: Text('الإدارة التربوية'),
                        ),
                      ],
                      selected: {_targetRole},
                      onSelectionChanged: (s) =>
                          setState(() => _targetRole = s.first),
                    ),
                    const SizedBox(height: 12),
                    const Text('2) سبب الزيارة:',
                        style: TextStyle(fontWeight: FontWeight.w600)),
                    const SizedBox(height: 6),
                    DropdownButtonFormField<String>(
                      initialValue: _selectedReason,
                      isExpanded: true,
                      decoration: InputDecoration(
                        isDense: true,
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12)),
                      ),
                      items: _reasons
                          .map((r) => DropdownMenuItem(
                              value: r, child: Text(r, style: const TextStyle(fontSize: 13))))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setState(() => _selectedReason = v);
                      },
                    ),
                    const SizedBox(height: 12),
                    const Text('3) اختر اليوم:',
                        style: TextStyle(fontWeight: FontWeight.w600)),
                    const SizedBox(height: 6),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: dates.map((d) {
                          final ds = DateFormat('yyyy-MM-dd').format(d);
                          final isSel = ds == dateStr;
                          return Padding(
                            padding: const EdgeInsets.only(left: 6),
                            child: ChoiceChip(
                              selected: isSel,
                              selectedColor: const Color(0xFF0F766E),
                              labelStyle: TextStyle(
                                color: isSel ? Colors.white : null,
                                fontWeight:
                                    isSel ? FontWeight.bold : FontWeight.normal,
                                fontSize: 12,
                              ),
                              label: Text('${_dayArabic(d.weekday)}\n${DateFormat('dd/MM').format(d)}'),
                              onSelected: (_) =>
                                  setState(() => _selectedDate = d),
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('4) الفترات الشاغرة الآن (لحظياً):',
                            style: TextStyle(fontWeight: FontWeight.w600)),
                        Text(
                          '${freeSlots.length} فترة متاحة',
                          style: const TextStyle(
                            color: Color(0xFF10B981),
                            fontSize: 11.5,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    if (_config['enabled'] == false)
                      const Padding(
                        padding: EdgeInsets.all(12),
                        child: Text(
                            'خدمة حجز المواعيد متوقفة مؤقتاً من طرف إدارة المؤسسة.'),
                      )
                    else if (freeSlots.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(12),
                        child: Text(
                          'جميع الفترات محجوزة في هذا اليوم. المرجو اختيار يوم آخر.',
                          style: TextStyle(color: Colors.orange),
                        ),
                      )
                    else
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: freeSlots.map((slot) {
                          return ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF0F766E),
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                            onPressed: _booking ? null : () => _bookSlot(slot),
                            icon: const Icon(Icons.event_available, size: 16),
                            label: Text('${slot.label} (${slot.periodLabel})',
                                style: const TextStyle(fontSize: 12)),
                          );
                        }).toList(),
                      ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
