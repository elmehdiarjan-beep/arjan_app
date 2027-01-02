part of 'main.dart';

class TeachersPortalPage extends StatefulWidget {
  const TeachersPortalPage({super.key});

  @override
  State<TeachersPortalPage> createState() => _TeachersPortalPageState();
}

class _TeachersPortalPageState extends State<TeachersPortalPage>
    with WidgetsBindingObserver {
  Map<String, int> _getTeacherNotesCounts(Map<String, dynamic> teacher) {
    String teacherName =
        (teacher['name'] ?? teacher['Teachers'] ?? '').toString().trim();
    int entered = 0;
    int notEntered = 0;

    // استخراج جميع الأقسام والمواد التي يدرسها هذا الأستاذ من استعمال الزمن
    List<dynamic> teacherClassesSubjects = [];
    for (var r in globalTimetableRows) {
      String tName = (r['teacher'] ?? r['Teachers'] ?? '').toString().trim();
      if (tName == teacherName) {
        String cls = (r['class'] ?? r['Students Sets'] ?? '').toString().trim();
        String subj = (r['subject'] ?? r['Subject'] ?? '').toString().trim();
        if (cls.isNotEmpty && subj.isNotEmpty) {
          bool exists = teacherClassesSubjects.any((item) =>
              item['class'] == cls &&
              _areSubjectsMatching(item['subject']!, subj));
          if (!exists) {
            teacherClassesSubjects.add({'class': cls, 'subject': subj});
          }
        }
      }
    }

    // فحص هل تم مسك نقط الفروض لكل قسم ومادة معنية
    for (var item in teacherClassesSubjects) {
      if (_isSubjectNotesEnteredForClass(item['class']!, item['subject']!)) {
        entered++;
      } else {
        notEntered++;
      }
    }

    return {'entered': entered, 'notEntered': notEntered};
  }

  Future<void> _refreshTeachersData({bool showSnackBar = false}) async {
    final prefs = await SharedPreferences.getInstance();
    String schoolCode = (prefs.getString('school_code') ??
            prefs.getString('saved_school_code') ??
            'XYZ')
        .trim();
    String adminPhone = (prefs.getString('admin_phone') ?? 'ADMIN').trim();
    String storageKey = '${schoolCode}_$adminPhone';

    // 1. التحميل المحلي الفوري أولاً (حتى يشتغل التطبيق بدون إنترنت أو عند ضعف الشبكة)
    if (globalProfsRows.isEmpty) {
      String? teachersJson =
          prefs.getString('saved_teachers_data_$storageKey') ??
              prefs.getString('saved_teachers_data_$schoolCode') ??
              prefs.getString('saved_teachers_data');
      if (teachersJson != null && teachersJson.isNotEmpty) {
        try {
          globalProfsRows = List<dynamic>.from(jsonDecode(teachersJson));
        } catch (_) {}
      }
    }
    if (globalTimetableRows.isEmpty) {
      String? ttJson = prefs.getString('saved_timetable_data_$storageKey') ??
          prefs.getString('saved_timetable_data_$schoolCode') ??
          prefs.getString('saved_timetable_data');
      if (ttJson != null && ttJson.isNotEmpty) {
        try {
          globalTimetableRows = List<dynamic>.from(jsonDecode(ttJson));
        } catch (_) {}
      }
    }

    // عرض البيانات المحلية فوراً قبل انتظار السحابة
    if (mounted &&
        (globalProfsRows.isNotEmpty || globalTimetableRows.isNotEmpty)) {
      setState(() {
        _allTeachersData =
            generateTeachersPortalData(globalTimetableRows, globalProfsRows);
        _searchResults = List.from(_allTeachersData);
      });
    }

    // 2. جلب التحديثات من السحابة وحفظها محلياً بشكل دائم
    try {
      final partitioned =
          await ScalableSchoolCloudService.loadAllBaseDataPartitioned(
                  schoolCode)
              .timeout(const Duration(seconds: 6));
      if (partitioned is Map && partitioned.isNotEmpty) {
        final trList = List<dynamic>.from(partitioned['teachers'] ?? []);
        if (trList.isNotEmpty) {
          globalProfsRows = trList;
          await prefs.setString(
              'saved_teachers_data', jsonEncode(globalProfsRows));
          await prefs.setString(
              'saved_teachers_data_$schoolCode', jsonEncode(globalProfsRows));
          await prefs.setString(
              'saved_teachers_data_$storageKey', jsonEncode(globalProfsRows));
        }
        final ttList = List<dynamic>.from(partitioned['timetable'] ?? []);
        if (ttList.isNotEmpty) {
          globalTimetableRows = ttList;
          await prefs.setString(
              'saved_timetable_data', jsonEncode(globalTimetableRows));
          await prefs.setString('saved_timetable_data_$schoolCode',
              jsonEncode(globalTimetableRows));
          await prefs.setString('saved_timetable_data_$storageKey',
              jsonEncode(globalTimetableRows));
        }
      }
      await _loadTeacherLogsFromLocalAndCloud();
    } catch (_) {}

    // 3. معالجة البيانات وتحديث الواجهة النهائية
    if (mounted) {
      setState(() {
        _allTeachersData =
            generateTeachersPortalData(globalTimetableRows, globalProfsRows);
        _searchResults = List.from(_allTeachersData);
      });

      if (showSnackBar) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
                '🔄 تم تحديث القائمة: ${_allTeachersData.length} أستاذ(ة)'),
            backgroundColor: Colors.blue,
            duration: const Duration(seconds: 2),
          ),
        );
      }
    }
  }

  Widget _buildTeacherTileItem(Map<String, dynamic> teacher) {
    final String tName = (teacher['name'] ?? '').toString();
    final bool isSelected = _selectedTeacherCodes.contains(teacher['code']);
    final bool isNotesFilled = _isTeacherNotesFilled(teacher);
    final bool isConcerned = _isTeacherConcernedWithExam1(teacher);
    final bool needsReminder = isConcerned && !isNotesFilled;
    final String todayStr = DateFormat('yyyy-MM-dd').format(DateTime.now());
    final String? leaveReason =
        TeacherLeaveService.getLeaveReasonOnDate(tName, todayStr);

    final Color cardColor = isSelected
        ? const Color(0xFF15803D)
        : (leaveReason != null
            ? const Color(0xFF78350F)
            : (needsReminder
                ? const Color(0xFF7F1D1D)
                : const Color(0xFF374151)));

    var counts = _getTeacherNotesCounts(teacher);
    int enteredCount = counts['entered']!;
    int notEnteredCount = counts['notEntered']!;

    return Card(
      color: cardColor,
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: Stack(
        children: [
          ListTile(
            contentPadding:
                const EdgeInsets.only(right: 12, left: 36, top: 4, bottom: 4),
            title: Text(
              tName,
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.bold),
            ),
            subtitle: Text(
              leaveReason != null
                  ? '${teacher['subject'] ?? ''} • $leaveReason'
                  : '${teacher['subject'] ?? ''}',
              style: TextStyle(
                color: leaveReason != null
                    ? const Color(0xFFFDE047)
                    : (isSelected ? Colors.white70 : const Color(0xFF38BDF8)),
                fontSize: 10,
                fontWeight:
                    leaveReason != null ? FontWeight.bold : FontWeight.normal,
              ),
            ),
            onTap: () {
              if (_isSelectionMode) {
                setState(() {
                  if (isSelected) {
                    _selectedTeacherCodes.remove(teacher['code']);
                  } else {
                    _selectedTeacherCodes.add(teacher['code']);
                  }
                });
              } else {
                setState(() {
                  _selectedTeacherDetails = teacher;
                });
              }
            },
            onLongPress: () {
              String phone = (teacher['رقم الهاتف'] ??
                      teacher['phone'] ??
                      teacher['الهاتف'] ??
                      '')
                  .toString();
              if (phone.isNotEmpty && phone != 'غير متوفر' && phone != 'null') {
                Clipboard.setData(ClipboardData(text: phone));
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                      content: Text('📋 تم نسخ رقم هاتف الأستاذ بنجاح')),
                );
              }
            },
          ),
          if (notEnteredCount > 0)
            Positioned(
              top: 6,
              left: 6,
              child: Container(
                padding: const EdgeInsets.all(5),
                decoration: const BoxDecoration(
                  color: Color(0xFFD97706),
                  shape: BoxShape.circle,
                ),
                child: Text(
                  '$notEnteredCount',
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 9,
                      fontWeight: FontWeight.bold),
                ),
              ),
            ),
          if (enteredCount > 0)
            Positioned(
              bottom: 6,
              left: 6,
              child: Container(
                padding: const EdgeInsets.all(5),
                decoration: const BoxDecoration(
                  color: Color(0xFF10B981),
                  shape: BoxShape.circle,
                ),
                child: Text(
                  '$enteredCount',
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 9,
                      fontWeight: FontWeight.bold),
                ),
              ),
            ),
        ],
      ),
    );
  }

  // 🟢 إضافة دالة تحديد المواد المعنية بنجمة
  bool _isSubjectConcerned(String className, String subject) {
    String cls = className.toUpperCase().replaceAll(' ', '').trim();
    String subj = subject.toUpperCase().trim();

    List<String> validSubjects = [];

    if (cls.contains('TCSF')) {
      validSubjects = ['FR', 'PC', 'INFO', 'فرنسية', 'فيزياء', 'إعلاميات'];
    } else if (cls.contains('TCLSHF')) {
      validSubjects = ['FR', 'INFO', 'فرنسية', 'إعلاميات'];
    } else if (cls.contains('1BACSM')) {
      validSubjects = [
        'EPS',
        'MTH',
        'MATH',
        'تربية بدنية',
        'ت بدنية',
        'رياضيات'
      ];
    } else if (cls.contains('1BACSEF')) {
      validSubjects = [
        'FR',
        'PC',
        'MTH',
        'MATH',
        'فرنسية',
        'فيزياء',
        'رياضيات'
      ];
    } else if (cls.contains('1BACSHF')) {
      validSubjects = ['EPS', 'FR', 'تربية بدنية', 'ت بدنية', 'فرنسية'];
    } else if (cls.contains('2BACSPF')) {
      validSubjects = ['FR', 'MTH', 'MATH', 'فرنسية', 'رياضيات'];
    } else if (cls.contains('2BACSHF')) {
      validSubjects = ['FR', 'فرنسية'];
    } else if (cls.contains('2BACLF')) {
      validSubjects = ['FR', 'فرنسية'];
    } else if (cls.contains('2BACSMAF')) {
      validSubjects = [
        'FR',
        'MTH',
        'MATH',
        'SVT',
        'فرنسية',
        'رياضيات',
        'علوم الحياة'
      ];
    }

    if (validSubjects.isEmpty) return false;
    return validSubjects.any((v) => subj.contains(v) || v.contains(subj));
  }

  bool _isSelectionMode = false;
  List<String> _selectedTeacherCodes = [];
  List<dynamic> _allTeachersData = [];
  List<dynamic> _searchResults = [];
  String _schoolName = 'مؤسسة تعليمية';
  String _regionInfo = '';
  final TextEditingController _searchController = TextEditingController();
  Map<String, dynamic>? _selectedTeacherDetails;
  Map<String, dynamic> _teacherLogs = {};
  bool _showingNoPhoneOnly = false;
  StreamSubscription<DocumentSnapshot>? _teachersDocSubscription;
  StreamSubscription<QuerySnapshot>? _teacherArchiveSubscription;
  String _currentAdminName = 'الإدارة';
  String _currentSchoolCode = 'XYZ';
  String? _pendingWhatsAppTeacherCode;

  String _cleanTeacherPhoneForCallOrSms(String raw) {
    String cleaned = raw
        .trim()
        .replaceAll(RegExp(r'\.0+$'), '')
        .replaceAll(RegExp(r'[^\d+]'), '');
    if (cleaned.startsWith('00212')) {
      cleaned = '0${cleaned.substring(5)}';
    } else if (cleaned.startsWith('+212')) {
      cleaned = '0${cleaned.substring(4)}';
    } else if (cleaned.startsWith('212') && cleaned.length >= 12) {
      cleaned = '0${cleaned.substring(3)}';
    } else if (cleaned.length == 9 && !cleaned.startsWith('0')) {
      cleaned = '0$cleaned';
    }
    return cleaned;
  }

  String _cleanTeacherPhoneForWhatsApp(String raw) {
    String digits = raw
        .trim()
        .replaceAll(RegExp(r'\.0+$'), '')
        .replaceAll(RegExp(r'\D'), '');
    if (digits.startsWith('00212')) {
      digits = '212${digits.substring(5)}';
    } else if (digits.length == 9 && !digits.startsWith('0')) {
      digits = '212$digits';
    } else if (digits.startsWith('0')) {
      digits = '212${digits.substring(1)}';
    }
    return digits;
  }

  Future<void> _launchTeacherExternalFast(Uri primaryUri,
      {Uri? fallbackUri, String? errorText}) async {
    try {
      bool launched =
          await launchUrl(primaryUri, mode: LaunchMode.externalApplication);
      if (!launched && fallbackUri != null) {
        launched =
            await launchUrl(fallbackUri, mode: LaunchMode.externalApplication);
      }
      if (!launched) {
        await launchUrl(primaryUri, mode: LaunchMode.platformDefault);
      }
    } catch (e) {
      if (fallbackUri != null) {
        try {
          await launchUrl(fallbackUri, mode: LaunchMode.externalApplication);
          return;
        } catch (_) {}
      }
      if (mounted && errorText != null) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(errorText)));
      }
    }
  }

  final TextEditingController _bulkCustomMessageController =
      TextEditingController(
    text:
        'السلام عليكم الأستاذ(ة) المحترم(ة)، نرجو تفقد الإدارة لضرورة ملحة. شكراً لتعاونكم.',
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadCurrentAdminName();
    _loadTeachersSchoolInfo();
    _loadNotesDataFromMemory();
    _loadTeacherLogsFromLocalAndCloud();
    _listenToTeachersCloudRealtimeChanges();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _refreshTeachersData(showSnackBar: false);
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        _pendingWhatsAppTeacherCode != null) {
      final tCode = _pendingWhatsAppTeacherCode!;
      _pendingWhatsAppTeacherCode = null;
      _showTeacherWhatsAppConfirmationDialog(tCode);
    }
  }

  Future<void> _loadCurrentAdminName() async {
    final prefs = await SharedPreferences.getInstance();
    String schoolCode = (prefs.getString('school_code') ??
            prefs.getString('saved_school_code') ??
            'XYZ')
        .trim();
    String adminPhone = (prefs.getString('admin_phone') ??
            prefs.getString('saved_admin_phone') ??
            prefs.getString('user_phone') ??
            prefs.getString('phone') ??
            '')
        .trim();

    String savedAdminName = prefs.getString('admin_name') ??
        prefs.getString('supervisor_name') ??
        prefs.getString('user_name') ??
        prefs.getString('saved_admin_name') ??
        '';

    if (savedAdminName.trim().isNotEmpty && savedAdminName != 'الإدارة') {
      if (mounted) setState(() => _currentAdminName = savedAdminName.trim());
    }

    try {
      var devicesSnapshot = await FirebaseFirestore.instance
          .collection('schools')
          .doc(schoolCode)
          .collection('devices')
          .orderBy('activated_at', descending: false)
          .get();

      String resolvedName = _currentAdminName;
      for (var d in devicesSnapshot.docs) {
        var dData = d.data();
        String dPhone =
            (dData['phone'] ?? dData['admin_phone'] ?? '').toString().trim();
        String dName =
            (dData['name'] ?? dData['admin_name'] ?? dData['owner_name'] ?? '')
                .toString()
                .trim();
        if (dName.isNotEmpty &&
            (dPhone == adminPhone || resolvedName == 'الإدارة')) {
          resolvedName = dName;
        }
      }
      if (resolvedName.isNotEmpty && resolvedName != 'الإدارة') {
        await prefs.setString('admin_name', resolvedName);
        if (mounted) setState(() => _currentAdminName = resolvedName);
      }
    } catch (_) {}
  }

  Future<void> _listenToTeachersCloudRealtimeChanges() async {
    final prefs = await SharedPreferences.getInstance();
    String schoolCode = (prefs.getString('school_code') ?? 'XYZ').trim();
    _currentSchoolCode = schoolCode.isEmpty ? 'XYZ' : schoolCode;
    await TeacherLeaveService.load(_currentSchoolCode);
    if (schoolCode.isEmpty) return;

    _teachersDocSubscription?.cancel();
    _teachersDocSubscription = FirebaseFirestore.instance
        .collection('schools')
        .doc(schoolCode)
        .snapshots()
        .listen((snapshot) {
      if (snapshot.exists && snapshot.data() != null && mounted) {
        var data = snapshot.data()!;
        if (data['teacher_logs'] != null) {
          setState(() {
            _teacherLogs = _mergeTeacherLogs(
              _teacherLogs,
              Map<String, dynamic>.from(data['teacher_logs']),
            );
          });
        }
      }
    });

    _teacherArchiveSubscription?.cancel();
    _teacherArchiveSubscription = FirebaseFirestore.instance
        .collection('schools')
        .doc(schoolCode)
        .collection('teacher_archive')
        .snapshots()
        .listen((snap) {
      if (snap.docs.isNotEmpty && mounted) {
        Map<String, dynamic> incoming = {};
        for (var d in snap.docs) {
          incoming[d.id] = d.data();
        }
        setState(() {
          _teacherLogs = _mergeTeacherLogs(_teacherLogs, incoming);
        });
      }
    });
  }

  // 🟢 دالة استرجاع النقط المخزنة للتعرف على الأساتذة الذين أدخلوا النقط فعلياً
  Future<void> _loadNotesDataFromMemory() async {
    if (globalNotesRows.isEmpty) {
      final prefs = await SharedPreferences.getInstance();
      String schoolCode = prefs.getString('school_code') ?? 'XYZ';
      String adminPhone = prefs.getString('admin_phone') ?? 'ADMIN';
      String storageKey = '${schoolCode}_$adminPhone';
      String? notesJson = prefs.getString('saved_notes_data_$storageKey');
      if (notesJson != null) {
        try {
          setState(() {
            globalNotesRows = jsonDecode(notesJson);
          });
        } catch (_) {}
      }
    }
  }

// 🟢 1. تفعيل الإشعار التلقائي يوم 15 نونبر (الدورة 1) ويوم 15 مارس (الدورة 2)
  bool _isNotesReminderDateActive() {
    DateTime now = DateTime.now();
    bool isSem1 =
        (now.month == 11 && now.day >= 15) || now.month == 12 || now.month == 1;
    bool isSem2 =
        (now.month == 3 && now.day >= 15) || now.month == 4 || now.month == 5;
    return isSem1 || isSem2;
  }

  final Set<String> _manualNotesFilledTeachers = {};

  bool _isSubjectNotesEnteredForClass(String className, String subject,
      {int examFilter = 0}) {
    if (globalNotesRows.isEmpty) return false;
    String cleanClass = className.trim().toLowerCase();
    int notesCount = 0;

    for (var n in globalNotesRows) {
      if (examFilter != 0) {
        final int nExam = int.tryParse('${n['exam_number'] ?? 1}') ?? 1;
        if (nExam != examFilter) continue;
      }
      String noteClass = (n['class'] ?? '').toString().trim().toLowerCase();

      if (noteClass.isEmpty) {
        String code = (n['code'] ?? '').toString().trim();
        if (code.isNotEmpty && globalStudentsData.isNotEmpty) {
          var st = globalStudentsData.firstWhere(
            (s) => (s['code'] ?? '').toString().trim() == code,
            orElse: () => {},
          );
          if (st.isNotEmpty)
            noteClass = (st['class'] ?? '').toString().trim().toLowerCase();
        }
      }

      String noteSubj = (n['subject'] ?? n['المادة'] ?? '').toString().trim();
      bool classMatch = noteClass == cleanClass ||
          noteClass.contains(cleanClass) ||
          cleanClass.contains(noteClass);

      if (classMatch && _areSubjectsMatching(subject, noteSubj)) {
        notesCount++;
        if (notesCount >= 2) return true;
      }
    }
    return false;
  }

// 🟢 2. الربط التلقائي للأساتذة المعنيين بالفرض الأول بمطابقة مواد وأقسام ملف استعمال الزمن
  bool _isTeacherConcernedWithExam1(Map<String, dynamic> teacher) {
    String teacherSubject = (teacher['subject'] ?? teacher['Subject'] ?? '')
        .toString()
        .toUpperCase()
        .trim();
    // إزالة الفراغات من اسم القسم ليطابق 1 BAC SH مع 1BACSH
    String teacherClasses =
        (teacher['classes'] ?? teacher['Students Sets'] ?? '')
            .toString()
            .toUpperCase()
            .replaceAll(' ', '')
            .trim();
    List<String> firstExamSubjects = [];

    // 1. TCSF (جذع مشترك علمي)
    if (teacherClasses.contains('TCSF') ||
        teacherClasses.contains('TCS') ||
        (teacherClasses.contains('جذع') && teacherClasses.contains('علوم'))) {
      firstExamSubjects
          .addAll(['PC', 'INFO', 'FR', 'فيزياء', 'إعلاميات', 'فرنسية']);
    }

    // 2. TCLSHF (جذع مشترك آداب وعلوم إنسانية)
    if (teacherClasses.contains('TCLSHF') ||
        teacherClasses.contains('TCL') ||
        teacherClasses.contains('TCA') ||
        (teacherClasses.contains('جذع') && teacherClasses.contains('آداب'))) {
      firstExamSubjects.addAll(['INFO', 'FR', 'إعلاميات', 'فرنسية']);
    }

    // 3. 1BACSEF (أولى باك علوم تجريبية)
    if (teacherClasses.contains('1BACSEF') ||
        teacherClasses.contains('1BACSE') ||
        teacherClasses.contains('1SE') ||
        teacherClasses.contains('1EX')) {
      firstExamSubjects
          .addAll(['PC', 'FR', 'MTH', 'MATH', 'فيزياء', 'فرنسية', 'رياضيات']);
    }

    // 4. 1BACSMF (أولى باك علوم رياضية)
    if (teacherClasses.contains('1BACSMF') ||
        teacherClasses.contains('1BACSM') ||
        teacherClasses.contains('1SM')) {
      firstExamSubjects
          .addAll(['EPS', 'MTH', 'MATH', 'تربية بدنية', 'ت بدنية', 'رياضيات']);
    }

    // 5. 1BACSHF (أولى باك آداب وعلوم إنسانية)
    if (teacherClasses.contains('1BACSHF') ||
        teacherClasses.contains('1BACSH') ||
        teacherClasses.contains('1L')) {
      firstExamSubjects
          .addAll(['EPS', 'FR', 'تربية بدنية', 'ت بدنية', 'فرنسية']);
    }

    // 6. 2BACSPF (ثانية باك علوم فيزيائية)
    if (teacherClasses.contains('2BACSPF') ||
        teacherClasses.contains('2BACSP') ||
        teacherClasses.contains('2PC')) {
      firstExamSubjects.addAll(['FR', 'MTH', 'MATH', 'فرنسية', 'رياضيات']);
    }

    // 7. 2BACSMAF (ثانية باك علوم رياضية)
    if (teacherClasses.contains('2BACSMAF') ||
        teacherClasses.contains('2BACSM') ||
        teacherClasses.contains('2SM')) {
      firstExamSubjects.addAll(
          ['MTH', 'MATH', 'FR', 'SVT', 'رياضيات', 'فرنسية', 'علوم الحياة']);
    }

    // 8. 2BACSHF (ثانية باك علوم إنسانية)
    if (teacherClasses.contains('2BACSHF') ||
        (teacherClasses.contains('2BACSH') &&
            !teacherClasses.contains('2BACSHF'))) {
      firstExamSubjects.addAll(['FR', 'فرنسية']);
    }

    // 9. 2BACLF (ثانية باك آداب)
    if (teacherClasses.contains('2BACLF') ||
        teacherClasses.contains('2BACL') ||
        teacherClasses.contains('2L')) {
      firstExamSubjects.addAll(['FR', 'فرنسية']);
    }

    return firstExamSubjects.any((subj) {
      String target = subj.toUpperCase().trim();
      return teacherSubject.contains(target) || target.contains(teacherSubject);
    });
  }

// 🟢 3. التحقق هل النقط ممسوكة من ملف المستورد أو تم التأكيد يدويًا
  bool _isTeacherNotesFilled(Map<String, dynamic> teacher) {
    String code =
        (teacher['code'] ?? teacher['Teachers'] ?? teacher['name'] ?? '')
            .toString();
    if (_manualNotesFilledTeachers.contains(code)) return true;

    if (globalNotesRows.isEmpty) return false;

    String teacherSubject = (teacher['subject'] ?? teacher['Subject'] ?? '')
        .toString()
        .trim()
        .toLowerCase();
    String teacherClassesStr =
        (teacher['classes'] ?? '').toString().toLowerCase();
    List<String> teacherClasses = teacherClassesStr
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();

    return globalNotesRows.any((n) {
      String studentCode = (n['code'] ?? '').toString();
      String noteSubj =
          (n['subject'] ?? n['المادة'] ?? '').toString().trim().toLowerCase();

      var st = globalStudentsData.firstWhere(
        (s) => (s['code'] ?? '').toString() == studentCode,
        orElse: () => {},
      );

      bool subjMatch = noteSubj.isEmpty ||
          noteSubj == 'غير محدد' ||
          _areSubjectsMatching(teacherSubject, noteSubj);

      bool classMatch = false;
      if (st.isNotEmpty) {
        String stClass = (st['class'] ?? '').toString().trim().toLowerCase();
        classMatch = teacherClasses
            .any((tc) => stClass.contains(tc) || tc.contains(stClass));
      }

      return subjMatch || classMatch;
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _teachersDocSubscription?.cancel();
    _teacherArchiveSubscription?.cancel();
    _searchController.dispose();
    _bulkCustomMessageController.dispose();
    super.dispose();
  }

  Future<void> _loadTeachersSchoolInfo() async {
    final prefs = await SharedPreferences.getInstance();

    String savedName = prefs.getString('saved_school_name') ??
        prefs.getString('school_name') ??
        'مؤسسة تعليمية';

    String rawRegion = prefs.getString('saved_region_info') ??
        prefs.getString('school_region') ??
        prefs.getString('city_name') ??
        '';

    String cleanedRegion =
        rawRegion.replaceAll('إقليم:', '').replaceAll('إقليم :', '').trim();

    if (!mounted) return;
    setState(() {
      if (savedName.isNotEmpty) {
        _schoolName = savedName;
      }
      _regionInfo = cleanedRegion;
    });
  }

  void _toggleNoPhoneFilter() {
    setState(() {
      _showingNoPhoneOnly = !_showingNoPhoneOnly;
      if (_showingNoPhoneOnly) {
        _searchResults = _allTeachersData.where((teacher) {
          final String rawPhone = (teacher['رقم الهاتف'] ??
                  teacher['phone'] ??
                  teacher['الهاتف'] ??
                  '')
              .toString()
              .trim()
              .toLowerCase();
          return rawPhone.isEmpty ||
              rawPhone == 'null' ||
              rawPhone == 'nan' ||
              rawPhone == '-' ||
              rawPhone == '0' ||
              rawPhone.contains('غير متوفر');
        }).toList();
      } else {
        _searchResults = List.from(_allTeachersData);
      }
    });
  }

  // دالة لتحديد اليوم الحالي لتصفية الأساتذة في استعمال الزمن
  List<String> _getTodayNamesForTimetable() {
    int weekday = DateTime.now().weekday;
    switch (weekday) {
      case 1:
        return ['الاثنين', 'lundi', 'monday', 'lun'];
      case 2:
        return ['الثلاثاء', 'mardi', 'tuesday', 'mar'];
      case 3:
        return ['الأربعاء', 'mercredi', 'wednesday', 'mer'];
      case 4:
        return ['الخميس', 'jeudi', 'thursday', 'jeu'];
      case 5:
        return ['الجمعة', 'vendredi', 'friday', 'ven'];
      case 6:
        return ['السبت', 'samedi', 'saturday', 'sam'];
      default:
        return ['الأحد', 'dimanche', 'sunday', 'dim'];
    }
  }

  bool isSubjectConcernedWithExam1(String className, String subject) {
    // إزالة الفراغات لضمان التطابق
    String cls = className.toUpperCase().replaceAll(' ', '').trim();
    String subj = subject.toUpperCase().trim();

    List<String> validSubjects = [];

    if (cls.contains('TCSF') ||
        cls.contains('TCS') ||
        (cls.contains('جذع') && cls.contains('علوم'))) {
      // الجذع المشترك العلمي: فيزياء، فرنسية، إعلاميات
      validSubjects = [
        'PC',
        'INFO',
        'FR',
        'فيزياء',
        'إعلاميات',
        'فرنسية',
        'PHYSIC'
      ];
    } else if (cls.contains('TCLSHF') ||
        cls.contains('TCL') ||
        cls.contains('TCA') ||
        (cls.contains('جذع') && cls.contains('آداب'))) {
      // الجذع المشترك آداب: فرنسية، إعلاميات فقط في الفرض 1
      validSubjects = ['FR', 'INFO', 'فرنسية', 'إعلاميات'];
    } else if (cls.contains('1BACSEF') ||
        cls.contains('1BACSE') ||
        cls.contains('1SE') ||
        cls.contains('1EX')) {
      // 1 باك علوم تجريبية: فيزياء، رياضيات، فرنسية
      validSubjects = [
        'PC',
        'FR',
        'MTH',
        'MATH',
        'فيزياء',
        'فرنسية',
        'رياضيات'
      ];
    } else if (cls.contains('1BACSMF') ||
        cls.contains('1BACSM') ||
        cls.contains('1SM')) {
      // 1 باك علوم رياضية: رياضيات، تربية بدنية
      validSubjects = [
        'EPS',
        'MTH',
        'MATH',
        'تربية بدنية',
        'ت بدنية',
        'رياضيات'
      ];
    } else if (cls.contains('1BACSHF') ||
        cls.contains('1BACSH') ||
        cls.contains('1L')) {
      // 1 باك آداب: فرنسية، تربية بدنية
      validSubjects = ['EPS', 'FR', 'تربية بدنية', 'ت بدنية', 'فرنسية'];
    } else if (cls.contains('2BACSPF') ||
        cls.contains('2BACSP') ||
        cls.contains('2PC')) {
      // 2 باك علوم فيزيائية: رياضيات، فرنسية
      validSubjects = ['FR', 'MTH', 'MATH', 'فرنسية', 'رياضيات'];
    } else if (cls.contains('2BACSMAF') ||
        cls.contains('2BACSM') ||
        cls.contains('2SM')) {
      // 2 باك علوم رياضية: رياضيات، فرنسية، علوم الحياة والأرض
      validSubjects = [
        'MTH',
        'MATH',
        'FR',
        'SVT',
        'رياضيات',
        'فرنسية',
        'علوم الحياة'
      ];
    } else if (cls.contains('2BACSHF') ||
        (cls.contains('2BACSH') && !cls.contains('2BACSHF'))) {
      // 2 باك علوم إنسانية: فرنسية
      validSubjects = ['FR', 'فرنسية'];
    } else if (cls.contains('2BACLF') ||
        cls.contains('2BACL') ||
        cls.contains('2L')) {
      // 2 باك آداب: فرنسية
      validSubjects = ['FR', 'فرنسية'];
    }

    if (validSubjects.isEmpty)
      return false; // عدم إظهار المواد أو الأقسام غير المعنية بالفرض 1

    return validSubjects.any((v) => subj.contains(v) || v.contains(subj));
  }

  void _showParentsTeachersCombinedOptions(BuildContext context) {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF1F2937),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: Padding(
          padding: const EdgeInsets.all(16.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    '👥 تواصل الأولياء والأساتذة',
                    style: TextStyle(
                      color: Color(0xFFFDE047),
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, color: Colors.grey),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              ListTile(
                leading: const CircleAvatar(
                  backgroundColor: Color(0xFF0284C7),
                  child:
                      Icon(Icons.person_search, color: Colors.white, size: 20),
                ),
                title: const Text(
                  '👨‍🏫 إشعار أستاذ بحضور ولي الأمر',
                  style: TextStyle(
                      color: Colors.white,
                      fontSize: 13,
                      fontWeight: FontWeight.bold),
                ),
                subtitle: const Text(
                  'إرسال إشعار فوري للأستاذ عند توجد ولي الأمر بالإدارة',
                  style: TextStyle(color: Colors.grey, fontSize: 11),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  _showParentVisitNotificationWizard(context);
                },
              ),
              const Divider(color: Color(0xFF374151)),
              ListTile(
                leading: const CircleAvatar(
                  backgroundColor: Color(0xFF10B981),
                  child: Icon(Icons.supervisor_account,
                      color: Colors.white, size: 20),
                ),
                title: const Text(
                  '💬 تواصل أولياء الأمور مع أساتذة القسم',
                  style: TextStyle(
                      color: Colors.white,
                      fontSize: 13,
                      fontWeight: FontWeight.bold),
                ),
                subtitle: const Text(
                  'تجميع ملاحظات السلوك والمشاركة والنقط من جميع أساتذة القسم',
                  style: TextStyle(color: Colors.grey, fontSize: 11),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  _showParentsTeacherCommunicationDialog(context);
                },
              ),
              const SizedBox(height: 10),
            ],
          ),
        ),
      ),
    );
  }

  String _resolveTeacherCodeByName(String teacherName) {
    final normTarget = _normTeacherName(teacherName);
    for (final t in _allTeachersData) {
      if (t is Map) {
        final cand = _normTeacherName((t['name'] ?? '').toString());
        if (cand == normTarget ||
            cand.contains(normTarget) ||
            normTarget.contains(cand)) {
          return (t['code'] ?? '').toString();
        }
      }
    }
    return '';
  }

  String _resolveTeacherPhoneByName(String teacherName) {
    final normTarget = _normTeacherName(teacherName);
    for (final t in _allTeachersData) {
      if (t is Map) {
        final cand = _normTeacherName((t['name'] ?? '').toString());
        if (cand == normTarget ||
            cand.contains(normTarget) ||
            normTarget.contains(cand)) {
          final ph = (t['phone'] ?? t['رقم الهاتف'] ?? '').toString().trim();
          if (ph.isNotEmpty && ph != 'غير متوفر' && ph != 'null') return ph;
        }
      }
    }
    for (final p in globalProfsRows) {
      if (p is Map) {
        final cand = _normTeacherName(
            (p['اسم الاستاذ'] ?? p['اسم الأستاذ'] ?? p['name'] ?? '')
                .toString());
        if (cand == normTarget ||
            cand.contains(normTarget) ||
            normTarget.contains(cand)) {
          final ph = (p['رقم الهاتف'] ?? p['phone'] ?? '').toString().trim();
          if (ph.isNotEmpty && ph != 'غير متوفر' && ph != 'null') return ph;
        }
      }
    }
    return 'غير متوفر';
  }

  void _showNotesRemindersDialog(BuildContext context) {
    Set<String> classSet = {};

    if (globalStudentsData.isNotEmpty) {
      for (var s in globalStudentsData) {
        String cls = (s['class'] ?? '').toString().trim();
        if (cls.isNotEmpty) classSet.add(cls);
      }
    }
    if (globalTimetableRows.isNotEmpty) {
      for (var r in globalTimetableRows) {
        String cls = (r['class'] ?? r['Students Sets'] ?? '').toString().trim();
        if (cls.isNotEmpty) classSet.add(cls);
      }
    }

    List<String> sortedClasses = classSet.toList()..sort();

    Map<String, List<String>> groupedClasses = {
      'الجذع المشترك': [],
      'الأولى باك': [],
      'الثانية باك': [],
      'مستويات أخرى': [],
    };

    for (String cls in sortedClasses) {
      String upperCls = cls.toUpperCase();
      if (upperCls.contains('TC') || upperCls.contains('جذع')) {
        groupedClasses['الجذع المشترك']!.add(cls);
      } else if (upperCls.contains('1BAC') ||
          upperCls.contains('1SE') ||
          upperCls.contains('1SM') ||
          upperCls.contains('1L') ||
          upperCls.contains('1EX') ||
          upperCls.startsWith('1')) {
        groupedClasses['الأولى باك']!.add(cls);
      } else if (upperCls.contains('2BAC') ||
          upperCls.contains('2PC') ||
          upperCls.contains('2SM') ||
          upperCls.contains('2L') ||
          upperCls.contains('2SE') ||
          upperCls.startsWith('2')) {
        groupedClasses['الثانية باك']!.add(cls);
      } else {
        groupedClasses['مستويات أخرى']!.add(cls);
      }
    }

    groupedClasses.removeWhere((key, value) => value.isEmpty);
    List<String> tabTitles = groupedClasses.keys.toList();
    int selectedExamFilter = 0; // 0 = الكل، 1 = الفرض 1، 2 = الفرض 2

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (dCtx, setDState) => DefaultTabController(
          length: tabTitles.isEmpty ? 1 : tabTitles.length,
          child: Directionality(
            textDirection: TextDirection.rtl,
            child: AlertDialog(
              backgroundColor: const Color(0xFF111827),
              contentPadding: EdgeInsets.zero,
              titlePadding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
              title: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(Icons.assessment,
                          color: Color(0xFFFDE047), size: 22),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'متابعة مسك نقط الفروض (حسب المستويات)',
                          style: TextStyle(
                              color: Color(0xFFFDE047),
                              fontSize: 15,
                              fontWeight: FontWeight.bold),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      ChoiceChip(
                        label:
                            const Text('الكل', style: TextStyle(fontSize: 11)),
                        selected: selectedExamFilter == 0,
                        selectedColor: const Color(0xFFFDE047),
                        backgroundColor: const Color(0xFF1F2937),
                        labelStyle: TextStyle(
                            color: selectedExamFilter == 0
                                ? Colors.black
                                : Colors.white,
                            fontWeight: FontWeight.bold),
                        onSelected: (_) =>
                            setDState(() => selectedExamFilter = 0),
                      ),
                      ChoiceChip(
                        label: const Text('الفرض 1',
                            style: TextStyle(fontSize: 11)),
                        selected: selectedExamFilter == 1,
                        selectedColor: const Color(0xFF38BDF8),
                        backgroundColor: const Color(0xFF1F2937),
                        labelStyle: TextStyle(
                            color: selectedExamFilter == 1
                                ? Colors.black
                                : Colors.white,
                            fontWeight: FontWeight.bold),
                        onSelected: (_) =>
                            setDState(() => selectedExamFilter = 1),
                      ),
                      ChoiceChip(
                        label: const Text('الفرض 2',
                            style: TextStyle(fontSize: 11)),
                        selected: selectedExamFilter == 2,
                        selectedColor: const Color(0xFF34D399),
                        backgroundColor: const Color(0xFF1F2937),
                        labelStyle: TextStyle(
                            color: selectedExamFilter == 2
                                ? Colors.black
                                : Colors.white,
                            fontWeight: FontWeight.bold),
                        onSelected: (_) =>
                            setDState(() => selectedExamFilter = 2),
                      ),
                    ],
                  ),
                ],
              ),
              content: SizedBox(
                width: 520,
                height: 530,
                child: tabTitles.isEmpty
                    ? const Center(
                        child: Text('⚠️ لم يتم استيراد أي أقسام بعد',
                            style: TextStyle(color: Colors.grey)))
                    : Column(
                        children: [
                          TabBar(
                            isScrollable: true,
                            indicatorColor: const Color(0xFFFDE047),
                            labelColor: const Color(0xFFFDE047),
                            unselectedLabelColor: Colors.grey,
                            tabs: tabTitles
                                .map((title) => Tab(text: title))
                                .toList(),
                          ),
                          Expanded(
                            child: TabBarView(
                              children: tabTitles.map((title) {
                                List<String> levelClasses =
                                    groupedClasses[title]!;
                                final Set<String> missingPhonesInLevel = {};

                                for (final cls in levelClasses) {
                                  for (var r in globalTimetableRows) {
                                    if ((r['class'] ?? r['Students Sets'] ?? '')
                                            .toString()
                                            .trim() ==
                                        cls) {
                                      String subj =
                                          (r['subject'] ?? r['Subject'] ?? '')
                                              .toString()
                                              .trim();
                                      String tName =
                                          (r['teacher'] ?? r['Teachers'] ?? '')
                                              .toString()
                                              .trim();
                                      if (subj.isNotEmpty &&
                                          tName.isNotEmpty &&
                                          !_isSubjectNotesEnteredForClass(
                                              cls, subj,
                                              examFilter: selectedExamFilter)) {
                                        final ph =
                                            _resolveTeacherPhoneByName(tName);
                                        if (ph != 'غير متوفر')
                                          missingPhonesInLevel.add(ph);
                                      }
                                    }
                                  }
                                }

                                return Column(
                                  children: [
                                    if (missingPhonesInLevel.isNotEmpty)
                                      Padding(
                                        padding: const EdgeInsets.fromLTRB(
                                            12, 8, 12, 0),
                                        child: Row(
                                          children: [
                                            Expanded(
                                              child: ElevatedButton.icon(
                                                style: ElevatedButton.styleFrom(
                                                    backgroundColor:
                                                        const Color(
                                                            0xFFD97706)),
                                                icon: const Icon(
                                                    Icons.notifications_active,
                                                    size: 15,
                                                    color: Colors.white),
                                                label: Text(
                                                    'تذكير جماعي للمتأخرين (${missingPhonesInLevel.length})',
                                                    style: const TextStyle(
                                                        color: Colors.white,
                                                        fontSize: 11.5,
                                                        fontWeight:
                                                            FontWeight.bold)),
                                                onPressed: () {
                                                  final examLabel =
                                                      selectedExamFilter == 0
                                                          ? 'المراقبة المستمرة'
                                                          : (selectedExamFilter ==
                                                                  1
                                                              ? 'الفرض الأول'
                                                              : 'الفرض الثاني');
                                                  final msg =
                                                      'السلام عليكم الأستاذ(ة) المحترم(ة)، نذكركم بضرورة مسك نقط $examLabel في منظومة مسار لقسمكم بمستوى ($title). شكراً لتعاونكم.';
                                                  _showBulkNotesReminderChoiceDialog(
                                                      context,
                                                      missingPhonesInLevel
                                                          .toList(),
                                                      msg);
                                                },
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    Expanded(
                                      child: ListView.builder(
                                        padding: const EdgeInsets.all(12),
                                        itemCount: levelClasses.length,
                                        itemBuilder: (c, idx) {
                                          String className = levelClasses[idx];
                                          Map<String, String>
                                              subjectTeacherMap = {};

                                          if (globalTimetableRows.isNotEmpty) {
                                            for (var r in globalTimetableRows) {
                                              String rClass = (r['class'] ??
                                                      r['Students Sets'] ??
                                                      '')
                                                  .toString()
                                                  .trim();
                                              if (rClass == className) {
                                                String subj = (r['subject'] ??
                                                        r['Subject'] ??
                                                        '')
                                                    .toString()
                                                    .trim();
                                                String teacherName =
                                                    (r['teacher'] ??
                                                            r['Teachers'] ??
                                                            'غير محدد')
                                                        .toString()
                                                        .trim();
                                                if (subj.isNotEmpty) {
                                                  bool alreadyExists = false;
                                                  for (var existingSubj
                                                      in subjectTeacherMap
                                                          .keys) {
                                                    if (_areSubjectsMatching(
                                                        existingSubj, subj)) {
                                                      alreadyExists = true;
                                                      break;
                                                    }
                                                  }
                                                  if (!alreadyExists) {
                                                    subjectTeacherMap[subj] =
                                                        teacherName;
                                                  }
                                                }
                                              }
                                            }
                                          }

                                          int enteredCount = 0;
                                          subjectTeacherMap
                                              .forEach((subj, teacher) {
                                            if (_isSubjectNotesEnteredForClass(
                                                className, subj,
                                                examFilter:
                                                    selectedExamFilter)) {
                                              enteredCount++;
                                            }
                                          });

                                          return Card(
                                            color: const Color(0xFF1F2937),
                                            margin: const EdgeInsets.symmetric(
                                                vertical: 6),
                                            child: ExpansionTile(
                                              collapsedIconColor:
                                                  const Color(0xFF38BDF8),
                                              iconColor:
                                                  const Color(0xFFFDE047),
                                              title: Row(
                                                mainAxisAlignment:
                                                    MainAxisAlignment
                                                        .spaceBetween,
                                                children: [
                                                  Text('🏫 $className',
                                                      style: const TextStyle(
                                                          color: Colors.white,
                                                          fontWeight:
                                                              FontWeight.bold,
                                                          fontSize: 13)),
                                                  Text(
                                                    '$enteredCount من ${subjectTeacherMap.length} مادة',
                                                    style: TextStyle(
                                                      color: enteredCount ==
                                                                  subjectTeacherMap
                                                                      .length &&
                                                              subjectTeacherMap
                                                                  .isNotEmpty
                                                          ? const Color(
                                                              0xFF34D399)
                                                          : Colors.grey,
                                                      fontSize: 11,
                                                      fontWeight:
                                                          FontWeight.bold,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                              children: subjectTeacherMap
                                                      .isEmpty
                                                  ? [
                                                      const Padding(
                                                          padding:
                                                              EdgeInsets.all(
                                                                  8.0),
                                                          child: Text(
                                                              'لا توجد مواد مسجلة لهذا القسم في استعمال الزمن',
                                                              style: TextStyle(
                                                                  color: Colors
                                                                      .grey,
                                                                  fontSize:
                                                                      11)))
                                                    ]
                                                  : subjectTeacherMap.entries
                                                      .map((entry) {
                                                      String subj = entry.key;
                                                      String teacherName =
                                                          entry.value;
                                                      bool isFilled =
                                                          _isSubjectNotesEnteredForClass(
                                                              className, subj,
                                                              examFilter:
                                                                  selectedExamFilter);
                                                      bool isConcerned =
                                                          _isSubjectConcerned(
                                                              className, subj);
                                                      String star = isConcerned
                                                          ? ' ⭐'
                                                          : '';
                                                      String teacherPhone =
                                                          teacherName !=
                                                                  'غير محدد'
                                                              ? _resolveTeacherPhoneByName(
                                                                  teacherName)
                                                              : 'غير متوفر';
                                                      String teacherCode =
                                                          _resolveTeacherCodeByName(
                                                              teacherName);

                                                      return Container(
                                                        padding:
                                                            const EdgeInsets
                                                                .symmetric(
                                                                horizontal: 12,
                                                                vertical: 8),
                                                        margin: const EdgeInsets
                                                            .only(bottom: 6),
                                                        decoration:
                                                            BoxDecoration(
                                                          color: const Color(
                                                              0xFF374151),
                                                          borderRadius:
                                                              BorderRadius
                                                                  .circular(6),
                                                        ),
                                                        child: Row(
                                                          children: [
                                                            Expanded(
                                                              child: Text(
                                                                '$subj$star: $teacherName',
                                                                style:
                                                                    const TextStyle(
                                                                  fontSize: 11,
                                                                  fontWeight:
                                                                      FontWeight
                                                                          .w600,
                                                                  color: Colors
                                                                      .white,
                                                                ),
                                                              ),
                                                            ),
                                                            Text(
                                                              isFilled
                                                                  ? '🟢 تم المسك'
                                                                  : '🔴 لم يتم المسك',
                                                              style: const TextStyle(
                                                                  color: Colors
                                                                      .white,
                                                                  fontSize: 10,
                                                                  fontWeight:
                                                                      FontWeight
                                                                          .bold),
                                                            ),
                                                            if (!isFilled) ...[
                                                              const SizedBox(
                                                                  width: 6),
                                                              ElevatedButton
                                                                  .icon(
                                                                onPressed: teacherPhone ==
                                                                        'غير متوفر'
                                                                    ? null
                                                                    : () =>
                                                                        _showTeacherReminderOptions(
                                                                          context,
                                                                          teacherPhone,
                                                                          teacherName,
                                                                          className,
                                                                          subj,
                                                                          teacherCode:
                                                                              teacherCode,
                                                                          examFilter:
                                                                              selectedExamFilter,
                                                                        ),
                                                                icon: const Icon(
                                                                    Icons
                                                                        .notifications_active,
                                                                    color: Colors
                                                                        .white,
                                                                    size: 12),
                                                                label: const Text(
                                                                    'تذكير',
                                                                    style: TextStyle(
                                                                        color: Colors
                                                                            .white,
                                                                        fontSize:
                                                                            10)),
                                                                style: ElevatedButton
                                                                    .styleFrom(
                                                                  backgroundColor:
                                                                      const Color(
                                                                          0xFFD97706),
                                                                  padding: const EdgeInsets
                                                                      .symmetric(
                                                                      horizontal:
                                                                          8,
                                                                      vertical:
                                                                          2),
                                                                  minimumSize:
                                                                      const Size(
                                                                          0,
                                                                          26),
                                                                ),
                                                              ),
                                                            ],
                                                          ],
                                                        ),
                                                      );
                                                    }).toList(),
                                            ),
                                          );
                                        },
                                      ),
                                    ),
                                  ],
                                );
                              }).toList(),
                            ),
                          ),
                        ],
                      ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child:
                      const Text('إغلاق', style: TextStyle(color: Colors.grey)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showBulkNotesReminderChoiceDialog(
      BuildContext context, List<String> phones, String msg) {
    showDialog(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: const Color(0xFF1F2937),
          title: Text('📢 تذكير جماعي (${phones.length} أستاذ)',
              style: const TextStyle(color: Color(0xFFFDE047), fontSize: 14)),
          content: Text(msg,
              style: const TextStyle(color: Colors.white70, fontSize: 12)),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child:
                    const Text('إلغاء', style: TextStyle(color: Colors.grey))),
            ElevatedButton.icon(
              onPressed: () {
                Navigator.pop(ctx);
                _sendBulkTeacherSmsWithArchive(phones, msg,
                    category: 'ملف متابعة مسك نقط الفروض');
              },
              icon: const Icon(Icons.sms, size: 14, color: Colors.white),
              label: const Text('SMS جماعي',
                  style: TextStyle(color: Colors.white)),
              style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF0284C7)),
            ),
            ElevatedButton.icon(
              onPressed: () {
                Navigator.pop(ctx);
                _startBatchTeacherWhatsAppSendingWithCustomMessage(
                  phones,
                  msg,
                  category: 'ملف متابعة مسك نقط الفروض',
                );
              },
              icon: const Icon(Icons.chat, size: 14, color: Colors.white),
              label: const Text('واتساب تتابعي',
                  style: TextStyle(color: Colors.white)),
              style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF25D366)),
            ),
          ],
        ),
      ),
    );
  }

  void _showTeacherReminderOptions(
    BuildContext context,
    String phone,
    String teacherName,
    String className,
    String subject, {
    String teacherCode = '',
    int examFilter = 0,
  }) {
    final String examTxt = examFilter == 1
        ? ' (الفرض الأول)'
        : (examFilter == 2 ? ' (الفرض الثاني)' : '');
    String msg =
        'السلام عليكم الأستاذ(ة) المحترم(ة) $teacherName، نذكركم بضرورة مسك نقط المراقبة المستمرة$examTxt لمادة ($subject) بقسم ($className) في منظومة مسار. شكراً لتعاونكم.';

    showDialog(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: const Color(0xFF1F2937),
          title: Text('إرسال تذكير لـ $teacherName',
              style: const TextStyle(
                  color: Color(0xFFFDE047),
                  fontSize: 14,
                  fontWeight: FontWeight.bold)),
          content: Text(
              'تذكير بمسك نقط مادة ($subject) - قسم ($className):\nاختر طريقة الإرسال:',
              style: const TextStyle(color: Colors.white, fontSize: 12)),
          actions: [
            ElevatedButton.icon(
              onPressed: () {
                Navigator.pop(ctx);
                _sendSmsMessage(phone, msg,
                    code: teacherCode, category: 'ملف متابعة مسك نقط الفروض');
              },
              icon: const Icon(Icons.sms, size: 14, color: Colors.white),
              label: const Text('SMS', style: TextStyle(color: Colors.white)),
              style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF0284C7)),
            ),
            ElevatedButton.icon(
              onPressed: () {
                Navigator.pop(ctx);
                _sendTeacherWhatsApp(phone, teacherName, teacherCode,
                    'ملف متابعة مسك نقط الفروض', msg);
              },
              icon: const Icon(Icons.chat, size: 14, color: Colors.white),
              label:
                  const Text('واتساب', style: TextStyle(color: Colors.white)),
              style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF25D366)),
            ),
          ],
        ),
      ),
    );
  }

  // 🚶‍♂️ نافذة اختيار التلاميذ الموجهين للإدارة (توضع في أسفل كلاس _TeachersPortalPageState كدالة مستقلة)
  void _showDirectedStudentsSelectionDialog(BuildContext context) {
    final TextEditingController searchPopupController = TextEditingController();
    List<dynamic> selectedStudents = [];

    // 🟢 استخراج جميع الأقسام المتاحة بدون تكرار وترتيبها أبجدياً
    List<String> allClasses = globalStudentsData
        .map((s) => (s['class'] ?? '').toString().trim())
        .where((c) => c.isNotEmpty)
        .toSet()
        .toList()
      ..sort();

    String? selectedClass = allClasses.isNotEmpty ? allClasses.first : null;
    List<dynamic> classStudents = [];
    List<dynamic> localSearchList = [];

    // دالة لتحديث لائحة التلاميذ بناءً على القسم المختار
    void updateClassList() {
      if (selectedClass != null) {
        classStudents = globalStudentsData
            .where((s) => (s['class'] ?? '').toString().trim() == selectedClass)
            .toList()
          ..sort((a, b) => (a['name'] ?? '')
              .toString()
              .compareTo((b['name'] ?? '').toString()));
      } else {
        classStudents = [];
      }
      localSearchList = List.from(classStudents);
    }

    // تهيئة اللائحة الأولية للقسم الأول
    updateClassList();

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          return Directionality(
            textDirection: TextDirection.rtl,
            child: AlertDialog(
              backgroundColor: const Color(0xFF1F2937),
              title: const Text('🚶‍♂️ تحديد التلاميذ الموجهين للإدارة',
                  style: TextStyle(
                      color: Color(0xFFEC4899),
                      fontSize: 15,
                      fontWeight: FontWeight.bold)),
              content: SizedBox(
                width: 450,
                height: 450,
                child: Column(
                  children: [
                    // 1️⃣ القائمة المنسدلة لاختيار القسم
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(
                        color: const Color(0xFF111827),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFF374151)),
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<String>(
                          value: selectedClass,
                          dropdownColor: const Color(0xFF1F2937),
                          isExpanded: true,
                          hint: const Text('اختر القسم...',
                              style:
                                  TextStyle(color: Colors.grey, fontSize: 12)),
                          icon: const Icon(Icons.arrow_drop_down,
                              color: Color(0xFF38BDF8)),
                          style: const TextStyle(
                              color: Colors.white,
                              fontSize: 13,
                              fontWeight: FontWeight.bold),
                          items: allClasses.map((cls) {
                            return DropdownMenuItem(
                                value: cls, child: Text(cls));
                          }).toList(),
                          onChanged: (val) {
                            setDialogState(() {
                              selectedClass = val;
                              updateClassList();
                              searchPopupController.clear();
                            });
                          },
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),

                    // 2️⃣ خانة البحث الذكي والتوجيه
                    TextField(
                      controller: searchPopupController,
                      style: const TextStyle(color: Colors.white, fontSize: 12),
                      decoration: InputDecoration(
                        hintText: 'ابحث بالاسم أو الأرقام (مثال: 2, 5 أو 2 5)',
                        hintStyle: const TextStyle(color: Colors.grey),
                        prefixIcon:
                            const Icon(Icons.search, color: Color(0xFF38BDF8)),
                        filled: true,
                        fillColor: const Color(0xFF111827),
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8)),
                        isDense: true,
                      ),
                      onChanged: (val) {
                        setDialogState(() {
                          if (val.endsWith(',') ||
                              val.endsWith('،') ||
                              val.endsWith('.') ||
                              val.endsWith(' ')) {
                            String cleanVal = val.trim();
                            if (cleanVal.isNotEmpty) {
                              int? targetNum = int.tryParse(cleanVal);
                              if (targetNum != null) {
                                // اختيار عبر إدخال الرقم
                                if (targetNum > 0 &&
                                    targetNum <= classStudents.length) {
                                  var student = classStudents[targetNum - 1];
                                  if (!selectedStudents
                                      .any((s) => s['code'] == student['code']))
                                    selectedStudents.add(student);
                                }
                              } else {
                                // 🟢 اختيار عبر الاسم (الكلمات الأولى) بمجرد الضغط على مساحة Espace
                                if (localSearchList.isNotEmpty) {
                                  var student = localSearchList.first;
                                  if (!selectedStudents
                                      .any((s) => s['code'] == student['code']))
                                    selectedStudents.add(student);
                                }
                              }
                            }
                            searchPopupController.clear();
                            localSearchList = List.from(classStudents);
                            return;
                          }

                          String textQuery = val
                              .replaceAll(RegExp(r'\d+'), '')
                              .trim()
                              .toLowerCase();
                          localSearchList = classStudents.where((s) {
                            String name =
                                (s['name'] ?? '').toString().toLowerCase();
                            return textQuery.isEmpty ||
                                name.contains(textQuery);
                          }).toList();
                        });
                      },
                      onSubmitted: (val) {
                        if (val.trim().isNotEmpty) {
                          setDialogState(() {
                            List<String> inputNumbers = val
                                .split(RegExp(r'[,،.\s]+'))
                                .where((s) => s.isNotEmpty)
                                .toList();

                            for (String numStr in inputNumbers) {
                              int? targetNum = int.tryParse(numStr);
                              if (targetNum != null &&
                                  targetNum > 0 &&
                                  targetNum <= classStudents.length) {
                                var student = classStudents[targetNum - 1];
                                if (!selectedStudents
                                    .any((s) => s['code'] == student['code'])) {
                                  selectedStudents.add(student);
                                }
                              }
                            }
                            searchPopupController.clear();
                            localSearchList = List.from(classStudents);
                          });
                        }
                      },
                    ),
                    const SizedBox(height: 8),

                    // 3️⃣ لائحة تلاميذ القسم المختار
                    Expanded(
                      child: localSearchList.isEmpty
                          ? const Center(
                              child: Text('لا يوجد تلاميذ في هذا القسم',
                                  style: TextStyle(color: Colors.grey)))
                          : ListView.builder(
                              itemCount: localSearchList.length,
                              itemBuilder: (c, i) {
                                var student = localSearchList[i];
                                int originalIndex =
                                    classStudents.indexOf(student) + 1;
                                bool isChecked = selectedStudents
                                    .any((s) => s['code'] == student['code']);

                                return CheckboxListTile(
                                  title: Text(
                                      '$originalIndex - ${student['name'] ?? ''}',
                                      style: const TextStyle(
                                          color: Colors.white, fontSize: 12)),
                                  subtitle: Text(student['class'] ?? '',
                                      style: const TextStyle(
                                          color: Color(0xFF38BDF8),
                                          fontSize: 10)),
                                  value: isChecked,
                                  activeColor: const Color(0xFFEC4899),
                                  onChanged: (bool? val) {
                                    setDialogState(() {
                                      if (val == true) {
                                        selectedStudents.add(student);
                                      } else {
                                        selectedStudents.removeWhere((s) =>
                                            s['code'] == student['code']);
                                      }
                                    });
                                  },
                                );
                              },
                            ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('إلغاء',
                        style: TextStyle(color: Colors.grey))),
                ElevatedButton(
                  onPressed: () {
                    if (selectedStudents.isEmpty) {
                      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                          content: Text('⚠️ يرجى تحديد تلميذ واحد على الأقل')));
                      return;
                    }
                    Navigator.pop(ctx);
                    _showDirectedStudentsTeachersDialog(
                        context, selectedStudents);
                  },
                  style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF15803D)),
                  child: Text('التالي (${selectedStudents.length})',
                      style: const TextStyle(color: Colors.white)),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  // 🟢 دالة فتح نافذة تواصل أولياء الأمور مع أساتذة القسم وتجميع الملاحظات
  void _showParentsTeacherCommunicationDialog(BuildContext context) {
    final TextEditingController searchPopupController = TextEditingController();
    List<dynamic> localSearchList = List.from(globalStudentsData);
    Map<String, dynamic>? selectedStudent;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          return Directionality(
            textDirection: TextDirection.rtl,
            child: AlertDialog(
              backgroundColor: const Color(0xFF1F2937),
              title: const Row(
                children: [
                  Icon(Icons.supervisor_account,
                      color: Color(0xFF38BDF8), size: 22),
                  SizedBox(width: 8),
                  Text('تواصل أولياء الأمور مع أساتذة القسم',
                      style: TextStyle(
                          color: Color(0xFF38BDF8),
                          fontSize: 14,
                          fontWeight: FontWeight.bold)),
                ],
              ),
              content: SizedBox(
                width: 450,
                height: 400,
                child: Column(
                  children: [
                    const Text('اختر التلميذ(ة) المعني لتجميع تقارير أساتذته:',
                        style: TextStyle(color: Colors.white, fontSize: 12)),
                    const SizedBox(height: 8),
                    TextField(
                      controller: searchPopupController,
                      style: const TextStyle(color: Colors.white, fontSize: 12),
                      decoration: InputDecoration(
                        hintText: 'ابحث باسم التلميذ أو القسم...',
                        hintStyle: const TextStyle(color: Colors.grey),
                        prefixIcon:
                            const Icon(Icons.search, color: Color(0xFF38BDF8)),
                        filled: true,
                        fillColor: const Color(0xFF111827),
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8)),
                        isDense: true,
                      ),
                      onChanged: (val) {
                        setDialogState(() {
                          String q = val.toLowerCase();
                          localSearchList = globalStudentsData.where((s) {
                            String name =
                                (s['name'] ?? '').toString().toLowerCase();
                            String cls =
                                (s['class'] ?? '').toString().toLowerCase();
                            return name.contains(q) || cls.contains(q);
                          }).toList();
                        });
                      },
                    ),
                    const SizedBox(height: 8),
                    Expanded(
                      child: ListView.builder(
                        itemCount: localSearchList.length,
                        itemBuilder: (c, i) {
                          var student = localSearchList[i];
                          bool isSelected = selectedStudent != null &&
                              selectedStudent!['code'] == student['code'];
                          return Card(
                            color: isSelected
                                ? const Color(0xFF15803D)
                                : const Color(0xFF374151),
                            child: ListTile(
                              title: Text(student['name'] ?? '',
                                  style: const TextStyle(
                                      color: Colors.white, fontSize: 12)),
                              subtitle: Text(student['class'] ?? '',
                                  style: const TextStyle(
                                      color: Color(0xFF38BDF8), fontSize: 10)),
                              onTap: () => setDialogState(
                                  () => selectedStudent = student),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('إغلاق',
                        style: TextStyle(color: Colors.grey))),
                ElevatedButton(
                  onPressed: selectedStudent == null
                      ? null
                      : () {
                          Navigator.pop(ctx);
                          _showStudentTeachersCollectionDialog(
                              context, selectedStudent!);
                        },
                  style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF15803D)),
                  child: const Text('التالي (عرض الأساتذة)',
                      style: TextStyle(color: Colors.white)),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  // نافذة عرض أساتذة التلميذ وإرسال طلب تجميع الملاحظات (السلوك، المشاركة، النقط)
  void _showStudentTeachersCollectionDialog(
      BuildContext context, Map<String, dynamic> student) {
    String studentClass = (student['class'] ?? '').toString().trim();
    List<String> classTeachers = [];

    // استخراج أساتذة هذا القسم من استعمال الزمن
    for (var row in globalTimetableRows) {
      String cls =
          (row['class'] ?? row['Students Sets'] ?? '').toString().trim();
      if (cls == studentClass) {
        String teacher =
            (row['teacher'] ?? row['Teachers'] ?? '').toString().trim();
        if (teacher.isNotEmpty && !classTeachers.contains(teacher)) {
          classTeachers.add(teacher);
        }
      }
    }

    List<dynamic> classTeachersData = _allTeachersData
        .where((t) => classTeachers.contains(t['name']))
        .toList();
    List<String> selectedTeacherPhones = classTeachersData
        .where((t) =>
            t['phone'] != 'غير متوفر' && t['phone'].toString().isNotEmpty)
        .map((t) => t['phone'].toString())
        .toList();

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          return Directionality(
            textDirection: TextDirection.rtl,
            child: AlertDialog(
              backgroundColor: const Color(0xFF1F2937),
              title: const Text('📋 إرسال طلب ملاحظات للأساتذة',
                  style: TextStyle(color: Color(0xFFFDE047), fontSize: 14)),
              content: SizedBox(
                width: 450,
                height: 400,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('التلميذ: ${student['name']} (${student['class']})',
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                            fontWeight: FontWeight.bold)),
                    const SizedBox(height: 10),
                    Text('أساتذة القسم المعنيين (${classTeachersData.length}):',
                        style: const TextStyle(
                            color: Color(0xFF38BDF8), fontSize: 12)),
                    const SizedBox(height: 8),
                    Expanded(
                      child: classTeachersData.isEmpty
                          ? const Center(
                              child: Text(
                                  'لم يتم العثور على أساتذة لهذا القسم.',
                                  style: TextStyle(color: Colors.grey)))
                          : ListView.builder(
                              itemCount: classTeachersData.length,
                              itemBuilder: (c, i) {
                                var t = classTeachersData[i];
                                bool hasPhone = t['phone'] != 'غير متوفر' &&
                                    t['phone'].toString().isNotEmpty;
                                bool isChecked =
                                    selectedTeacherPhones.contains(t['phone']);

                                return CheckboxListTile(
                                  title: Text(t['name'],
                                      style: const TextStyle(
                                          color: Colors.white, fontSize: 12)),
                                  subtitle: Text(
                                      '${t['subject']} | ${hasPhone ? '📱 متوفر' : '❌ بدون هاتف'}',
                                      style: TextStyle(
                                          color: hasPhone
                                              ? const Color(0xFF34D399)
                                              : Colors.red,
                                          fontSize: 10)),
                                  value: isChecked,
                                  activeColor: const Color(0xFF0284C7),
                                  onChanged: hasPhone
                                      ? (bool? val) {
                                          setDialogState(() {
                                            if (val == true) {
                                              selectedTeacherPhones
                                                  .add(t['phone']);
                                            } else {
                                              selectedTeacherPhones
                                                  .remove(t['phone']);
                                            }
                                          });
                                        }
                                      : null,
                                );
                              },
                            ),
                    ),
                  ],
                ),
              ),
              // ✅ الجزء الجديد (مكان actions القديمة)
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child:
                      const Text('إغلاق', style: TextStyle(color: Colors.grey)),
                ),
                ElevatedButton.icon(
                  onPressed: selectedTeacherPhones.isEmpty
                      ? null
                      : () async {
                          Navigator.pop(ctx);
                          String msg =
                              'السلام عليكم الأستاذ(ة) المحترم(ة)، في إطار تواصل أولياء الأمور، يرجى موافاتنا بملاحظاتكم حول التلميذ(ة): ${student['name']} (${student['class']}) بخصوص (المشاركة، السلوك، ومستوى النقط) لتجميع المعطيات وإرسالها لولي الأمر. شكراً لتعاونكم.';
                          await _sendBulkTeacherSmsWithArchive(
                            selectedTeacherPhones,
                            msg,
                            category: 'ملف تواصل الاولياء و الاساتذة',
                          );
                        },
                  icon: const Icon(Icons.sms, size: 14, color: Colors.white),
                  label: Text('SMS (${selectedTeacherPhones.length})',
                      style:
                          const TextStyle(color: Colors.white, fontSize: 11)),
                  style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF0284C7)),
                ),
                ElevatedButton.icon(
                  onPressed: selectedTeacherPhones.isEmpty
                      ? null
                      : () async {
                          Navigator.pop(ctx);
                          String msg =
                              'السلام عليكم الأستاذ(ة) المحترم(ة)، في إطار تواصل أولياء الأمور، يرجى موافاتنا بملاحظاتكم حول التلميذ(ة): ${student['name']} (${student['class']}) بخصوص (المشاركة، السلوك، ومستوى النقط) لتجميع المعطيات وإرسالها لولي الأمر. شكراً لتعاونكم.';
                          _startBatchTeacherWhatsAppSendingWithCustomMessage(
                            selectedTeacherPhones,
                            msg,
                            category: 'ملف تواصل الاولياء و الاساتذة',
                          );
                        },
                  icon: const Icon(Icons.chat, size: 14, color: Colors.white),
                  label: Text('واتساب (${selectedTeacherPhones.length})',
                      style:
                          const TextStyle(color: Colors.white, fontSize: 11)),
                  style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF25D366)),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  void _showTeacherNotificationWizard(BuildContext context,
      {required bool isHealth}) {
    final TextEditingController searchPopupController = TextEditingController();
    List<dynamic> localSearchList = List.from(globalStudentsData);
    Map<String, dynamic>? selectedStudent;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          return Directionality(
            textDirection: TextDirection.rtl,
            child: AlertDialog(
              backgroundColor: const Color(0xFF1F2937),
              title: Text(
                  isHealth
                      ? '🏥 إشعار الحالة الصحية السري'
                      : '⚖️ تتبع الحالات الانضباطية',
                  style: TextStyle(
                      color: isHealth
                          ? const Color(0xFF10B981)
                          : const Color(0xFFEF4444),
                      fontSize: 15,
                      fontWeight: FontWeight.bold)),
              content: SizedBox(
                width: 450,
                height: 400,
                child: Column(
                  children: [
                    const Text('اختر التلميذ(ة) المعني من اللائحة:',
                        style: TextStyle(color: Colors.white, fontSize: 12)),
                    const SizedBox(height: 8),
                    TextField(
                      controller: searchPopupController,
                      style: const TextStyle(color: Colors.white, fontSize: 12),
                      decoration: InputDecoration(
                        hintText: 'ابحث باسم التلميذ أو القسم...',
                        hintStyle: const TextStyle(color: Colors.grey),
                        prefixIcon:
                            const Icon(Icons.search, color: Color(0xFF38BDF8)),
                        filled: true,
                        fillColor: const Color(0xFF111827),
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8)),
                        isDense: true,
                      ),
                      onChanged: (val) {
                        setDialogState(() {
                          String q = val.toLowerCase();
                          localSearchList = globalStudentsData.where((s) {
                            String name =
                                (s['name'] ?? '').toString().toLowerCase();
                            String cls =
                                (s['class'] ?? '').toString().toLowerCase();
                            return name.contains(q) || cls.contains(q);
                          }).toList();
                        });
                      },
                    ),
                    const SizedBox(height: 8),
                    Expanded(
                      child: ListView.builder(
                        itemCount: localSearchList.length,
                        itemBuilder: (c, i) {
                          var student = localSearchList[i];
                          bool isSelected = selectedStudent != null &&
                              selectedStudent!['code'] == student['code'];
                          return Card(
                            color: isSelected
                                ? const Color(0xFF15803D)
                                : const Color(0xFF374151),
                            child: ListTile(
                              title: Text(student['name'] ?? '',
                                  style: const TextStyle(
                                      color: Colors.white, fontSize: 12)),
                              subtitle: Text(student['class'] ?? '',
                                  style: const TextStyle(
                                      color: Color(0xFF38BDF8), fontSize: 10)),
                              onTap: () => setDialogState(
                                  () => selectedStudent = student),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child:
                      const Text('إلغاء', style: TextStyle(color: Colors.grey)),
                ),
                ElevatedButton(
                  onPressed: selectedStudent == null
                      ? null
                      : () {
                          Navigator.pop(ctx);
                          _showConditionAndTeachersSelection(
                              context, selectedStudent!, isHealth);
                        },
                  style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF15803D)),
                  child: const Text('التالي',
                      style: TextStyle(color: Colors.white)),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  void _showConditionAndTeachersSelection(
      BuildContext context, Map<String, dynamic> student, bool isHealth) {
    String studentClass = (student['class'] ?? '').toString().trim();
    List<String> classTeachers = [];

    // استخراج أساتذة هذا القسم من استعمال الزمن
    for (var row in globalTimetableRows) {
      String cls =
          (row['class'] ?? row['Students Sets'] ?? '').toString().trim();
      if (cls == studentClass) {
        String teacher =
            (row['teacher'] ?? row['Teachers'] ?? '').toString().trim();
        if (teacher.isNotEmpty && !classTeachers.contains(teacher)) {
          classTeachers.add(teacher);
        }
      }
    }

    List<dynamic> classTeachersData = _allTeachersData
        .where((t) => classTeachers.contains(t['name']))
        .toList();
    List<String> selectedTeacherPhones = classTeachersData
        .where((t) =>
            t['phone'] != 'غير متوفر' && t['phone'].toString().isNotEmpty)
        .map((t) => t['phone'].toString())
        .toList();

    List<String> healthConditions = [
      'إعفاء من التربية البدنية',
      'ضعف البصر',
      'ضعف السمع',
      'اضطراب الحركة وضعف الانتباه',
      'مرض السكري',
      'أزمة تنفسية/ربو',
      'أخرى...'
    ];
    String selectedCondition = healthConditions[0];
    TextEditingController customConditionController = TextEditingController();

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          return Directionality(
            textDirection: TextDirection.rtl,
            child: AlertDialog(
              backgroundColor: const Color(0xFF1F2937),
              title: Text(
                  isHealth
                      ? '🏥 تفاصيل الحالة والأساتذة المعنيين'
                      : '⚖️ تفاصيل التقرير والأساتذة المعنيين',
                  style: TextStyle(
                      color: isHealth
                          ? const Color(0xFF10B981)
                          : const Color(0xFFEF4444),
                      fontSize: 14)),
              content: SizedBox(
                width: 450,
                height: 450,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('التلميذ: ${student['name']} (${student['class']})',
                        style: const TextStyle(
                            color: Color(0xFFFDE047),
                            fontSize: 13,
                            fontWeight: FontWeight.bold)),
                    const SizedBox(height: 10),
                    if (isHealth) ...[
                      const Text('حدد نوع الحالة الصحية:',
                          style: TextStyle(color: Colors.white, fontSize: 12)),
                      const SizedBox(height: 5),
                      DropdownButton<String>(
                        value: healthConditions.contains(selectedCondition)
                            ? selectedCondition
                            : healthConditions.last,
                        dropdownColor: const Color(0xFF111827),
                        style:
                            const TextStyle(color: Colors.white, fontSize: 12),
                        isExpanded: true,
                        items: healthConditions
                            .map((c) =>
                                DropdownMenuItem(value: c, child: Text(c)))
                            .toList(),
                        onChanged: (val) {
                          setDialogState(() => selectedCondition = val!);
                        },
                      ),
                      if (selectedCondition == 'أخرى...') ...[
                        const SizedBox(height: 5),
                        TextField(
                          controller: customConditionController,
                          style: const TextStyle(
                              color: Colors.white, fontSize: 12),
                          decoration: InputDecoration(
                            hintText: 'اكتب الحالة الصحية بدقة...',
                            hintStyle: const TextStyle(color: Colors.grey),
                            filled: true,
                            fillColor: const Color(0xFF111827),
                            isDense: true,
                          ),
                        ),
                      ]
                    ],
                    const SizedBox(height: 10),
                    Text('أساتذة القسم المعنيين (${classTeachersData.length}):',
                        style: const TextStyle(
                            color: Color(0xFF38BDF8), fontSize: 12)),
                    const SizedBox(height: 5),
// إضافة حقل البحث الذكي
                    TextField(
                      style: const TextStyle(color: Colors.white, fontSize: 12),
                      decoration: InputDecoration(
                        hintText: 'ابحث باسم الأستاذ أو المادة...',
                        prefixIcon: const Icon(Icons.search,
                            color: Color(0xFF38BDF8), size: 16),
                        filled: true,
                        fillColor: const Color(0xFF111827),
                        isDense: true,
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8)),
                      ),
                      onChanged: (val) {
                        setDialogState(() {
                          String q = val.toLowerCase();
                          classTeachersData = _allTeachersData.where((t) {
                            String tName = (t['name'] ?? '').toString().trim();
                            // الاعتماد على لائحة (classTeachers) المستخرجة من استعمال الزمن في بداية الدالة
                            bool isMyClass = classTeachers.contains(tName);
                            String tNameLower = tName.toLowerCase();
                            String tSubj =
                                (t['subject'] ?? '').toString().toLowerCase();
                            return isMyClass &&
                                (tNameLower.contains(q) || tSubj.contains(q));
                          }).toList();
                        });
                      },
                    ),
                    const SizedBox(height: 5),
                    Expanded(
                      child: classTeachersData.isEmpty
                          ? const Center(
                              child: Text(
                                  'لم يتم العثور على أساتذة لهذا القسم في استعمال الزمن.',
                                  style: TextStyle(color: Colors.grey)))
                          : ListView.builder(
                              itemCount: classTeachersData.length,
                              itemBuilder: (c, i) {
                                var t = classTeachersData[i];
                                bool hasPhone = t['phone'] != 'غير متوفر' &&
                                    t['phone'].toString().isNotEmpty;
                                bool isChecked =
                                    selectedTeacherPhones.contains(t['phone']);

                                return CheckboxListTile(
                                  title: Text(t['name'],
                                      style: const TextStyle(
                                          color: Colors.white, fontSize: 12)),
                                  subtitle: Text(
                                      '${t['subject']} | ${hasPhone ? '📱 متوفر' : '❌ بدون هاتف'}',
                                      style: TextStyle(
                                          color: hasPhone
                                              ? const Color(0xFF34D399)
                                              : Colors.red,
                                          fontSize: 10)),
                                  value: isChecked,
                                  activeColor: isHealth
                                      ? const Color(0xFF10B981)
                                      : const Color(0xFFEF4444),
                                  onChanged: hasPhone
                                      ? (bool? val) {
                                          setDialogState(() {
                                            if (val == true) {
                                              selectedTeacherPhones
                                                  .add(t['phone']);
                                            } else {
                                              selectedTeacherPhones
                                                  .remove(t['phone']);
                                            }
                                          });
                                        }
                                      : null,
                                );
                              },
                            ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('إلغاء',
                        style: TextStyle(color: Colors.grey))),
                ElevatedButton.icon(
                  onPressed: selectedTeacherPhones.isEmpty
                      ? null
                      : () async {
                          Navigator.pop(ctx);
                          String condition = selectedCondition == 'أخرى...'
                              ? customConditionController.text.trim()
                              : selectedCondition;
                          String archiveCat = isHealth
                              ? 'ملف الحالة الصحية'
                              : 'ملف تتبع الحالات الانضباطية';

                          String msg = isHealth
                              ? 'الأستاذ(ة) الكريم(ة)، التلميذ(ة) ${student['name']} (${student['class']}) يعاني من [$condition]. نرجو مراعاة حالته بسرية تامة.'
                              : 'الأستاذ(ة) الكريم(ة)، التلميذ(ة) ${student['name']} (${student['class']}) موضوع تحت المراقبة. نرجو إفادتنا بملاحظاتكم حول سلوكه.';

                          await _sendBulkTeacherSmsWithArchive(
                            selectedTeacherPhones,
                            msg,
                            category: archiveCat,
                          );
                        },
                  icon: const Icon(Icons.sms, size: 14, color: Colors.white),
                  label: Text('SMS (${selectedTeacherPhones.length})',
                      style: const TextStyle(color: Colors.white)),
                  style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF0284C7)),
                ),
                ElevatedButton.icon(
                  onPressed: selectedTeacherPhones.isEmpty
                      ? null
                      : () async {
                          Navigator.pop(ctx);
                          String condition = selectedCondition == 'أخرى...'
                              ? customConditionController.text.trim()
                              : selectedCondition;
                          String archiveCat = isHealth
                              ? 'ملف الحالة الصحية'
                              : 'ملف تتبع الحالات الانضباطية';

                          String msg = isHealth
                              ? 'الأستاذ(ة) الكريم(ة)، في إطار المواكبة التربوية وبسرية تامة حفاظاً على نفسية التلميذ(ة)، نحيطكم علماً أن ${student['name']} (${student['class']}) يعاني من [$condition]. نرجو منكم أخذ هذه الحالة بعين الاعتبار في تدبيركم للفصل، والتعامل معها بتكتم تام ودون إحراج للمعني(ة) بالأمر. شكراً لتعاونكم وتفهمكم.'
                              : 'الأستاذ(ة) الكريم(ة)، التلميذ(ة) ${student['name']} (${student['class']}) موضوع تحت المراقبة الإدارية بسبب تقارير تأديبية. المرجو إفادتنا بأي ملاحظات حول سلوكه داخل حصتكم. شكراً لتعاونكم.';

                          _startBatchTeacherWhatsAppSendingWithCustomMessage(
                            selectedTeacherPhones,
                            msg,
                            category: archiveCat,
                          );
                        },
                  icon: const Icon(Icons.chat, size: 14, color: Colors.white),
                  label: Text('واتساب (${selectedTeacherPhones.length})',
                      style: const TextStyle(color: Colors.white)),
                  style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF25D366)),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  void _showDirectedStudentsTeachersDialog(
      BuildContext context, List<dynamic> selectedStudents) {
    Set<String> involvedClasses = selectedStudents
        .map((s) => (s['class'] ?? '').toString().trim())
        .toSet();
    List<String> todayNames = _getTodayNamesForTimetable();

    Set<String> classTeachersAllDays = {};
    Set<String> todayTeachersForClasses = {};

    for (var row in globalTimetableRows) {
      String cls =
          (row['class'] ?? row['Students Sets'] ?? '').toString().trim();
      if (involvedClasses.contains(cls)) {
        String teacher =
            (row['teacher'] ?? row['Teachers'] ?? '').toString().trim();
        if (teacher.isNotEmpty) {
          classTeachersAllDays.add(teacher); // الأستاذ يدرس هذا القسم بشكل عام

          String day = (row['day'] ?? row['Day'] ?? row['يوم'] ?? '')
              .toString()
              .toLowerCase();
          bool isToday = todayNames.any((d) => day.contains(d));
          if (isToday) {
            todayTeachersForClasses
                .add(teacher); // الأستاذ يدرس هذا القسم هذا اليوم بالذات
          }
        }
      }
    }

    // تصفية اللائحة لتظهر فقط أساتذة الأقسام المعنية
    List<dynamic> filteredTeachersForClasses = _allTeachersData.where((t) {
      return classTeachersAllDays.contains(t['name']);
    }).toList();

    List<String> selectedTeacherPhones = [];

    // التحديد التلقائي لأساتذة اليوم فقط
    for (var t in filteredTeachersForClasses) {
      if (todayTeachersForClasses.contains(t['name'])) {
        if (t['phone'] != 'غير متوفر' && t['phone'].toString().isNotEmpty) {
          selectedTeacherPhones.add(t['phone']);
        }
      }
    }

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          return Directionality(
            textDirection: TextDirection.rtl,
            child: AlertDialog(
              backgroundColor: const Color(0xFF1F2937),
              title: const Text('👨‍🏫 اختيار أساتذة الأقسام المعنية',
                  style: TextStyle(color: Color(0xFFFDE047), fontSize: 14)),
              content: SizedBox(
                width: 450,
                height: 400,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                        'هؤلاء هم أساتذة الأقسام (${involvedClasses.join(', ')}). تم تحديد أساتذة اليوم تلقائياً، يمكنك التعديل:',
                        style: const TextStyle(
                            color: Colors.white70, fontSize: 11)),
                    const SizedBox(height: 10),
                    Expanded(
                      child: filteredTeachersForClasses.isEmpty
                          ? const Center(
                              child: Text(
                                  'لم يتم العثور على أساتذة لهذه الأقسام في ملف استعمال الزمن.',
                                  style: TextStyle(color: Colors.grey)))
                          : ListView.builder(
                              itemCount: filteredTeachersForClasses.length,
                              itemBuilder: (c, i) {
                                var t = filteredTeachersForClasses[i];
                                bool hasPhone = t['phone'] != 'غير متوفر' &&
                                    t['phone'].toString().isNotEmpty;
                                bool isChecked =
                                    selectedTeacherPhones.contains(t['phone']);
                                bool isTodayTeacher =
                                    todayTeachersForClasses.contains(t['name']);

                                return CheckboxListTile(
                                  title: Text(t['name'],
                                      style: TextStyle(
                                          color: isTodayTeacher
                                              ? const Color(0xFFFDE047)
                                              : Colors.white,
                                          fontSize: 12,
                                          fontWeight: isTodayTeacher
                                              ? FontWeight.bold
                                              : FontWeight.normal)),
                                  subtitle: Text(
                                      '${t['subject']} | ${hasPhone ? '📱 متوفر' : '❌ بدون هاتف'}',
                                      style: TextStyle(
                                          color: hasPhone
                                              ? const Color(0xFF34D399)
                                              : Colors.red,
                                          fontSize: 10)),
                                  value: isChecked,
                                  activeColor: const Color(0xFF15803D),
                                  onChanged: hasPhone
                                      ? (bool? val) {
                                          setDialogState(() {
                                            if (val == true) {
                                              selectedTeacherPhones
                                                  .add(t['phone']);
                                            } else {
                                              selectedTeacherPhones
                                                  .remove(t['phone']);
                                            }
                                          });
                                        }
                                      : null,
                                );
                              },
                            ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('إلغاء',
                        style: TextStyle(color: Colors.grey))),
                ElevatedButton.icon(
                  onPressed: selectedTeacherPhones.isEmpty
                      ? null
                      : () async {
                          Navigator.pop(ctx);
                          String names = selectedStudents
                              .map((s) => "- ${s['name']} (${s['class']})")
                              .join('\n');
                          String msg =
                              'السلام عليكم الأستاذ(ة) المحترم(ة)، نخبركم أن التلاميذ الموجَّهين إلى الإدارة:\n$names\nلا يُسمح لهم بولوج القسم إلا بعد تسوية وضعيتهم والإدلاء بورقة الدخول. شكراً لتعاونكم.';
                          await _sendBulkTeacherSmsWithArchive(
                            selectedTeacherPhones,
                            msg,
                            category: 'ملف التلاميذ الموجهين للادارة',
                          );
                        },
                  icon: const Icon(Icons.sms, size: 14, color: Colors.white),
                  label: Text('SMS (${selectedTeacherPhones.length})',
                      style: const TextStyle(color: Colors.white)),
                  style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF0284C7)),
                ),
                ElevatedButton.icon(
                  onPressed: selectedTeacherPhones.isEmpty
                      ? null
                      : () async {
                          Navigator.pop(ctx);
                          String names = selectedStudents
                              .map((s) => "- ${s['name']} (${s['class']})")
                              .join('\n');
                          String msg =
                              'السلام عليكم الأستاذ(ة) المحترم(ة)، نخبركم أن التلاميذ الموجَّهين إلى الإدارة:\n$names\nلا يُسمح لهم بولوج القسم إلا بعد تسوية وضعيتهم والإدلاء بورقة الدخول. شكراً لتعاونكم.';
                          _startBatchTeacherWhatsAppSendingWithCustomMessage(
                            selectedTeacherPhones,
                            msg,
                            category: 'ملف التلاميذ الموجهين للادارة',
                          );
                        },
                  icon: const Icon(Icons.chat, size: 14, color: Colors.white),
                  label: Text('واتساب (${selectedTeacherPhones.length})',
                      style: const TextStyle(color: Colors.white)),
                  style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF25D366)),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<DateTime?> _pickMeetingDate(BuildContext context) async {
    return await showDatePicker(
      context: context,
      initialDate: DateTime.now().add(const Duration(days: 1)),
      firstDate: DateTime.now(),
      lastDate: DateTime(2030),
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: const ColorScheme.dark(
              primary: Color(0xFFFDE047),
              onPrimary: Colors.black,
              surface: Color(0xFF1F2937),
              onSurface: Colors.white,
            ),
          ),
          child: child!,
        );
      },
    );
  }

  void _showManagementOfficeDialog(
      BuildContext context, String teacherName, Function(String, bool) onSend) {
    String selectedOfficial = 'السيد الناظر';
    showDialog(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: StatefulBuilder(
          builder: (context, setStateDialog) {
            return AlertDialog(
              backgroundColor: const Color(0xFF1F2937),
              title: const Text('🏢 التوجيه لمكتب الإدارة',
                  style: TextStyle(color: Color(0xFFFDE047), fontSize: 14)),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('اختر المسؤول المعني بالاستقبال:',
                      style: TextStyle(color: Colors.white, fontSize: 12)),
                  const SizedBox(height: 10),
                  DropdownButton<String>(
                    value: selectedOfficial,
                    dropdownColor: const Color(0xFF111827),
                    style: const TextStyle(color: Colors.white),
                    isExpanded: true,
                    items: [
                      'السيد الناظر',
                      'السيد المدير',
                      'السيد الكاتب العام'
                    ]
                        .map((m) => DropdownMenuItem(
                            value: m,
                            child:
                                Text(m, style: const TextStyle(fontSize: 12))))
                        .toList(),
                    onChanged: (val) {
                      setStateDialog(() => selectedOfficial = val!);
                    },
                  ),
                ],
              ),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('إلغاء',
                        style: TextStyle(color: Colors.grey))),
                ElevatedButton.icon(
                  onPressed: () {
                    String msg =
                        'حضرة الأستاذ(ة) المحترم(ة)، المرجو التفضل بالالتحاق بمكتب [$selectedOfficial] خلال أوقات الاستراحة. شكراً.';
                    Navigator.pop(ctx);
                    onSend(msg, false); // false يعني SMS
                  },
                  icon: const Icon(Icons.sms, size: 12, color: Colors.white),
                  label: const Text('SMS',
                      style: TextStyle(color: Colors.white, fontSize: 11)),
                  style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF0284C7)),
                ),
                ElevatedButton.icon(
                  onPressed: () {
                    String msg =
                        'حضرة الأستاذ(ة) المحترم(ة)، المرجو التفضل بالالتحاق بمكتب [$selectedOfficial] خلال أوقات الاستراحة. شكراً.';
                    Navigator.pop(ctx);
                    onSend(msg, true); // true يعني واتساب
                  },
                  icon: const Icon(Icons.chat, size: 12, color: Colors.white),
                  label: const Text('واتساب',
                      style: TextStyle(color: Colors.white, fontSize: 11)),
                  style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF25D366)),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  // 🟢 أضف هذه الدالة الجديدة تحتها مباشرة (خاصة بالاجتماع لتدعم SMS/WhatsApp):
  Future<void> _handleMeetingAction(List<String> phones) async {
    DateTime? pickedDate = await _pickMeetingDate(context);
    if (pickedDate != null) {
      String dateStr = DateFormat('yyyy/MM/dd').format(pickedDate);
      String msg =
          'السلام عليكم الأستاذ(ة) المحترم(ة)، نذكركم بحضور الاجتماع المقرر عقده يوم $dateStr. المرجو الحضور في الموعد المحدد. شكراً لتعاونكم.';

      if (!mounted) return;
      showDialog(
        context: context,
        builder: (ctx) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            backgroundColor: const Color(0xFF1F2937),
            title: const Text('إرسال الاستدعاء',
                style: TextStyle(color: Color(0xFFFDE047), fontSize: 14)),
            content: const Text('اختر طريقة إرسال استدعاء الاجتماع:',
                style: TextStyle(color: Colors.white, fontSize: 12)),
            actions: [
              ElevatedButton.icon(
                onPressed: () {
                  Navigator.pop(ctx);
                  _sendBulkTeacherSmsWithArchive(phones, msg,
                      category: 'رسائل حرة وإشعارات عامة');
                },
                icon: const Icon(Icons.sms, size: 14, color: Colors.white),
                label: const Text('SMS', style: TextStyle(color: Colors.white)),
                style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF0284C7)),
              ),
              ElevatedButton.icon(
                onPressed: () {
                  Navigator.pop(ctx);
                  _startBatchTeacherWhatsAppSendingWithCustomMessage(
                      phones, msg);
                },
                icon: const Icon(Icons.chat, size: 14, color: Colors.white),
                label:
                    const Text('واتساب', style: TextStyle(color: Colors.white)),
                style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF25D366)),
              ),
            ],
          ),
        ),
      );
    }
  }

  Future<void> _launchTeacherSmsOrCopyFallback(
    String pathOrPhones,
    String body, {
    String? errorText,
  }) async {
    final Uri smsUri =
        Uri.parse('sms:$pathOrPhones?body=${Uri.encodeComponent(body)}');
    try {
      final bool launched =
          await launchUrl(smsUri, mode: LaunchMode.externalApplication);
      if (launched) return;
    } catch (_) {}
    if (!kIsWeb && Platform.isWindows) {
      await Clipboard.setData(
          ClipboardData(text: 'الأرقام: $pathOrPhones\n\n$body'));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
                '📋 لا يوجد تطبيق SMS افتراضي على الحاسوب — تم نسخ الأرقام ونص الرسالة للحافظة!'),
            backgroundColor: Colors.orange,
          ),
        );
      }
      return;
    }
    await _launchTeacherExternalFast(smsUri,
        errorText: errorText ?? '❌ تعذر فتح تطبيق الرسائل النصية');
  }

  void _showTeacherWhatsAppConfirmationDialog(String teacherCode) {
    if (!mounted) return;
    showDialog(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: const Color(0xFF1F2937),
          title: const Text('💬 تأكيد إرسال واتساب للأستاذ(ة)',
              style: TextStyle(color: Color(0xFFFDE047), fontSize: 15)),
          content: const Text('هل تم إرسال الرسالة بنجاح عبر واتساب؟',
              style: TextStyle(color: Colors.white, fontSize: 13)),
          actions: [
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF15803D)),
              icon: const Icon(Icons.check, size: 14, color: Colors.white),
              label: const Text('نعم، تم الإرسال ✅',
                  style: TextStyle(color: Colors.white, fontSize: 11.5)),
              onPressed: () => Navigator.pop(ctx),
            ),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFDC2626)),
              icon: const Icon(Icons.close, size: 14, color: Colors.white),
              label: const Text('إلغاء من السجل ❌',
                  style: TextStyle(color: Colors.white, fontSize: 11.5)),
              onPressed: () {
                final log = _teacherLogs[teacherCode];
                if (log is Map) {
                  final hist = List<dynamic>.from(log['history'] ?? []);
                  if (hist.isNotEmpty) {
                    hist.removeLast();
                    log['history'] = hist;
                    log['notifications_count'] = hist.length;
                  }
                }
                if (mounted) setState(() {});
                unawaited(_syncTeacherLogsToCloudAndMemory());
                Navigator.pop(ctx);
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _sendTeacherWhatsApp(String phone, String name, String code,
      String category, String messageContent) async {
    if (phone.trim().isEmpty || phone.contains('غير متوفر')) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('⚠️ رقم الهاتف غير متوفر لهذا الأستاذ')));
      return;
    }
    String cleanPhone = _cleanTeacherPhoneForWhatsApp(phone);
    if (cleanPhone.isEmpty) return;

    final String resolved =
        code.isNotEmpty ? code : _resolveTeacherCodeByName(name);
    if (resolved.isNotEmpty) _pendingWhatsAppTeacherCode = resolved;

    String encodedMessage = Uri.encodeComponent(messageContent);
    final Uri whatsappUri =
        Uri.parse('https://wa.me/$cleanPhone?text=$encodedMessage');
    final Uri whatsappAppUri =
        Uri.parse('whatsapp://send?phone=$cleanPhone&text=$encodedMessage');

    await _launchTeacherExternalFast(whatsappUri,
        fallbackUri: whatsappAppUri, errorText: '❌ تعذر فتح تطبيق واتساب');

    unawaited(_recordTeacherNotificationInArchive(
      teacherCode: resolved,
      phone: phone,
      messageContent: messageContent,
      category: category,
      communicationType: 'واتساب 🟢',
    ));
  }

  Future<void> _sendSmsMessage(
    String phone,
    String messageContent, {
    String? code,
    String category = 'رسائل حرة وإشعارات عامة',
  }) async {
    if (phone.trim().isEmpty || phone.contains('غير متوفر')) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('⚠️ رقم الهاتف غير متوفر')));
      return;
    }
    String cleanPhone = _cleanTeacherPhoneForCallOrSms(phone);
    if (cleanPhone.isEmpty) return;

    await _launchTeacherSmsOrCopyFallback(
      cleanPhone,
      messageContent,
      errorText: '❌ تعذر فتح تطبيق الرسائل النصية',
    );

    unawaited(_recordTeacherNotificationInArchive(
      teacherCode: code,
      phone: phone,
      messageContent: messageContent,
      category: category,
      communicationType: 'SMS 📱',
    ));
  }

  Future<void> _startBatchTeacherWhatsAppSendingWithCustomMessage(
    List<String> phones,
    String message, {
    String category = 'رسائل حرة وإشعارات عامة',
  }) async {
    if (phones.isEmpty) return;

    for (int i = 0; i < phones.length; i++) {
      String phone = phones[i];
      String cleanPhone = _cleanTeacherPhoneForWhatsApp(phone);
      if (cleanPhone.isEmpty) continue;

      String encodedMessage = Uri.encodeComponent(message);
      final Uri whatsappUri =
          Uri.parse('https://wa.me/$cleanPhone?text=$encodedMessage');
      final Uri whatsappAppUri =
          Uri.parse('whatsapp://send?phone=$cleanPhone&text=$encodedMessage');

      await _launchTeacherExternalFast(whatsappUri,
          fallbackUri: whatsappAppUri);

      unawaited(_recordTeacherNotificationInArchive(
        phone: phone,
        messageContent: message,
        category: category,
        communicationType: 'واتساب جماعي 🟢',
      ));

      if (i < phones.length - 1) {
        if (!mounted) break;
        bool? continueBatch = await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (ctx) => Directionality(
            textDirection: TextDirection.rtl,
            child: AlertDialog(
              backgroundColor: const Color(0xFF1F2937),
              title: const Row(
                children: [
                  Icon(Icons.mark_chat_read,
                      color: Color(0xFFFDE047), size: 22),
                  SizedBox(width: 8),
                  Text('الطابور التتابعي لـ WhatsApp',
                      style: TextStyle(color: Color(0xFFFDE047), fontSize: 15)),
                ],
              ),
              content: Text(
                  'تم توجيه رسالة للرقم: ($phone).\n\nالتقدم: (${i + 1} من ${phones.length})\n\nاضغط "التالي" لفتح محادثة الأستاذ الموالي.',
                  style: const TextStyle(
                      color: Colors.white, fontSize: 13, height: 1.5)),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: const Text('إيقاف',
                        style: TextStyle(color: Colors.red))),
                ElevatedButton.icon(
                  onPressed: () => Navigator.pop(ctx, true),
                  icon: const Icon(Icons.navigate_next,
                      size: 18, color: Colors.white),
                  label: const Text('التالي',
                      style: TextStyle(
                          color: Colors.white, fontWeight: FontWeight.bold)),
                  style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF15803D)),
                ),
              ],
            ),
          ),
        );
        if (continueBatch != true) break;
      } else {
        if (mounted)
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
              content: Text('✅ تم الانتهاء من الإرسال لجميع الأساتذة بنجاح!')));
      }
    }
  }

  // 🟢 دالة إشعار الأستاذ برغبة ولي أمر التلميذ في التواصل
  void _showParentVisitNotificationWizard(BuildContext context) {
    final TextEditingController searchPopupController = TextEditingController();
    List<dynamic> localSearchList = List.from(globalStudentsData);
    Map<String, dynamic>? selectedStudent;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          return Directionality(
            textDirection: TextDirection.rtl,
            child: AlertDialog(
              backgroundColor: const Color(0xFF1F2937),
              title: const Row(
                children: [
                  Icon(Icons.person_search, color: Color(0xFFFDE047), size: 22),
                  SizedBox(width: 8),
                  Text('إشعار أستاذ بحضور ولي الأمر',
                      style: TextStyle(
                          color: Color(0xFFFDE047),
                          fontSize: 14,
                          fontWeight: FontWeight.bold)),
                ],
              ),
              content: SizedBox(
                width: 450,
                height: 400,
                child: Column(
                  children: [
                    const Text('ابحث عن التلميذ لإرسال إشعار لأساتذته:',
                        style: TextStyle(color: Colors.white, fontSize: 12)),
                    const SizedBox(height: 8),
                    TextField(
                      controller: searchPopupController,
                      style: const TextStyle(color: Colors.white, fontSize: 12),
                      decoration: InputDecoration(
                        hintText: 'ابحث باسم التلميذ أو القسم...',
                        hintStyle: const TextStyle(color: Colors.grey),
                        prefixIcon:
                            const Icon(Icons.search, color: Color(0xFF38BDF8)),
                        filled: true,
                        fillColor: const Color(0xFF111827),
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8)),
                        isDense: true,
                      ),
                      onChanged: (val) {
                        setDialogState(() {
                          String q = val.toLowerCase();
                          localSearchList = globalStudentsData.where((s) {
                            String name =
                                (s['name'] ?? '').toString().toLowerCase();
                            String cls =
                                (s['class'] ?? '').toString().toLowerCase();
                            return name.contains(q) || cls.contains(q);
                          }).toList();
                        });
                      },
                    ),
                    const SizedBox(height: 8),
                    Expanded(
                      child: ListView.builder(
                        itemCount: localSearchList.length,
                        itemBuilder: (c, i) {
                          var student = localSearchList[i];
                          bool isSelected = selectedStudent != null &&
                              selectedStudent!['code'] == student['code'];
                          return Card(
                            color: isSelected
                                ? const Color(0xFF15803D)
                                : const Color(0xFF374151),
                            child: ListTile(
                              title: Text(student['name'] ?? '',
                                  style: const TextStyle(
                                      color: Colors.white, fontSize: 12)),
                              subtitle: Text(student['class'] ?? '',
                                  style: const TextStyle(
                                      color: Color(0xFF38BDF8), fontSize: 10)),
                              onTap: () => setDialogState(
                                  () => selectedStudent = student),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('إلغاء',
                        style: TextStyle(color: Colors.grey))),
                ElevatedButton(
                  onPressed: selectedStudent == null
                      ? null
                      : () {
                          Navigator.pop(ctx);
                          _showParentVisitTeachersDialog(
                              context, selectedStudent!);
                        },
                  style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF15803D)),
                  child: const Text('التالي (اختيار الأستاذ)',
                      style: TextStyle(color: Colors.white)),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  void _showParentVisitTeachersDialog(
      BuildContext context, Map<String, dynamic> student) {
    String studentClass = (student['class'] ?? '').toString().trim();
    List<String> classTeachers = [];

    for (var row in globalTimetableRows) {
      String cls =
          (row['class'] ?? row['Students Sets'] ?? '').toString().trim();
      if (cls == studentClass) {
        String teacher =
            (row['teacher'] ?? row['Teachers'] ?? '').toString().trim();
        if (teacher.isNotEmpty && !classTeachers.contains(teacher)) {
          classTeachers.add(teacher);
        }
      }
    }

    List<dynamic> classTeachersData = _allTeachersData
        .where((t) => classTeachers.contains(t['name']))
        .toList();
    List<String> selectedTeacherPhones = classTeachersData
        .where((t) =>
            t['phone'] != 'غير متوفر' && t['phone'].toString().isNotEmpty)
        .map((t) => t['phone'].toString())
        .toList();

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          return Directionality(
            textDirection: TextDirection.rtl,
            child: AlertDialog(
              backgroundColor: const Color(0xFF1F2937),
              title: const Text('👨‍🏫 إشعار الأستاذ بحضور ولي الأمر',
                  style: TextStyle(color: Color(0xFFFDE047), fontSize: 14)),
              content: SizedBox(
                width: 450,
                height: 400,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('التلميذ: ${student['name']} (${student['class']})',
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                            fontWeight: FontWeight.bold)),
                    const SizedBox(height: 10),
                    const Text('اختر الأساتذة المعنيين بالإشعار:',
                        style:
                            TextStyle(color: Color(0xFF38BDF8), fontSize: 12)),
                    const SizedBox(height: 8),
                    Expanded(
                      child: classTeachersData.isEmpty
                          ? const Center(
                              child: Text(
                                  'لم يتم العثور على أساتذة لهذا القسم.',
                                  style: TextStyle(color: Colors.grey)))
                          : ListView.builder(
                              itemCount: classTeachersData.length,
                              itemBuilder: (c, i) {
                                var t = classTeachersData[i];
                                bool hasPhone = t['phone'] != 'غير متوفر' &&
                                    t['phone'].toString().isNotEmpty;
                                bool isChecked =
                                    selectedTeacherPhones.contains(t['phone']);

                                return CheckboxListTile(
                                  title: Text(t['name'],
                                      style: const TextStyle(
                                          color: Colors.white, fontSize: 12)),
                                  subtitle: Text(
                                      '${t['subject']} | ${hasPhone ? '📱 متوفر' : '❌ بدون هاتف'}',
                                      style: TextStyle(
                                          color: hasPhone
                                              ? const Color(0xFF34D399)
                                              : Colors.red,
                                          fontSize: 10)),
                                  value: isChecked,
                                  activeColor: const Color(0xFF0284C7),
                                  onChanged: hasPhone
                                      ? (bool? val) {
                                          setDialogState(() {
                                            if (val == true) {
                                              selectedTeacherPhones
                                                  .add(t['phone']);
                                            } else {
                                              selectedTeacherPhones
                                                  .remove(t['phone']);
                                            }
                                          });
                                        }
                                      : null,
                                );
                              },
                            ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child:
                      const Text('إغلاق', style: TextStyle(color: Colors.grey)),
                ),
                ElevatedButton.icon(
                  onPressed: selectedTeacherPhones.isEmpty
                      ? null
                      : () async {
                          Navigator.pop(ctx);
                          String msg =
                              'السلام عليكم الأستاذ(ة) المحترم(ة)، نود إخباركم أن ولي أمر التلميذ(ة): ${student['name']} (${student['class']}) حاضر حالياً بالإدارة ويرغب في التواصل معكم. شكراً لتعاونكم.';
                          await _sendBulkTeacherSmsWithArchive(
                            selectedTeacherPhones,
                            msg,
                            category: 'ملف تواصل الاولياء و الاساتذة',
                          );
                        },
                  icon: const Icon(Icons.sms, size: 14, color: Colors.white),
                  label: Text('SMS (${selectedTeacherPhones.length})',
                      style:
                          const TextStyle(color: Colors.white, fontSize: 11)),
                  style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF0284C7)),
                ),
                ElevatedButton.icon(
                  onPressed: selectedTeacherPhones.isEmpty
                      ? null
                      : () async {
                          Navigator.pop(ctx);
                          String msg =
                              'السلام عليكم الأستاذ(ة) المحترم(ة)، نود إخباركم أن ولي أمر التلميذ(ة): ${student['name']} (${student['class']}) حاضر حالياً بالإدارة ويرغب في التواصل معكم. شكراً لتعاونكم.';
                          _startBatchTeacherWhatsAppSendingWithCustomMessage(
                            selectedTeacherPhones,
                            msg,
                            category: 'ملف تواصل الاولياء و الاساتذة',
                          );
                        },
                  icon: const Icon(Icons.chat, size: 14, color: Colors.white),
                  label: Text('واتساب (${selectedTeacherPhones.length})',
                      style:
                          const TextStyle(color: Colors.white, fontSize: 11)),
                  style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF25D366)),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  void _showWhatsAppTemplates(
      BuildContext context, String phone, String name, String code) {
    if (phone == 'غير متوفر' || phone.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('⚠️ رقم هاتف الأستاذ غير متوفر!')));
      return;
    }

    final List<String> validPhones = [phone];
    // 🟢 تعريف Controller هنا يمنع مسح الكلمات المكتوبة
    final TextEditingController freeMsgController = TextEditingController();

    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF1F2937),
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (BuildContext context) {
        return Directionality(
          textDirection: TextDirection.rtl,
          child: Padding(
            padding: const EdgeInsets.all(16.0),
            child: SizedBox(
              height: MediaQuery.of(context).size.height * 0.85,
              child: ListView(
                children: [
                  const Text('💬 إشعارات الأساتذة الفردية:',
                      style: TextStyle(
                          color: Color(0xFFFDE047),
                          fontWeight: FontWeight.bold,
                          fontSize: 15)),
                  const SizedBox(height: 10),
                  const Padding(
                      padding: EdgeInsets.symmetric(vertical: 6.0),
                      child: Text('✍️ رسالة حرة مخصصة للأستاذ:',
                          style: TextStyle(
                              color: Color(0xFFFDE047),
                              fontSize: 13,
                              fontWeight: FontWeight.bold))),
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFF374151),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Column(
                      children: [
                        TextField(
                          controller: freeMsgController,
                          maxLines: 2,
                          style: const TextStyle(
                              color: Colors.white, fontSize: 12),
                          decoration: InputDecoration(
                            hintText: 'اكتب رسالتك الحرة هنا...',
                            hintStyle: const TextStyle(
                                color: Colors.grey, fontSize: 11),
                            filled: true,
                            fillColor: const Color(0xFF111827),
                            border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(6)),
                            isDense: true,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            ElevatedButton.icon(
                              onPressed: () {
                                String text = freeMsgController.text.trim();
                                if (text.isEmpty) return;
                                Navigator.pop(context);
                                String fullFormattedMessage =
                                    "الحراسة العامة للخارجية\n\n$text\n\n$_schoolName${_regionInfo.isNotEmpty ? ' - $_regionInfo' : ''}";
                                _sendSmsMessage(phone, fullFormattedMessage,
                                    code: code);
                              },
                              icon: const Icon(Icons.sms,
                                  size: 12, color: Colors.white),
                              label: const Text('SMS',
                                  style: TextStyle(
                                      color: Colors.white, fontSize: 9)),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF0284C7),
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 2),
                                minimumSize: const Size(0, 24),
                              ),
                            ),
                            const SizedBox(width: 6),
                            ElevatedButton.icon(
                              onPressed: () {
                                String text = freeMsgController.text.trim();
                                if (text.isEmpty) return;
                                Navigator.pop(context);
                                String fullFormattedMessage =
                                    "الحراسة العامة للخارجية\n\n$text\n\n$_schoolName${_regionInfo.isNotEmpty ? ' - $_regionInfo' : ''}";
                                _sendTeacherWhatsApp(
                                    phone,
                                    name,
                                    code,
                                    'رسائل حرة وإشعارات عامة',
                                    fullFormattedMessage);
                              },
                              icon: const Icon(Icons.chat,
                                  size: 12, color: Colors.white),
                              label: const Text('واتساب',
                                  style: TextStyle(
                                      color: Colors.white, fontSize: 9)),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF25D366),
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 2),
                                minimumSize: const Size(0, 24),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const Divider(color: Color(0xFF374151)),
                  const Padding(
                      padding: EdgeInsets.symmetric(vertical: 6.0),
                      child: Text('📈 منظومة مسار:',
                          style: TextStyle(
                              color: Color(0xFF60A5FA),
                              fontSize: 13,
                              fontWeight: FontWeight.bold))),
                  _buildTeacherWhatsAppOption(
                      context,
                      phone,
                      name,
                      code,
                      'ملف متابعة مسك نقط الفروض',
                      'تذكير مسك النقط',
                      'السلام عليكم الأستاذ(ة) المحترم(ة)، نذكركم بضرورة مسك نقط المراقبة المستمرة في منظومة مسار قبل الآجال المحددة. شكراً لتعاونكم.'),
                  const Divider(color: Color(0xFF374151)),
                  const Padding(
                      padding: EdgeInsets.symmetric(vertical: 6.0),
                      child: Text('📑 التقارير التربوية:',
                          style: TextStyle(
                              color: Color(0xFFF87171),
                              fontSize: 13,
                              fontWeight: FontWeight.bold))),
                  _buildTeacherWhatsAppOption(
                      context,
                      phone,
                      name,
                      code,
                      'التقارير',
                      'تقرير الصفر (0)',
                      'السلام عليكم الأستاذ(ة) المحترم(ة)، المرجو موافاتنا بتقرير مفصل حول النقطة صفر (0) الممنوحة، وذلك لإرفاقها بالملف الإداري. تقبلوا تحياتنا.'),
                  _buildTeacherWhatsAppOption(
                      context,
                      phone,
                      name,
                      code,
                      'التقارير',
                      'تقرير الغش',
                      'السلام عليكم الأستاذ(ة) المحترم(ة)، المرجو إيداع تقرير حالة الغش التي تم ضبطها بالإدارة لاتخاذ الاجراءات المناسبة.'),
                  const Divider(color: Color(0xFF374151)),
                  const Padding(
                      padding: EdgeInsets.symmetric(vertical: 6.0),
                      child: Text('🗓️ الاجتماعات والمجالس:',
                          style: TextStyle(
                              color: Color(0xFF34D399),
                              fontSize: 13,
                              fontWeight: FontWeight.bold))),
                  ListTile(
                    title: const Text('🗓️ استدعاء اجتماع (اختيار التاريخ)',
                        style: TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.bold)),
                    subtitle: const Text('انقر لاختيار التاريخ وإرسال الإشعار',
                        style: TextStyle(color: Colors.white70, fontSize: 10)),
                    trailing: const Icon(Icons.calendar_month,
                        color: Color(0xFF34D399)),
                    onTap: () {
                      Navigator.pop(context);
                      _handleMeetingAction(validPhones);
                    },
                  ),
                  const Divider(color: Color(0xFF374151)),
                  const Padding(
                      padding: EdgeInsets.symmetric(vertical: 6.0),
                      child: Text('🏢 التوجيه لمكتب الإدارة:',
                          style: TextStyle(
                              color: Color(0xFFFBBF24),
                              fontSize: 13,
                              fontWeight: FontWeight.bold))),
                  ListTile(
                    title: const Text('🏢 التوجيه لمكتب المسؤول',
                        style: TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.bold)),
                    subtitle: const Text(
                        'اختيار المسؤول (الناظر / المدير / الكاتب العام)',
                        style: TextStyle(color: Colors.white70, fontSize: 10)),
                    trailing:
                        const Icon(Icons.business, color: Color(0xFFFBBF24)),
                    onTap: () {
                      Navigator.pop(context);
                      _showManagementOfficeDialog(context, '',
                          (msg, isWhatsApp) {
                        if (isWhatsApp) {
                          _startBatchTeacherWhatsAppSendingWithCustomMessage(
                              validPhones, msg);
                        } else {
                          _sendBulkTeacherSmsWithArchive(
                            validPhones,
                            msg,
                            category: 'رسائل حرة وإشعارات عامة',
                          );
                        }
                      });
                    },
                  ),
                  const Divider(color: Color(0xFF374151)),
                  const Padding(
                      padding: EdgeInsets.symmetric(vertical: 6.0),
                      child: Text('⏰ الحراسة والتنسيق:',
                          style: TextStyle(
                              color: Color(0xFF38BDF8),
                              fontSize: 13,
                              fontWeight: FontWeight.bold))),
                  _buildTeacherBulkProxyOption(
                      context,
                      validPhones,
                      'الالتحاق بالحراسة العامة',
                      'حضرة الأستاذ(ة) المحترم(ة), المرجو الالتحاق بمكتب الحراسة العامة خلال أوقات الاستراحة. بارك الله في جهودكم.'),
                  const SizedBox(height: 20),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildTeacherWhatsAppOption(
      BuildContext context,
      String phone,
      String name,
      String code,
      String category,
      String title,
      String messageContent) {
    String fullFormattedMessage =
        "الحراسة العامة للخارجية\n\n$messageContent\n\n$_schoolName${_regionInfo.isNotEmpty ? ' - $_regionInfo' : ''}";

    return Card(
      color: const Color(0xFF374151),
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: Padding(
        padding: const EdgeInsets.all(8.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title,
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.bold)),
            const SizedBox(height: 3),
            Text(messageContent,
                style: const TextStyle(color: Colors.white70, fontSize: 10),
                maxLines: 2,
                overflow: TextOverflow.ellipsis),
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                ElevatedButton.icon(
                  onPressed: () {
                    Navigator.pop(context);
                    _sendSmsMessage(phone, fullFormattedMessage,
                        code: code, category: category);
                  },
                  icon: const Icon(Icons.sms, size: 12, color: Colors.white),
                  label: const Text('SMS',
                      style: TextStyle(color: Colors.white, fontSize: 9)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF0284C7),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    minimumSize: const Size(0, 24),
                  ),
                ),
                const SizedBox(width: 6),
                ElevatedButton.icon(
                  onPressed: () {
                    Navigator.pop(context);
                    _sendTeacherWhatsApp(
                        phone, name, code, category, fullFormattedMessage);
                  },
                  icon: const Icon(Icons.chat, size: 12, color: Colors.white),
                  label: const Text('واتساب',
                      style: TextStyle(color: Colors.white, fontSize: 9)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF25D366),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    minimumSize: const Size(0, 24),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Map<String, dynamic> _getTeacherLog(String code) {
    if (!_teacherLogs.containsKey(code)) {
      _teacherLogs[code] = {
        'calls_count': 0,
        'notifications_count': 0,
        'last_notification': 'لم يتم تسجيل إشعار بعد',
        'communication_type': 'لم يتم التواصل',
        'archive_category': 'رسائل حرة وإشعارات عامة',
        'responded': 'لا',
        'followed_up': 'لا',
        'author': '',
        'history': [],
      };
    }
    return Map<String, dynamic>.from(_teacherLogs[code]);
  }

  Map<String, dynamic> _getTeacherArchiveLogRef(String code) {
    if (!_teacherLogs.containsKey(code)) {
      _teacherLogs[code] = {
        'calls_count': 0,
        'notifications_count': 0,
        'last_notification': 'لم يتم تسجيل إشعار بعد',
        'communication_type': 'لم يتم التواصل',
        'archive_category': 'رسائل حرة وإشعارات عامة',
        'responded': 'لا',
        'followed_up': 'لا',
        'author': '',
        'history': [],
      };
    }
    return _teacherLogs[code]!;
  }

  Map<String, dynamic>? _findTeacherByPhone(String phone) {
    String cleanTarget = phone.replaceAll(RegExp(r'\D'), '');
    if (cleanTarget.length > 9) {
      cleanTarget = cleanTarget.substring(cleanTarget.length - 9);
    }
    if (cleanTarget.isEmpty) return null;

    for (var t in _allTeachersData) {
      String tPhone = (t['phone'] ?? t['رقم الهاتف'] ?? '')
          .toString()
          .replaceAll(RegExp(r'\D'), '');
      if (tPhone.length > 9) {
        tPhone = tPhone.substring(tPhone.length - 9);
      }
      if (tPhone.isNotEmpty && tPhone == cleanTarget) {
        return Map<String, dynamic>.from(t);
      }
    }
    return null;
  }

  Map<String, dynamic> _mergeTeacherLogs(
      Map<String, dynamic> localLogs, Map<String, dynamic> cloudLogs) {
    Map<String, dynamic> merged = {};

    void ingest(Map<String, dynamic> source) {
      source.forEach((code, rawEntry) {
        if (rawEntry is! Map) return;
        final entry = Map<String, dynamic>.from(rawEntry);
        final rawHist = List<dynamic>.from(entry['history'] ?? []);

        if (!merged.containsKey(code)) {
          final cleanHist = <dynamic>[];
          final seen = <String>{};
          for (final rh in rawHist) {
            if (rh is! Map) continue;
            final h = Map<String, dynamic>.from(rh);
            final dt = (h['date'] ?? '').toString().trim();
            if (dt == 'سجل مسترجع') continue;
            final details = (h['details'] ?? '').toString().trim();
            final cat = (h['category'] ?? '').toString().trim();
            final dayOnly = dt.length >= 10 ? dt.substring(0, 10) : dt;
            final dedupKey = '$dayOnly|$details|$cat';
            if (seen.add(dedupKey)) cleanHist.add(h);
          }
          entry['history'] = cleanHist;
          entry['notifications_count'] = cleanHist.length;
          merged[code] = entry;
          return;
        }

        final existing = Map<String, dynamic>.from(merged[code] as Map);
        final eHist = List<dynamic>.from(existing['history'] ?? []);
        for (final rh in rawHist) {
          if (rh is! Map) continue;
          final h = Map<String, dynamic>.from(rh);
          final dt = (h['date'] ?? '').toString().trim();
          if (dt == 'سجل مسترجع') continue;
          final dayOnly = dt.length >= 10 ? dt.substring(0, 10) : dt;
          final details = (h['details'] ?? '').toString().trim();
          final idx = eHist.indexWhere((c) {
            if (c is! Map) return false;
            final cdt = (c['date'] ?? '').toString().trim();
            final cDay = cdt.length >= 10 ? cdt.substring(0, 10) : cdt;
            return cDay == dayOnly &&
                (c['details'] ?? '').toString().trim() == details;
          });
          if (idx == -1) {
            eHist.add(h);
          } else {
            final cur = Map<String, dynamic>.from(eHist[idx] as Map);
            if ((cur['reply_details'] ?? '').toString().isEmpty &&
                (h['reply_details'] ?? '').toString().isNotEmpty) {
              cur['reply_details'] = h['reply_details'];
            }
            if ((cur['sent_at'] ?? '').toString().isEmpty &&
                (h['sent_at'] ?? '').toString().isNotEmpty) {
              cur['sent_at'] = h['sent_at'];
            }
            eHist[idx] = cur;
          }
        }

        existing['history'] = eHist;
        existing['notifications_count'] = eHist.length;
        final eCalls = (existing['calls_count'] as num?)?.toInt() ?? 0;
        final nCalls = (entry['calls_count'] as num?)?.toInt() ?? 0;
        existing['calls_count'] = eCalls > nCalls ? eCalls : nCalls;
        if (existing['responded'] != 'نعم' && entry['responded'] == 'نعم')
          existing['responded'] = 'نعم';
        if (existing['followed_up'] != 'نعم' && entry['followed_up'] == 'نعم')
          existing['followed_up'] = 'نعم';
        String firstAuth = (existing['first_author'] ??
                entry['first_author'] ??
                existing['author'] ??
                entry['author'] ??
                '')
            .toString()
            .trim();
        if (firstAuth.isNotEmpty) {
          existing['first_author'] = firstAuth;
          existing['author'] = firstAuth;
        }
        if ((existing['reply_details'] ?? '').toString().isEmpty &&
            (entry['reply_details'] ?? '').toString().isNotEmpty) {
          existing['reply_details'] = entry['reply_details'];
        }
        merged[code] = existing;
      });
    }

    ingest(cloudLogs);
    ingest(localLogs);
    return merged;
  }

  Future<String> _resolveActivationName(
      SharedPreferences prefs, String schoolCode) async {
    String name = (prefs.getString('admin_name') ??
            prefs.getString('supervisor_name') ??
            prefs.getString('user_name') ??
            prefs.getString('saved_admin_name') ??
            '')
        .trim();
    if (name.isNotEmpty && name != 'الإدارة') return name;

    String adminPhone = (prefs.getString('admin_phone') ??
            prefs.getString('saved_admin_phone') ??
            '')
        .trim();
    try {
      var devicesSnap = await FirebaseFirestore.instance
          .collection('schools')
          .doc(schoolCode)
          .collection('devices')
          .orderBy('activated_at', descending: false)
          .get();
      for (var d in devicesSnap.docs) {
        var dData = d.data();
        String dPhone =
            (dData['phone'] ?? dData['admin_phone'] ?? '').toString().trim();
        String dName =
            (dData['name'] ?? dData['admin_name'] ?? dData['owner_name'] ?? '')
                .toString()
                .trim();
        if (dName.isNotEmpty && (dPhone == adminPhone || name.isEmpty)) {
          name = dName;
        }
      }
      if (name.isNotEmpty && name != 'الإدارة') {
        await prefs.setString('admin_name', name);
        return name;
      }
    } catch (_) {}
    return 'الإدارة';
  }

  dynamic _loadTeacherLogsFromLocalAndCloud() async {
    final prefs = await SharedPreferences.getInstance();
    String schoolCode = (prefs.getString('school_code') ?? 'XYZ').trim();
    String adminPhone = (prefs.getString('admin_phone') ?? 'ADMIN').trim();
    String storageKey = '${schoolCode}_$adminPhone';
    final schoolRef =
        FirebaseFirestore.instance.collection('schools').doc(schoolCode);

    Map<String, dynamic> combined = Map<String, dynamic>.from(_teacherLogs);

    // 1. استرجاع جميع النسخ المحلية المخزنة في الهاتف
    for (final key in prefs.getKeys()) {
      if (key.contains('teacher_logs')) {
        try {
          final raw = prefs.getString(key);
          if (raw != null && raw.isNotEmpty) {
            combined = _mergeTeacherLogs(
                combined, Map<String, dynamic>.from(jsonDecode(raw) as Map));
          }
        } catch (_) {}
      }
    }

    // 2. استرجاع السجلات السحابية بالتوازي وبمهلة قصيرة حتى لا تتجمد الواجهة
    try {
      final snaps = await Future.wait<dynamic>([
        schoolRef.collection('teacher_archive').get(),
        schoolRef.collection('archive').doc('logs').get(),
        schoolRef.get(),
      ]).timeout(const Duration(seconds: 4));

      final partSnap = snaps[0] as QuerySnapshot;
      final Map<String, dynamic> partMap = {};
      for (var d in partSnap.docs) {
        partMap[d.id] = d.data();
      }
      combined = _mergeTeacherLogs(combined, partMap);

      final archDoc = snaps[1] as DocumentSnapshot;
      if (archDoc.exists && (archDoc.data() as Map?)?['teacher_logs'] != null) {
        combined = _mergeTeacherLogs(
            combined,
            Map<String, dynamic>.from(
                (archDoc.data() as Map)['teacher_logs'] as Map));
      }

      final rootDoc = snaps[2] as DocumentSnapshot;
      if (rootDoc.exists && (rootDoc.data() as Map?)?['teacher_logs'] != null) {
        combined = _mergeTeacherLogs(
            combined,
            Map<String, dynamic>.from(
                (rootDoc.data() as Map)['teacher_logs'] as Map));
      }
    } catch (_) {}

    // 4. تنظيف وإزالة التكرار وأي سجلات مسترجعة وهمية قديمة من السجل التفصيلي
    final List<dynamic> codesList = combined.keys.toList();
    for (var rawCode in codesList) {
      String code = rawCode.toString();
      var log = Map<String, dynamic>.from(combined[code] as Map);
      List<dynamic> hist = List<dynamic>.from(log['history'] ?? []);
      final seenKeys = <String>{};
      final deduped = <dynamic>[];
      for (final rawItem in hist) {
        if (rawItem is! Map) continue;
        final item = Map<String, dynamic>.from(rawItem);
        final dt = (item['date'] ?? '').toString().trim();
        if (dt == 'سجل مسترجع') continue;
        final details = (item['details'] ?? '').toString().trim();
        final auth = (item['author'] ?? '').toString().trim();
        final dayOnly = dt.length >= 10 ? dt.substring(0, 10) : dt;
        final key = '$dayOnly|$details|$auth';
        if (seenKeys.add(key)) deduped.add(item);
      }
      log['history'] = deduped;
      log['notifications_count'] = deduped.length;
      combined[code] = log;
    }

    if (mounted) {
      setState(() {
        _teacherLogs = combined;
      });
    }
    await prefs.setString(
        'saved_teacher_logs_$storageKey', jsonEncode(_teacherLogs));
    await prefs.setString(
        'backup_teacher_logs_$schoolCode', jsonEncode(_teacherLogs));
    if (_teacherLogs.isNotEmpty) {
      await _syncTeacherLogsToCloudAndMemory();
    }
  }

  dynamic _syncTeacherLogsToCloudAndMemory() async {
    final prefs = await SharedPreferences.getInstance();
    String schoolCode = (prefs.getString('school_code') ?? 'XYZ').trim();
    String adminPhone = (prefs.getString('admin_phone') ?? 'ADMIN').trim();
    String storageKey = '${schoolCode}_$adminPhone';

    await prefs.setString(
        'saved_teacher_logs_$storageKey', jsonEncode(_teacherLogs));
    await prefs.setString(
        'backup_teacher_logs_$schoolCode', jsonEncode(_teacherLogs));

    if (schoolCode.isEmpty || _teacherLogs.isEmpty) return null;
    final schoolRef =
        FirebaseFirestore.instance.collection('schools').doc(schoolCode);
    final List<dynamic> entries = _teacherLogs.entries.toList();
    for (int i = 0; i < entries.length; i += 400) {
      final batch = FirebaseFirestore.instance.batch();
      final end = (i + 400 > entries.length) ? entries.length : i + 400;
      for (int j = i; j < end; j++) {
        final e = entries[j];
        final cleanData = Map<String, dynamic>.from(e.value as Map);
        cleanData.remove('updated_at');
        Map<String, dynamic> payload = {
          ...cleanData,
          'teacher_code': e.key.toString(),
          'updated_at': FieldValue.serverTimestamp(),
        };
        batch.set(
          schoolRef.collection('teacher_archive').doc(e.key.toString()),
          payload,
          SetOptions(merge: true),
        );
      }
      try {
        await batch.commit();
      } catch (_) {}
    }
    return null;
  }

  dynamic _recordTeacherNotificationInArchive({
    String? teacherCode,
    String? phone,
    required String messageContent,
    required String category,
    required String communicationType,
  }) async {
    String resolvedCode = (teacherCode ?? '').trim();
    Map<String, dynamic>? foundTeacher;
    if (phone != null && phone.isNotEmpty) {
      foundTeacher = _findTeacherByPhone(phone);
      if (resolvedCode.isEmpty && foundTeacher != null) {
        resolvedCode = (foundTeacher['code'] ?? '').toString().trim();
      }
    }
    if (resolvedCode.isEmpty && phone != null && phone.trim().isNotEmpty) {
      String digits = phone.replaceAll(RegExp(r'\D'), '');
      resolvedCode = digits.isNotEmpty ? 'PHONE_$digits' : 'GENERAL_TEACHER';
    }
    if (resolvedCode.isEmpty) resolvedCode = 'GENERAL_TEACHER';

    var log = _getTeacherArchiveLogRef(resolvedCode);
    final now = DateTime.now();
    String currentDate = DateFormat('yyyy-MM-dd').format(now);
    String currentStamp = DateFormat('yyyy-MM-dd HH:mm').format(now);

    List<dynamic> history = List<dynamic>.from(log['history'] ?? []);
    final bool isDup = history.any((h) =>
        h is Map &&
        (h['date'] ?? '').toString().startsWith(currentDate) &&
        (h['details'] ?? '').toString().trim() == messageContent.trim() &&
        (h['communication_type'] ?? '') == communicationType);

    final prefs = await SharedPreferences.getInstance();
    String schoolCode = (prefs.getString('school_code') ?? 'XYZ').trim();
    String activationName = await _resolveActivationName(prefs, schoolCode);

    String existingFirst =
        (log['first_author'] ?? log['author'] ?? '').toString().trim();
    String firstAuthor =
        (existingFirst.isNotEmpty && existingFirst != 'الإدارة')
            ? existingFirst
            : activationName;

    if (!isDup) {
      Map<String, dynamic> entry = {
        'date': currentDate,
        'sent_at': currentStamp,
        'category': category,
        'details': messageContent,
        'communication_type': communicationType,
        'author': firstAuthor,
        'reply_details': '',
      };
      history.add(entry);
      log['history'] = history;
      log['notifications_count'] = history.length;
    }

    log['communication_type'] = communicationType;
    log['last_notification'] = messageContent;
    log['archive_category'] = category;
    log['first_author'] = firstAuthor;
    log['author'] = firstAuthor;

    if (mounted) setState(() {});
    await _syncTeacherLogsToCloudAndMemory();
    try {
      await ScalableSchoolCloudService.saveSingleTeacherArchive(
          schoolCode, resolvedCode, log);
      final tObj = foundTeacher ??
          _allTeachersData.firstWhere(
            (t) => t is Map && (t['code'] ?? '').toString() == resolvedCode,
            orElse: () => <String, dynamic>{},
          );
      await ShardedArchiveService.logArchiveEntry(
        portal: 'بوابة الأساتذة',
        type: 'teacher_notification',
        title: category,
        message: messageContent,
        recipientName: (tObj is Map ? (tObj['name'] ?? '') : '').toString(),
        recipientPhone: phone ?? '',
        className: (tObj is Map ? (tObj['classes'] ?? '') : '').toString(),
        massarCode: resolvedCode,
        channel: communicationType,
        extra: {
          'subject': (tObj is Map ? (tObj['subject'] ?? '') : '').toString(),
          'author': firstAuthor,
        },
      );
    } catch (_) {}
    return null;
  }

  Future<void> _sendBulkTeacherSmsWithArchive(
    List<String> phones,
    String messageContent, {
    required String category,
  }) async {
    if (phones.isEmpty) return;
    List<String> cleanPhones = [];

    for (var p in phones) {
      String clean = _cleanTeacherPhoneForCallOrSms(p);
      if (clean.isNotEmpty && !cleanPhones.contains(clean)) {
        cleanPhones.add(clean);
      }
    }

    if (cleanPhones.isEmpty) return;
    String separator = (!kIsWeb && Platform.isIOS) ? ',' : ';';
    await _launchTeacherSmsOrCopyFallback(
      cleanPhones.join(separator),
      messageContent,
      errorText: '❌ تعذر فتح تطبيق الرسائل الجماعية',
    );

    for (var p in phones) {
      if (p.trim().isNotEmpty && !p.contains('غير متوفر')) {
        unawaited(_recordTeacherNotificationInArchive(
          phone: p,
          messageContent: messageContent,
          category: category,
          communicationType: 'SMS جماعي 📱',
        ));
      }
    }
  }

  String _normTeacherName(String s) {
    return s
        .replaceAll(RegExp(r'[أإآ]'), 'ا')
        .replaceAll('ة', 'ه')
        .replaceAll('ى', 'ي')
        .replaceAll(RegExp(r'[\u064B-\u065F\u0670]'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim()
        .toLowerCase();
  }

  void _filterSearch(String query) {
    setState(() {
      _showingNoPhoneOnly = false;
      if (query.trim().isEmpty) {
        _searchResults = List.from(_allTeachersData);
      } else {
        final String normQ = _normTeacherName(query);
        final String digitsQ = query.replaceAll(RegExp(r'\D'), '');
        _searchResults = _allTeachersData.where((teacher) {
          final String name =
              _normTeacherName((teacher['name'] ?? '').toString());
          final String subject =
              _normTeacherName((teacher['subject'] ?? '').toString());
          final String classes = _normTeacherName(
              (teacher['classes'] ?? teacher['Students Sets'] ?? '')
                  .toString());
          final String phoneDigits =
              (teacher['phone'] ?? teacher['رقم الهاتف'] ?? '')
                  .toString()
                  .replaceAll(RegExp(r'\D'), '');
          final bool textMatch = name.contains(normQ) ||
              subject.contains(normQ) ||
              classes.contains(normQ);
          final bool phoneMatch =
              digitsQ.length >= 4 && phoneDigits.contains(digitsQ);
          return textMatch || phoneMatch;
        }).toList();
        if (digitsQ.length >= 6 && _searchResults.length == 1) {
          _selectedTeacherDetails =
              Map<String, dynamic>.from(_searchResults.first as Map);
        }
      }
    });
  }

  void _showTeachersBulkActionDialog(BuildContext dialogContext) {
    final List<String> validPhones = [];
    for (final code in _selectedTeacherCodes) {
      final teacher = _allTeachersData.firstWhere((t) => t['code'] == code,
          orElse: () => {});
      if (teacher.isNotEmpty &&
          teacher['phone'] != 'غير متوفر' &&
          teacher['phone'] != null) {
        validPhones.add(teacher['phone']);
      }
    }

    if (validPhones.isEmpty) {
      ScaffoldMessenger.of(dialogContext).showSnackBar(const SnackBar(
          content: Text('⚠️ لم يتم اختيار أي رقم هاتف صحيح للأساتذة!')));
      return;
    }

    showModalBottomSheet(
      context: dialogContext,
      backgroundColor: const Color(0xFF1F2937),
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (BuildContext context) {
        return Directionality(
          textDirection: TextDirection.rtl,
          child: Padding(
            padding: EdgeInsets.only(
              left: 16.0,
              right: 16.0,
              top: 16.0,
              bottom: MediaQuery.of(context).viewInsets.bottom + 16.0,
            ),
            child: SizedBox(
              height: MediaQuery.of(context).size.height * 0.85,
              child: ListView(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('💬 إجراء جماعي لـ (${validPhones.length}) أستاذ(ة)',
                          style: const TextStyle(
                              color: Color(0xFFFDE047),
                              fontWeight: FontWeight.bold,
                              fontSize: 14)),
                      IconButton(
                          icon: const Icon(Icons.close, color: Colors.grey),
                          onPressed: () => Navigator.pop(context)),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFF374151),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFF4B5563)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('✍️ كتابة رسالة موحدة مخصصة:',
                            style: TextStyle(
                                color: Color(0xFFFDE047),
                                fontSize: 12,
                                fontWeight: FontWeight.bold)),
                        const SizedBox(height: 8),
                        TextField(
                          controller: _bulkCustomMessageController,
                          maxLines: 3,
                          style: const TextStyle(
                              color: Colors.white, fontSize: 12),
                          decoration: InputDecoration(
                            filled: true,
                            fillColor: const Color(0xFF1F2937),
                            border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8)),
                            hintText: 'اكتب الرسالة هنا...',
                            hintStyle: const TextStyle(color: Colors.grey),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: ElevatedButton.icon(
                                onPressed: () {
                                  Navigator.pop(context);
                                  String msg =
                                      _bulkCustomMessageController.text.trim();
                                  _sendBulkTeacherSmsWithArchive(
                                    validPhones,
                                    msg,
                                    category: 'رسائل حرة وإشعارات عامة',
                                  );
                                },
                                icon: const Icon(Icons.sms,
                                    size: 14, color: Colors.white),
                                label: const Text('SMS جماعي',
                                    style: TextStyle(
                                        color: Colors.white, fontSize: 11)),
                                style: ElevatedButton.styleFrom(
                                    backgroundColor: const Color(0xFF0284C7)),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: ElevatedButton.icon(
                                onPressed: () {
                                  Navigator.pop(context);
                                  _startBatchTeacherWhatsAppSendingWithCustomMessage(
                                      validPhones,
                                      _bulkCustomMessageController.text);
                                },
                                icon: const Icon(Icons.chat,
                                    size: 14, color: Colors.white),
                                label: const Text('واتساب جماعي',
                                    style: TextStyle(
                                        color: Colors.white, fontSize: 11)),
                                style: ElevatedButton.styleFrom(
                                    backgroundColor: const Color(0xFF25D366)),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 15),
                  const Divider(color: Color(0xFF4B5563)),
                  const Text('📌 إشعارات جاهزة (جماعية):',
                      style: TextStyle(
                          color: Color(0xFF38BDF8),
                          fontSize: 12,
                          fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  const Padding(
                      padding: EdgeInsets.symmetric(vertical: 4.0),
                      child: Text('📈 منظومة مسار:',
                          style: TextStyle(
                              color: Color(0xFF60A5FA),
                              fontSize: 12,
                              fontWeight: FontWeight.bold))),
                  _buildTeacherBulkProxyOption(
                      context,
                      validPhones,
                      'تذكير مسك النقط',
                      'السلام عليكم الأستاذ(ة) المحترم(ة)، نذكركم بضرورة مسك نقط المراقبة المستمرة في منظومة مسار قبل الآجال المحددة. شكراً لتعاونكم.',
                      category: 'ملف متابعة مسك نقط الفروض'),
                  const Divider(color: Color(0xFF374151)),
                  const Padding(
                      padding: EdgeInsets.symmetric(vertical: 4.0),
                      child: Text('📑 التقارير التربوية:',
                          style: TextStyle(
                              color: Color(0xFFF87171),
                              fontSize: 12,
                              fontWeight: FontWeight.bold))),
                  _buildTeacherBulkProxyOption(
                      context,
                      validPhones,
                      'تقرير الصفر (0)',
                      'السلام عليكم الأستاذ(ة) المحترم(ة)، المرجو موافاتنا بتقرير مفصل حول النقطة صفر (0) الممنوحة، وذلك لإرفاقها بالملف الإداري. تقبلوا تحياتنا.',
                      category: 'التقارير'),
                  _buildTeacherBulkProxyOption(
                      context,
                      validPhones,
                      'تقرير الغش',
                      'السلام عليكم الأستاذ(ة) المحترم(ة)، المرجو إيداع تقرير حالة الغش التي تم ضبطها بالإدارة لاتخاذ الاجراءات المناسبة.',
                      category: 'التقارير'),
                  const Divider(color: Color(0xFF374151)),
                  const Padding(
                      padding: EdgeInsets.symmetric(vertical: 6.0),
                      child: Text('🗓️ الاجتماعات والمجالس:',
                          style: TextStyle(
                              color: Color(0xFF34D399),
                              fontSize: 13,
                              fontWeight: FontWeight.bold))),
                  ListTile(
                    title: const Text('🗓️ استدعاء اجتماع (اختيار التاريخ)',
                        style: TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.bold)),
                    subtitle: const Text('انقر لاختيار التاريخ وإرسال الإشعار',
                        style: TextStyle(color: Colors.white70, fontSize: 10)),
                    trailing: const Icon(Icons.calendar_month,
                        color: Color(0xFF34D399)),
                    onTap: () {
                      Navigator.pop(context);
                      _handleMeetingAction(validPhones);
                    },
                  ),
                  const Divider(color: Color(0xFF374151)),
                  const Padding(
                      padding: EdgeInsets.symmetric(vertical: 6.0),
                      child: Text('🏢 التوجيه لمكتب الإدارة:',
                          style: TextStyle(
                              color: Color(0xFFFBBF24),
                              fontSize: 13,
                              fontWeight: FontWeight.bold))),
                  ListTile(
                    title: const Text('🏢 التوجيه لمكتب المسؤول',
                        style: TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.bold)),
                    subtitle: const Text(
                        'اختيار المسؤول (الناظر / المدير / الكاتب العام)',
                        style: TextStyle(color: Colors.white70, fontSize: 10)),
                    trailing:
                        const Icon(Icons.business, color: Color(0xFFFBBF24)),
                    onTap: () {
                      Navigator.pop(context);
                      _showManagementOfficeDialog(context, '',
                          (msg, isWhatsApp) {
                        if (isWhatsApp) {
                          _startBatchTeacherWhatsAppSendingWithCustomMessage(
                              validPhones, msg);
                        } else {
                          _sendBulkTeacherSmsWithArchive(
                            validPhones,
                            msg,
                            category: 'رسائل حرة وإشعارات عامة',
                          );
                        }
                      });
                    },
                  ),
                  const Divider(color: Color(0xFF374151)),
                  const Padding(
                      padding: EdgeInsets.symmetric(vertical: 6.0),
                      child: Text('⏰ الحراسة والتنسيق:',
                          style: TextStyle(
                              color: Color(0xFF38BDF8),
                              fontSize: 13,
                              fontWeight: FontWeight.bold))),
                  _buildTeacherBulkProxyOption(
                      context,
                      validPhones,
                      'الالتحاق بالحراسة العامة',
                      'حضرة الأستاذ(ة) المحترم(ة)، المرجو الالتحاق بمكتب الحراسة العامة خلال أوقات الاستراحة. بارك الله في جهودكم.'),
                  const SizedBox(height: 20),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildTeacherBulkProxyOption(BuildContext context, List<String> phones,
      String title, String messageContent,
      {String category = 'رسائل حرة وإشعارات عامة'}) {
    String fullFormattedMessage =
        "الحراسة العامة للخارجية\n\n$messageContent\n\n$_schoolName${_regionInfo.isNotEmpty ? ' - $_regionInfo' : ''}";

    return Card(
      color: const Color(0xFF374151),
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: ListTile(
        title: Text(title,
            style: const TextStyle(
                color: Colors.white,
                fontSize: 12,
                fontWeight: FontWeight.bold)),
        subtitle: Text(messageContent,
            style: const TextStyle(color: Colors.white70, fontSize: 10),
            maxLines: 2,
            overflow: TextOverflow.ellipsis),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              icon: const Icon(Icons.chat, color: Color(0xFF25D366), size: 20),
              tooltip: 'واتساب',
              onPressed: () {
                Navigator.pop(context);
                _startBatchTeacherWhatsAppSendingWithCustomMessage(
                    phones, fullFormattedMessage,
                    category: category);
              },
            ),
            IconButton(
              icon: const Icon(Icons.sms, color: Color(0xFF38BDF8), size: 20),
              tooltip: 'SMS',
              onPressed: () {
                Navigator.pop(context);
                _sendBulkTeacherSmsWithArchive(phones, fullFormattedMessage,
                    category: category);
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openLegacyTeacherImportDialog() async {
    final prefs = await SharedPreferences.getInstance();
    String schoolCode = (prefs.getString('school_code') ??
            prefs.getString('saved_school_code') ??
            'XYZ')
        .trim();
    String adminPhone = (prefs.getString('admin_phone') ??
            prefs.getString('saved_admin_phone') ??
            prefs.getString('user_phone') ??
            prefs.getString('phone') ??
            'ADMIN')
        .trim();

    if (!mounted) return;
    await showLegacyMessagesImportDialog(
      context,
      schoolCode: schoolCode,
      adminPhone: adminPhone,
      defaultAuthor: _currentAdminName,
      currentStudentLogs: <String, dynamic>{},
      defaultMode: 'teacher',
      onImportCompleted: () async {
        await _loadTeacherLogsFromLocalAndCloud();
      },
    );
  }

  Future<void> _showArchiveReports(BuildContext context) async {
    // تحديث السجلات بمهلة قصيرة حتى لا يتجمد زر الأرشيف عند ضعف الشبكة
    try {
      await _loadTeacherLogsFromLocalAndCloud()
          .timeout(const Duration(seconds: 2));
    } catch (_) {}
    if (!context.mounted) return;
    showDialog(
      context: context,
      builder: (BuildContext context) {
        return Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            backgroundColor: const Color(0xFF1F2937),
            title: const Row(
              children: [
                Icon(Icons.folder_shared, color: Color(0xFFFDE047)),
                SizedBox(width: 8),
                Text('📁 الأرشيف الإداري لبوابة الأساتذة',
                    style: TextStyle(color: Colors.white, fontSize: 16)),
              ],
            ),
            content: SizedBox(
              width: double.maxFinite,
              height: 510,
              child: ListView(
                children: [
                  _buildTeacherArchiveCategoryTile(
                      context,
                      'ملف تتبع الحالات الانضباطية',
                      'إشعارات مراقبة سلوك التلاميذ وتقارير الانضباط'),
                  _buildTeacherArchiveCategoryTile(
                      context,
                      'ملف تواصل الاولياء و الاساتذة',
                      'إشعار حضور ولي الأمر وتجميع ملاحظات الأساتذة'),
                  _buildTeacherArchiveCategoryTile(context, 'ملف الحالة الصحية',
                      'الإشعارات السرية المتعلقة بالحالات الصحية والإعفاءات'),
                  _buildTeacherArchiveCategoryTile(
                      context,
                      'ملف التلاميذ الموجهين للادارة',
                      'إشعارات منع ولوج القسم بدون ورقة الدخول'),
                  _buildTeacherArchiveCategoryTile(
                      context,
                      'ملف متابعة مسك نقط الفروض',
                      'تذكيرات مسك نقط المراقبة المستمرة في مسار'),
                  _buildTeacherArchiveCategoryTile(context, 'التقارير',
                      'تقارير الصفر (0) وحالات الغش والتقارير التربوية'),
                  _buildTeacherArchiveCategoryTile(
                      context,
                      'رسائل حرة وإشعارات عامة',
                      'استدعاءات الاجتماعات، التوجيه لمكتب الإدارة، والرسائل الحرة'),
                  _buildTeacherArchiveCategoryTile(context, 'رسالة حرة',
                      'الرسائل الحرة والملاحظات المستوردة من SMS وواتساب'),
                  const Divider(color: Color(0xFF4B5563)),
                  _buildTeacherArchiveCategoryTile(
                      context,
                      'الملف الاحصائي الشامل',
                      'ملخص إحصائي عام لجميع الإشعارات والرسائل الحرة'),
                  const SizedBox(height: 8),
                  ElevatedButton.icon(
                    onPressed: () {
                      Navigator.pop(context);
                      _openLegacyTeacherImportDialog();
                    },
                    icon: const Icon(Icons.history_edu,
                        color: Colors.black, size: 18),
                    label: const Text(
                      '📥 استيراد ملاحظات الأساتذة القديمة (SMS وواتساب)',
                      style: TextStyle(
                          color: Colors.black,
                          fontSize: 11.5,
                          fontWeight: FontWeight.bold),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFFDE047),
                      padding: const EdgeInsets.symmetric(vertical: 10),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('إغلاق',
                    style: TextStyle(color: Color(0xFF38BDF8))),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildTeacherArchiveCategoryTile(
      BuildContext context, String categoryTitle, String subtitle) {
    return Card(
      color: const Color(0xFF374151),
      margin: const EdgeInsets.symmetric(vertical: 6),
      child: ListTile(
        title: Text(categoryTitle,
            style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
                fontSize: 13)),
        subtitle: Text(subtitle,
            style: const TextStyle(color: Colors.grey, fontSize: 11)),
        trailing: const Icon(Icons.arrow_forward_ios,
            size: 14, color: Color(0xFF38BDF8)),
        onTap: () {
          _showTeachersSpreadsheetTableDialog(context, categoryTitle);
        },
      ),
    );
  }

  void _showTeachersSpreadsheetTableDialog(
      BuildContext context, String categoryTitle) {
    TextEditingController tableSearchController = TextEditingController();

    showDialog(
      context: context,
      builder: (BuildContext context) {
        return StatefulBuilder(
          builder: (context, setStateDialog) {
            List<dynamic> allItems = [];

            String normalizeAr(String s) => s
                .replaceAll('أ', 'ا')
                .replaceAll('إ', 'ا')
                .replaceAll('آ', 'ا')
                .replaceAll('ة', 'ه')
                .replaceAll('ى', 'ي')
                .replaceAll(' ', '')
                .trim();

            bool matchesCategory(String savedCat, String targetTitle) {
              String normTarget = normalizeAr(targetTitle);
              if (normTarget.contains('الشامل')) return true;
              String normSaved = normalizeAr(savedCat);
              if (normSaved == normTarget) return true;
              if (normTarget.contains('الانضباط') &&
                  normSaved.contains('الانضباط')) return true;
              if (normTarget.contains('الاولياء') &&
                  (normSaved.contains('الاولياء') || normSaved.contains('ولي')))
                return true;
              if (normTarget.contains('الصحيه') && normSaved.contains('الصحيه'))
                return true;
              if (normTarget.contains('الموجهين') &&
                  normSaved.contains('الموجهين')) return true;
              if (normTarget.contains('نقط') &&
                  (normSaved.contains('نقط') || normSaved.contains('مسار')))
                return true;
              if (normTarget.contains('التقارير') &&
                  normSaved.contains('التقارير')) return true;
              if (normTarget.contains('حره') &&
                  (normSaved.contains('حره') ||
                      normSaved.contains('اجتماع') ||
                      normSaved.contains('الحراسه'))) return true;
              return false;
            }

            _teacherLogs.forEach((code, rawLog) {
              if (rawLog is! Map) return;
              Map<String, dynamic> log = Map<String, dynamic>.from(rawLog);
              var teacher = _allTeachersData.firstWhere(
                (t) => t['code'] == code,
                orElse: () {
                  if (code.startsWith('PHONE_')) {
                    var byPhone =
                        _findTeacherByPhone(code.replaceFirst('PHONE_', ''));
                    if (byPhone != null) return byPhone;
                  }
                  return {
                    'name': code,
                    'subject': 'غير محدد',
                    'classes': 'غير محدد'
                  };
                },
              );
              List<dynamic> history = List<dynamic>.from(log['history'] ?? []);

              if (history.isNotEmpty) {
                for (var item in history) {
                  if (item is! Map) continue;
                  String itemCat =
                      (item['category'] ?? log['archive_category'] ?? '')
                          .toString();
                  if (matchesCategory(itemCat, categoryTitle)) {
                    allItems.add({
                      'code': code,
                      'name': (teacher['name'] ?? code).toString(),
                      'subject': (teacher['subject'] ?? 'غير محدد').toString(),
                      'classes': (teacher['classes'] ?? 'غير محدد').toString(),
                      'log': rawLog,
                      'date': (item['date'] ?? '').toString(),
                      'category': itemCat.isEmpty ? categoryTitle : itemCat,
                      'details': (item['details'] ?? '').toString(),
                      'communication_type': (item['communication_type'] ??
                              log['communication_type'] ??
                              '')
                          .toString(),
                      'author': (log['first_author'] != null &&
                              log['first_author'].toString().trim().isNotEmpty)
                          ? log['first_author'].toString()
                          : (item['author'] ?? '').toString(),
                      'reply_details':
                          (item['reply_details'] ?? log['reply_details'] ?? '')
                              .toString(),
                      'is_history': true,
                      'history_item': item,
                    });
                  }
                }
              } else if ((log['notifications_count'] ?? 0) > 0 ||
                  (log['calls_count'] ?? 0) > 0) {
                String logCat = (log['archive_category'] ?? '').toString();
                if (matchesCategory(logCat, categoryTitle)) {
                  allItems.add({
                    'code': code,
                    'name': (teacher['name'] ?? code).toString(),
                    'subject': (teacher['subject'] ?? 'غير محدد').toString(),
                    'classes': (teacher['classes'] ?? 'غير محدد').toString(),
                    'log': rawLog,
                    'date': 'سابق',
                    'category': logCat.isEmpty ? categoryTitle : logCat,
                    'details':
                        (log['last_notification'] ?? 'بدون تفاصيل').toString(),
                    'communication_type':
                        (log['communication_type'] ?? '').toString(),
                    'author': (log['author'] ?? '').toString(),
                    'reply_details': (log['reply_details'] ?? '').toString(),
                    'is_history': false,
                  });
                }
              }
            });

            allItems.sort((a, b) {
              String dA = (a['date'] ?? '').toString();
              String dB = (b['date'] ?? '').toString();
              if (dA == 'سابق' && dB != 'سابق') return 1;
              if (dB == 'سابق' && dA != 'سابق') return -1;
              int cmpDate = dB.compareTo(dA);
              if (cmpDate != 0) return cmpDate;

              int cmpCat = (a['category'] ?? '')
                  .toString()
                  .compareTo((b['category'] ?? '').toString());
              if (cmpCat != 0) return cmpCat;

              int cmpTopic = (a['details'] ?? '')
                  .toString()
                  .compareTo((b['details'] ?? '').toString());
              if (cmpTopic != 0) return cmpTopic;

              return (a['name'] ?? '')
                  .toString()
                  .compareTo((b['name'] ?? '').toString());
            });

            String searchQuery =
                tableSearchController.text.trim().toLowerCase();
            List<dynamic> items = allItems.where((item) {
              if (searchQuery.isEmpty) return true;
              String name = (item['name'] ?? '').toString().toLowerCase();
              String subject = (item['subject'] ?? '').toString().toLowerCase();
              String classes = (item['classes'] ?? '').toString().toLowerCase();
              String cat = (item['category'] ?? '').toString().toLowerCase();
              String details = (item['details'] ?? '').toString().toLowerCase();
              String author = (item['author'] ?? '').toString().toLowerCase();
              return name.contains(searchQuery) ||
                  subject.contains(searchQuery) ||
                  classes.contains(searchQuery) ||
                  cat.contains(searchQuery) ||
                  details.contains(searchQuery) ||
                  author.contains(searchQuery);
            }).toList();

            return Directionality(
              textDirection: TextDirection.rtl,
              child: AlertDialog(
                backgroundColor: const Color(0xFF111827),
                title: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text('📊 $categoryTitle',
                          style: const TextStyle(
                              color: Color(0xFFFDE047),
                              fontSize: 16,
                              fontWeight: FontWeight.bold),
                          overflow: TextOverflow.ellipsis),
                    ),
                    InkWell(
                      onTap: items.isEmpty
                          ? null
                          : () =>
                              _exportTeachersArchiveToPDF(categoryTitle, items),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: items.isEmpty
                              ? Colors.grey
                              : const Color(0xFFDC2626),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Icon(Icons.picture_as_pdf,
                            size: 20, color: Colors.white),
                      ),
                    ),
                  ],
                ),
                content: SizedBox(
                  width: MediaQuery.of(context).size.width * 0.98,
                  height: MediaQuery.of(context).size.height * 0.8,
                  child: Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8.0),
                        child: TextField(
                          controller: tableSearchController,
                          style: const TextStyle(
                              color: Colors.white, fontSize: 12),
                          decoration: InputDecoration(
                            hintText:
                                '🔍 بحث ذكي (باسم الأستاذ، المادة، القسم، تفاصيل الإشعار، صاحب الإشعار)...',
                            hintStyle: const TextStyle(
                                color: Colors.grey, fontSize: 11),
                            filled: true,
                            fillColor: const Color(0xFF1F2937),
                            isDense: true,
                            prefixIcon: const Icon(Icons.search,
                                color: Color(0xFF38BDF8), size: 18),
                            border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide: BorderSide.none),
                          ),
                          onChanged: (val) {
                            setStateDialog(() {});
                          },
                        ),
                      ),
                      Expanded(
                        child: items.isEmpty
                            ? const Center(
                                child: Text(
                                    'لا توجد سجلات مطابقة في هذا الملف حالياً.',
                                    style: TextStyle(
                                        color: Colors.grey, fontSize: 14)))
                            : Container(
                                decoration: BoxDecoration(
                                  border: Border.all(
                                      color: const Color(0xFF374151)),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Scrollbar(
                                  thumbVisibility: true,
                                  child: SingleChildScrollView(
                                    scrollDirection: Axis.horizontal,
                                    child: SingleChildScrollView(
                                      scrollDirection: Axis.vertical,
                                      child: DataTable(
                                        headingRowColor:
                                            WidgetStateProperty.all(
                                                const Color(0xFF1F2937)),
                                        dataRowColor: WidgetStateProperty
                                            .resolveWith<Color?>(
                                                (Set<WidgetState> states) {
                                          if (states
                                              .contains(WidgetState.selected))
                                            return const Color(0xFF374151);
                                          return const Color(0xFF111827);
                                        }),
                                        border: TableBorder.all(
                                            color: const Color(0xFF374151),
                                            width: 1),
                                        columnSpacing: 15,
                                        columns: const [
                                          DataColumn(
                                              label: Text('اسم الأستاذ(ة)',
                                                  style: TextStyle(
                                                      color: Colors.white,
                                                      fontWeight:
                                                          FontWeight.bold))),
                                          DataColumn(
                                              label: Text('المادة',
                                                  style: TextStyle(
                                                      color: Colors.white,
                                                      fontWeight:
                                                          FontWeight.bold))),
                                          DataColumn(
                                              label: Text('نوع الإشعار',
                                                  style: TextStyle(
                                                      color: Colors.white,
                                                      fontWeight:
                                                          FontWeight.bold))),
                                          DataColumn(
                                              label: Text('تفاصيل الإشعار',
                                                  style: TextStyle(
                                                      color: Colors.white,
                                                      fontWeight:
                                                          FontWeight.bold))),
                                          DataColumn(
                                              label: Text('وسيلة التواصل',
                                                  style: TextStyle(
                                                      color: Colors.white,
                                                      fontWeight:
                                                          FontWeight.bold))),
                                          DataColumn(
                                              label: Text('تاريخ الإشعار',
                                                  style: TextStyle(
                                                      color: Colors.white,
                                                      fontWeight:
                                                          FontWeight.bold))),
                                          DataColumn(
                                              label: Text('صاحب الإشعار',
                                                  style: TextStyle(
                                                      color: Color(0xFFFDE047),
                                                      fontWeight:
                                                          FontWeight.bold))),
                                          DataColumn(
                                              label: Text('تم الرد',
                                                  style: TextStyle(
                                                      color: Colors.white,
                                                      fontWeight:
                                                          FontWeight.bold))),
                                          DataColumn(
                                              label: Text('تفاصيل الرد',
                                                  style: TextStyle(
                                                      color: Color(0xFF38BDF8),
                                                      fontWeight:
                                                          FontWeight.bold))),
                                          DataColumn(
                                              label: Text('مجموع الإشعارات',
                                                  style: TextStyle(
                                                      color: Colors.white,
                                                      fontWeight:
                                                          FontWeight.bold))),
                                        ],
                                        rows: items.map((e) {
                                          var log = e['log'];
                                          return DataRow(cells: [
                                            DataCell(Text(e['name'],
                                                style: const TextStyle(
                                                    color: Colors.white,
                                                    fontSize: 12,
                                                    fontWeight:
                                                        FontWeight.bold))),
                                            DataCell(Text(e['subject'],
                                                style: const TextStyle(
                                                    color: Color(0xFF38BDF8),
                                                    fontSize: 12))),
                                            DataCell(Text(e['category'],
                                                style: const TextStyle(
                                                    color: Colors.white70,
                                                    fontSize: 11))),
                                            DataCell(
                                              InkWell(
                                                onTap: () {
                                                  showDialog(
                                                    context: context,
                                                    builder: (ctx) =>
                                                        Directionality(
                                                      textDirection:
                                                          TextDirection.rtl,
                                                      child: AlertDialog(
                                                        backgroundColor:
                                                            const Color(
                                                                0xFF1F2937),
                                                        title: const Text(
                                                            '📋 تفاصيل الإشعار المرسل للأستاذ',
                                                            style: TextStyle(
                                                                color: Color(
                                                                    0xFFFDE047),
                                                                fontSize: 14,
                                                                fontWeight:
                                                                    FontWeight
                                                                        .bold)),
                                                        content:
                                                            SingleChildScrollView(
                                                          child: Text(
                                                            e['details'],
                                                            style: const TextStyle(
                                                                color: Colors
                                                                    .white,
                                                                fontSize: 13,
                                                                height: 1.5),
                                                          ),
                                                        ),
                                                        actions: [
                                                          TextButton(
                                                            onPressed: () =>
                                                                Navigator.pop(
                                                                    ctx),
                                                            child: const Text(
                                                                'إغلاق',
                                                                style: TextStyle(
                                                                    color: Color(
                                                                        0xFF38BDF8))),
                                                          ),
                                                        ],
                                                      ),
                                                    ),
                                                  );
                                                },
                                                child: SizedBox(
                                                  width: 280,
                                                  child: Text(
                                                    e['details'],
                                                    style: const TextStyle(
                                                        color: Colors.white,
                                                        fontSize: 11),
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    maxLines: 4,
                                                  ),
                                                ),
                                              ),
                                            ),
                                            DataCell(Text(
                                                e['communication_type'] ?? '',
                                                style: const TextStyle(
                                                    color: Color(0xFF34D399),
                                                    fontSize: 11))),
                                            DataCell(
                                              InkWell(
                                                onTap: () async {
                                                  DateTime? picked =
                                                      await showDatePicker(
                                                    context: context,
                                                    initialDate:
                                                        DateTime.tryParse(
                                                                e['date']
                                                                    .toString()
                                                                    .replaceAll(
                                                                        'سابق',
                                                                        '')) ??
                                                            DateTime.now(),
                                                    firstDate: DateTime(2020),
                                                    lastDate: DateTime(2030),
                                                    builder: (context, child) {
                                                      return Theme(
                                                        data: Theme.of(context)
                                                            .copyWith(
                                                          colorScheme:
                                                              const ColorScheme
                                                                  .dark(
                                                            primary: Color(
                                                                0xFFFDE047),
                                                            onPrimary:
                                                                Colors.black,
                                                            surface: Color(
                                                                0xFF1F2937),
                                                            onSurface:
                                                                Colors.white,
                                                          ),
                                                        ),
                                                        child: child!,
                                                      );
                                                    },
                                                  );

                                                  if (picked != null) {
                                                    if (!context.mounted)
                                                      return;
                                                    String newDate =
                                                        DateFormat('yyyy-MM-dd')
                                                            .format(picked);
                                                    setStateDialog(() {
                                                      if (e['is_history'] ==
                                                          true) {
                                                        e['history_item']
                                                            ['date'] = newDate;
                                                      } else {
                                                        e['log']['history'] = [
                                                          {
                                                            'date': newDate,
                                                            'category':
                                                                e['category'],
                                                            'details':
                                                                e['details'],
                                                            'communication_type':
                                                                e['communication_type'],
                                                            'author':
                                                                e['author']
                                                          }
                                                        ];
                                                        e['is_history'] = true;
                                                        e['history_item'] =
                                                            e['log']['history']
                                                                [0];
                                                      }
                                                      e['date'] = newDate;
                                                    });
                                                    _syncTeacherLogsToCloudAndMemory();
                                                  }
                                                },
                                                child: Container(
                                                  padding: const EdgeInsets
                                                      .symmetric(
                                                      horizontal: 6,
                                                      vertical: 4),
                                                  decoration: BoxDecoration(
                                                    color:
                                                        const Color(0xFF374151),
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                            4),
                                                    border: Border.all(
                                                        color: const Color(
                                                            0xFF4B5563)),
                                                  ),
                                                  child: Row(
                                                    mainAxisSize:
                                                        MainAxisSize.min,
                                                    children: [
                                                      Text(e['date'],
                                                          style: const TextStyle(
                                                              color: Color(
                                                                  0xFFFDE047),
                                                              fontSize: 11)),
                                                      const SizedBox(width: 4),
                                                      const Icon(
                                                          Icons.edit_calendar,
                                                          size: 12,
                                                          color: Colors.grey),
                                                    ],
                                                  ),
                                                ),
                                              ),
                                            ),
                                            DataCell(SizedBox(
                                              width: 140,
                                              child: TextFormField(
                                                initialValue: e['author'] ?? '',
                                                style: const TextStyle(
                                                    color: Colors.white,
                                                    fontSize: 11),
                                                decoration:
                                                    const InputDecoration(
                                                  hintText: 'اسم المسؤول...',
                                                  hintStyle: TextStyle(
                                                      color: Colors.grey,
                                                      fontSize: 10),
                                                  border: InputBorder.none,
                                                  isDense: true,
                                                ),
                                                onChanged: (val) {
                                                  if (e['is_history'] == true) {
                                                    e['history_item']
                                                        ['author'] = val;
                                                  } else {
                                                    e['log']['author'] = val;
                                                  }
                                                  _syncTeacherLogsToCloudAndMemory();
                                                },
                                              ),
                                            )),
                                            DataCell(_buildTeacherTableDropdown(
                                                log['responded'] ?? 'لا',
                                                (val) {
                                              setStateDialog(() =>
                                                  log['responded'] = val!);
                                              _syncTeacherLogsToCloudAndMemory();
                                            })),
                                            DataCell(
                                              SizedBox(
                                                width: 220,
                                                child: Row(
                                                  children: [
                                                    Expanded(
                                                      child: InkWell(
                                                        onTap: () {
                                                          final TextEditingController
                                                              replyCtrl =
                                                              TextEditingController(
                                                            text:
                                                                (e['reply_details'] ??
                                                                        '')
                                                                    .toString(),
                                                          );
                                                          showDialog(
                                                            context: context,
                                                            builder: (rCtx) =>
                                                                Directionality(
                                                              textDirection:
                                                                  TextDirection
                                                                      .rtl,
                                                              child:
                                                                  AlertDialog(
                                                                backgroundColor:
                                                                    const Color(
                                                                        0xFF1F2937),
                                                                title: const Text(
                                                                    '💬 تفاصيل الرد (واتساب / SMS)',
                                                                    style: TextStyle(
                                                                        color: Color(
                                                                            0xFFFDE047),
                                                                        fontSize:
                                                                            14,
                                                                        fontWeight:
                                                                            FontWeight.bold)),
                                                                content:
                                                                    TextField(
                                                                  controller:
                                                                      replyCtrl,
                                                                  maxLines: 4,
                                                                  style: const TextStyle(
                                                                      color: Colors
                                                                          .white,
                                                                      fontSize:
                                                                          12),
                                                                  decoration:
                                                                      InputDecoration(
                                                                    hintText:
                                                                        'ألصق أو اكتب جواب الأستاذ هنا...',
                                                                    hintStyle: const TextStyle(
                                                                        color: Colors
                                                                            .grey,
                                                                        fontSize:
                                                                            11),
                                                                    filled:
                                                                        true,
                                                                    fillColor:
                                                                        const Color(
                                                                            0xFF111827),
                                                                    border: OutlineInputBorder(
                                                                        borderRadius:
                                                                            BorderRadius.circular(8)),
                                                                  ),
                                                                ),
                                                                actions: [
                                                                  TextButton
                                                                      .icon(
                                                                    onPressed:
                                                                        () async {
                                                                      ClipboardData?
                                                                          clip =
                                                                          await Clipboard.getData(
                                                                              Clipboard.kTextPlain);
                                                                      if (clip?.text !=
                                                                              null &&
                                                                          clip!
                                                                              .text!
                                                                              .trim()
                                                                              .isNotEmpty) {
                                                                        replyCtrl.text = clip
                                                                            .text!
                                                                            .trim();
                                                                      }
                                                                    },
                                                                    icon: const Icon(
                                                                        Icons
                                                                            .content_paste,
                                                                        size:
                                                                            16,
                                                                        color: Color(
                                                                            0xFF38BDF8)),
                                                                    label: const Text(
                                                                        'لصق',
                                                                        style: TextStyle(
                                                                            color:
                                                                                Color(0xFF38BDF8))),
                                                                  ),
                                                                  TextButton(
                                                                    onPressed: () =>
                                                                        Navigator.pop(
                                                                            rCtx),
                                                                    child: const Text(
                                                                        'إلغاء',
                                                                        style: TextStyle(
                                                                            color:
                                                                                Colors.grey)),
                                                                  ),
                                                                  ElevatedButton(
                                                                    onPressed:
                                                                        () {
                                                                      String
                                                                          txt =
                                                                          replyCtrl
                                                                              .text
                                                                              .trim();
                                                                      Navigator.pop(
                                                                          rCtx);
                                                                      setStateDialog(
                                                                          () {
                                                                        e['reply_details'] =
                                                                            txt;
                                                                        log['reply_details'] =
                                                                            txt;
                                                                        if (e['is_history'] ==
                                                                            true) {
                                                                          e['history_item']['reply_details'] =
                                                                              txt;
                                                                        }
                                                                        if (txt
                                                                            .isNotEmpty)
                                                                          log['responded'] =
                                                                              'نعم';
                                                                      });
                                                                      _syncTeacherLogsToCloudAndMemory();
                                                                    },
                                                                    style: ElevatedButton.styleFrom(
                                                                        backgroundColor:
                                                                            const Color(0xFF15803D)),
                                                                    child: const Text(
                                                                        'حفظ',
                                                                        style: TextStyle(
                                                                            color:
                                                                                Colors.white)),
                                                                  ),
                                                                ],
                                                              ),
                                                            ),
                                                          );
                                                        },
                                                        child: Text(
                                                          (e['reply_details'] ??
                                                                      '')
                                                                  .toString()
                                                                  .trim()
                                                                  .isEmpty
                                                              ? 'اضغط لإضافة أو لصق الرد...'
                                                              : e['reply_details']
                                                                  .toString(),
                                                          style: TextStyle(
                                                            color: (e['reply_details'] ??
                                                                        '')
                                                                    .toString()
                                                                    .trim()
                                                                    .isEmpty
                                                                ? Colors.grey
                                                                : Colors.white,
                                                            fontSize: 11,
                                                          ),
                                                          maxLines: 2,
                                                          overflow: TextOverflow
                                                              .ellipsis,
                                                        ),
                                                      ),
                                                    ),
                                                    IconButton(
                                                      icon: const Icon(
                                                          Icons.content_paste,
                                                          size: 16,
                                                          color: Color(
                                                              0xFF38BDF8)),
                                                      tooltip:
                                                          'لصق الرد المنسوخ مباشرة',
                                                      onPressed: () async {
                                                        ClipboardData? clip =
                                                            await Clipboard
                                                                .getData(Clipboard
                                                                    .kTextPlain);
                                                        if (clip?.text !=
                                                                null &&
                                                            clip!.text!
                                                                .trim()
                                                                .isNotEmpty) {
                                                          String pasted =
                                                              clip.text!.trim();
                                                          setStateDialog(() {
                                                            e['reply_details'] =
                                                                pasted;
                                                            log['reply_details'] =
                                                                pasted;
                                                            if (e['is_history'] ==
                                                                true) {
                                                              e['history_item'][
                                                                      'reply_details'] =
                                                                  pasted;
                                                            }
                                                            log['responded'] =
                                                                'نعم';
                                                          });
                                                          await _syncTeacherLogsToCloudAndMemory();
                                                          if (context.mounted) {
                                                            ScaffoldMessenger
                                                                    .of(context)
                                                                .showSnackBar(
                                                              const SnackBar(
                                                                  content: Text(
                                                                      '📋 تم لصق وحفظ تفاصيل الرد بنجاح')),
                                                            );
                                                          }
                                                        }
                                                      },
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ),
                                            DataCell(Center(
                                                child: Text(
                                                    '${log['history']?.length ?? log['notifications_count'] ?? 1}',
                                                    style: const TextStyle(
                                                        color:
                                                            Color(0xFF34D399),
                                                        fontWeight:
                                                            FontWeight.bold,
                                                        fontSize: 13)))),
                                          ]);
                                        }).toList(),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                      ),
                    ],
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('إغلاق',
                        style:
                            TextStyle(color: Color(0xFF38BDF8), fontSize: 14)),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildTeacherTableDropdown(
      String currentValue, Function(String?) onChanged) {
    return DropdownButtonHideUnderline(
      child: DropdownButtonFormField<String>(
        initialValue: currentValue == 'نعم' ? 'نعم' : 'لا',
        dropdownColor: const Color(0xFF1F2937),
        style: TextStyle(
          color: currentValue == 'نعم'
              ? const Color(0xFF34D399)
              : const Color(0xFFF87171),
          fontSize: 12,
          fontWeight: FontWeight.bold,
        ),
        decoration: const InputDecoration(
            isDense: true,
            border: InputBorder.none,
            contentPadding: EdgeInsets.zero),
        items: ['نعم', 'لا']
            .map((val) => DropdownMenuItem(value: val, child: Text(val)))
            .toList(),
        onChanged: onChanged,
      ),
    );
  }

  Future<void> _exportTeachersArchiveToPDF(
      String title, List<dynamic> items) async {
    final pdf = pw.Document();
    final font = await PdfGoogleFonts.amiriRegular();
    final boldFont = await PdfGoogleFonts.amiriBold();

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4.landscape,
        textDirection: pw.TextDirection.rtl,
        margin: const pw.EdgeInsets.all(15),
        theme: pw.ThemeData.withFont(base: font, bold: boldFont),
        build: (pw.Context context) {
          return [
            pw.Header(
              level: 0,
              child: pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text(cleanPdfText(_schoolName),
                      style: pw.TextStyle(
                          fontSize: 11, fontWeight: pw.FontWeight.bold)),
                  pw.Text('أرشيف بوابة الأساتذة: $title',
                      style: pw.TextStyle(
                          fontSize: 13, fontWeight: pw.FontWeight.bold)),
                  pw.Text(DateFormat('yyyy-MM-dd').format(DateTime.now()),
                      style: const pw.TextStyle(
                          fontSize: 9, color: PdfColors.grey700)),
                ],
              ),
            ),
            pw.SizedBox(height: 10),
            pw.TableHelper.fromTextArray(
              tableWidth: pw.TableWidth.max,
              border: pw.TableBorder.all(color: PdfColors.grey500, width: 0.5),
              headerDecoration:
                  const pw.BoxDecoration(color: PdfColors.blueGrey100),
              headerStyle:
                  pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 8),
              cellStyle: const pw.TextStyle(fontSize: 7),
              cellAlignment: pw.Alignment.centerRight,
              cellPadding:
                  const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 3),
              columnWidths: {
                0: const pw.FlexColumnWidth(0.8), // مجموع الإشعارات
                1: const pw.FlexColumnWidth(0.8), // تمت المتابعة
                2: const pw.FlexColumnWidth(0.8), // تم الرد
                3: const pw.FlexColumnWidth(1.4), // صاحب الإشعار
                4: const pw.FlexColumnWidth(1.1), // تاريخ الإشعار
                5: const pw.FlexColumnWidth(3.5), // تفاصيل الإشعار
                6: const pw.FlexColumnWidth(1.6), // نوع الإشعار
                7: const pw.FlexColumnWidth(1.2), // المادة
                8: const pw.FlexColumnWidth(1.8), // اسم الأستاذ
              },
              headers: [
                'مجموع الإشعارات',
                'تفاصيل الرد',
                'تم الرد',
                'صاحب الإشعار',
                'تاريخ الإشعار',
                'تفاصيل الإشعار',
                'نوع الإشعار',
                'المادة',
                'اسم الأستاذ(ة)',
              ],
              data: items.map((e) {
                var log = e['log'];
                return [
                  '${log['history']?.length ?? log['notifications_count'] ?? 1}',
                  cleanPdfText(
                      e['reply_details'] ?? log['reply_details'] ?? ''),
                  cleanPdfText(log['responded'] ?? 'لا'),
                  cleanPdfText(
                      e['author'] != null && e['author'].toString().isNotEmpty
                          ? e['author']
                          : 'الإدارة'),
                  cleanPdfText(e['date']),
                  cleanPdfText(e['details']),
                  cleanPdfText(e['category']),
                  cleanPdfText(e['subject']),
                  cleanPdfText(e['name']),
                ];
              }).toList(),
            ),
          ];
        },
      ),
    );

    await Printing.layoutPdf(
      onLayout: (PdfPageFormat format) async => pdf.save(),
      name: 'ارشيف_الاساتذة_${title.replaceAll(' ', '_')}.pdf',
    );
  }

  Future<void> _showTeacherLeaveQuickDialog(String teacherName) async {
    final prefs = await SharedPreferences.getInstance();
    final schoolCode =
        (prefs.getString('school_code') ?? _currentSchoolCode).trim();
    await TeacherLeaveService.load(schoolCode);
    final startCtrl = TextEditingController(
        text: DateFormat('yyyy-MM-dd').format(DateTime.now()));
    final endCtrl = TextEditingController(
        text: DateFormat('yyyy-MM-dd')
            .format(DateTime.now().add(const Duration(days: 3))));
    final reasonCtrl = TextEditingController(text: 'رخصة إدارية / مرضية');
    if (!mounted) return;

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDState) {
          final normKey =
              teacherName.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
          final leaves = TeacherLeaveService.leavesByTeacher[normKey] ?? [];
          return Directionality(
            textDirection: TextDirection.rtl,
            child: AlertDialog(
              backgroundColor: const Color(0xFF1F2937),
              title: Text('🏖️ رخص الأستاذ(ة): $teacherName',
                  style: const TextStyle(
                      color: Color(0xFFFDE047),
                      fontSize: 15,
                      fontWeight: FontWeight.bold)),
              content: SizedBox(
                width: 420,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: startCtrl,
                      style: const TextStyle(color: Colors.white, fontSize: 13),
                      decoration: const InputDecoration(
                          labelText: 'تاريخ البداية (yyyy-MM-dd)',
                          labelStyle: TextStyle(color: Colors.white70)),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: endCtrl,
                      style: const TextStyle(color: Colors.white, fontSize: 13),
                      decoration: const InputDecoration(
                          labelText: 'تاريخ النهاية (yyyy-MM-dd)',
                          labelStyle: TextStyle(color: Colors.white70)),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: reasonCtrl,
                      style: const TextStyle(color: Colors.white, fontSize: 13),
                      decoration: const InputDecoration(
                          labelText: 'سبب / نوع الرخصة',
                          labelStyle: TextStyle(color: Colors.white70)),
                    ),
                    const SizedBox(height: 12),
                    if (leaves.isNotEmpty) ...[
                      const Align(
                        alignment: Alignment.centerRight,
                        child: Text('الرخص المسجلة:',
                            style: TextStyle(
                                color: Color(0xFFFDE047),
                                fontSize: 12,
                                fontWeight: FontWeight.bold)),
                      ),
                      const SizedBox(height: 6),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 160),
                        child: ListView.builder(
                          shrinkWrap: true,
                          itemCount: leaves.length,
                          itemBuilder: (_, i) {
                            final item = leaves[i];
                            return ListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              title: Text('${item['start']} ← ${item['end']}',
                                  style: const TextStyle(
                                      color: Colors.white, fontSize: 12)),
                              subtitle: Text(item['reason'] ?? '',
                                  style: const TextStyle(
                                      color: Colors.white70, fontSize: 11)),
                              trailing: IconButton(
                                icon: const Icon(Icons.delete_outline,
                                    color: Color(0xFFEF4444), size: 18),
                                onPressed: () async {
                                  await TeacherLeaveService.removeLeave(
                                      schoolCode: schoolCode,
                                      teacherName: teacherName,
                                      index: i);
                                  setDState(() {});
                                  if (mounted) setState(() {});
                                },
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('إغلاق',
                        style: TextStyle(color: Colors.grey))),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF15803D)),
                  onPressed: () async {
                    await TeacherLeaveService.addLeave(
                      schoolCode: schoolCode,
                      teacherName: teacherName,
                      startDate: startCtrl.text.trim(),
                      endDate: endCtrl.text.trim(),
                      reason: reasonCtrl.text.trim(),
                    );
                    setDState(() {});
                    if (mounted) setState(() {});
                  },
                  icon: const Icon(Icons.add, size: 16, color: Colors.white),
                  label: const Text('تسجيل الرخصة',
                      style: TextStyle(color: Colors.white)),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  void _showTeacherManualCounterDialog(String teacherCode) {
    final log = _getTeacherArchiveLogRef(teacherCode);
    final callCtrl = TextEditingController(text: '${log['calls_count'] ?? 0}');
    final notifCtrl =
        TextEditingController(text: '${log['notifications_count'] ?? 0}');
    showDialog(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: const Color(0xFF1F2937),
          title: const Text('⚙️ تعديل عدادات الأستاذ يدوياً',
              style: TextStyle(color: Color(0xFFFDE047), fontSize: 15)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: callCtrl,
                keyboardType: TextInputType.number,
                style: const TextStyle(color: Colors.white),
                decoration: const InputDecoration(
                    labelText: 'عدد المكالمات الصادرة 📞', isDense: true),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: notifCtrl,
                keyboardType: TextInputType.number,
                style: const TextStyle(color: Colors.white),
                decoration: const InputDecoration(
                    labelText: 'عدد الإشعارات المرسلة 💬', isDense: true),
              ),
            ],
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child:
                    const Text('إلغاء', style: TextStyle(color: Colors.grey))),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF15803D)),
              onPressed: () {
                log['calls_count'] = int.tryParse(callCtrl.text.trim()) ??
                    (log['calls_count'] ?? 0);
                log['notifications_count'] =
                    int.tryParse(notifCtrl.text.trim()) ??
                        (log['notifications_count'] ?? 0);
                if (mounted) setState(() {});
                unawaited(_syncTeacherLogsToCloudAndMemory());
                Navigator.pop(ctx);
              },
              child: const Text('حفظ', style: TextStyle(color: Colors.white)),
            ),
          ],
        ),
      ),
    );
  }

  void _showTeacherCardDialog(Map<String, dynamic> teacher) {
    final String tCode = (teacher['code'] ?? '').toString();
    final String tName = (teacher['name'] ?? '').toString();
    final String tSubject = (teacher['subject'] ?? 'غير محدد').toString();
    final String tPhone = (teacher['phone'] ?? 'غير متوفر').toString();
    final log = _getTeacherArchiveLogRef(tCode);
    final List<dynamic> history = List<dynamic>.from(log['history'] ?? []);

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (dCtx, setDState) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            backgroundColor: const Color(0xFF111827),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: const BorderSide(color: Color(0xFF374151)),
            ),
            title: Row(
              children: [
                const Icon(Icons.badge, color: Color(0xFF38BDF8), size: 28),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('البطاقة التربوية للأستاذ(ة): $tName',
                          style: const TextStyle(
                              color: Colors.white,
                              fontSize: 14.5,
                              fontWeight: FontWeight.bold)),
                      Wrap(
                        spacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text('$tSubject | هاتف: ',
                              style: const TextStyle(
                                  color: Color(0xFF38BDF8), fontSize: 11)),
                          SmartPhoneText(
                            phone: tPhone,
                            copyLabel: 'رقم الأستاذ(ة)',
                            onCallTriggered: () {
                              final log = _getTeacherArchiveLogRef(tCode);
                              log['calls_count'] =
                                  (log['calls_count'] ?? 0) + 1;
                              if (mounted) setState(() {});
                              unawaited(_syncTeacherLogsToCloudAndMemory());
                            },
                            style: const TextStyle(
                              color: Color(0xFF38BDF8),
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
            content: SizedBox(
              width: 460,
              height: 400,
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                          color: const Color(0xFF1F2937),
                          borderRadius: BorderRadius.circular(8)),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceAround,
                        children: [
                          Text('📞 مكالمات: ${log['calls_count'] ?? 0}',
                              style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold)),
                          Text('💬 إشعارات: ${history.length}',
                              style: const TextStyle(
                                  color: Color(0xFFFDE047),
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold)),
                          Text('تم الرد: ${log['responded'] ?? 'لا'}',
                              style: const TextStyle(
                                  color: Color(0xFF34D399),
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold)),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    const Text(
                        '📜 سجل الإشعارات والمراسلات التفصيلي (يمكن حذف الخطأ 🗑️):',
                        style: TextStyle(
                            color: Color(0xFF93C5FD),
                            fontSize: 12,
                            fontWeight: FontWeight.bold)),
                    const SizedBox(height: 6),
                    if (history.isEmpty)
                      const Text(
                          'لا توجد إشعارات مسجلة في سجل هذا الأستاذ بعد.',
                          style:
                              TextStyle(color: Colors.white54, fontSize: 11.5))
                    else
                      ...history.asMap().entries.map((entry) {
                        final idx = entry.key;
                        final item =
                            Map<String, dynamic>.from(entry.value as Map);
                        return Container(
                          margin: const EdgeInsets.only(bottom: 6),
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                              color: const Color(0xFF1F2937),
                              borderRadius: BorderRadius.circular(6)),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '📅 [${item['sent_at'] ?? item['date']}] - ${item['details']}\n(${item['category']} | ${item['communication_type'] ?? ''})',
                                  style: const TextStyle(
                                      color: Colors.white70,
                                      fontSize: 10.5,
                                      height: 1.4),
                                ),
                              ),
                              IconButton(
                                icon: const Icon(Icons.delete_outline,
                                    color: Color(0xFFEF4444), size: 18),
                                onPressed: () {
                                  setDState(() {
                                    history.removeAt(idx);
                                    log['history'] = history;
                                    log['notifications_count'] = history.length;
                                  });
                                  if (mounted) setState(() {});
                                  unawaited(_syncTeacherLogsToCloudAndMemory());
                                },
                              ),
                            ],
                          ),
                        );
                      }),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('إغلاق',
                      style: TextStyle(color: Colors.grey))),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFDC2626)),
                icon: const Icon(Icons.print, size: 14, color: Colors.white),
                label: const Text('تصدير PDF',
                    style: TextStyle(color: Colors.white)),
                onPressed: () async {
                  final items = history.map((h) {
                    final m = Map<String, dynamic>.from(h as Map);
                    return {
                      'code': tCode,
                      'name': tName,
                      'subject': tSubject,
                      'log': log,
                      'date': (m['date'] ?? '').toString(),
                      'category': (m['category'] ?? '').toString(),
                      'details': (m['details'] ?? '').toString(),
                      'author': (m['author'] ?? _currentAdminName).toString(),
                      'reply_details': (m['reply_details'] ?? '').toString(),
                    };
                  }).toList();
                  await _exportTeachersArchiveToPDF('بطاقة_$tName', items);
                },
              ),
            ],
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
        bottomNavigationBar: Container(
          padding: const EdgeInsets.all(10),
          color: AppThemeHelper.surfaceAlt(context),
          child: Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: () => openAppDocumentsFolder(context),
                  icon: const Icon(Icons.folder_open,
                      size: 14, color: Colors.white),
                  label: const Text('مجلد الوثائق',
                      style: TextStyle(
                          color: Colors.white,
                          fontSize: 10,
                          fontWeight: FontWeight.bold)),
                  style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF0D9488),
                      padding: const EdgeInsets.symmetric(vertical: 8)),
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: GestureDetector(
                  onTap: () => showAdministrationContactsDialog(context),
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    decoration: BoxDecoration(
                      color: const Color(0xFF1F2937),
                      borderRadius: BorderRadius.circular(8),
                      border:
                          Border.all(color: const Color(0xFF3B82F6), width: 1),
                    ),
                    child: const Column(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text('ARJAN',
                                style: TextStyle(
                                    color: Color(0xFFFDE047),
                                    fontSize: 10,
                                    fontWeight: FontWeight.bold)),
                            SizedBox(width: 3),
                            Icon(Icons.phone_in_talk,
                                size: 10, color: Color(0xFF34D399)),
                          ],
                        ),
                        SizedBox(height: 1),
                        Text('0706438755',
                            style: TextStyle(
                                color: Colors.white70,
                                fontSize: 9,
                                fontWeight: FontWeight.w600)),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: () => _showArchiveReports(context),
                  icon: const Icon(Icons.folder_shared,
                      size: 14, color: Colors.white),
                  label: const Text('الأرشيف',
                      style: TextStyle(
                          color: Colors.white,
                          fontSize: 10,
                          fontWeight: FontWeight.bold)),
                  style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF059669),
                      padding: const EdgeInsets.symmetric(vertical: 8)),
                ),
              ),
            ],
          ),
        ),
        body: Container(
          decoration: BoxDecoration(
            gradient: AppThemeHelper.pageGradient(context),
          ),
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Column(
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                        colors: [Color(0xFF3B82F6), Color(0xFF1E40AF)]),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Align(
                        alignment: Alignment.centerRight,
                        child: IconButton(
                          icon:
                              const Icon(Icons.arrow_back, color: Colors.white),
                          onPressed: () {
                            if (Navigator.canPop(context)) {
                              Navigator.pop(context);
                            } else {
                              Navigator.pushReplacement(
                                context,
                                MaterialPageRoute(
                                    builder: (context) =>
                                        const DashboardPage()),
                              );
                            }
                          },
                        ),
                      ),
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text('بوابة الأساتذة',
                              style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.white)),
                          const SizedBox(height: 3),
                          Text(
                            _regionInfo.isNotEmpty
                                ? '$_schoolName\n$_regionInfo'
                                : _schoolName,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                                fontSize: 11,
                                color: Color(0xFFE0E7FF),
                                height: 1.1),
                          ),
                        ],
                      ),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: IconButton(
                          icon: const Icon(Icons.refresh, color: Colors.white),
                          onPressed: () =>
                              _refreshTeachersData(showSnackBar: true),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                // 🟢 خانة البحث مع أزرار التحديد المتعدد في نفس السطر
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _searchController,
                        onChanged: _filterSearch,
                        textDirection: TextDirection.rtl,
                        style:
                            const TextStyle(color: Colors.white, fontSize: 13),
                        decoration: InputDecoration(
                          labelText: 'ابحث باسم الأستاذ أو المادة أو القسم...',
                          labelStyle: const TextStyle(
                              color: Color(0xFFFDE047), fontSize: 12),
                          border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8)),
                          prefixIcon: const Icon(Icons.search,
                              color: Color(0xFF15803D), size: 18),
                          filled: true,
                          fillColor: const Color(0xFF1F2937),
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    IconButton(
                      onPressed: () {
                        setState(() {
                          _isSelectionMode = !_isSelectionMode;
                          if (!_isSelectionMode) _selectedTeacherCodes.clear();
                        });
                      },
                      icon: Icon(
                          _isSelectionMode ? Icons.close : Icons.checklist,
                          color: Colors.white,
                          size: 20),
                      tooltip:
                          _isSelectionMode ? 'إلغاء التحديد' : 'تحديد متعدد',
                      style: IconButton.styleFrom(
                        backgroundColor:
                            _isSelectionMode ? Colors.red : Colors.blue,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8)),
                      ),
                    ),
                    if (_isSelectionMode) ...[
                      const SizedBox(width: 4),
                      ElevatedButton.icon(
                        onPressed: () {
                          setState(() {
                            if (_selectedTeacherCodes.length ==
                                _searchResults.length) {
                              _selectedTeacherCodes.clear();
                            } else {
                              _selectedTeacherCodes = _searchResults
                                  .map((t) => t['code'].toString())
                                  .toList();
                            }
                          });
                        },
                        icon: const Icon(Icons.done_all,
                            size: 14, color: Colors.white),
                        label: const Text('الكل',
                            style:
                                TextStyle(color: Colors.white, fontSize: 11)),
                        style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.green,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 6, vertical: 10)),
                      ),
                      const SizedBox(width: 4),
                      ElevatedButton.icon(
                        onPressed: _selectedTeacherCodes.isEmpty
                            ? null
                            : () => _showTeachersBulkActionDialog(context),
                        icon: const Icon(Icons.send,
                            size: 14, color: Colors.white),
                        label: Text('إجراء (${_selectedTeacherCodes.length})',
                            style: const TextStyle(
                                color: Colors.white, fontSize: 11)),
                        style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.orange,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 6, vertical: 10)),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 10),
                // 🟢 2. الأزرار المتبقية تحت خانة البحث (للحفاظ على المساحة)
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    IconButton(
                      onPressed: () => _showNotesRemindersDialog(context),
                      icon: Badge(
                        isLabelVisible: globalNotesRows.isEmpty ||
                            _isNotesReminderDateActive(),
                        backgroundColor: Colors.red,
                        label: const Text('!',
                            style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold)),
                        child: const Icon(Icons.edit_note,
                            color: Colors.white, size: 20),
                      ),
                      tooltip: globalNotesRows.isEmpty
                          ? '🚨 لم يتم مسك النقط بعد! اضغط لتذكير ومتابعة الأساتذة'
                          : (_isNotesReminderDateActive()
                              ? '🚨 حان موعد تذكير ومتابعة مسك النقط!'
                              : 'تذكير ومتابعة مسك النقط'),
                      style: IconButton.styleFrom(
                        backgroundColor: (globalNotesRows.isEmpty ||
                                _isNotesReminderDateActive())
                            ? const Color(0xFFDC2626)
                            : const Color(0xFF8B5CF6),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8)),
                      ),
                    ),
                    IconButton(
                      onPressed: () =>
                          _showDirectedStudentsSelectionDialog(context),
                      icon: const Icon(Icons.directions_walk,
                          color: Colors.white, size: 20),
                      tooltip: 'الموجهون إلى الإدارة',
                      style: IconButton.styleFrom(
                        backgroundColor: const Color(0xFFEC4899),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8)),
                      ),
                    ),
                    IconButton(
                      onPressed: () => _showTeacherNotificationWizard(context,
                          isHealth: true),
                      icon: const Icon(Icons.health_and_safety,
                          color: Colors.white, size: 20),
                      tooltip: 'الحالة الصحية للتلميذ',
                      style: IconButton.styleFrom(
                          backgroundColor: const Color(0xFF10B981),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8))),
                    ),
                    // 🟢 الزر الجديد: تواصل أولياء الأمور مع أساتذة القسم (تجميع ملاحظات السلوك والمشاركة والنقط)
                    // الزر الموحد الجديد
                    IconButton(
                      onPressed: () =>
                          _showParentsTeachersCombinedOptions(context),
                      icon: const Icon(Icons.supervisor_account,
                          color: Colors.white, size: 20),
                      tooltip: 'تواصل الأولياء مع الأساتذة',
                      style: IconButton.styleFrom(
                        backgroundColor: const Color(0xFF10B981),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8)),
                      ),
                    ),
                    IconButton(
                      onPressed: () => _showTeacherNotificationWizard(context,
                          isHealth: false),
                      icon: const Icon(Icons.gavel,
                          color: Colors.white, size: 20),
                      tooltip: 'تتبع الحالات الانضباطية',
                      style: IconButton.styleFrom(
                          backgroundColor: const Color(0xFFEF4444),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8))),
                    ),
                    IconButton(
                      onPressed: _toggleNoPhoneFilter,
                      icon: Icon(
                        _showingNoPhoneOnly
                            ? Icons.phone_disabled
                            : Icons.phone_disabled_outlined,
                        color: _showingNoPhoneOnly
                            ? const Color(0xFFFDE047)
                            : Colors.white70,
                        size: 20,
                      ),
                      tooltip: _showingNoPhoneOnly
                          ? 'عرض الكل'
                          : 'تصفية الأساتذة بدون هاتف',
                      style: IconButton.styleFrom(
                        backgroundColor: _showingNoPhoneOnly
                            ? const Color(0xFFB45309)
                            : const Color(0xFF374151),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8)),
                        padding: const EdgeInsets.all(8),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 10),
                Expanded(
                  child: Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: Container(
                          decoration: BoxDecoration(
                            color: const Color(0xFF1F2937),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: _searchResults.isEmpty
                              ? const Center(
                                  child: Text(
                                    'لا توجد بيانات أساتذة\nاضغط زر التحديث 🔄',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                        color: Colors.white54, fontSize: 12),
                                  ),
                                )
                              : ListView.builder(
                                  itemCount: _searchResults.length,
                                  itemBuilder: (context, index) {
                                    return _buildTeacherTileItem(
                                        _searchResults[index]);
                                  },
                                ),
                        ),
                      ), // إغلاق Expanded (flex: 3) فقط
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 7,
                        child: Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                              color: const Color(0xFF1F2937),
                              borderRadius: BorderRadius.circular(10)),
                          child: _selectedTeacherDetails == null
                              ? const Center(
                                  child: Text(
                                      'اختر أستاذاً لعرض التفاصيل ولوحة الإشعارات',
                                      style: TextStyle(
                                          color: Colors.grey, fontSize: 12)))
                              : Builder(
                                  builder: (context) {
                                    final tMap = Map<String, dynamic>.from(
                                        _selectedTeacherDetails!);
                                    final String tName =
                                        (tMap['name'] ?? '').toString();
                                    final String tCode =
                                        (tMap['code'] ?? '').toString();
                                    final String tPhone =
                                        (tMap['phone'] ?? 'غير متوفر')
                                            .toString()
                                            .trim();
                                    final bool hasValidPhone =
                                        tPhone.isNotEmpty &&
                                            tPhone != 'غير متوفر' &&
                                            tPhone != 'null';
                                    final String todayStr =
                                        DateFormat('yyyy-MM-dd')
                                            .format(DateTime.now());
                                    final String? leaveReason =
                                        TeacherLeaveService
                                            .getLeaveReasonOnDate(
                                                tName, todayStr);
                                    final counts = _getTeacherNotesCounts(tMap);
                                    final tLog = _getTeacherLog(tCode);

                                    return ListView(
                                      children: [
                                        Row(
                                          mainAxisAlignment:
                                              MainAxisAlignment.spaceBetween,
                                          children: [
                                            const Expanded(
                                              child: Text(
                                                  '📌 معلومات الأستاذ(ة) والمتابعة الإدارية',
                                                  style: TextStyle(
                                                      color: Color(0xFFFDE047),
                                                      fontWeight:
                                                          FontWeight.bold,
                                                      fontSize: 14)),
                                            ),
                                            IconButton(
                                              tooltip: 'رخص الأستاذ(ة)',
                                              icon: const Icon(Icons.event_busy,
                                                  color: Color(0xFFFCA5A5),
                                                  size: 20),
                                              onPressed: () =>
                                                  _showTeacherLeaveQuickDialog(
                                                      tName),
                                            ),
                                            InkWell(
                                              onTap: () =>
                                                  _showTeacherCardDialog(tMap),
                                              child: Container(
                                                padding:
                                                    const EdgeInsets.all(7),
                                                decoration: BoxDecoration(
                                                  color:
                                                      const Color(0xFF8B5CF6),
                                                  borderRadius:
                                                      BorderRadius.circular(8),
                                                ),
                                                child: const Icon(Icons.badge,
                                                    size: 20,
                                                    color: Colors.white),
                                              ),
                                            ),
                                          ],
                                        ),
                                        if (leaveReason != null) ...[
                                          const SizedBox(height: 6),
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 10, vertical: 6),
                                            decoration: BoxDecoration(
                                              color: const Color(0xFF7F1D1D)
                                                  .withValues(alpha: 0.5),
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                              border: Border.all(
                                                  color:
                                                      const Color(0xFFEF4444)),
                                            ),
                                            child: Text(
                                              '🏖️ الأستاذ(ة) $leaveReason اليوم ($todayStr)',
                                              style: const TextStyle(
                                                  color: Color(0xFFFECACA),
                                                  fontSize: 11.5,
                                                  fontWeight: FontWeight.bold),
                                            ),
                                          ),
                                        ],
                                        const Divider(color: Color(0xFF374151)),
                                        Row(
                                          children: [
                                            const Text('• المادة: ',
                                                style: TextStyle(
                                                    color: Colors.white70,
                                                    fontSize: 12)),
                                            Text(tMap['subject'] ?? 'غير محدد',
                                                style: const TextStyle(
                                                    color: Color(0xFF38BDF8),
                                                    fontSize: 12,
                                                    fontWeight:
                                                        FontWeight.bold)),
                                          ],
                                        ),
                                        const SizedBox(height: 6),
                                        Row(
                                          children: [
                                            const Text('• حالة مسك النقط: ',
                                                style: TextStyle(
                                                    color: Colors.white70,
                                                    fontSize: 11.5)),
                                            Text(
                                              '🟢 ممسوكة: ${counts['entered']}   |   🟠 متبقية: ${counts['notEntered']}',
                                              style: const TextStyle(
                                                  color: Colors.white,
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.bold),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 8),
                                        const Text('• الأقسام المسندة:',
                                            style: TextStyle(
                                                color: Colors.white70,
                                                fontSize: 12)),
                                        const SizedBox(height: 6),
                                        Wrap(
                                          spacing: 6.0,
                                          runSpacing: 6.0,
                                          children:
                                              (tMap['classes'] ?? 'غير محدد')
                                                  .toString()
                                                  .split(',')
                                                  .map((cls) {
                                            String cleanCls = cls.trim();
                                            if (cleanCls.isEmpty)
                                              return const SizedBox.shrink();
                                            final bool filled =
                                                _isSubjectNotesEnteredForClass(
                                                    cleanCls,
                                                    (tMap['subject'] ?? '')
                                                        .toString());
                                            return Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 8,
                                                      vertical: 3),
                                              decoration: BoxDecoration(
                                                color: filled
                                                    ? const Color(0xFF065F46)
                                                    : const Color(0xFF374151),
                                                borderRadius:
                                                    BorderRadius.circular(6),
                                                border: Border.all(
                                                    color: filled
                                                        ? const Color(
                                                            0xFF34D399)
                                                        : const Color(
                                                            0xFF4B5563)),
                                              ),
                                              child: Text(cleanCls,
                                                  style: const TextStyle(
                                                      color: Color(0xFFE5E7EB),
                                                      fontSize: 10,
                                                      fontWeight:
                                                          FontWeight.w600)),
                                            );
                                          }).toList(),
                                        ),
                                        const Divider(
                                            color: Color(0xFF374151),
                                            height: 22),
                                        Row(
                                          mainAxisAlignment:
                                              MainAxisAlignment.spaceBetween,
                                          children: [
                                            Expanded(
                                              child: Text(
                                                  '👤 الأستاذ(ة): $tName',
                                                  style: const TextStyle(
                                                      color: Colors.white,
                                                      fontSize: 13,
                                                      fontWeight:
                                                          FontWeight.bold)),
                                            ),
                                            if (hasValidPhone)
                                              ElevatedButton.icon(
                                                onPressed: () =>
                                                    _showWhatsAppTemplates(
                                                        context,
                                                        tPhone,
                                                        tName,
                                                        tCode),
                                                icon: const Icon(Icons.chat,
                                                    size: 12,
                                                    color: Colors.white),
                                                label: const Text(
                                                    'إشعارات / واتساب',
                                                    style: TextStyle(
                                                        color: Colors.white,
                                                        fontSize: 10)),
                                                style: ElevatedButton.styleFrom(
                                                    backgroundColor:
                                                        const Color(0xFF25D366),
                                                    padding: const EdgeInsets
                                                        .symmetric(
                                                        horizontal: 8,
                                                        vertical: 2),
                                                    minimumSize:
                                                        const Size(0, 26)),
                                              ),
                                          ],
                                        ),
                                        const SizedBox(height: 6),
                                        Row(
                                          children: [
                                            const Text('📞 هاتف الأستاذ(ة): ',
                                                style: TextStyle(
                                                    color: Colors.white70,
                                                    fontSize: 11)),
                                            Flexible(
                                              child: SmartPhoneText(
                                                phone: tPhone,
                                                copyLabel: 'رقم الأستاذ(ة)',
                                                onCallTriggered: () {
                                                  final log =
                                                      _getTeacherArchiveLogRef(
                                                          tCode);
                                                  log['calls_count'] =
                                                      (log['calls_count'] ??
                                                              0) +
                                                          1;
                                                  if (mounted) setState(() {});
                                                  unawaited(
                                                      _syncTeacherLogsToCloudAndMemory());
                                                },
                                                style: const TextStyle(
                                                  color: Color(0xFF38BDF8),
                                                  fontWeight: FontWeight.bold,
                                                  fontSize: 12,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                        const Divider(
                                            color: Color(0xFF374151),
                                            height: 22),
                                        Container(
                                          padding: const EdgeInsets.all(10),
                                          decoration: BoxDecoration(
                                              color: const Color(0xFF374151),
                                              borderRadius:
                                                  BorderRadius.circular(8)),
                                          child: Row(
                                            mainAxisAlignment:
                                                MainAxisAlignment.spaceBetween,
                                            children: [
                                              Text(
                                                  '📞 مكالمات صادرة: ${tLog['calls_count'] ?? 0}',
                                                  style: const TextStyle(
                                                      color: Colors.white,
                                                      fontSize: 11.5)),
                                              Text(
                                                  '💬 إشعارات مرسلة: ${tLog['notifications_count'] ?? 0}',
                                                  style: const TextStyle(
                                                      color: Color(0xFFFDE047),
                                                      fontSize: 11.5)),
                                              InkWell(
                                                onTap: () =>
                                                    _showTeacherManualCounterDialog(
                                                        tCode),
                                                child: const Icon(Icons.edit,
                                                    size: 17,
                                                    color: Color(0xFFFDE047)),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    );
                                  },
                                ),
                        ),
                      ),
                    ], // إغلاق قائمة عناصر Row
                  ), // إغلاق Row
                ), // إغلاق Expanded الخارجي
              ],
            ), // إغلاق Column
          ), // إغلاق Padding
        ), // إغلاق Container (الخاص بالـ body)
      ), // إغلاق Scaffold (تمت إضافته لرفع الخطأ)
    ); // إغلاق Directionality وتصريح return
  }
}

// 1. دالة توليد بيانات الأساتذة
List generateTeachersPortalData(List timetableRows, List profsRows) {
  Map<String, Set<String>> teacherClassesMap = {};
  Map<String, String> teacherSubjectMap = {};

  for (var row in timetableRows) {
    String teacher = row['Teachers']?.toString().trim() ??
        row['teacher']?.toString().trim() ??
        '';
    String className = row['Students Sets']?.toString().trim() ??
        row['class']?.toString().trim() ??
        '';
    String subject = row['Subject']?.toString().trim() ??
        row['subject']?.toString().trim() ??
        '';

    if (teacher.isNotEmpty && teacher != 'null') {
      teacherClassesMap.putIfAbsent(teacher, () => {});
      if (className.isNotEmpty && className != 'null')
        teacherClassesMap[teacher]!.add(className);
      if (subject.isNotEmpty && subject != 'null')
        teacherSubjectMap[teacher] = subject;
    }
  }

  List finalTeachersList = [];
  int idCounter = 1;
  Set<String> processedNames = {};

  for (var prof in profsRows) {
    String profName = (prof['اسم الاستاذ'] ??
            prof['اسم الأستاذ'] ??
            prof['name'] ??
            prof['المدرس'] ??
            '')
        .toString()
        .trim();
    if (profName.isEmpty || processedNames.contains(profName)) continue;

    processedNames.add(profName);

    String codeSubject = (prof['المادة'] ?? '').toString().trim();
    if (codeSubject.isEmpty || codeSubject == 'null' || codeSubject == 'nan') {
      codeSubject = '';
    }

    String profSubject = (prof['المادة المدرّسة'] ??
                prof['المادة المدرسة'] ??
                prof['المادة_المدرسة'] ??
                prof['subject'] ??
                prof['المادة'])
            ?.toString()
            .trim() ??
        '';
    if (profSubject.isEmpty || profSubject == 'null' || profSubject == 'nan') {
      profSubject = 'غير محدد';
    }

    Set<String> matchedClasses = {};
    teacherClassesMap.forEach((tName, cSet) {
      if (tName == profName ||
          tName.contains(profName) ||
          profName.contains(tName)) {
        matchedClasses.addAll(cSet);
        if (profSubject == 'غير محدد' && teacherSubjectMap.containsKey(tName)) {
          profSubject = teacherSubjectMap[tName]!;
        }
      }
    });

    String rawPhone = (prof['رقم الهاتف'] ?? prof['phone'] ?? prof['الهاتف'])
            ?.toString()
            .trim() ??
        '';
    rawPhone = rawPhone.replaceAll(RegExp(r'\.0+$'), '');

    String lowerPhone = rawPhone.toLowerCase();
    bool isNoPhone = rawPhone.isEmpty ||
        lowerPhone == 'null' ||
        lowerPhone == 'nan' ||
        lowerPhone == '0' ||
        rawPhone == '-' ||
        rawPhone.contains('غير متوفر');

    String finalPhone;
    if (isNoPhone) {
      finalPhone = 'غير متوفر';
    } else {
      final String normalized = _normalizeAdminPhone(rawPhone);
      finalPhone = normalized.isNotEmpty ? normalized : rawPhone;
    }

    finalTeachersList.add({
      'code': 'T${idCounter.toString().padLeft(3, '0')}',
      'name': profName,
      'code_subject': codeSubject,
      'subject': profSubject,
      'classes':
          matchedClasses.isEmpty ? 'غير محدد' : matchedClasses.join(', '),
      'phone': finalPhone,
      'رقم الهاتف': finalPhone,
    });
    idCounter++;
  }

  teacherClassesMap.forEach((teacherName, classesSet) {
    String cleanName = teacherName.trim();
    if (!processedNames.any((p) =>
        p == cleanName || p.contains(cleanName) || cleanName.contains(p))) {
      processedNames.add(cleanName);
      finalTeachersList.add({
        'code': 'T${idCounter.toString().padLeft(3, '0')}',
        'name': cleanName,
        'code_subject': '',
        'subject': teacherSubjectMap[cleanName] ?? 'غير محدد',
        'classes': classesSet.join(', '),
        'phone': 'غير متوفر',
        'رقم الهاتف': 'غير متوفر',
      });
      idCounter++;
    }
  });

  return finalTeachersList;
}
