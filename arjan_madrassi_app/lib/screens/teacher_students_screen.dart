import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../services/teacher_cloud_service.dart';
import 'teacher_theme_helper.dart';

/// بوابة التلاميذ والأولياء المحدّثة للأستاذ:
/// - مطابقة للهوية البصرية لتطبيق التدبير الإداري (ليلي / فاتح)
/// - تعرض الأقسام المسندة للأستاذ فقط
/// - الأرشيف يعرض فقط إشعارات هذا الأستاذ (وليس أرشيف الإدارة كاملة)
/// - كل إشعار يرسله الأستاذ يُسجَّل أيضاً في أرشيف التطبيق الإداري وبوابة أولياء الأمور
class TeacherStudentsScreen extends StatefulWidget {
  final String teacherName;
  final String subjectName;
  final List<String> assignedClasses;
  final List<dynamic> allStudents;
  final Map<String, Map<String, String>> tuteursDb;

  const TeacherStudentsScreen({
    super.key,
    required this.teacherName,
    required this.subjectName,
    required this.assignedClasses,
    required this.allStudents,
    required this.tuteursDb,
  });

  @override
  State<TeacherStudentsScreen> createState() => _TeacherStudentsScreenState();
}

class _TeacherStudentsScreenState extends State<TeacherStudentsScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabCtrl;
  String _selectedClass = 'ALL';
  String _searchQuery = '';
  String _schoolName = 'المؤسسة التعليمية';
  List<Map<String, dynamic>> _myArchive = [];
  bool _loadingArchive = true;

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 2, vsync: this);
    _loadContextAndArchive();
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

  Future<void> _loadContextAndArchive() async {
    final ctx = await TeacherCloudService.loadTeacherContext();
    final archive = await TeacherCloudService.loadOwnArchive(onlyDocuments: false);
    if (mounted) {
      setState(() {
        _schoolName = ctx['school_name'] ?? _schoolName;
        _myArchive = archive;
        _loadingArchive = false;
      });
    }
  }

  List<Map<String, dynamic>> _filteredStudents() {
    final allowed = widget.assignedClasses.toSet();
    final q = _norm(_searchQuery);
    final out = <Map<String, dynamic>>[];

    for (final raw in widget.allStudents.whereType<Map>()) {
      final cls = (raw['class'] ?? raw['classe'] ?? '').toString().trim();
      if (!allowed.contains(cls)) continue;
      if (_selectedClass != 'ALL' && cls != _selectedClass) continue;
      final name = (raw['name'] ?? raw['full_name'] ?? '').toString().trim();
      final code = (raw['code'] ?? '').toString().trim();
      if (q.isNotEmpty &&
          !_norm(name).contains(q) &&
          !_norm(code).contains(q) &&
          !_norm(cls).contains(q)) {
        continue;
      }
      out.add(Map<String, dynamic>.from(raw));
    }
    out.sort((a, b) {
      final ca = (a['class'] ?? '').toString();
      final cb = (b['class'] ?? '').toString();
      final cmp = ca.compareTo(cb);
      if (cmp != 0) return cmp;
      return (a['name'] ?? '').toString().compareTo((b['name'] ?? '').toString());
    });
    return out;
  }

  String _bestPhone(Map<String, dynamic> st) {
    final code = (st['code'] ?? '').toString().trim();
    final tut = widget.tuteursDb[code] ?? const {};
    for (final candidate in [
      tut['tuteur_phone'],
      st['tuteur_phone'],
      tut['father_phone'],
      st['father_phone'],
      tut['mother_phone'],
      st['mother_phone'],
    ]) {
      final p = (candidate ?? '').toString().trim();
      if (p.isNotEmpty) return p;
    }
    return '';
  }

  String _cleanWhatsappPhone(String raw) {
    var d = raw.replaceAll(RegExp(r'[^\d]'), '');
    if (d.startsWith('00')) d = d.substring(2);
    if (d.startsWith('0') && d.length == 10) d = '212${d.substring(1)}';
    return d;
  }

  Future<void> _composeAndSend({
    required Map<String, dynamic> student,
    required String channel, // 'WhatsApp' | 'SMS' | 'Call'
  }) async {
    final name = (student['name'] ?? student['full_name'] ?? '').toString();
    final code = (student['code'] ?? '').toString();
    final cls = (student['class'] ?? '').toString();
    final phone = _bestPhone(student);

    if (phone.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('⚠️ لا يوجد رقم هاتف مسجل لولي أمر هذا التلميذ.'),
        backgroundColor: Colors.orange,
      ));
      return;
    }

    if (channel == 'Call') {
      final msg = 'مكالمة هاتفية بخصوص متابعة التلميذ(ة) $name ($cls) في مادة ${widget.subjectName}.';
      await TeacherCloudService.logTeacherArchiveEntry(
        portal: 'التلاميذ والأولياء',
        type: 'notification',
        title: 'مكالمة هاتفية — $name',
        message: msg,
        recipientName: name,
        recipientPhone: phone,
        className: cls,
        massarCode: code,
        channel: 'Call',
        category: 'ملاحظات هيئة التدريس',
      );
      await _loadContextAndArchive();
      try {
        await launchUrl(Uri(scheme: 'tel', path: phone));
      } catch (_) {}
      return;
    }

    final msgCtrl = TextEditingController(
      text:
          'السلام عليكم، بخصوص متابعة مسار التلميذ(ة) $name ($cls) في مادة ${widget.subjectName} بمؤسسة $_schoolName: ',
    );

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: TeacherThemeHelper.surface(ctx),
          title: Text(
            'إرسال $channel إلى ولي أمر $name',
            style: TextStyle(
                color: TeacherThemeHelper.textPrimary(ctx),
                fontSize: 14.5,
                fontWeight: FontWeight.bold),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('الهاتف: $phone',
                  style: TextStyle(
                      color: TeacherThemeHelper.accentLink(ctx),
                      fontSize: 12,
                      fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              TextField(
                controller: msgCtrl,
                maxLines: 4,
                decoration: const InputDecoration(
                  labelText: 'نص الملاحظة / الإشعار',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'ملاحظة: يُسجَّل الإشعار تلقائياً في أرشيفك، وأرشيف الإدارة، ويظهر لولي الأمر بدون إظهار اسم الأستاذ.',
                style: TextStyle(
                    color: TeacherThemeHelper.textSecondary(ctx), fontSize: 10.5),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء'),
            ),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: channel == 'WhatsApp'
                    ? const Color(0xFF16A34A)
                    : const Color(0xFF0284C7),
              ),
              onPressed: () => Navigator.pop(ctx, true),
              icon: const Icon(Icons.send, color: Colors.white, size: 17),
              label: Text('إرسال وأرشفة',
                  style: const TextStyle(color: Colors.white)),
            ),
          ],
        ),
      ),
    );

    if (ok != true) return;
    final body = msgCtrl.text.trim();
    if (body.isEmpty) return;

    await TeacherCloudService.logTeacherArchiveEntry(
      portal: 'التلاميذ والأولياء',
      type: 'remark',
      title: 'ملاحظة تربوية ($channel) — $name',
      message: body,
      recipientName: name,
      recipientPhone: phone,
      className: cls,
      massarCode: code,
      channel: channel,
      category: 'ملاحظات هيئة التدريس',
    );
    await _loadContextAndArchive();

    try {
      if (channel == 'WhatsApp') {
        final wp = _cleanWhatsappPhone(phone);
        await launchUrl(
          Uri.parse('https://wa.me/$wp?text=${Uri.encodeComponent(body)}'),
          mode: LaunchMode.externalApplication,
        );
      } else {
        await launchUrl(
          Uri(scheme: 'sms', path: phone, queryParameters: {'body': body}),
          mode: LaunchMode.externalApplication,
        );
      }
    } catch (_) {}

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('✅ تم حفظ الإشعار في أرشيفك وفي أرشيف الإدارة وبوابة الأولياء'),
        backgroundColor: Color(0xFF15803D),
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    final students = _filteredStudents();

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: const Color(0xFF1E40AF),
          foregroundColor: Colors.white,
          title: const Text('التلاميذ والأولياء (أقسامي فقط)',
              style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.bold)),
          actions: [
            IconButton(
              tooltip: 'تحديث الأرشيف',
              icon: const Icon(Icons.refresh),
              onPressed: _loadContextAndArchive,
            ),
          ],
          bottom: TabBar(
            controller: _tabCtrl,
            labelColor: const Color(0xFFFDE047),
            unselectedLabelColor: Colors.white70,
            indicatorColor: const Color(0xFFFDE047),
            tabs: [
              Tab(text: 'تلاميذي (${students.length})'),
              Tab(text: 'أرشيفي فقط (${_myArchive.length})'),
            ],
          ),
        ),
        body: Container(
          decoration:
              BoxDecoration(gradient: TeacherThemeHelper.pageGradient(context)),
          child: TabBarView(
            controller: _tabCtrl,
            children: [
              Column(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    color: TeacherThemeHelper.surface(context),
                    child: Column(
                      children: [
                        TextField(
                          onChanged: (v) => setState(() => _searchQuery = v),
                          decoration: InputDecoration(
                            hintText: 'ابحث بالاسم أو رقم مسار...',
                            prefixIcon: const Icon(Icons.search),
                            filled: true,
                            fillColor: TeacherThemeHelper.surfaceAlt(context),
                            isDense: true,
                            border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(10)),
                          ),
                        ),
                        const SizedBox(height: 8),
                        SizedBox(
                          height: 36,
                          child: ListView(
                            scrollDirection: Axis.horizontal,
                            children: [
                              Padding(
                                padding: const EdgeInsets.only(left: 6),
                                child: ChoiceChip(
                                  label: const Text('كل أقسامي'),
                                  selected: _selectedClass == 'ALL',
                                  onSelected: (_) =>
                                      setState(() => _selectedClass = 'ALL'),
                                ),
                              ),
                              ...widget.assignedClasses.map(
                                (c) => Padding(
                                  padding: const EdgeInsets.only(left: 6),
                                  child: ChoiceChip(
                                    label: Text(c),
                                    selected: _selectedClass == c,
                                    onSelected: (_) =>
                                        setState(() => _selectedClass = c),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1),
                  Expanded(
                    child: students.isEmpty
                        ? Center(
                            child: Text(
                              'لا توجد تلاميذ في الأقسام المسندة.',
                              style: TextStyle(
                                  color: TeacherThemeHelper.textSecondary(
                                      context)),
                            ),
                          )
                        : ListView.builder(
                            padding: const EdgeInsets.all(8),
                            itemCount: students.length,
                            itemBuilder: (_, i) {
                              final st = students[i];
                              final phone = _bestPhone(st);
                              return Card(
                                color: TeacherThemeHelper.surface(context),
                                margin: const EdgeInsets.symmetric(vertical: 4),
                                child: ListTile(
                                  leading: CircleAvatar(
                                    backgroundColor: const Color(0xFF1E40AF),
                                    child: Text(
                                      (st['name'] ?? 'ت')
                                          .toString()
                                          .trim()
                                          .characters
                                          .first,
                                      style: const TextStyle(color: Colors.white),
                                    ),
                                  ),
                                  title: Text(
                                    '${st['name'] ?? st['full_name'] ?? ''}',
                                    style: TextStyle(
                                        color: TeacherThemeHelper.textPrimary(
                                            context),
                                        fontWeight: FontWeight.bold,
                                        fontSize: 13.5),
                                  ),
                                  subtitle: Text(
                                    '${st['class'] ?? ''} • مسار: ${st['code'] ?? ''}${phone.isNotEmpty ? ' • $phone' : ' • بدون هاتف'}',
                                    style: TextStyle(
                                        color: TeacherThemeHelper.textSecondary(
                                            context),
                                        fontSize: 11),
                                  ),
                                  trailing: Wrap(
                                    spacing: 2,
                                    children: [
                                      IconButton(
                                        tooltip: 'واتساب',
                                        icon: const Icon(Icons.chat,
                                            color: Color(0xFF16A34A), size: 21),
                                        onPressed: () => _composeAndSend(
                                            student: st, channel: 'WhatsApp'),
                                      ),
                                      IconButton(
                                        tooltip: 'SMS',
                                        icon: const Icon(Icons.sms,
                                            color: Color(0xFF0284C7), size: 20),
                                        onPressed: () => _composeAndSend(
                                            student: st, channel: 'SMS'),
                                      ),
                                      IconButton(
                                        tooltip: 'اتصال',
                                        icon: const Icon(Icons.call,
                                            color: Color(0xFFF59E0B), size: 20),
                                        onPressed: () => _composeAndSend(
                                            student: st, channel: 'Call'),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                  ),
                ],
              ),
              _loadingArchive
                  ? const Center(child: CircularProgressIndicator())
                  : _myArchive.isEmpty
                      ? Center(
                          child: Text(
                            'لا توجد إشعارات مرسلة من طرفك بعد.\nيظهر هنا أرشيفك الخاص فقط، ويُزامَن تلقائياً مع أرشيف الإدارة.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                                color:
                                    TeacherThemeHelper.textSecondary(context)),
                          ),
                        )
                      : ListView.builder(
                          padding: const EdgeInsets.all(10),
                          itemCount: _myArchive.length,
                          itemBuilder: (_, i) {
                            final item = _myArchive[i];
                            return Card(
                              color: TeacherThemeHelper.surface(context),
                              child: ListTile(
                                leading: const Icon(Icons.mark_chat_read,
                                    color: Color(0xFF0F766E)),
                                title: Text(
                                  '${item['recipient_name'] ?? ''} (${item['class_name'] ?? ''}) • ${item['channel'] ?? ''}',
                                  style: TextStyle(
                                      color: TeacherThemeHelper.textPrimary(
                                          context),
                                      fontWeight: FontWeight.bold,
                                      fontSize: 13),
                                ),
                                subtitle: Text(
                                  '${item['message'] ?? ''}\n${item['date'] ?? ''} ${item['time'] ?? ''}',
                                  style: TextStyle(
                                      color: TeacherThemeHelper.textSecondary(
                                          context),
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
