import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'zero_cost_cloud_services.dart';

/// نافذة إدارة المواعيد الإدارية الذكية وإعدادات أوقات الاستقبال الأسبوعية
/// - تعرض المواعيد لحظياً عبر StreamBuilder مع بيانات التلميذ الكاملة:
///   (القسم، مجموع ساعات الغياب، هل هو ضمن لائحة التلاميذ الموجهين للإدارة)
/// - أزرار الإجراءات: تأكيد الموعد • تمت الزيارة • إلغاء وتحرير الفترة
class AdminAppointmentsManagerDialog extends StatefulWidget {
  final String schoolCode;
  final List<dynamic> studentsData;
  final double Function(String massarCode) absenceHoursResolver;
  final bool Function(String massarCode) isReferredToAdminResolver;

  const AdminAppointmentsManagerDialog({
    super.key,
    required this.schoolCode,
    required this.studentsData,
    required this.absenceHoursResolver,
    required this.isReferredToAdminResolver,
  });

  static Future<void> show(
    BuildContext context, {
    required String schoolCode,
    required List<dynamic> studentsData,
    required double Function(String massarCode) absenceHoursResolver,
    required bool Function(String massarCode) isReferredToAdminResolver,
  }) {
    return showDialog(
      context: context,
      builder: (_) => AdminAppointmentsManagerDialog(
        schoolCode: schoolCode,
        studentsData: studentsData,
        absenceHoursResolver: absenceHoursResolver,
        isReferredToAdminResolver: isReferredToAdminResolver,
      ),
    );
  }

  @override
  State<AdminAppointmentsManagerDialog> createState() =>
      _AdminAppointmentsManagerDialogState();
}

class _AdminAppointmentsManagerDialogState
    extends State<AdminAppointmentsManagerDialog>
    with SingleTickerProviderStateMixin {
  late final TabController _tabCtrl;
  Map<String, dynamic> _cfg =
      Map<String, dynamic>.from(AppointmentsService.defaultConfig);
  bool _savingCfg = false;
  String _roleFilter = 'all'; // 'all' | 'surveillance' | 'administration'

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 2, vsync: this);
    _loadConfig();
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadConfig() async {
    final loaded = await AppointmentsService.loadConfig(widget.schoolCode);
    if (mounted) setState(() => _cfg = loaded);
  }

  Future<void> _saveConfig() async {
    setState(() => _savingCfg = true);
    try {
      await AppointmentsService.saveConfig(widget.schoolCode, _cfg);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            backgroundColor: Color(0xFF0F766E),
            content: Text('✅ تم حفظ إعدادات أوقات الاستقبال الأسبوعية بنجاح.'),
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            backgroundColor: Colors.redAccent,
            content: Text('تعذر حفظ الإعدادات. تحقق من اتصال الأنترنت.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _savingCfg = false);
    }
  }

  String _dayName(int weekday) {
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

  Color _statusColor(String status) {
    switch (status) {
      case 'confirmed':
        return const Color(0xFF10B981);
      case 'completed':
        return const Color(0xFF38BDF8);
      default:
        return const Color(0xFFF59E0B);
    }
  }

  Map<String, dynamic>? _findStudent(String massarCode) {
    final mc = massarCode.trim().toUpperCase();
    for (final raw in widget.studentsData) {
      if (raw is Map &&
          (raw['code'] ?? raw['massar'] ?? '')
                  .toString()
                  .trim()
                  .toUpperCase() ==
              mc) {
        return Map<String, dynamic>.from(raw);
      }
    }
    return null;
  }

  Future<void> _updateStatus(String slotId, String status) async {
    try {
      await AppointmentsService.updateStatus(
        schoolCode: widget.schoolCode,
        slotId: slotId,
        status: status,
      );
      if (mounted) {
        final msg = status == 'cancelled'
            ? 'تم إلغاء الموعد وتحرير الفترة لولي أمر آخر.'
            : (status == 'confirmed'
                ? '✅ تم تأكيد الموعد.'
                : '🏁 تم تعليم الموعد كـ «تمت الزيارة».');
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: status == 'cancelled'
                ? Colors.orange.shade800
                : const Color(0xFF0F766E),
            content: Text(msg),
          ),
        );
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final today = DateFormat('yyyy-MM-dd').format(DateTime.now());
    return Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        backgroundColor: const Color(0xFF0F172A),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: const BorderSide(color: Color(0xFF334155)),
        ),
        titlePadding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
        title: Column(
          children: [
            Row(
              children: [
                const CircleAvatar(
                  backgroundColor: Color(0xFF0EA5E9),
                  child: Icon(Icons.calendar_month, color: Colors.white),
                ),
                const SizedBox(width: 10),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'المواعيد الإدارية الذكية',
                        style: TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.bold),
                      ),
                      Text(
                        'قفل لحظي للفترات الزمنية بدون اكتظاظ أو حجز مزدوج',
                        style:
                            TextStyle(color: Color(0xFF94A3B8), fontSize: 11),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close, color: Color(0xFF94A3B8)),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
            const SizedBox(height: 8),
            TabBar(
              controller: _tabCtrl,
              labelColor: const Color(0xFF38BDF8),
              unselectedLabelColor: const Color(0xFF94A3B8),
              indicatorColor: const Color(0xFF38BDF8),
              tabs: const [
                Tab(icon: Icon(Icons.event_note, size: 18), text: 'المواعيد'),
                Tab(
                    icon: Icon(Icons.tune, size: 18),
                    text: 'إعدادات أوقات الاستقبال'),
              ],
            ),
          ],
        ),
        content: SizedBox(
          width: 680,
          height: 500,
          child: TabBarView(
            controller: _tabCtrl,
            children: [
              // 1) قائمة المواعيد اللحظية
              Column(
                children: [
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    children: [
                      ChoiceChip(
                        label: const Text('الكل'),
                        selected: _roleFilter == 'all',
                        onSelected: (_) => setState(() => _roleFilter = 'all'),
                      ),
                      ChoiceChip(
                        label: const Text('الحراسة العامة'),
                        selected: _roleFilter == 'surveillance',
                        onSelected: (_) =>
                            setState(() => _roleFilter = 'surveillance'),
                      ),
                      ChoiceChip(
                        label: const Text('الإدارة التربوية'),
                        selected: _roleFilter == 'administration',
                        onSelected: (_) =>
                            setState(() => _roleFilter = 'administration'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                      stream:
                          AppointmentsService.watchAppointments(widget.schoolCode),
                      builder: (context, snap) {
                        if (snap.connectionState == ConnectionState.waiting &&
                            !snap.hasData) {
                          return const Center(
                              child: CircularProgressIndicator());
                        }
                        final items = (snap.data?.docs ?? [])
                            .map((d) => {...d.data(), 'slot_id': d.id})
                            .where((m) {
                          if ((m['status'] ?? 'pending') == 'cancelled') {
                            return false;
                          }
                          if (_roleFilter == 'all') return true;
                          return m['target_role'] == _roleFilter;
                        }).toList()
                          ..sort((a, b) => '${a['date']} ${a['slot_code']}'
                              .compareTo('${b['date']} ${b['slot_code']}'));

                        if (items.isEmpty) {
                          return const Center(
                            child: Text(
                              'لا توجد مواعيد محجوزة حالياً.',
                              style: TextStyle(color: Color(0xFF94A3B8)),
                            ),
                          );
                        }

                        return ListView.builder(
                          itemCount: items.length,
                          itemBuilder: (_, i) {
                            final ap = items[i];
                            final slotId = ap['slot_id'].toString();
                            final mc = (ap['massar_code'] ?? '').toString();
                            final st = _findStudent(mc);
                            final name = (ap['student_name'] ??
                                    st?['name'] ??
                                    mc)
                                .toString();
                            final cls = (ap['class_name'] ??
                                    st?['class'] ??
                                    '')
                                .toString();
                            final absHours = widget.absenceHoursResolver(mc) > 0
                                ? widget.absenceHoursResolver(mc)
                                : ((ap['absence_hours'] as num?)?.toDouble() ??
                                    0);
                            final referred =
                                widget.isReferredToAdminResolver(mc) ||
                                    ap['referred_to_admin'] == true;
                            final status =
                                (ap['status'] ?? 'pending').toString();
                            final sColor = _statusColor(status);
                            final isToday = (ap['date'] ?? '').toString() == today;

                            return Card(
                              color: const Color(0xFF1E293B),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                                side: BorderSide(
                                  color: isToday
                                      ? const Color(0xFF38BDF8)
                                      : const Color(0xFF334155),
                                  width: isToday ? 1.4 : 0.8,
                                ),
                              ),
                              margin: const EdgeInsets.only(bottom: 10),
                              child: Padding(
                                padding: const EdgeInsets.all(12),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            '$name ($cls) • $mc',
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontWeight: FontWeight.bold,
                                              fontSize: 13.5,
                                            ),
                                          ),
                                        ),
                                        if (isToday)
                                          Container(
                                            margin:
                                                const EdgeInsets.only(left: 6),
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 7, vertical: 2),
                                            decoration: BoxDecoration(
                                              color: const Color(0xFF0EA5E9),
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                            ),
                                            child: const Text(
                                              'اليوم',
                                              style: TextStyle(
                                                  color: Colors.white,
                                                  fontSize: 10,
                                                  fontWeight: FontWeight.bold),
                                            ),
                                          ),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 8, vertical: 2),
                                          decoration: BoxDecoration(
                                            color: sColor.withValues(alpha: 0.2),
                                            borderRadius:
                                                BorderRadius.circular(8),
                                          ),
                                          child: Text(
                                            AppointmentsService.statusLabel(
                                                status),
                                            style: TextStyle(
                                              color: sColor,
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 6),
                                    Wrap(
                                      spacing: 12,
                                      runSpacing: 4,
                                      children: [
                                        Text(
                                          '📅 ${ap['date']} • ${ap['slot_label'] ?? ap['slot_code']}',
                                          style: const TextStyle(
                                              color: Color(0xFFE2E8F0),
                                              fontSize: 12),
                                        ),
                                        Text(
                                          '🏢 ${AppointmentsService.roleLabel('${ap['target_role']}')}',
                                          style: const TextStyle(
                                              color: Color(0xFF38BDF8),
                                              fontSize: 12),
                                        ),
                                        Text(
                                          '⏰ الغياب: ${absHours.toStringAsFixed(0)} س',
                                          style: TextStyle(
                                            color: absHours >= 6
                                                ? const Color(0xFFF87171)
                                                : const Color(0xFFCBD5E1),
                                            fontSize: 12,
                                            fontWeight: absHours >= 6
                                                ? FontWeight.bold
                                                : FontWeight.normal,
                                          ),
                                        ),
                                        if (referred)
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 7, vertical: 1),
                                            decoration: BoxDecoration(
                                              color: const Color(0xFFEF4444)
                                                  .withValues(alpha: 0.2),
                                              borderRadius:
                                                  BorderRadius.circular(6),
                                            ),
                                            child: const Text(
                                              '⚠️ ضمن لائحة الموجهين للإدارة',
                                              style: TextStyle(
                                                color: Color(0xFFFCA5A5),
                                                fontSize: 10.5,
                                                fontWeight: FontWeight.bold,
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      'السبب: ${ap['reason'] ?? ''}',
                                      style: const TextStyle(
                                          color: Color(0xFF94A3B8),
                                          fontSize: 12),
                                    ),
                                    const SizedBox(height: 8),
                                    Wrap(
                                      spacing: 8,
                                      runSpacing: 6,
                                      children: [
                                        if (status != 'confirmed' &&
                                            status != 'completed')
                                          ElevatedButton.icon(
                                            style: ElevatedButton.styleFrom(
                                              backgroundColor:
                                                  const Color(0xFF10B981),
                                              foregroundColor: Colors.white,
                                              visualDensity:
                                                  VisualDensity.compact,
                                            ),
                                            onPressed: () => _updateStatus(
                                                slotId, 'confirmed'),
                                            icon: const Icon(Icons.check,
                                                size: 16),
                                            label: const Text('تأكيد الموعد',
                                                style: TextStyle(fontSize: 11.5)),
                                          ),
                                        if (status != 'completed')
                                          ElevatedButton.icon(
                                            style: ElevatedButton.styleFrom(
                                              backgroundColor:
                                                  const Color(0xFF0EA5E9),
                                              foregroundColor: Colors.white,
                                              visualDensity:
                                                  VisualDensity.compact,
                                            ),
                                            onPressed: () => _updateStatus(
                                                slotId, 'completed'),
                                            icon: const Icon(Icons.done_all,
                                                size: 16),
                                            label: const Text('تمت الزيارة',
                                                style: TextStyle(fontSize: 11.5)),
                                          ),
                                        OutlinedButton.icon(
                                          style: OutlinedButton.styleFrom(
                                            foregroundColor:
                                                const Color(0xFFF87171),
                                            side: const BorderSide(
                                                color: Color(0xFFF87171)),
                                            visualDensity:
                                                VisualDensity.compact,
                                          ),
                                          onPressed: () => _updateStatus(
                                              slotId, 'cancelled'),
                                          icon: const Icon(Icons.lock_open,
                                              size: 16),
                                          label: const Text('إلغاء وتحرير الفترة',
                                              style: TextStyle(fontSize: 11.5)),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        );
                      },
                    ),
                  ),
                ],
              ),

              // 2) إعدادات أوقات الاستقبال الأسبوعية
              SingleChildScrollView(
                padding: const EdgeInsets.only(top: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SwitchListTile(
                      activeThumbColor: const Color(0xFF10B981),
                      title: const Text('تفعيل حجز المواعيد للأولياء',
                          style: TextStyle(color: Colors.white)),
                      value: _cfg['enabled'] != false,
                      onChanged: (v) => setState(() => _cfg['enabled'] = v),
                    ),
                    const Divider(color: Color(0xFF334155)),
                    const Text('أيام الاستقبال الأسبوعية:',
                        style: TextStyle(
                            color: Color(0xFF38BDF8),
                            fontWeight: FontWeight.bold)),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [1, 2, 3, 4, 5, 6].map((day) {
                        final days = List<int>.from(
                            (_cfg['reception_days'] as List? ?? [1, 2, 3, 4, 5])
                                .map((e) => (e as num).toInt()));
                        final sel = days.contains(day);
                        return FilterChip(
                          label: Text(_dayName(day)),
                          selected: sel,
                          selectedColor: const Color(0xFF0EA5E9),
                          onSelected: (v) {
                            setState(() {
                              if (v) {
                                if (!days.contains(day)) days.add(day);
                              } else {
                                days.remove(day);
                              }
                              days.sort();
                              _cfg['reception_days'] = days;
                            });
                          },
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 16),
                    const Text('نمط الحجز:',
                        style: TextStyle(
                            color: Color(0xFF38BDF8),
                            fontWeight: FontWeight.bold)),
                    const SizedBox(height: 8),
                    SegmentedButton<String>(
                      segments: const [
                        ButtonSegment(
                          value: 'single_per_half_day',
                          label: Text('موعد حصري واحد\n(صباحاً / مساءً)',
                              textAlign: TextAlign.center,
                              style: TextStyle(fontSize: 11.5)),
                        ),
                        ButtonSegment(
                          value: 'interval_slots',
                          label: Text('حصص قصيرة\n(20 أو 30 دقيقة)',
                              textAlign: TextAlign.center,
                              style: TextStyle(fontSize: 11.5)),
                        ),
                      ],
                      selected: {(_cfg['mode'] ?? 'interval_slots').toString()},
                      onSelectionChanged: (s) =>
                          setState(() => _cfg['mode'] = s.first),
                    ),
                    if (_cfg['mode'] != 'single_per_half_day') ...[
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          const Text('مدة كل موعد: ',
                              style: TextStyle(color: Colors.white)),
                          const SizedBox(width: 8),
                          ChoiceChip(
                            label: const Text('20 دقيقة'),
                            selected:
                                (_cfg['slot_duration_minutes'] ?? 30) == 20,
                            onSelected: (_) => setState(
                                () => _cfg['slot_duration_minutes'] = 20),
                          ),
                          const SizedBox(width: 8),
                          ChoiceChip(
                            label: const Text('30 دقيقة'),
                            selected:
                                (_cfg['slot_duration_minutes'] ?? 30) == 30,
                            onSelected: (_) => setState(
                                () => _cfg['slot_duration_minutes'] = 30),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            initialValue: '${_cfg['morning_start'] ?? '08:30'}',
                            style: const TextStyle(color: Colors.white),
                            decoration: const InputDecoration(
                                labelText: 'بداية الصباح (HH:MM)'),
                            onChanged: (v) => _cfg['morning_start'] = v.trim(),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextFormField(
                            initialValue: '${_cfg['morning_end'] ?? '12:00'}',
                            style: const TextStyle(color: Colors.white),
                            decoration: const InputDecoration(
                                labelText: 'نهاية الصباح (HH:MM)'),
                            onChanged: (v) => _cfg['morning_end'] = v.trim(),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            initialValue:
                                '${_cfg['afternoon_start'] ?? '14:30'}',
                            style: const TextStyle(color: Colors.white),
                            decoration: const InputDecoration(
                                labelText: 'بداية المساء (HH:MM)'),
                            onChanged: (v) =>
                                _cfg['afternoon_start'] = v.trim(),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextFormField(
                            initialValue: '${_cfg['afternoon_end'] ?? '18:00'}',
                            style: const TextStyle(color: Colors.white),
                            decoration: const InputDecoration(
                                labelText: 'نهاية المساء (HH:MM)'),
                            onChanged: (v) => _cfg['afternoon_end'] = v.trim(),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    SizedBox(
                      width: double.infinity,
                      height: 44,
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF0F766E),
                          foregroundColor: Colors.white,
                        ),
                        onPressed: _savingCfg ? null : _saveConfig,
                        icon: const Icon(Icons.save),
                        label: Text(
                          _savingCfg
                              ? 'جاري الحفظ...'
                              : 'حفظ إعدادات أوقات الاستقبال',
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
