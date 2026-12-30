part of 'main.dart';

class DocumentGeneratorPortalPage extends StatefulWidget {
  const DocumentGeneratorPortalPage({super.key});

  @override
  State<DocumentGeneratorPortalPage> createState() =>
      _DocumentGeneratorPortalPageState();
}

class _DocumentGeneratorPortalPageState
    extends State<DocumentGeneratorPortalPage> {
  String _schoolName = 'مؤسسة تعليمية';
  String _regionInfo = '';
  String _docFilterQuery = '';
  String _selectedDocType = 'student_list_sheet';

  String _selectedClass = 'الكل';
  String _studentSearchQuery = '';
  String _selectedTeacher = '';
  String _selectedSemester = '';
  DateTime _noticeDate = DateTime.now();
  DateTime _secondaryDate = DateTime.now();
  final Set<String> _selectedWeeklyClasses = {};
  final Set<String> _expandedWeeklyLevels = {
    'الجذع المشترك',
    'الأولى بكالوريا',
    'الثانية بكالوريا',
  };
  final Set<String> _expandedWeeklyStreams = {};
  final Set<String> _suspendedStudentsNames = {};
  final TextEditingController _suspendedSearchController =
      TextEditingController();
  final FocusNode _suspendedSearchFocusNode = FocusNode();
  String _suspendedSearchQuery = '';

  final Set<String> _expandedCategories = {'التقارير واللوائح'};
  final List<dynamic> _selectedStudents = [];

  final TextEditingController _docSearchController = TextEditingController();
  final TextEditingController _studentSearchController =
      TextEditingController();
  final FocusNode _studentSearchFocusNode = FocusNode();
  final TextEditingController _customTitleController =
      TextEditingController(text: 'لائحة التلاميذ');

// 🟢 متغيرات محضر ساعات الدعم / التعويض
  String _supportSessionType = 'support'; // 'support' | 'compensation' | 'none'
  final TextEditingController _supportLessonController =
      TextEditingController();
  final TextEditingController _supportTimeController = TextEditingController();
  String _supportTeacher = '';
  final Set<String> _selectedSupportClasses = {};

// 🟢 متغيرات ورقة التنقيط
  String _notesTeacher = '';
  String _notesSemester = 'الأولى';
  final Set<String> _selectedNotesClasses = {};
  bool _autoFillNotes = true;
  bool _showAllClassesForNotes = false;
  bool? _overrideHasActivities; // null = تلقائي من النموذج المستورد
  int? _overrideNumExams; // null = تلقائي من النموذج المستورد
  bool _gradebookIsGeneral =
      true; // true = عام (4 فروض + أنشطة) | false = مخصص حسب المادة والشعبة

  // متغيرات الذكاء الاصطناعي لصياغة التقارير
  final TextEditingController _aiInputController = TextEditingController();
  final TextEditingController _aiReportTitleController =
      TextEditingController(text: 'تقرير إداري وتربوي');
  final TextEditingController _aiReportBodyController = TextEditingController();
  String _aiTargetDestination =
      'director'; // 'director' | 'guard' | 'directorate'
  String? _aiAttachedAudioPath;
  String? _aiAttachedAudioName;
  bool _isAiGenerating = false;
  List<dynamic> _aiLearnedMemory = [];

  static const List<dynamic> _documentCatalog = [
    {
      'type': 'ai_smart_report',
      'title': 'تقرير إداري ذكي (AI)',
      'category': 'التقارير واللوائح',
      'icon': Icons.auto_awesome,
      'color': Color(0xFF0EA5E9),
    },
    {
      'type': 'student_list_sheet',
      'title': 'لائحة التلاميذ',
      'category': 'التقارير واللوائح',
      'icon': Icons.list_alt,
      'color': Color(0xFF6D28D9),
    },
    {
      'type': 'attendance_list_sheet',
      'title': 'لائحة الحاضرون',
      'category': 'التقارير واللوائح',
      'icon': Icons.how_to_reg,
      'color': Color(0xFF059669),
    },
    {
      'type': 'disciplinary_report',
      'title': 'تقرير سلوكي / تأديبي',
      'category': 'التقارير واللوائح',
      'icon': Icons.warning_amber_rounded,
      'color': Color(0xFFB91C1C),
    },
    {
      'type': 'collective_educational_report',
      'title': 'تقرير تربوي جماعي',
      'category': 'التقارير واللوائح',
      'icon': Icons.summarize,
      'color': Color(0xFF4338CA),
    },
    {
      'type': 'teacher_gradebook',
      'title': 'دفتر التنقيط / ورقة التنقيط',
      'category': 'وثائق الأستاذ',
      'icon': Icons.menu_book,
      'color': Color(0xFF047857),
    },
    {
      'type': 'grade_entry_tool',
      'title': 'مسك النقط (الكاميرا / الصوتي / اليدوي)',
      'category': 'وثائق الأستاذ',
      'icon': Icons.calculate,
      'color': Color(0xFF1D4ED8),
    },
    {
      'type': 'zero_grade_report',
      'title': 'تقرير حول نقطة الصفر',
      'category': 'وثائق الأستاذ',
      'icon': Icons.exposure_zero,
      'color': Color(0xFF991B1B),
    },
    {
      'type': 'support_compensation_minutes',
      'title': 'محضر ساعات الدعم / التعويض',
      'category': 'وثائق الأستاذ',
      'icon': Icons.access_time_filled,
      'color': Color(0xFFB45309),
    },
    {
      'type': 'student_mobility_folder',
      'title': 'حركية التلاميذ (الوافدون والمغادرون)',
      'category': 'حركية التلاميذ',
      'icon': Icons.swap_horiz,
      'color': Color(0xFF0F766E),
    },
    {
      'type': 'medical_check',
      'title': 'مطبوع إجراء فحص طبي',
      'category': 'مطبوع التطبيب',
      'icon': Icons.medical_services,
      'color': Color(0xFF0288D1),
    },
    {
      'type': 'hospital_transfer_report',
      'title': 'تقرير نقل تلميذ للمستشفى',
      'category': 'مطبوع التطبيب',
      'icon': Icons.local_hospital,
      'color': Color(0xFFDC2626),
    },
    {
      'type': 'absence_notice',
      'title': 'إشعار بالغياب',
      'category': 'الإشعارات',
      'icon': Icons.notifications_active,
      'color': Color(0xFFE65100),
    },
    {
      'type': 'non_attendance_notice',
      'title': 'إشعار بعدم الالتحاق',
      'category': 'الإشعارات',
      'icon': Icons.person_off,
      'color': Color(0xFFD84315),
    },
    {
      'type': 'interruption_notice',
      'title': 'إشعار بالانقطاع',
      'category': 'الإشعارات',
      'icon': Icons.exit_to_app,
      'color': Color(0xFFC62828),
    },
    {
      'type': 'strikeoff_notice',
      'title': 'إشعار بالتشطيب',
      'category': 'الإشعارات',
      'icon': Icons.person_remove,
      'color': Color(0xFF8E24AA),
    },
    {
      'type': 'ponctuality_notice',
      'title': 'التزام بالمواظبة',
      'category': 'الالتزامات',
      'icon': Icons.verified_user,
      'color': Color(0xFF2E7D32),
    },
    {
      'type': 'good_behavior_notice',
      'title': 'التزام بحسن السلوك',
      'category': 'الالتزامات',
      'icon': Icons.handshake,
      'color': Color(0xFF1B5E20),
    },
    {
      'type': 'dropout_parent_consent',
      'title': 'موافقة الولي على الانقطاع',
      'category': 'الالتزامات',
      'icon': Icons.assignment_returned,
      'color': Color(0xFFB91C1C),
    },
    {
      'type': 'student_code_slips',
      'title': 'القن السري للتلميذ (مسار)',
      'category': 'الأقنان السرية',
      'icon': Icons.vpn_key,
      'color': Color(0xFF0F766E),
    },
    {
      'type': 'tuteur_code_slips',
      'title': 'القن السري للولي (مسار)',
      'category': 'الأقنان السرية',
      'icon': Icons.family_restroom,
      'color': Color(0xFF115E59),
    },
    {
      'type': 'weekly_absence_general',
      'title': 'أوراق الغياب الأسبوعية (عامة - 8 حصص)',
      'category': 'مطبوعات الغياب',
      'icon': Icons.calendar_view_week,
      'color': Color(0xFF15803D),
    },
    {
      'type': 'weekly_absence_custom',
      'title': 'أوراق الغياب الأسبوعية (مخصصة حسب استعمال الزمن)',
      'category': 'مطبوعات الغياب',
      'icon': Icons.event_note,
      'color': Color(0xFF0D9488),
    },
    {
      'type': 'blank_admission_permit',
      'title': 'أوراق السماح بالدخول (يدوية)',
      'category': 'مطبوعات الغياب',
      'icon': Icons.print,
      'color': Color(0xFF0369A1),
    },
  ];

  @override
  void initState() {
    super.initState();
    _loadSchoolInfo();
    _loadAiReportMemory();
  }

  @override
  void dispose() {
    _supportLessonController.dispose();
    _supportTimeController.dispose();
    _aiInputController.dispose();
    _aiReportTitleController.dispose();
    _aiReportBodyController.dispose();

    _docSearchController.dispose();
    _studentSearchController.dispose();
    _studentSearchFocusNode.dispose();
    _customTitleController.dispose();
    _suspendedSearchController.dispose();
    _suspendedSearchFocusNode.dispose();

    super.dispose();
  }

  Future<void> _loadSchoolInfo() async {
    final header =
        await TimetableHelper.loadSchoolHeaderData() as SchoolHeaderData;
    if (!mounted) return;
    setState(() {
      _schoolName = header.schoolName;
      _regionInfo = header.regionInfo;
    });
  }

  String _getCurrentSchoolYear([DateTime? refDate]) {
    final dt = refDate ?? DateTime.now();
    return dt.month >= 9
        ? '${dt.year}/${dt.year + 1}'
        : '${dt.year - 1}/${dt.year}';
  }

  void _showLoading(VoidCallback onCancel, String message) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: Dialog(
          backgroundColor: const Color(0xFF1F2937),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const CircularProgressIndicator(color: Color(0xFF10B981)),
                const SizedBox(height: 16),
                Text(message,
                    style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 14),
                    textAlign: TextAlign.center),
                const SizedBox(height: 6),
                const Text(
                  'اختر بعد التوليد: الحفظ في مجلد التدبير الإداري أو الطباعة مباشرة',
                  style: TextStyle(color: Colors.white60, fontSize: 11),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 12),
                TextButton.icon(
                  onPressed: () {
                    onCancel();
                    if (dialogContext.mounted) Navigator.pop(dialogContext);
                  },
                  icon: const Icon(Icons.cancel,
                      color: Colors.redAccent, size: 18),
                  label: const Text('إلغاء العملية',
                      style: TextStyle(color: Colors.redAccent)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<String> _getTeachersForClassAndDate(
    String clsFilter,
    DateTime date, {
    bool filterByDay = true,
  }) {
    final Set<String> allTeachers = {};
    for (var p in globalProfsRows) {
      final t = (p['اسم الاستاذ'] ??
              p['full_name'] ??
              p['name'] ??
              p['Teacher'] ??
              p['Teachers'] ??
              '')
          .toString()
          .trim();
      if (t.isNotEmpty && t != 'null' && t != '-') allTeachers.add(t);
    }
    for (var r in globalTimetableRows) {
      final t = (r['Teachers'] ?? r['teacher'] ?? r['اسم الاستاذ'] ?? '')
          .toString()
          .trim();
      if (t.isNotEmpty && t != 'null' && t != '-') allTeachers.add(t);
    }

    final bool isAllClasses = clsFilter.trim().isEmpty || clsFilter == 'الكل';

    if (!filterByDay) {
      if (isAllClasses) return allTeachers.toList()..sort();
      final Set<String> classTeachers = {};
      final String targetCls = clsFilter.trim().toUpperCase();
      for (var row in globalTimetableRows) {
        final rClass = (row['Students Sets'] ??
                row['class'] ??
                row['القسم'] ??
                row['classe'] ??
                '')
            .toString()
            .trim()
            .toUpperCase();
        final rTeacher = (row['Teachers'] ??
                row['teacher'] ??
                row['اسم الاستاذ'] ??
                row['الأستاذ'] ??
                '')
            .toString()
            .trim();
        if (rClass == targetCls &&
            rTeacher.isNotEmpty &&
            rTeacher != 'null' &&
            rTeacher != '-') {
          classTeachers.add(rTeacher);
        }
      }
      return classTeachers.toList()..sort();
    }

    String effectiveClass = !isAllClasses ? clsFilter.trim() : '';
    if (effectiveClass.isEmpty && _selectedStudents.isNotEmpty) {
      final firstSt = Map<String, dynamic>.from(_selectedStudents.first as Map);
      effectiveClass = (firstSt['class'] ?? '').toString().trim();
    }

    if (globalTimetableRows.isEmpty) return allTeachers.toList()..sort();

    const Map<int, List<String>> weekdayKeywords = {
      DateTime.monday: ['LUNDI', 'الإثنين', 'الاثنين'],
      DateTime.tuesday: ['MARDI', 'الثلاثاء'],
      DateTime.wednesday: ['MERCREDI', 'الأربعاء', 'الاربعاء'],
      DateTime.thursday: ['JEUDI', 'الخميس'],
      DateTime.friday: ['VENDREDI', 'الجمعة'],
      DateTime.saturday: ['SAMEDI', 'السبت'],
      DateTime.sunday: ['DIMANCHE', 'الأحد', 'الاحد'],
    };

    final dayKeys = weekdayKeywords[date.weekday] ?? [];
    final Set<String> filteredSet = {};

    for (var row in globalTimetableRows) {
      final rClass = (row['Students Sets'] ??
              row['class'] ??
              row['القسم'] ??
              row['classe'] ??
              '')
          .toString()
          .trim()
          .toUpperCase();
      final rDay = (row['Day'] ?? row['day'] ?? row['اليوم'] ?? '')
          .toString()
          .trim()
          .toUpperCase();
      final rTeacher = (row['Teachers'] ??
              row['teacher'] ??
              row['اسم الاستاذ'] ??
              row['الأستاذ'] ??
              '')
          .toString()
          .trim();

      if (rTeacher.isEmpty || rTeacher == 'null' || rTeacher == '-') continue;
      final bool dayMatches =
          dayKeys.any((k) => rDay.contains(k.toUpperCase()));
      if (!dayMatches) continue;
      if (effectiveClass.isNotEmpty && rClass != effectiveClass.toUpperCase()) {
        continue;
      }
      filteredSet.add(rTeacher);
    }

    return filteredSet.toList()..sort();
  }

  List<dynamic> _filterStudentsList(String qText, String clsFilter) {
    final List<dynamic> res = [];
    final String q = _normText(qText);
    for (var item in globalStudentsData) {
      final st = Map<String, dynamic>.from(item as Map);
      final stClass = (st['class'] ?? '').toString().trim();
      final stName = (st['full_name'] ?? st['name'] ?? '').toString().trim();
      final stCode = (st['code'] ?? st['massar'] ?? '').toString().trim();

      if (clsFilter != 'الكل' && stClass != clsFilter) continue;
      if (q.isNotEmpty) {
        if (!_normText(stName).contains(q) && !_normText(stCode).contains(q)) {
          continue;
        }
      }
      res.add(st);
    }
    return res;
  }

  bool _isStudentSelected(dynamic st) {
    final m = Map<String, dynamic>.from(st as Map);
    final code = (m['code'] ?? m['massar'] ?? m['full_name'] ?? '').toString();
    return _selectedStudents.any((s) {
      final sm = s as Map;
      return (sm['code'] ?? sm['massar'] ?? sm['full_name'] ?? '').toString() ==
          code;
    });
  }

  void _toggleStudent(dynamic st) {
    final m = Map<String, dynamic>.from(st as Map);
    final code = (m['code'] ?? m['massar'] ?? m['full_name'] ?? '').toString();
    setState(() {
      if (_isStudentSelected(m)) {
        _selectedStudents.removeWhere((s) {
          final sm = s as Map;
          return (sm['code'] ?? sm['massar'] ?? sm['full_name'] ?? '')
                  .toString() ==
              code;
        });
      } else {
        _selectedStudents.add(m);
      }
    });
  }

  String _normText(String s) {
    return s
        .replaceAll(RegExp(r'[أإآ]'), 'ا')
        .replaceAll('ة', 'ه')
        .replaceAll('ى', 'ي')
        .replaceAll(RegExp(r'[\u064B-\u065F\u0670]'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim()
        .toLowerCase();
  }

  List<String> _getAllTeachersList() {
    final Set<String> teachers = {};
    for (final p in globalProfsRows) {
      if (p is! Map) continue;
      final t = (p['اسم الاستاذ'] ??
              p['full_name'] ??
              p['name'] ??
              p['Teacher'] ??
              p['Teachers'] ??
              '')
          .toString()
          .trim();
      if (t.isNotEmpty && t != 'null' && t != '-') teachers.add(t);
    }
    for (final r in globalTimetableRows) {
      if (r is! Map) continue;
      final t = (r['Teachers'] ??
              r['teacher'] ??
              r['اسم الاستاذ'] ??
              r['الأستاذ'] ??
              '')
          .toString()
          .trim();
      if (t.isNotEmpty && t != 'null' && t != '-') teachers.add(t);
    }
    return teachers.toList()..sort();
  }

  List<String> _getClassesForTeacher(String teacher) {
    final String tNorm = _normText(teacher);
    if (tNorm.isEmpty) return [];
    final Set<String> classes = {};
    for (final r in globalTimetableRows) {
      if (r is! Map) continue;
      final rt = _normText((r['Teachers'] ??
              r['teacher'] ??
              r['اسم الاستاذ'] ??
              r['الأستاذ'] ??
              '')
          .toString());
      final rc =
          (r['Students Sets'] ?? r['class'] ?? r['القسم'] ?? r['classe'] ?? '')
              .toString()
              .trim();
      if (rt == tNorm && rc.isNotEmpty && rc != 'null') classes.add(rc);
    }
    return classes.toList()..sort();
  }

  String _getSubjectForTeacher(String teacher, {String className = ''}) {
    final String tNorm = _normText(teacher);
    if (tNorm.isEmpty) return '';
    final String cUp = className.trim().toUpperCase();
    String fallback = '';

    for (final r in globalTimetableRows) {
      if (r is! Map) continue;
      final rt = _normText((r['Teachers'] ??
              r['teacher'] ??
              r['اسم الاستاذ'] ??
              r['الأستاذ'] ??
              '')
          .toString());
      if (rt != tNorm) continue;
      final rc =
          (r['Students Sets'] ?? r['class'] ?? r['القسم'] ?? r['classe'] ?? '')
              .toString()
              .trim()
              .toUpperCase();
      final rs =
          (r['Subject'] ?? r['subject'] ?? r['المادة'] ?? '').toString().trim();
      if (rs.isEmpty) continue;
      if (cUp.isNotEmpty && rc == cUp) {
        return WeeklyAbsenceBridgeService._translateSubj(rs);
      }
      if (fallback.isEmpty) fallback = rs;
    }

    if (fallback.isEmpty) {
      for (final p in globalProfsRows) {
        if (p is! Map) continue;
        final rt = _normText((p['اسم الاستاذ'] ??
                p['full_name'] ??
                p['name'] ??
                p['Teacher'] ??
                p['Teachers'] ??
                '')
            .toString());
        if (rt == tNorm) {
          final rs = (p['المادة المدرسة'] ?? p['subject'] ?? p['Subject'] ?? '')
              .toString()
              .trim();
          if (rs.isNotEmpty && rs != 'غير محدد') {
            fallback = rs;
            break;
          }
        }
      }
    }
    return fallback.isNotEmpty
        ? WeeklyAbsenceBridgeService._translateSubj(fallback)
        : '';
  }

  String _extractLevelPrefix(String cls) {
    final up = cls.replaceAll(' ', '').replaceAll('-', '').toUpperCase();
    if (up.startsWith('TCS') || up.startsWith('TCSF')) return 'TCS';
    if (up.startsWith('TCL') || up.startsWith('TCA')) return 'TCL';
    if (up.startsWith('1BACSE') || up.startsWith('1SE')) return '1BACSE';
    if (up.startsWith('1BACSM') || up.startsWith('1SM')) return '1BACSM';
    if (up.startsWith('1BACSH') || up.startsWith('1L')) return '1BACSH';
    if (up.startsWith('2BACSP') || up.startsWith('2PC')) return '2BACSP';
    if (up.startsWith('2BACSM') || up.startsWith('2SM')) return '2BACSM';
    if (up.startsWith('2BACSH')) return '2BACSH';
    if (up.startsWith('2BACL') || up.startsWith('2L')) return '2BACL';
    return up;
  }

  Map<String, dynamic>? _findSubjectModel({
    required String className,
    required String subject,
    required String semester,
  }) {
    if (globalSubjectModels.isEmpty) return null;
    final String normSubj = _normText(subject);
    if (normSubj.isEmpty) return null;
    final String clsUp = className.trim().toUpperCase();
    final String lvlPrefix = _extractLevelPrefix(className);
    final String semClean = semester.trim();

    bool subjMatch(Map m) {
      final ms =
          _normText((m['subject_norm'] ?? m['subject'] ?? '').toString());
      return ms.isNotEmpty &&
          (ms == normSubj || ms.contains(normSubj) || normSubj.contains(ms));
    }

    bool semMatch(Map m) {
      final ms = (m['semester'] ?? '').toString().trim();
      return ms.isEmpty || ms.contains(semClean) || semClean.contains(ms);
    }

    final List candidates = [];
    for (final item in globalSubjectModels) {
      if (item is Map && subjMatch(item)) {
        candidates.add(item);
      }
    }

    if (candidates.isEmpty) return null;

    for (final test in [
      (Map m) =>
          (m['class'] ?? '').toString().trim().toUpperCase() == clsUp &&
          semMatch(m),
      (Map m) => (m['class'] ?? '').toString().trim().toUpperCase() == clsUp,
      (Map m) =>
          lvlPrefix.isNotEmpty &&
          (m['level_prefix'] ?? '').toString() == lvlPrefix &&
          semMatch(m),
      (Map m) =>
          lvlPrefix.isNotEmpty &&
          (m['level_prefix'] ?? '').toString() == lvlPrefix,
      (Map m) => semMatch(m),
    ]) {
      for (final m in candidates) {
        if (test(m)) return Map<String, dynamic>.from(m);
      }
    }
    return Map<String, dynamic>.from(candidates.first);
  }

  String _extractStudentFullName(Map<String, dynamic> m) {
    String name = (m['full_name'] ?? m['name'] ?? '').toString().trim();
    if (name.isEmpty) {
      final last = (m['val_nasab'] ?? m['nasab'] ?? '').toString().trim();
      final first = (m['val_ism'] ?? m['ism'] ?? '').toString().trim();
      name = '$last $first'.trim();
    }
    return name;
  }

  List<dynamic> _buildSupportPages(
    List<String> classes, {
    required bool isBlank,
  }) {
    if (isBlank && classes.isEmpty) {
      return [
        {
          'class_name': '',
          'teacher': _supportTeacher,
          'subject': _getSubjectForTeacher(_supportTeacher),
          'students': [],
        }
      ];
    }
    return classes.map((cls) {
      final List<dynamic> clsStudents = isBlank
          ? []
          : globalStudentsData
              .where((s) => (s['class'] ?? '').toString().trim() == cls)
              .map((s) {
              final m = Map<String, dynamic>.from(s as Map);
              final fullName = _extractStudentFullName(m);
              // ضمان وجود مفتاح name لبايثون ومفتاح full_name لدارت
              m['name'] = fullName;
              m['full_name'] = fullName;
              return m;
            }).toList();
      return {
        'class_name': cls,
        'teacher': _supportTeacher,
        'subject': _getSubjectForTeacher(_supportTeacher, className: cls),
        'students': clsStudents,
      };
    }).toList();
  }

  List<dynamic> _buildGradeSheets(
    List<String> classes, {
    required bool isBlank,
  }) {
    final String schoolYear = _getCurrentSchoolYear(_noticeDate);
    if (isBlank && classes.isEmpty) {
      return [
        {
          'class_name': '',
          'teacher': _notesTeacher,
          'subject': _getSubjectForTeacher(_notesTeacher),
          'semester': _notesSemester,
          'school_year': schoolYear,
          'has_activities': _overrideHasActivities ?? false,
          'num_exams': (_overrideNumExams ?? 4).clamp(1, 6),
          'students': [],
        }
      ];
    }
    return classes.map((cls) {
      final String subj = _getSubjectForTeacher(_notesTeacher, className: cls);
      final Map<String, dynamic>? model = _findSubjectModel(
        className: cls,
        subject: subj,
        semester: _notesSemester,
      );
      final bool hasAct =
          _overrideHasActivities ?? (model?['has_activities'] == true);
      final int modelExams = int.tryParse('${model?['num_exams'] ?? ''}') ?? 4;
      final int numExams = (_overrideNumExams ?? modelExams).clamp(1, 6);

      final String clsNormKey =
          cls.trim().toUpperCase().replaceAll(RegExp(r'\s+'), '');
      final List<dynamic> students = isBlank
          ? []
          : globalStudentsData
              .where((s) =>
                  (s['class'] ?? '')
                      .toString()
                      .trim()
                      .toUpperCase()
                      .replaceAll(RegExp(r'\s+'), '') ==
                  clsNormKey)
              .map((s) {
              final m = Map<String, dynamic>.from(s as Map);
              final String code = (m['code'] ?? m['massar'] ?? '')
                  .toString()
                  .trim()
                  .toUpperCase();
              final String name = _extractStudentFullName(m);
              final List<String> scores = List<String>.filled(numExams, '');
              String avg = '';

              if (_autoFillNotes) {
                final String normName = _normText(name);
                final String normSubj = _normText(subj);
                for (final n in globalNotesRows) {
                  if (n is! Map) continue;
                  final nCode =
                      (n['code'] ?? '').toString().trim().toUpperCase();
                  final nName = _normText((n['name'] ?? '').toString());
                  final nSubjRaw = (n['subject'] ?? '').toString().trim();
                  final nSubj = _normText(nSubjRaw);
                  final nSem = (n['semester'] ?? '').toString().trim();
                  final bool stMatch = (code.isNotEmpty && nCode == code) ||
                      (normName.isNotEmpty && nName == normName);
                  final bool subjMatch = normSubj.isNotEmpty &&
                      (_areSubjectsMatching(subj, nSubjRaw) ||
                          nSubj == normSubj ||
                          nSubj.contains(normSubj) ||
                          normSubj.contains(nSubj));
                  final bool semMatch = nSem.isEmpty ||
                      nSem.contains(_notesSemester) ||
                      _notesSemester.contains(nSem);
                  if (!stMatch || !subjMatch || !semMatch) continue;

                  if (n['exam_scores'] is List) {
                    final List rawSc = n['exam_scores'] as List;
                    for (int k = 0; k < rawSc.length && k < numExams; k++) {
                      final sv = rawSc[k].toString().trim();
                      if (sv.isNotEmpty) scores[k] = sv;
                    }
                    final candidateAvg = (n['note'] ?? '').toString().trim();
                    if (candidateAvg.isNotEmpty) avg = candidateAvg;
                  } else {
                    final singleNote = (n['note'] ?? '').toString().trim();
                    if (singleNote.isNotEmpty) {
                      final exIdx =
                          ((int.tryParse('${n['exam_number'] ?? 1}') ?? 1) - 1)
                              .clamp(0, numExams - 1);
                      scores[exIdx] = singleNote;
                    }
                  }
                }

                final filledNums = scores
                    .map((sv) => double.tryParse(sv.replaceAll(',', '.')))
                    .whereType<double>()
                    .toList();
                if (filledNums.length > 1) {
                  if (avg.isEmpty) {
                    final sum = filledNums.reduce((a, b) => a + b);
                    avg = (sum / filledNums.length)
                        .toStringAsFixed(2)
                        .replaceAll('.', ',');
                  }
                } else {
                  avg = '';
                }
              }
              return {'name': name, 'scores': scores, 'avg': avg};
            }).toList();

      return {
        'class_name': cls,
        'teacher': _notesTeacher,
        'subject': subj,
        'semester': _notesSemester,
        'school_year': schoolYear,
        'has_activities': hasAct,
        'num_exams': numExams,
        'students': students,
      };
    }).toList();
  }

  Future<void> _handlePdfOutputChoice({
    required String tempPath,
    required String fileName,
    required String docType,
    required String docTitle,
    required String archiveMessage,
    String recipientName = '',
    String className = '',
    Map<String, dynamic> extraArchive = const {},
  }) async {
    final File tempFile = File(tempPath);
    if (!await tempFile.exists() || !mounted) return;

    await showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF1F2937),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (sheetCtx) => Directionality(
        textDirection: TextDirection.rtl,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '✅ الوثيقة جاهزة: $docTitle',
                style: const TextStyle(
                  color: Color(0xFFFDE047),
                  fontWeight: FontWeight.bold,
                  fontSize: 14,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 14),
              // الخيار 1: حفظ في مجلد التدبير الإداري
              ListTile(
                tileColor: const Color(0xFF111827),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                  side: const BorderSide(color: Color(0xFF10B981)),
                ),
                leading: const Icon(Icons.save_alt, color: Color(0xFF34D399)),
                title: const Text(
                  'حفظ الوثيقة في مجلد "التدبير الإداري"',
                  style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 13),
                ),
                subtitle: const Text(
                  'حفظ نسخة PDF في الجهاز وتسجيلها في الأرشيف ثم فتحها',
                  style: TextStyle(color: Colors.white60, fontSize: 11),
                ),
                onTap: () async {
                  Navigator.pop(sheetCtx);
                  final bytes = await tempFile.readAsBytes();
                  String savedPath = '';
                  try {
                    savedPath =
                        await WeeklyAbsenceBridgeService.buildSafeOutputPath(
                            fileName);
                    await tempFile.copy(savedPath);
                  } catch (_) {
                    savedPath = '';
                  }

                  if (savedPath.isEmpty &&
                      (!kIsWeb && (Platform.isAndroid || Platform.isIOS))) {
                    await Printing.sharePdf(bytes: bytes, filename: fileName);
                  }

                  if (await tempFile.exists()) await tempFile.delete();

                  await ShardedArchiveService.logArchiveEntry(
                    portal: 'بوابة مولد الوثائق',
                    type: docType,
                    title: docTitle,
                    message: archiveMessage,
                    recipientName: recipientName,
                    className: className,
                    channel: 'PDF',
                    extra: {
                      'doc_type': docType,
                      'file_path': savedPath,
                      ...extraArchive
                    },
                  );
                  if (mounted && savedPath.isNotEmpty) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content:
                            Text('✅ تم حفظ الوثيقة في مجلد "التدبير الإداري"'),
                        backgroundColor: Colors.green,
                      ),
                    );
                  }
                  if (savedPath.isNotEmpty) {
                    await OpenFile.open(savedPath);
                  }
                },
              ),
              const SizedBox(height: 10),
              // الخيار 2: طباعة مباشرة بدون حفظ
              ListTile(
                tileColor: const Color(0xFF111827),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                  side: const BorderSide(color: Color(0xFF38BDF8)),
                ),
                leading: const Icon(Icons.print, color: Color(0xFF38BDF8)),
                title: const Text(
                  'طباعة مباشرة (بدون حفظ في الجهاز)',
                  style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 13),
                ),
                subtitle: const Text(
                  'إرسال للطابعة عبر الهاتف أو الحاسوب وحذف الملف تلقائياً لتفادي ملء التخزين',
                  style: TextStyle(color: Colors.white60, fontSize: 11),
                ),
                onTap: () async {
                  Navigator.pop(sheetCtx);
                  final bytes = await tempFile.readAsBytes();
                  await Printing.layoutPdf(
                    name: fileName,
                    onLayout: (_) async => bytes,
                  );
                  if (await tempFile.exists()) await tempFile.delete();
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _generateDocument({required bool isBlank}) async {
    final currentDoc = _documentCatalog.firstWhere(
      (d) => d['type'] == _selectedDocType,
      orElse: () => _documentCatalog.first,
    );
    final String cleanTitle = currentDoc['title'].toString();

    if (_selectedDocType == 'blank_admission_permit') {
      bool isCancelled = false;
      _showLoading(
          () => isCancelled = true, 'جاري توليد أوراق السماح بالدخول...');
      try {
        const String fileName = 'أوراق_السماح_بالدخول.pdf';
        final String outputPath =
            '${Directory.systemTemp.path}${Platform.pathSeparator}$fileName';
        await WeeklyAbsenceBridgeService.generateBlankAdmissionPermitPdf(
            outputPdfPath: outputPath);
        if (!isCancelled && mounted) {
          Navigator.of(context, rootNavigator: true).pop();
        }
        if (!isCancelled && await File(outputPath).exists()) {
          await _handlePdfOutputChoice(
            tempPath: outputPath,
            fileName: fileName,
            docType: 'document',
            docTitle: cleanTitle,
            archiveMessage: 'توليد مطبوع: $cleanTitle',
            extraArchive: {'doc_type': _selectedDocType, 'is_blank': true},
          );
        }
      } catch (e) {
        if (!isCancelled && mounted) {
          Navigator.of(context, rootNavigator: true).pop();
          ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('⚠️ خطأ أثناء التوليد: $e')));
        }
      }
      return;
    }

    if (_selectedDocType == 'weekly_absence_general' ||
        _selectedDocType == 'weekly_absence_custom') {
      final bool isCustom = (_selectedDocType == 'weekly_absence_custom');
      if (_selectedWeeklyClasses.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
                '⚠️ المرجو تحديد قسم واحد على الأقل من المستويات أو الشعب'),
            backgroundColor: Colors.orange,
          ),
        );
        return;
      }
      if (isCustom && globalTimetableRows.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
                '⚠️ لم يتم استيراد استعمال الزمن بعد! استورد استعمال الزمن أو اختر "أوراق الغياب الأسبوعية (عامة - 8 حصص)".'),
            backgroundColor: Colors.orange,
          ),
        );
        return;
      }
      final sortedClasses = _selectedWeeklyClasses.toList()
        ..sort(_compareClassCodes);
      await _runWeeklyGeneration(sortedClasses, isCustom: isCustom);
      return;
    }

    if (_selectedDocType == 'support_compensation_minutes') {
      if (!isBlank && _selectedSupportClasses.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
                '⚠️ المرجو تحديد قسم واحد على الأقل أو الضغط على "نموذج فارغ (يدوي)"'),
            backgroundColor: Colors.orange,
          ),
        );
        return;
      }

      final List<String> sortedClasses = _selectedSupportClasses.toList()
        ..sort();
      final List<dynamic> supportPages =
          _buildSupportPages(sortedClasses, isBlank: isBlank);
      final String firstSupportClass =
          sortedClasses.isNotEmpty ? sortedClasses.first : '';
      final String firstSupportSubj = supportPages.isNotEmpty
          ? (supportPages.first['subject'] ?? '').toString()
          : '';
      final String safeFileTitle =
          cleanTitle.replaceAll(RegExp(r'[\\/*?:"<>|\s]+'), '_');
      final String suffix = isBlank
          ? 'نموذج_فارغ'
          : (sortedClasses.length == 1
              ? sortedClasses.first.replaceAll(RegExp(r'\s+'), '_')
              : 'أقسام_${sortedClasses.length}');
      final String fileName = '${safeFileTitle}_$suffix.pdf';

      bool isCancelled = false;
      _showLoading(() => isCancelled = true, 'جاري توليد: $cleanTitle...');
      try {
        final String outputPath =
            '${Directory.systemTemp.path}${Platform.pathSeparator}$fileName';
        await WeeklyAbsenceBridgeService.generateAdminDocumentPdf(
          actionType: _selectedDocType,
          docTitle: cleanTitle,
          outputPdfPath: outputPath,
          extraData: {
            'is_blank': isBlank,
            'session_type': _supportSessionType,
            'lesson_title': _supportLessonController.text.trim(),
            'time_range': _supportTimeController.text.trim(),
            'teacher': _supportTeacher,
            'subject': firstSupportSubj,
            'selected_class': firstSupportClass,
            'school_year': _getCurrentSchoolYear(_noticeDate),
            'notice_date': DateFormat('yyyy/MM/dd').format(_noticeDate),
            'support_pages': supportPages,
            'timetable': globalTimetableRows,
          },
        );
        if (!isCancelled && mounted) {
          Navigator.of(context, rootNavigator: true).pop();
        }
        if (!isCancelled && await File(outputPath).exists()) {
          await _handlePdfOutputChoice(
            tempPath: outputPath,
            fileName: fileName,
            docType: 'document',
            docTitle: cleanTitle,
            archiveMessage:
                'الأستاذ: $_supportTeacher | الأقسام: ${sortedClasses.join(", ")}',
            recipientName: _supportTeacher,
            className: sortedClasses.join(', '),
            extraArchive: {'doc_type': _selectedDocType, 'is_blank': isBlank},
          );
        }
      } catch (e) {
        if (!isCancelled && mounted) {
          Navigator.of(context, rootNavigator: true).pop();
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('⚠️ خطأ أثناء التوليد: $e'),
              backgroundColor: Colors.red,
            ),
          );
        }
      }
      return;
    }

    if (_selectedDocType == 'teacher_notes_sheet' ||
        _selectedDocType == 'teacher_gradebook') {
      final bool effectiveBlank = isBlank ||
          (_selectedDocType == 'teacher_gradebook' &&
              _gradebookIsGeneral &&
              _selectedNotesClasses.isEmpty);

      if (!effectiveBlank && _selectedNotesClasses.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
                '⚠️ المرجو تحديد قسم واحد على الأقل أو الضغط على "نموذج فارغ (يدوي)"'),
            backgroundColor: Colors.orange,
          ),
        );
        return;
      }

      final List<String> sortedClasses = _selectedNotesClasses.toList()..sort();
      final List<dynamic> gradeSheets =
          _buildGradeSheets(sortedClasses, isBlank: effectiveBlank);
      final String safeFileTitle =
          cleanTitle.replaceAll(RegExp(r'[\\/*?:"<>|\s]+'), '_');
      final String suffix = effectiveBlank
          ? 'نموذج_فارغ'
          : (sortedClasses.length == 1
              ? sortedClasses.first.replaceAll(RegExp(r'[\\/*?:"<>|\s]+'), '_')
              : 'أقسام_${sortedClasses.length}');
      final String fileName = '${safeFileTitle}_$suffix.pdf';

      bool isCancelled = false;
      _showLoading(() => isCancelled = true, 'جاري توليد: $cleanTitle...');
      try {
        final String outputPath =
            '${Directory.systemTemp.path}${Platform.pathSeparator}$fileName';
        await WeeklyAbsenceBridgeService.generateAdminDocumentPdf(
          actionType: _selectedDocType,
          docTitle: cleanTitle,
          outputPdfPath: outputPath,
          extraData: {
            'is_blank': effectiveBlank,
            'teacher': _notesTeacher,
            'semester': _notesSemester,
            'school_year': _getCurrentSchoolYear(_noticeDate),
            'notice_date': DateFormat('yyyy/MM/dd').format(_noticeDate),
            'grade_sheets': gradeSheets,
            'timetable': globalTimetableRows,
          },
        );
        if (!isCancelled && mounted) {
          Navigator.of(context, rootNavigator: true).pop();
        }
        if (!isCancelled && await File(outputPath).exists()) {
          await _handlePdfOutputChoice(
            tempPath: outputPath,
            fileName: fileName,
            docType: 'document',
            docTitle: cleanTitle,
            archiveMessage:
                'الأستاذ: $_notesTeacher | الدورة: $_notesSemester | الأقسام: ${sortedClasses.join(", ")}',
            recipientName: _notesTeacher,
            className: sortedClasses.join(', '),
            extraArchive: {
              'doc_type': _selectedDocType,
              'is_blank': effectiveBlank
            },
          );
        }
      } catch (e) {
        if (!isCancelled && mounted) {
          Navigator.of(context, rootNavigator: true).pop();
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('⚠️ خطأ أثناء التوليد: $e'),
              backgroundColor: Colors.red,
            ),
          );
        }
      }
      return;
    }

    if (_selectedDocType == 'ai_smart_report') {
      if (_aiReportBodyController.text.trim().isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content:
                Text('⚠️ صِغ التقرير أولاً عبر الذكاء الاصطناعي أو اكتب نصه.'),
            backgroundColor: Colors.orange,
          ),
        );
        return;
      }
      await _saveCurrentAiReportToMemory();
      final String rTitle = _aiReportTitleController.text.trim().isNotEmpty
          ? _aiReportTitleController.text.trim()
          : 'تقرير إداري وتربوي';
      final String recipientText = _aiTargetDestination == 'director'
          ? 'السيد مدير $_schoolName'
          : (_aiTargetDestination == 'directorate'
              ? 'السيد(ة) المدير(ة) الإقليمي(ة) ب$_regionInfo (تحت إشراف السيد مدير المؤسسة)'
              : 'ملف الحراسة العامة للخارجية (حفظ وأرشفة)');
      final String safeTitle =
          rTitle.replaceAll(RegExp(r'[\\/*?:"<>|\s]+'), '_');
      final String fileName =
          '${safeTitle}_${DateFormat('yyyyMMdd_HHmm').format(DateTime.now())}.pdf';

      bool isCancelled = false;
      _showLoading(
          () => isCancelled = true, 'جاري توليد التقرير الرسمي باللوغو...');
      try {
        final String outputPath =
            '${Directory.systemTemp.path}${Platform.pathSeparator}$fileName';
        await WeeklyAbsenceBridgeService.generateAdminDocumentPdf(
          actionType: 'ai_smart_report',
          docTitle: rTitle,
          outputPdfPath: outputPath,
          extraData: {
            'ai_report_title': rTitle,
            'ai_recipient': recipientText,
            'ai_report_body': _aiReportBodyController.text.trim(),
            'ai_sender_role': 'الحارس العام للخارجية',
            'school_year': _getCurrentSchoolYear(_noticeDate),
            'notice_date': DateFormat('yyyy/MM/dd').format(_noticeDate),
          },
        );
        if (!isCancelled && mounted) {
          Navigator.of(context, rootNavigator: true).pop();
        }
        if (!isCancelled && await File(outputPath).exists()) {
          await _handlePdfOutputChoice(
            tempPath: outputPath,
            fileName: fileName,
            docType: 'ai_smart_report',
            docTitle: rTitle,
            archiveMessage: 'الجهة: $recipientText',
            recipientName: recipientText,
            extraArchive: {'destination': _aiTargetDestination},
          );
        }
      } catch (e) {
        if (!isCancelled && mounted) {
          Navigator.of(context, rootNavigator: true).pop();
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
                content: Text('⚠️ خطأ أثناء التوليد: $e'),
                backgroundColor: Colors.red),
          );
        }
      }
      return;
    }

    if (!isBlank && _selectedStudents.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text(
                '⚠️ المرجو اختيار تلميذ واحد على الأقل أو الضغط على "نموذج فارغ"')),
      );
      return;
    }

    final String manualTitle = ((_selectedDocType == 'student_list_sheet' ||
                _selectedDocType == 'attendance_list_sheet') &&
            _customTitleController.text.trim().isNotEmpty)
        ? _customTitleController.text.trim()
        : cleanTitle;

    final String firstClass = _selectedStudents.isNotEmpty
        ? (Map<String, dynamic>.from(_selectedStudents.first as Map)['class'] ??
                '')
            .toString()
        : '';

    bool isCancelled = false;
    final String safeFileTitle =
        manualTitle.replaceAll(RegExp(r'[\\/*?:"<>|\s]+'), '_');
    String firstStudentName = '';
    if (_selectedStudents.isNotEmpty) {
      final firstMap =
          Map<String, dynamic>.from(_selectedStudents.first as Map);
      firstStudentName = (firstMap['full_name'] ?? firstMap['name'] ?? '')
          .toString()
          .replaceAll(' ', '_');
    }
    final String suffix = isBlank
        ? 'نموذج_فارغ'
        : (_selectedStudents.length == 1
            ? firstStudentName
            : 'دفعة_${_selectedStudents.length}');
    final String fileName = '${safeFileTitle}_$suffix.pdf';

    _showLoading(() => isCancelled = true, 'جاري توليد: $manualTitle...');

    try {
      final String outputPath =
          '${Directory.systemTemp.path}${Platform.pathSeparator}$fileName';

      final List<dynamic> enrichedStudents = _selectedStudents.map((st) {
        final m = Map<String, dynamic>.from(st as Map);
        final code =
            (m['code'] ?? m['massar'] ?? '').toString().trim().toUpperCase();
        final Set<String> allPhones = {};

        void collectPhones(Map<dynamic, dynamic> source) {
          source.forEach((k, v) {
            final keyLow = k.toString().toLowerCase();
            if (keyLow.contains('phone') ||
                keyLow.contains('tel') ||
                keyLow.contains('gsm') ||
                keyLow.contains('هاتف')) {
              final raw = (v ?? '').toString().trim();
              if (raw.isNotEmpty && raw != 'غير متوفر' && raw != 'nan') {
                final extracted = extractPhoneNumbers(raw);
                if (extracted.isNotEmpty) {
                  allPhones.addAll(extracted);
                } else {
                  allPhones.add(raw);
                }
              }
            }
          });
        }

        collectPhones(m);
        if (globalTuteursDb.containsKey(code)) {
          final tMap = globalTuteursDb[code]!;
          collectPhones(tMap);
          tMap.forEach((k, v) {
            if (v.trim().isNotEmpty && v.trim() != 'غير متوفر') {
              final existing = (m[k] ?? '').toString().trim();
              if (existing.isEmpty || existing == 'غير متوفر') {
                m[k] = v.trim();
              }
            }
          });
        }

        if (allPhones.isNotEmpty) {
          m['all_phones'] = allPhones.join(' / ');
          m['phone'] = allPhones.join(' / ');
        }
        return m;
      }).toList();

      final bool keepStudentInfoWhenBlank = const {
        'absence_notice',
        'non_attendance_notice',
        'interruption_notice',
        'strikeoff_notice',
        'ponctuality_notice',
        'good_behavior_notice',
        'dropout_parent_consent',
      }.contains(_selectedDocType);

      await WeeklyAbsenceBridgeService.generateAdminDocumentPdf(
        actionType: _selectedDocType,
        docTitle: manualTitle,
        outputPdfPath: outputPath,
        extraData: {
          'is_blank': isBlank,
          'custom_list_title': manualTitle,
          'students':
              (isBlank && !keepStudentInfoWhenBlank) ? [] : enrichedStudents,
          'selected_class':
              _selectedClass == 'الكل' ? firstClass : _selectedClass,
          'teacher': _selectedTeacher,
          'semester': _selectedSemester,
          'school_year': _getCurrentSchoolYear(_noticeDate),
          'notice_date': DateFormat('yyyy/MM/dd').format(_noticeDate),
          'secondary_date': DateFormat('yyyy/MM/dd').format(_secondaryDate),
          'timetable': globalTimetableRows,
        },
      );

      if (!isCancelled && mounted) {
        Navigator.of(context, rootNavigator: true).pop();
      }
      if (!isCancelled && await File(outputPath).exists()) {
        final List<String> studentNamesList = isBlank
            ? []
            : _selectedStudents
                .map((st) {
                  final m = Map<String, dynamic>.from(st as Map);
                  final nm =
                      (m['full_name'] ?? m['name'] ?? '').toString().trim();
                  final cl = (m['class'] ?? '').toString().trim();
                  return cl.isNotEmpty ? '$nm ($cl)' : nm;
                })
                .where((s) => s.isNotEmpty)
                .toList();

        final String studentsDisplay = isBlank
            ? 'نموذج فارغ (يدوي)'
            : (studentNamesList.length <= 4
                ? studentNamesList.join(' ، ')
                : '${studentNamesList.take(3).join(' ، ')} (+${studentNamesList.length - 3} آخرين)');

        final String teacherInfo = _selectedTeacher.trim();
        final String resolvedClass = _selectedClass != 'الكل'
            ? _selectedClass
            : _selectedStudents
                .map((s) => ((s as Map)['class'] ?? '').toString().trim())
                .where((c) => c.isNotEmpty)
                .toSet()
                .join('، ');

        final List<String> msgParts = [];
        if (teacherInfo.isNotEmpty) msgParts.add('الأستاذ(ة): $teacherInfo');
        msgParts.add('التلميذ(ة): $studentsDisplay');
        if (resolvedClass.isNotEmpty) msgParts.add('القسم: $resolvedClass');

        await _handlePdfOutputChoice(
          tempPath: outputPath,
          fileName: fileName,
          docType: _selectedDocType,
          docTitle: manualTitle,
          archiveMessage: msgParts.join(' | '),
          recipientName: studentsDisplay,
          className: resolvedClass,
          extraArchive: {
            'is_blank': isBlank,
            'teacher': teacherInfo,
            'students_names': studentNamesList,
            'students_count': isBlank ? 0 : _selectedStudents.length,
          },
        );
      }
    } catch (e) {
      if (!isCancelled && mounted) {
        Navigator.of(context, rootNavigator: true).pop();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text('⚠️ خطأ أثناء التوليد: $e'),
              backgroundColor: Colors.red),
        );
      }
    }
  }

  Future<void> _runWeeklyGeneration(List<String> classes,
      {required bool isCustom}) async {
    int daysToMonday = _noticeDate.weekday - DateTime.monday;
    DateTime mondayDate = _noticeDate.subtract(
      Duration(days: daysToMonday >= 0 ? daysToMonday : 7 + daysToMonday),
    );
    final String modeLabel =
        isCustom ? 'مخصصة (باستعمال الزمن)' : 'عامة (8 حصص)';
    final String stamp =
        DateFormat('yyyy-MM-dd_HH-mm-ss').format(DateTime.now());
    final String fileName = isCustom
        ? 'أوراق_الغياب_الأسبوعية_مخصصة_$stamp.pdf'
        : 'أوراق_الغياب_الأسبوعية_عامة_$stamp.pdf';

    bool isCancelled = false;
    _showLoading(() => isCancelled = true,
        'جاري توليد أوراق الغياب الأسبوعية $modeLabel (${classes.length} قسم)...');

    try {
      final String outputPath =
          '${Directory.systemTemp.path}${Platform.pathSeparator}$fileName';
      await WeeklyAbsenceBridgeService.generateWeeklyPdfWithPython(
        startDateStr: DateFormat('yyyy-MM-dd').format(mondayDate),
        selectedClasses: classes,
        studentsData: globalStudentsData,
        timetableData: isCustom ? globalTimetableRows : const [],
        action: 'generate',
        templateType: isCustom ? 'custom' : 'standard',
        outputPdfPath: outputPath,
        suspendedNames: _suspendedStudentsNames.toList(),
      );
      if (!isCancelled && mounted) {
        Navigator.of(context, rootNavigator: true).pop();
      }
      if (!isCancelled && await File(outputPath).exists()) {
        final String docTitle = isCustom
            ? 'أوراق الغياب الأسبوعية (مخصصة)'
            : 'أوراق الغياب الأسبوعية (عامة - 8 حصص)';
        final String wType =
            isCustom ? 'weekly_absence_custom' : 'weekly_absence_general';

        await _handlePdfOutputChoice(
          tempPath: outputPath,
          fileName: fileName,
          docType: wType,
          docTitle: docTitle,
          archiveMessage: 'الأقسام (${classes.length}): ${classes.join(" ، ")}',
          className: classes.join(', '),
          extraArchive: {'is_custom': isCustom},
        );
      }
    } catch (e) {
      if (!isCancelled && mounted) {
        Navigator.of(context, rootNavigator: true).pop();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text('⚠️ خطأ أثناء التوليد: $e'),
              backgroundColor: Colors.red),
        );
      }
    }
  }

  int _compareClassCodes(String a, String b) {
    final reg = RegExp(r'^(\D*)(\d+)(.*)$');
    final ma = reg.firstMatch(a);
    final mb = reg.firstMatch(b);
    if (ma != null && mb != null && ma.group(1) == mb.group(1)) {
      final na = int.tryParse(ma.group(2)!) ?? 0;
      final nb = int.tryParse(mb.group(2)!) ?? 0;
      if (na != nb) return na.compareTo(nb);
    }
    return a.compareTo(b);
  }

  String _detectLevelLabel(String cls) {
    final up = cls.trim().toUpperCase();
    if (up.contains('2BAC') || up.contains('2-BAC') || up.startsWith('2')) {
      return 'الثانية بكالوريا';
    }
    if (up.contains('1BAC') || up.contains('1-BAC') || up.startsWith('1')) {
      return 'الأولى بكالوريا';
    }
    if (up.contains('TC') || up.startsWith('T')) {
      return 'الجذع المشترك';
    }
    return 'مستويات أخرى';
  }

  String _detectStreamLabel(String cls) {
    final up = cls.trim().toUpperCase();
    if (up.contains('TC') || up.startsWith('T')) {
      if (up.contains('LSH') ||
          up.contains('CA') ||
          up.contains('LA') ||
          up.contains('LF') ||
          up.contains('AF')) {
        return 'الآداب والعلوم الإنسانية';
      }
      if (up.contains('CS') || up.contains('SF') || up.contains('SE')) {
        return 'العلوم';
      }
      if (up.contains('CT')) return 'التكنولوجي';
      return 'شعب أخرى';
    }
    if (up.contains('1BAC') || up.contains('1-BAC') || up.startsWith('1')) {
      if (up.contains('SM')) return 'العلوم الرياضية';
      if (up.contains('SE')) return 'العلوم التجريبية';
      if (up.contains('SH') ||
          up.contains('SA') ||
          up.contains('LA') ||
          up.contains('LF') ||
          up.contains('LSH')) {
        return 'الآداب والعلوم الإنسانية';
      }
      if (up.contains('STE') || up.contains('STM'))
        return 'العلوم والتكنولوجيات';
      return 'شعب أخرى';
    }
    if (up.contains('2BAC') || up.contains('2-BAC') || up.startsWith('2')) {
      if (up.contains('PC')) return 'العلوم الفيزيائية';
      if (up.contains('SVT')) return 'علوم الحياة والأرض';
      if (up.contains('SM')) return 'العلوم الرياضية';
      if (up.contains('SE')) return 'العلوم التجريبية';
      if (up.contains('SH') ||
          up.contains('SA') ||
          up.contains('LA') ||
          up.contains('LF') ||
          up.contains('LSH')) {
        return 'الآداب والعلوم الإنسانية';
      }
      if (up.contains('STE') || up.contains('STM'))
        return 'العلوم والتكنولوجيات';
      return 'شعب أخرى';
    }
    return 'عام';
  }

  Future<void> _loadAiReportMemory() async {
    final prefs = await SharedPreferences.getInstance();
    final schoolCode = (prefs.getString('school_code') ?? 'XYZ').trim();
    final localRaw = prefs.getString('ai_report_memory_$schoolCode');
    if (localRaw != null && localRaw.isNotEmpty) {
      try {
        if (mounted)
          setState(() =>
              _aiLearnedMemory = List<dynamic>.from(jsonDecode(localRaw)));
      } catch (_) {}
    }
    try {
      final doc = await FirebaseFirestore.instance
          .collection('schools')
          .doc(schoolCode)
          .collection('ai_memory')
          .doc('reports_style')
          .get();
      if (doc.exists && doc.data()?['examples'] is List) {
        final cloudList = List<dynamic>.from(doc.data()!['examples']);
        await prefs.setString(
            'ai_report_memory_$schoolCode', jsonEncode(cloudList));
        if (mounted) setState(() => _aiLearnedMemory = cloudList);
      }
    } catch (_) {}
  }

  Future<void> _saveCurrentAiReportToMemory() async {
    final title = _aiReportTitleController.text.trim();
    final body = _aiReportBodyController.text.trim();
    if (body.isEmpty) return;

    final prefs = await SharedPreferences.getInstance();
    final schoolCode = (prefs.getString('school_code') ?? 'XYZ').trim();

    _aiLearnedMemory
        .removeWhere((e) => (e['body'] ?? '').toString().trim() == body);
    _aiLearnedMemory.insert(0, {
      'prompt': _aiInputController.text.trim(),
      'destination': _aiTargetDestination,
      'title': title,
      'body': body,
      'date': DateFormat('yyyy-MM-dd').format(DateTime.now()),
    });
    if (_aiLearnedMemory.length > 20) {
      _aiLearnedMemory = _aiLearnedMemory.sublist(0, 20);
    }

    await prefs.setString(
        'ai_report_memory_$schoolCode', jsonEncode(_aiLearnedMemory));
    try {
      await FirebaseFirestore.instance
          .collection('schools')
          .doc(schoolCode)
          .collection('ai_memory')
          .doc('reports_style')
          .set({
        'examples': _aiLearnedMemory,
        'updated_at': FieldValue.serverTimestamp()
      }, SetOptions(merge: true));
    } catch (_) {}
  }

  Future<void> _generateReportWithAi() async {
    final userInput = _aiInputController.text.trim();
    if (userInput.isEmpty && _aiAttachedAudioPath == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content:
                Text('⚠️ اكتب الوقائع بالدارجة أو أرفق تسجيلاً صوتياً أولاً.'),
            backgroundColor: Colors.orange),
      );
      return;
    }

    setState(() => _isAiGenerating = true);
    try {
      final destLabel = _aiTargetDestination == 'director'
          ? 'السيد مدير المؤسسة'
          : (_aiTargetDestination == 'directorate'
              ? 'السيد(ة) المدير(ة) الإقليمي(ة) لوزارة التربية الوطنية'
              : 'أرشيف الحراسة العامة للخارجية');

      final historySamples = _aiLearnedMemory.take(4).map((e) {
        return '- الموضوع: ${e['title']} | الجهة: ${e['destination']}\nالنص المعتمد سابقاً:\n${e['body']}';
      }).join('\n\n');

      final systemPrompt = '''
أنت خبير في الصياغة الإدارية والتربوية بالمملكة المغربية (وزارة التربية الوطنية والتعليم الأولي والرياضة - الحراسة العامة للخارجية).
المطلوب: حوّل المعطيات أو التسجيل الصوتي المقدم بالدارجة المغربية أو العربية إلى تقرير إداري رسمي رصين ومكتمل الأركان.
المؤسسة: $_schoolName | المديرية: $_regionInfo
الجهة الموجه إليها التقرير: $destLabel

${historySamples.isNotEmpty ? 'أسلوب وتراكمات تقارير المؤسسة السابقة (تعلّم منها نفس الأسلوب الإداري):\n$historySamples\n' : ''}
أرجع النتيجة بصيغة JSON فقط بهذا الشكل بدون أي نص خارجي:
{"title": "عنوان التقرير الإداري المختصر", "body": "نص التقرير الإداري الكامل بدون تكرار الترويسة أو التوقيع في الأسفل"}
''';

      Uint8List? audioBytes;
      String? audioMime;
      if (_aiAttachedAudioPath != null &&
          await File(_aiAttachedAudioPath!).exists()) {
        audioBytes = await File(_aiAttachedAudioPath!).readAsBytes();
        final ext = _aiAttachedAudioPath!.split('.').last.toLowerCase();
        audioMime = ext == 'mp3'
            ? 'audio/mp3'
            : (ext == 'wav'
                ? 'audio/wav'
                : (ext == 'ogg' ? 'audio/ogg' : 'audio/mp4'));
      }

      String rawText = await CloudAiService.generateText(
        '$systemPrompt\n\nالمعطيات بالدارجة / العربية:\n$userInput',
        jsonMode: true,
        mediaBytes: audioBytes,
        mediaMimeType: audioMime,
      );
      rawText = rawText.replaceAll('```json', '').replaceAll('```', '').trim();

      String parsedTitle = _aiReportTitleController.text.trim();
      String parsedBody = rawText;
      try {
        final jsonMap = jsonDecode(rawText) as Map<String, dynamic>;
        if ((jsonMap['title'] ?? '').toString().trim().isNotEmpty) {
          parsedTitle = jsonMap['title'].toString().trim();
        }
        if ((jsonMap['body'] ?? '').toString().trim().isNotEmpty) {
          parsedBody = jsonMap['body'].toString().trim();
        }
      } catch (_) {}

      if (mounted) {
        setState(() {
          _aiReportTitleController.text = parsedTitle;
          _aiReportBodyController.text = parsedBody;
        });
        await _saveCurrentAiReportToMemory();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
                content: Text('✅ تم صياغة التقرير وحفظه في ذاكرة التعلم الذكي'),
                backgroundColor: Colors.green),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text('❌ خطأ أثناء التوليد بالذكاء الاصطناعي: $e'),
              backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _isAiGenerating = false);
    }
  }

  Future<void> _sendAiReportToDirectorWhatsApp() async {
    final prefs = await SharedPreferences.getInstance();
    final dirPhone = (prefs.getString('admin_dir') ?? '').trim();
    if (dirPhone.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content:
                  Text('⚠️ رقم هاتف السيد المدير غير مسجل في أرقام الإدارة.'),
              backgroundColor: Colors.orange),
        );
      }
      return;
    }
    String clean = dirPhone.replaceAll(RegExp(r'\D'), '');
    if (clean.startsWith('0')) clean = '212${clean.substring(1)}';
    final msg =
        '*${_aiReportTitleController.text.trim()}*\n\n${_aiReportBodyController.text.trim()}\n\n$_schoolName';
    await launchUrl(
        Uri.parse('https://wa.me/$clean?text=${Uri.encodeComponent(msg)}'),
        mode: LaunchMode.externalApplication);
  }

  Widget _buildAiSmartReportPanel() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            ChoiceChip(
              label: const Text('👔 إرسال للمدير',
                  style: TextStyle(fontSize: 11.5)),
              selected: _aiTargetDestination == 'director',
              selectedColor: const Color(0xFF34D399),
              backgroundColor: const Color(0xFF111827),
              labelStyle: TextStyle(
                  color: _aiTargetDestination == 'director'
                      ? Colors.black
                      : Colors.white,
                  fontWeight: FontWeight.bold),
              onSelected: (_) =>
                  setState(() => _aiTargetDestination = 'director'),
            ),
            ChoiceChip(
              label: const Text('🏫 حفظ بالحراسة العامة',
                  style: TextStyle(fontSize: 11.5)),
              selected: _aiTargetDestination == 'guard',
              selectedColor: const Color(0xFF34D399),
              backgroundColor: const Color(0xFF111827),
              labelStyle: TextStyle(
                  color: _aiTargetDestination == 'guard'
                      ? Colors.black
                      : Colors.white,
                  fontWeight: FontWeight.bold),
              onSelected: (_) => setState(() => _aiTargetDestination = 'guard'),
            ),
            ChoiceChip(
              label: const Text('🏛️ المديرية الإقليمية',
                  style: TextStyle(fontSize: 11.5)),
              selected: _aiTargetDestination == 'directorate',
              selectedColor: const Color(0xFF34D399),
              backgroundColor: const Color(0xFF111827),
              labelStyle: TextStyle(
                  color: _aiTargetDestination == 'directorate'
                      ? Colors.black
                      : Colors.white,
                  fontWeight: FontWeight.bold),
              onSelected: (_) =>
                  setState(() => _aiTargetDestination = 'directorate'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          '🧠 الذاكرة التراكمية: ${_aiLearnedMemory.length} تقرير سابق (يتعلم أسلوبك تلقائياً) | 🎙️ استعمل ميكروفون الهاتف أو Win+H بالويندوز للإملاء الصوتي بالدارجة',
          style: const TextStyle(color: Color(0xFF93C5FD), fontSize: 11),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _aiInputController,
          maxLines: 4,
          style: const TextStyle(color: Colors.white, fontSize: 12),
          decoration: InputDecoration(
            labelText: 'حكي الواقعة بالدارجة المغربية أو بالصوت...',
            hintText:
                'مثال: اليوم مع العشرة فالقسم TCSF-2 تلميذ سميتو ... جبد التلفون ودار الفوضى...',
            hintStyle: const TextStyle(color: Colors.white38, fontSize: 11),
            filled: true,
            fillColor: const Color(0xFF111827),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            ElevatedButton.icon(
              onPressed: () async {
                const audioGroup = XTypeGroup(
                    label: 'Audio Files',
                    extensions: ['m4a', 'mp3', 'ogg', 'wav', 'aac']);
                final XFile? file =
                    await openFile(acceptedTypeGroups: [audioGroup]);
                if (file != null) {
                  setState(() {
                    _aiAttachedAudioPath = file.path;
                    _aiAttachedAudioName = file.name;
                  });
                }
              },
              icon: const Icon(Icons.mic, size: 16, color: Colors.white),
              label: Text(_aiAttachedAudioName ?? 'إرفاق تسجيل صوتي (أوديو)',
                  style: const TextStyle(color: Colors.white, fontSize: 11.5)),
              style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF4B5563)),
            ),
            if (_aiAttachedAudioPath != null)
              IconButton(
                icon: const Icon(Icons.close, color: Colors.redAccent),
                onPressed: () => setState(() {
                  _aiAttachedAudioPath = null;
                  _aiAttachedAudioName = null;
                }),
              ),
            ElevatedButton.icon(
              onPressed: _isAiGenerating ? null : _generateReportWithAi,
              icon: _isAiGenerating
                  ? const SizedBox(
                      width: 15,
                      height: 15,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Colors.black))
                  : const Icon(Icons.auto_awesome,
                      size: 16, color: Colors.black),
              label: Text(
                  _isAiGenerating
                      ? 'جاري الصياغة...'
                      : 'صياغة التقرير بالذكاء الاصطناعي',
                  style: const TextStyle(
                      color: Colors.black,
                      fontWeight: FontWeight.bold,
                      fontSize: 12)),
              style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFFDE047)),
            ),
          ],
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _aiReportTitleController,
          style: const TextStyle(
              color: Color(0xFFFDE047),
              fontSize: 12.5,
              fontWeight: FontWeight.bold),
          decoration: InputDecoration(
            labelText: 'عنوان التقرير الرسمي (قابل للتعديل)',
            filled: true,
            fillColor: const Color(0xFF111827),
            isDense: true,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _aiReportBodyController,
          maxLines: 7,
          style:
              const TextStyle(color: Colors.white, fontSize: 12.5, height: 1.5),
          decoration: InputDecoration(
            labelText:
                'نص التقرير المصاغ (قابل للمراجعة والتعديل قبل الاستخراج)',
            filled: true,
            fillColor: const Color(0xFF111827),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
          ),
        ),
        if (_aiReportBodyController.text.trim().isNotEmpty &&
            _aiTargetDestination == 'director') ...[
          const SizedBox(height: 8),
          ElevatedButton.icon(
            onPressed: _sendAiReportToDirectorWhatsApp,
            icon: const Icon(Icons.chat, size: 15, color: Colors.white),
            label: const Text('إرسال فوري للسيد المدير (واتساب)',
                style: TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.bold)),
            style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF25D366)),
          ),
        ],
      ],
    );
  }

  Widget _buildSuspendedStudentsPanel() {
    final List<dynamic> pool = globalStudentsData.where((raw) {
      if (raw is! Map) return false;
      final cls = (raw['class'] ?? '').toString().trim();
      if (_selectedWeeklyClasses.isNotEmpty &&
          !_selectedWeeklyClasses.contains(cls)) {
        return false;
      }
      if (_suspendedSearchQuery.trim().isEmpty) return true;
      final q = _normText(_suspendedSearchQuery);
      final nm = _normText((raw['full_name'] ?? raw['name'] ?? '').toString());
      final cd = _normText((raw['code'] ?? raw['massar'] ?? '').toString());
      return nm.contains(q) || cd.contains(q);
    }).toList();

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: const Color(0xFF111827),
        borderRadius: BorderRadius.circular(8),
        border:
            Border.all(color: const Color(0xFFF59E0B).withValues(alpha: 0.7)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.pause_circle_filled,
                  color: Color(0xFFF59E0B), size: 17),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'موقوف للتسوية (${_suspendedStudentsNames.length})',
                  style: const TextStyle(
                      color: Color(0xFFFDE047),
                      fontWeight: FontWeight.bold,
                      fontSize: 12),
                ),
              ),
              if (_suspendedStudentsNames.isNotEmpty)
                TextButton(
                  style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      minimumSize: const Size(0, 24)),
                  onPressed: () =>
                      setState(() => _suspendedStudentsNames.clear()),
                  child: const Text('تفريغ',
                      style: TextStyle(color: Color(0xFFF87171), fontSize: 11)),
                ),
            ],
          ),
          const SizedBox(height: 6),
          TextField(
            controller: _suspendedSearchController,
            focusNode: _suspendedSearchFocusNode,
            style: const TextStyle(color: Colors.white, fontSize: 12),
            decoration: InputDecoration(
              labelText:
                  'موقوف للتسوية — ابحث بالاسم واضغط Space للإضافة الفورية',
              labelStyle: const TextStyle(color: Colors.white70, fontSize: 11),
              prefixIcon:
                  const Icon(Icons.search, color: Color(0xFFF59E0B), size: 18),
              filled: true,
              fillColor: const Color(0xFF1F2937),
              isDense: true,
              border:
                  OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
            ),
            onChanged: (val) {
              if (val.endsWith(' ') && val.trim().isNotEmpty) {
                final q = _normText(val.trim());
                final match = globalStudentsData.firstWhere(
                  (raw) {
                    if (raw is! Map) return false;
                    final cls = (raw['class'] ?? '').toString().trim();
                    if (_selectedWeeklyClasses.isNotEmpty &&
                        !_selectedWeeklyClasses.contains(cls)) {
                      return false;
                    }
                    final nm = _normText(
                        (raw['full_name'] ?? raw['name'] ?? '').toString());
                    final cd = _normText(
                        (raw['code'] ?? raw['massar'] ?? '').toString());
                    return nm.contains(q) || cd.contains(q);
                  },
                  orElse: () => null,
                );
                if (match is Map) {
                  final fullName = (match['full_name'] ?? match['name'] ?? '')
                      .toString()
                      .trim();
                  if (fullName.isNotEmpty) {
                    setState(() {
                      _suspendedStudentsNames.add(fullName);
                      _suspendedSearchQuery = '';
                      _suspendedSearchController.clear();
                    });
                    _suspendedSearchFocusNode.requestFocus();
                    return;
                  }
                }
              }
              setState(() => _suspendedSearchQuery = val.trim());
            },
          ),
          if (_suspendedSearchQuery.isNotEmpty && pool.isNotEmpty) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: pool.take(6).map((st) {
                final m = Map<String, dynamic>.from(st as Map);
                final nm =
                    (m['full_name'] ?? m['name'] ?? '').toString().trim();
                final cls = (m['class'] ?? '').toString().trim();
                return ActionChip(
                  backgroundColor: const Color(0xFF374151),
                  label: Text('$nm ($cls)',
                      style:
                          const TextStyle(color: Colors.white, fontSize: 10.5)),
                  onPressed: () {
                    setState(() {
                      _suspendedStudentsNames.add(nm);
                      _suspendedSearchQuery = '';
                      _suspendedSearchController.clear();
                    });
                    _suspendedSearchFocusNode.requestFocus();
                  },
                );
              }).toList(),
            ),
          ],
          if (_suspendedStudentsNames.isNotEmpty) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: _suspendedStudentsNames.map((nm) {
                return Chip(
                  backgroundColor: const Color(0xFFE5E7EB),
                  label: Text('* $nm',
                      style: const TextStyle(
                          color: Colors.black,
                          fontSize: 10.5,
                          fontWeight: FontWeight.bold)),
                  deleteIconColor: const Color(0xFFB91C1C),
                  onDeleted: () =>
                      setState(() => _suspendedStudentsNames.remove(nm)),
                );
              }).toList(),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildHierarchicalWeeklyClassesSelector(List<String> allClasses) {
    final List<String> levelOrder = [
      'الجذع المشترك',
      'الأولى بكالوريا',
      'الثانية بكالوريا',
      'مستويات أخرى',
    ];

    final Map<String, Map<String, List<String>>> tree = {};
    for (final cls in allClasses) {
      final lvl = _detectLevelLabel(cls);
      final stm = _detectStreamLabel(cls);
      tree.putIfAbsent(lvl, () => {});
      tree[lvl]!.putIfAbsent(stm, () => []).add(cls);
    }

    tree.forEach((_, streamsMap) {
      streamsMap.forEach((_, clsList) => clsList.sort(_compareClassCodes));
    });

    final sortedLevels = tree.keys.toList()
      ..sort((a, b) => levelOrder.indexOf(a).compareTo(levelOrder.indexOf(b)));

    if (allClasses.isEmpty) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: const Color(0xFF111827),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: const Color(0xFF374151)),
        ),
        child: const Text('لا توجد أقسام مستوردة بعد',
            style: TextStyle(color: Colors.grey)),
      );
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: const Color(0xFF111827),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFF374151)),
      ),
      child: Column(
        children: sortedLevels.map((lvl) {
          final streamsMap = tree[lvl]!;
          final List<String> allLevelClasses =
              streamsMap.values.expand((e) => e).toList();
          final int selectedInLevel = allLevelClasses
              .where((c) => _selectedWeeklyClasses.contains(c))
              .length;
          final bool isLevelExpanded = _expandedWeeklyLevels.contains(lvl);

          return Container(
            margin: const EdgeInsets.only(bottom: 6),
            decoration: BoxDecoration(
              color: const Color(0xFF1F2937),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: selectedInLevel > 0
                    ? const Color(0xFF34D399)
                    : const Color(0xFF374151),
              ),
            ),
            child: Column(
              children: [
                // 1. شريط المستوى (جدع مشترك / أولى بكالوريا / ثانية بكالوريا)
                InkWell(
                  onTap: () => setState(() {
                    if (isLevelExpanded) {
                      _expandedWeeklyLevels.remove(lvl);
                    } else {
                      _expandedWeeklyLevels.add(lvl);
                    }
                  }),
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    child: Row(
                      children: [
                        Icon(
                          isLevelExpanded
                              ? Icons.expand_more
                              : Icons.chevron_left,
                          color: const Color(0xFFFDE047),
                          size: 20,
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            '$lvl ($selectedInLevel / ${allLevelClasses.length})',
                            style: const TextStyle(
                              color: Color(0xFFFDE047),
                              fontWeight: FontWeight.bold,
                              fontSize: 12.5,
                            ),
                          ),
                        ),
                        TextButton(
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            minimumSize: const Size(0, 26),
                          ),
                          onPressed: () => setState(() {
                            if (selectedInLevel == allLevelClasses.length) {
                              _selectedWeeklyClasses.removeAll(allLevelClasses);
                            } else {
                              _selectedWeeklyClasses.addAll(allLevelClasses);
                            }
                          }),
                          child: Text(
                            selectedInLevel == allLevelClasses.length
                                ? 'إلغاء المستوى'
                                : 'تحديد المستوى',
                            style: const TextStyle(
                                color: Color(0xFF38BDF8), fontSize: 11),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                // 2. الشعب داخل المستوى (علوم / آداب...)
                if (isLevelExpanded)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(10, 0, 14, 8),
                    child: Column(
                      children: streamsMap.entries.map((stEntry) {
                        final String streamName = stEntry.key;
                        final List<String> streamClasses = stEntry.value;
                        final String streamKey = '$lvl|$streamName';
                        final int selectedInStream = streamClasses
                            .where((c) => _selectedWeeklyClasses.contains(c))
                            .length;
                        final bool isStreamExpanded =
                            _expandedWeeklyStreams.contains(streamKey) ||
                                streamsMap.length == 1;

                        return Container(
                          margin: const EdgeInsets.only(top: 5),
                          decoration: BoxDecoration(
                            color: const Color(0xFF111827),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                              color: selectedInStream > 0
                                  ? const Color(0xFF10B981)
                                  : const Color(0xFF374151),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              InkWell(
                                onTap: () => setState(() {
                                  if (isStreamExpanded) {
                                    _expandedWeeklyStreams.remove(streamKey);
                                  } else {
                                    _expandedWeeklyStreams.add(streamKey);
                                  }
                                }),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 5),
                                  child: Row(
                                    children: [
                                      Icon(
                                        isStreamExpanded
                                            ? Icons.folder_open
                                            : Icons.folder,
                                        color: const Color(0xFF38BDF8),
                                        size: 16,
                                      ),
                                      const SizedBox(width: 6),
                                      Expanded(
                                        child: Text(
                                          '$streamName ($selectedInStream / ${streamClasses.length})',
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontWeight: FontWeight.bold,
                                            fontSize: 11.5,
                                          ),
                                        ),
                                      ),
                                      TextButton(
                                        style: TextButton.styleFrom(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 6),
                                          minimumSize: const Size(0, 24),
                                        ),
                                        onPressed: () => setState(() {
                                          if (selectedInStream ==
                                              streamClasses.length) {
                                            _selectedWeeklyClasses
                                                .removeAll(streamClasses);
                                          } else {
                                            _selectedWeeklyClasses
                                                .addAll(streamClasses);
                                          }
                                        }),
                                        child: Text(
                                          selectedInStream ==
                                                  streamClasses.length
                                              ? 'إلغاء'
                                              : 'تحديد الشعبة',
                                          style: const TextStyle(
                                              color: Color(0xFF34D399),
                                              fontSize: 10.5),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),

                              // 3. الأقسام داخل الشعبة
                              if (isStreamExpanded)
                                Padding(
                                  padding:
                                      const EdgeInsets.fromLTRB(8, 2, 8, 8),
                                  child: Wrap(
                                    spacing: 6,
                                    runSpacing: 6,
                                    children: streamClasses.map((cls) {
                                      final bool isSel =
                                          _selectedWeeklyClasses.contains(cls);
                                      return FilterChip(
                                        label: Text(
                                          cls,
                                          style: TextStyle(
                                            color: isSel
                                                ? Colors.black
                                                : Colors.white,
                                            fontWeight: FontWeight.bold,
                                            fontSize: 11.5,
                                          ),
                                        ),
                                        selected: isSel,
                                        selectedColor: const Color(0xFF34D399),
                                        checkmarkColor: Colors.black,
                                        backgroundColor:
                                            const Color(0xFF1F2937),
                                        onSelected: (val) => setState(() {
                                          if (val) {
                                            _selectedWeeklyClasses.add(cls);
                                          } else {
                                            _selectedWeeklyClasses.remove(cls);
                                          }
                                        }),
                                      );
                                    }).toList(),
                                  ),
                                ),
                            ],
                          ),
                        );
                      }).toList(),
                    ),
                  ),
              ],
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildStudentsChecklist(List<dynamic> filteredStudents) {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF111827),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFF374151)),
      ),
      child: filteredStudents.isEmpty
          ? const Center(
              child: Text('لا توجد نتائج مطابقة',
                  style: TextStyle(color: Colors.grey, fontSize: 12)))
          : ListView.builder(
              itemCount: filteredStudents.length,
              itemBuilder: (_, idx) {
                final st =
                    Map<String, dynamic>.from(filteredStudents[idx] as Map);
                final name = (st['full_name'] ?? st['name'] ?? '').toString();
                final cls = (st['class'] ?? '').toString();
                final code = (st['code'] ?? st['massar'] ?? '').toString();
                return CheckboxListTile(
                  dense: true,
                  value: _isStudentSelected(st),
                  activeColor: const Color(0xFF10B981),
                  title: Text(
                    '${idx + 1}. $name',
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.bold),
                  ),
                  subtitle: Text(
                    'القسم: $cls  |  مسار: $code',
                    style: const TextStyle(color: Colors.white60, fontSize: 10),
                  ),
                  onChanged: (_) => _toggleStudent(st),
                );
              },
            ),
    );
  }

  Widget _buildSupportMinutesPanel(List<String> allClasses) {
    final allTeachers = _getAllTeachersList();
    final String? validTeacher =
        (_supportTeacher.isNotEmpty && allTeachers.contains(_supportTeacher))
            ? _supportTeacher
            : null;
    final List<String> teacherClasses = _supportTeacher.isNotEmpty
        ? _getClassesForTeacher(_supportTeacher)
        : [];
    final String sampleClass =
        _selectedSupportClasses.isNotEmpty ? _selectedSupportClasses.first : '';
    final String autoSubject =
        _getSubjectForTeacher(_supportTeacher, className: sampleClass);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            ChoiceChip(
              label: const Text('الدعم', style: TextStyle(fontSize: 11.5)),
              selected: _supportSessionType == 'support',
              selectedColor: const Color(0xFF34D399),
              backgroundColor: const Color(0xFF111827),
              labelStyle: TextStyle(
                color: _supportSessionType == 'support'
                    ? Colors.black
                    : Colors.white,
                fontWeight: FontWeight.bold,
              ),
              onSelected: (_) =>
                  setState(() => _supportSessionType = 'support'),
            ),
            ChoiceChip(
              label: const Text('التعويض', style: TextStyle(fontSize: 11.5)),
              selected: _supportSessionType == 'compensation',
              selectedColor: const Color(0xFF34D399),
              backgroundColor: const Color(0xFF111827),
              labelStyle: TextStyle(
                color: _supportSessionType == 'compensation'
                    ? Colors.black
                    : Colors.white,
                fontWeight: FontWeight.bold,
              ),
              onSelected: (_) =>
                  setState(() => _supportSessionType = 'compensation'),
            ),
            ChoiceChip(
              label: const Text('بدون تحديد', style: TextStyle(fontSize: 11.5)),
              selected: _supportSessionType == 'none',
              selectedColor: const Color(0xFF34D399),
              backgroundColor: const Color(0xFF111827),
              labelStyle: TextStyle(
                color:
                    _supportSessionType == 'none' ? Colors.black : Colors.white,
                fontWeight: FontWeight.bold,
              ),
              onSelected: (_) => setState(() => _supportSessionType = 'none'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          key: ValueKey('support_teacher_$validTeacher'),
          initialValue: validTeacher,
          isExpanded: true,
          dropdownColor: const Color(0xFF111827),
          style: const TextStyle(color: Colors.white, fontSize: 12),
          decoration: InputDecoration(
            labelText: 'الأستاذ(ة) (${allTeachers.length})',
            labelStyle: const TextStyle(color: Color(0xFFFDE047), fontSize: 11),
            filled: true,
            fillColor: const Color(0xFF111827),
            isDense: true,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
          ),
          items: allTeachers
              .map((t) => DropdownMenuItem(
                    value: t,
                    child: Text(t, overflow: TextOverflow.ellipsis),
                  ))
              .toList(),
          onChanged: (val) => setState(() => _supportTeacher = val ?? ''),
        ),
        if (autoSubject.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            'المادة المستخرجة تلقائياً: $autoSubject',
            style: const TextStyle(color: Color(0xFF38BDF8), fontSize: 11),
          ),
        ],
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              flex: 3,
              child: TextField(
                controller: _supportLessonController,
                style: const TextStyle(color: Colors.white, fontSize: 12),
                decoration: InputDecoration(
                  labelText: 'عنوان الدرس',
                  labelStyle:
                      const TextStyle(color: Color(0xFFFDE047), fontSize: 11),
                  filled: true,
                  fillColor: const Color(0xFF111827),
                  isDense: true,
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8)),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              flex: 2,
              child: TextField(
                controller: _supportTimeController,
                style: const TextStyle(color: Colors.white, fontSize: 12),
                decoration: InputDecoration(
                  labelText: 'التوقيت (مثال: 10h00-12h00)',
                  labelStyle:
                      const TextStyle(color: Color(0xFFFDE047), fontSize: 11),
                  filled: true,
                  fillColor: const Color(0xFF111827),
                  isDense: true,
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8)),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              'الأقسام المختارة: ${_selectedSupportClasses.length} من ${allClasses.length}',
              style: const TextStyle(
                color: Color(0xFF34D399),
                fontSize: 12,
                fontWeight: FontWeight.bold,
              ),
            ),
            if (teacherClasses.isNotEmpty)
              TextButton.icon(
                onPressed: () => setState(() {
                  _selectedSupportClasses
                    ..clear()
                    ..addAll(teacherClasses);
                }),
                icon: const Icon(Icons.person_search,
                    size: 15, color: Color(0xFFFDE047)),
                label: Text('أقسام الأستاذ (${teacherClasses.length})',
                    style: const TextStyle(
                        color: Color(0xFFFDE047), fontSize: 11)),
              ),
            TextButton.icon(
              onPressed: () =>
                  setState(() => _selectedSupportClasses.addAll(allClasses)),
              icon: const Icon(Icons.select_all,
                  size: 15, color: Color(0xFF38BDF8)),
              label: const Text('تحديد الكل',
                  style: TextStyle(color: Color(0xFF38BDF8), fontSize: 11)),
            ),
            TextButton.icon(
              onPressed: () => setState(() => _selectedSupportClasses.clear()),
              icon: const Icon(Icons.clear_all,
                  size: 15, color: Color(0xFFF87171)),
              label: const Text('تفريغ',
                  style: TextStyle(color: Color(0xFFF87171), fontSize: 11)),
            ),
          ],
        ),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: const Color(0xFF111827),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: const Color(0xFF374151)),
          ),
          child: allClasses.isEmpty
              ? const Text('لا توجد أقسام مستوردة بعد',
                  style: TextStyle(color: Colors.grey))
              : Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: allClasses.map((cls) {
                    final bool isSel = _selectedSupportClasses.contains(cls);
                    return FilterChip(
                      label: Text(
                        cls,
                        style: TextStyle(
                          color: isSel ? Colors.black : Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
                        ),
                      ),
                      selected: isSel,
                      selectedColor: const Color(0xFF34D399),
                      checkmarkColor: Colors.black,
                      backgroundColor: const Color(0xFF1F2937),
                      onSelected: (val) => setState(() {
                        if (val) {
                          _selectedSupportClasses.add(cls);
                        } else {
                          _selectedSupportClasses.remove(cls);
                        }
                      }),
                    );
                  }).toList(),
                ),
        ),
      ],
    );
  }

  Widget _buildNotesSheetPanel(List<String> allClasses) {
    final allTeachers = _getAllTeachersList();
    final String? validTeacher =
        (_notesTeacher.isNotEmpty && allTeachers.contains(_notesTeacher))
            ? _notesTeacher
            : null;
    final List<String> teacherClasses =
        _notesTeacher.isNotEmpty ? _getClassesForTeacher(_notesTeacher) : [];
    final List<String> displayedClasses =
        (_showAllClassesForNotes || _notesTeacher.isEmpty)
            ? allClasses
            : teacherClasses;

    final String sampleClass = _selectedNotesClasses.isNotEmpty
        ? _selectedNotesClasses.first
        : (displayedClasses.isNotEmpty ? displayedClasses.first : '');
    final String autoSubject =
        _getSubjectForTeacher(_notesTeacher, className: sampleClass);
    final Map<String, dynamic>? matchedModel = sampleClass.isNotEmpty
        ? _findSubjectModel(
            className: sampleClass,
            subject: autoSubject,
            semester: _notesSemester,
          )
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_selectedDocType == 'teacher_gradebook') ...[
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              ChoiceChip(
                label: const Text('دفتر تنقيط عام (4 فروض + الأنشطة)',
                    style: TextStyle(fontSize: 11)),
                selected: _gradebookIsGeneral,
                selectedColor: const Color(0xFF34D399),
                backgroundColor: const Color(0xFF111827),
                labelStyle: TextStyle(
                  color: _gradebookIsGeneral ? Colors.black : Colors.white,
                  fontWeight: FontWeight.bold,
                ),
                onSelected: (_) => setState(() {
                  _gradebookIsGeneral = true;
                  _overrideNumExams = 4;
                  _overrideHasActivities = true;
                }),
              ),
              ChoiceChip(
                label: const Text(
                    'دفتر تنقيط خاص بكل مادة وشعبة (من نماذج مسار)',
                    style: TextStyle(fontSize: 11)),
                selected: !_gradebookIsGeneral,
                selectedColor: const Color(0xFF34D399),
                backgroundColor: const Color(0xFF111827),
                labelStyle: TextStyle(
                  color: !_gradebookIsGeneral ? Colors.black : Colors.white,
                  fontWeight: FontWeight.bold,
                ),
                onSelected: (_) => setState(() {
                  _gradebookIsGeneral = false;
                  _overrideNumExams = null;
                  _overrideHasActivities = null;
                }),
              ),
            ],
          ),
          const SizedBox(height: 8),
        ],
        Row(
          children: [
            Expanded(
              flex: 3,
              child: DropdownButtonFormField<String>(
                key: ValueKey('notes_teacher_$validTeacher'),
                initialValue: validTeacher,
                isExpanded: true,
                dropdownColor: const Color(0xFF111827),
                style: const TextStyle(color: Colors.white, fontSize: 12),
                decoration: InputDecoration(
                  labelText: 'الأستاذ(ة) (${allTeachers.length})',
                  labelStyle:
                      const TextStyle(color: Color(0xFFFDE047), fontSize: 11),
                  filled: true,
                  fillColor: const Color(0xFF111827),
                  isDense: true,
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8)),
                ),
                items: allTeachers
                    .map((t) => DropdownMenuItem(
                          value: t,
                          child: Text(t, overflow: TextOverflow.ellipsis),
                        ))
                    .toList(),
                onChanged: (val) => setState(() {
                  _notesTeacher = val ?? '';
                  if (!_showAllClassesForNotes && _notesTeacher.isNotEmpty) {
                    final tCls = _getClassesForTeacher(_notesTeacher).toSet();
                    _selectedNotesClasses.retainAll(tCls);
                  }
                }),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              flex: 2,
              child: DropdownButtonFormField<String>(
                key: ValueKey('notes_sem_$_notesSemester'),
                initialValue: _notesSemester,
                isExpanded: true,
                dropdownColor: const Color(0xFF111827),
                style: const TextStyle(color: Colors.white, fontSize: 12),
                decoration: InputDecoration(
                  labelText: 'الدورة',
                  labelStyle:
                      const TextStyle(color: Color(0xFFFDE047), fontSize: 11),
                  filled: true,
                  fillColor: const Color(0xFF111827),
                  isDense: true,
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8)),
                ),
                items: const [
                  DropdownMenuItem(
                      value: 'الأولى', child: Text('الدورة الأولى')),
                  DropdownMenuItem(
                      value: 'الثانية', child: Text('الدورة الثانية')),
                ],
                onChanged: (val) =>
                    setState(() => _notesSemester = val ?? 'الأولى'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          autoSubject.isNotEmpty
              ? (matchedModel != null
                  ? 'المادة: $autoSubject | نموذج مستورد: أنشطة (${matchedModel['has_activities'] == true ? 'نعم' : 'لا'}) - فروض (${matchedModel['num_exams'] ?? 4})'
                  : 'المادة: $autoSubject | بدون نموذج مستورد (الافتراضي: بدون أنشطة، 4 فروض)')
              : 'اختر الأستاذ(ة) لاستخراج المادة ونموذج ورقة التنقيط تلقائياً',
          style: const TextStyle(color: Color(0xFF38BDF8), fontSize: 11),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: DropdownButtonFormField<bool?>(
                key: ValueKey('notes_act_$_overrideHasActivities'),
                initialValue: _overrideHasActivities,
                isExpanded: true,
                dropdownColor: const Color(0xFF111827),
                style: const TextStyle(color: Colors.white, fontSize: 12),
                decoration: InputDecoration(
                  labelText: 'الأنشطة المندمجة',
                  labelStyle:
                      const TextStyle(color: Color(0xFFFDE047), fontSize: 11),
                  filled: true,
                  fillColor: const Color(0xFF111827),
                  isDense: true,
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8)),
                ),
                items: const [
                  DropdownMenuItem<bool?>(
                      value: null, child: Text('تلقائي (من النموذج)')),
                  DropdownMenuItem<bool?>(
                      value: true, child: Text('نعم (مع أنشطة)')),
                  DropdownMenuItem<bool?>(
                      value: false, child: Text('لا (بدون أنشطة)')),
                ],
                onChanged: (val) =>
                    setState(() => _overrideHasActivities = val),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: DropdownButtonFormField<int?>(
                key: ValueKey('notes_exams_$_overrideNumExams'),
                initialValue: _overrideNumExams,
                isExpanded: true,
                dropdownColor: const Color(0xFF111827),
                style: const TextStyle(color: Colors.white, fontSize: 12),
                decoration: InputDecoration(
                  labelText: 'عدد الفروض',
                  labelStyle:
                      const TextStyle(color: Color(0xFFFDE047), fontSize: 11),
                  filled: true,
                  fillColor: const Color(0xFF111827),
                  isDense: true,
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8)),
                ),
                items: [
                  const DropdownMenuItem<int?>(
                      value: null, child: Text('تلقائي (من النموذج)')),
                  ...List.generate(
                    6,
                    (i) => DropdownMenuItem<int?>(
                      value: i + 1,
                      child: Text(
                          '${i + 1} ${i == 0 ? 'فرض' : (i == 1 ? 'فرضان' : 'فروض')}'),
                    ),
                  ),
                ],
                onChanged: (val) => setState(() => _overrideNumExams = val),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        CheckboxListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          value: _autoFillNotes,
          activeColor: const Color(0xFF10B981),
          title: const Text(
            'ملء نقط الفروض والمعدل تلقائياً من النقط المستوردة',
            style: TextStyle(color: Colors.white, fontSize: 11.5),
          ),
          onChanged: (val) => setState(() => _autoFillNotes = val ?? true),
        ),
        CheckboxListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          value: _showAllClassesForNotes,
          activeColor: const Color(0xFF38BDF8),
          title: const Text(
            'عرض جميع أقسام المؤسسة (بدل أقسام الأستاذ فقط)',
            style: TextStyle(color: Colors.white, fontSize: 11.5),
          ),
          onChanged: (val) =>
              setState(() => _showAllClassesForNotes = val ?? false),
        ),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              'الأقسام المختارة: ${_selectedNotesClasses.length} من ${displayedClasses.length}',
              style: const TextStyle(
                color: Color(0xFF34D399),
                fontSize: 12,
                fontWeight: FontWeight.bold,
              ),
            ),
            TextButton.icon(
              onPressed: () => setState(
                  () => _selectedNotesClasses.addAll(displayedClasses)),
              icon: const Icon(Icons.select_all,
                  size: 15, color: Color(0xFF38BDF8)),
              label: const Text('تحديد الكل',
                  style: TextStyle(color: Color(0xFF38BDF8), fontSize: 11)),
            ),
            TextButton.icon(
              onPressed: () => setState(() => _selectedNotesClasses.clear()),
              icon: const Icon(Icons.clear_all,
                  size: 15, color: Color(0xFFF87171)),
              label: const Text('تفريغ',
                  style: TextStyle(color: Color(0xFFF87171), fontSize: 11)),
            ),
          ],
        ),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: const Color(0xFF111827),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: const Color(0xFF374151)),
          ),
          child: displayedClasses.isEmpty
              ? Text(
                  _notesTeacher.isNotEmpty && !_showAllClassesForNotes
                      ? 'لا توجد أقسام مسجلة لهذا الأستاذ في استعمال الزمن، فعّل "عرض جميع أقسام المؤسسة".'
                      : 'لا توجد أقسام مستوردة بعد',
                  style: const TextStyle(color: Colors.grey, fontSize: 11.5),
                )
              : Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: displayedClasses.map((cls) {
                    final bool isSel = _selectedNotesClasses.contains(cls);
                    return FilterChip(
                      label: Text(
                        cls,
                        style: TextStyle(
                          color: isSel ? Colors.black : Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
                        ),
                      ),
                      selected: isSel,
                      selectedColor: const Color(0xFF34D399),
                      checkmarkColor: Colors.black,
                      backgroundColor: const Color(0xFF1F2937),
                      onSelected: (val) => setState(() {
                        if (val) {
                          _selectedNotesClasses.add(cls);
                        } else {
                          _selectedNotesClasses.remove(cls);
                        }
                      }),
                    );
                  }).toList(),
                ),
        ),
      ],
    );
  }

  Future<void> _showGeneratedDocumentsLog() async {
    String logQuery = '';
    int reloadCounter = 0;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (dialogCtx, setDialogState) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            backgroundColor: const Color(0xFF1F2937),
            title: Row(
              children: [
                const Icon(Icons.history_edu, color: Color(0xFFFDE047)),
                const SizedBox(width: 8),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'سجل الوثائق والتقارير المستخرجة',
                        style: TextStyle(
                            color: Colors.white,
                            fontSize: 15,
                            fontWeight: FontWeight.bold),
                      ),
                      SizedBox(height: 2),
                      Row(
                        children: [
                          Icon(Icons.cloud_done,
                              color: Color(0xFF34D399), size: 13),
                          SizedBox(width: 4),
                          Text(
                            'محفوظ ومتزامن تلقائياً في التخزين السحابي (Firestore)',
                            style: TextStyle(
                                color: Color(0xFF34D399), fontSize: 10.5),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'تحديث ومزامنة من السحابة',
                  icon: const Icon(Icons.sync, color: Color(0xFF38BDF8)),
                  onPressed: () => setDialogState(() => reloadCounter++),
                ),
              ],
            ),
            content: SizedBox(
              width: 580,
              height: 440,
              child: Column(
                children: [
                  TextField(
                    onChanged: (v) => setDialogState(() => logQuery = v.trim()),
                    style: const TextStyle(color: Colors.white, fontSize: 12),
                    decoration: InputDecoration(
                      hintText:
                          'ابحث باسم الأستاذ(ة)، التلميذ(ة)، القسم، أو نوع الوثيقة...',
                      hintStyle:
                          const TextStyle(color: Colors.white54, fontSize: 11),
                      prefixIcon: const Icon(Icons.search,
                          color: Color(0xFF38BDF8), size: 18),
                      filled: true,
                      fillColor: const Color(0xFF111827),
                      isDense: true,
                      border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8)),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: FutureBuilder(
                      key: ValueKey('docs_log_$reloadCounter'),
                      future: ShardedArchiveService.getAllArchivedEntries(
                        category: ShardedArchiveService.catDocuments,
                      ),
                      builder: (context, snapshot) {
                        if (snapshot.connectionState ==
                            ConnectionState.waiting) {
                          return const Center(
                              child: CircularProgressIndicator(
                                  color: Color(0xFF10B981)));
                        }
                        final List allDocs = (snapshot.data as List?) ?? [];
                        final docs = logQuery.isEmpty
                            ? allDocs
                            : allDocs.where((d) {
                                final q = _normText(logQuery);
                                final blob = _normText(
                                    '${d['title']} ${d['message']} ${d['recipient_name']} ${d['class_name']} ${d['date']}');
                                return blob.contains(q);
                              }).toList();

                        if (docs.isEmpty) {
                          return const Center(
                            child: Text('لا توجد وثائق أو تقارير مطابقة',
                                style: TextStyle(color: Colors.white70)),
                          );
                        }
                        return ListView.separated(
                          itemCount: docs.length,
                          separatorBuilder: (_, __) => const Divider(
                              color: Color(0xFF374151), height: 8),
                          itemBuilder: (_, i) {
                            final d = Map<String, dynamic>.from(docs[i] as Map);
                            final extra = (d['extra'] is Map)
                                ? Map<String, dynamic>.from(d['extra'])
                                : <String, dynamic>{};
                            final String filePath =
                                (extra['file_path'] ?? '').toString();
                            final String teacherName =
                                (extra['teacher'] ?? '').toString().trim();
                            final String studentInfo =
                                (d['recipient_name'] ?? '').toString().trim();
                            final String clsInfo =
                                (d['class_name'] ?? '').toString().trim();

                            return Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: const Color(0xFF111827),
                                borderRadius: BorderRadius.circular(8),
                                border:
                                    Border.all(color: const Color(0xFF374151)),
                              ),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Padding(
                                    padding: EdgeInsets.only(top: 2),
                                    child: Icon(Icons.picture_as_pdf,
                                        color: Color(0xFF34D399), size: 22),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          (d['title'] ?? '').toString(),
                                          style: const TextStyle(
                                              color: Color(0xFFFDE047),
                                              fontWeight: FontWeight.bold,
                                              fontSize: 12.5),
                                        ),
                                        const SizedBox(height: 3),
                                        if (teacherName.isNotEmpty)
                                          Text(
                                            '👨‍🏫 الأستاذ(ة): $teacherName',
                                            style: const TextStyle(
                                                color: Color(0xFF38BDF8),
                                                fontWeight: FontWeight.bold,
                                                fontSize: 11.5),
                                          ),
                                        if (studentInfo.isNotEmpty)
                                          Text(
                                            '🎓 التلميذ(ة): $studentInfo',
                                            style: const TextStyle(
                                                color: Colors.white,
                                                fontSize: 11.5),
                                          )
                                        else
                                          Text(
                                            (d['message'] ?? '').toString(),
                                            style: const TextStyle(
                                                color: Colors.white70,
                                                fontSize: 11),
                                          ),
                                        if (clsInfo.isNotEmpty &&
                                            !studentInfo.contains(clsInfo))
                                          Text(
                                            '🏫 القسم: $clsInfo',
                                            style: const TextStyle(
                                                color: Colors.white70,
                                                fontSize: 11),
                                          ),
                                        const SizedBox(height: 4),
                                        Text(
                                          '📅 التاريخ: ${d['date']}   ⏰ الساعة: ${d['time']}',
                                          style: const TextStyle(
                                              color: Color(0xFF34D399),
                                              fontWeight: FontWeight.bold,
                                              fontSize: 11),
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (filePath.isNotEmpty)
                                    IconButton(
                                      icon: const Icon(Icons.open_in_new,
                                          color: Color(0xFF38BDF8), size: 20),
                                      tooltip: 'فتح الملف المحلي',
                                      onPressed: () async {
                                        if (await File(filePath).exists()) {
                                          await OpenFile.open(filePath);
                                        } else if (dialogCtx.mounted) {
                                          ScaffoldMessenger.of(dialogCtx)
                                              .showSnackBar(
                                            const SnackBar(
                                              content: Text(
                                                  '☁️ هذا السجل متزامن من السحابة (تم توليده من جهاز آخر، نسخة PDF المحلية غير موجودة على هذا الجهاز).'),
                                              backgroundColor: Colors.orange,
                                            ),
                                          );
                                        }
                                      },
                                    ),
                                ],
                              ),
                            );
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
                child: const Text('إغلاق',
                    style: TextStyle(color: Color(0xFFFDE047))),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final filteredDocs = _documentCatalog.where((d) {
      if (_docFilterQuery.trim().isEmpty) return true;
      final q = _docFilterQuery.trim().toLowerCase();
      return d['title'].toString().toLowerCase().contains(q) ||
          d['category'].toString().toLowerCase().contains(q);
    }).toList();

    final currentDoc = _documentCatalog.firstWhere(
      (d) => d['type'] == _selectedDocType,
      orElse: () => _documentCatalog.first,
    );

    final allClasses = globalStudentsData
        .map((s) => (s['class'] ?? '').toString().trim())
        .where((c) => c.isNotEmpty)
        .toSet()
        .toList()
      ..sort();

    final String safeSelectedClass =
        allClasses.contains(_selectedClass) ? _selectedClass : 'الكل';

    final filteredStudents =
        _filterStudentsList(_studentSearchQuery, safeSelectedClass);

    final bool isStudentList = (_selectedDocType == 'student_list_sheet' ||
        _selectedDocType == 'attendance_list_sheet');
    final bool isWeeklyGeneral = (_selectedDocType == 'weekly_absence_general');
    final bool isWeeklyCustom = (_selectedDocType == 'weekly_absence_custom');
    final bool isWeeklyAbsence = isWeeklyGeneral || isWeeklyCustom;
    final bool isSupportMinutes =
        (_selectedDocType == 'support_compensation_minutes');
    final bool isNotesSheet = (_selectedDocType == 'teacher_notes_sheet' ||
        _selectedDocType == 'teacher_gradebook');
    final bool isAiSmartReport = (_selectedDocType == 'ai_smart_report');

    final bool isZeroGrade = (_selectedDocType == 'zero_grade_report');
    final bool needsTeacher = (_selectedDocType == 'disciplinary_report' ||
        _selectedDocType == 'collective_educational_report' ||
        _selectedDocType == 'zero_grade_report');
    final bool needsSecondaryDate =
        (_selectedDocType == 'interruption_notice' ||
            _selectedDocType == 'strikeoff_notice');
    final bool isDirectDoc = (_selectedDocType == 'blank_admission_permit' ||
        isWeeklyAbsence ||
        isSupportMinutes ||
        isNotesSheet ||
        isAiSmartReport);
    final bool hasBlankButton = (_selectedDocType != 'blank_admission_permit' &&
        !isWeeklyAbsence &&
        !isAiSmartReport &&
        _selectedDocType != 'student_code_slips' &&
        _selectedDocType != 'tuteur_code_slips');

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
                  onPressed: _showGeneratedDocumentsLog,
                  icon: const Icon(Icons.history_edu,
                      size: 14, color: Colors.white),
                  label: const Text('سجل الوثائق',
                      style: TextStyle(
                          color: Colors.white,
                          fontSize: 10,
                          fontWeight: FontWeight.bold)),
                  style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF7C3AED),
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
                // 1. الترويسة الزرقاء الموحدة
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
                          onPressed: () => Navigator.pop(context),
                        ),
                      ),
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text('بوابة مولد الوثائق المدرسية',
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
                          onPressed: _loadSchoolInfo,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),

                // 2. خانة البحث الموحدة في الوثائق
                TextField(
                  controller: _docSearchController,
                  onChanged: (val) => setState(() => _docFilterQuery = val),
                  textDirection: TextDirection.rtl,
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                  decoration: InputDecoration(
                    labelText:
                        'ابحث عن وثيقة إدارية (إشعار، التزام، تقرير، فحص طبي، قن سري...)...',
                    labelStyle:
                        const TextStyle(color: Color(0xFFFDE047), fontSize: 12),
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8)),
                    prefixIcon: const Icon(Icons.search,
                        color: Color(0xFF15803D), size: 18),
                    filled: true,
                    fillColor: const Color(0xFF1F2937),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),

                // 3. التقسيم المتجاوب + مجلدات قابلة للطي
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final bool isMobile = constraints.maxWidth < 720;

                      final Map<String, List<dynamic>> groupedDocs = {};
                      for (final item in filteredDocs) {
                        final doc = Map<String, dynamic>.from(item as Map);
                        final cat = doc['category'].toString();
                        groupedDocs.putIfAbsent(cat, () => []).add(doc);
                      }

                      final Widget foldersPanel = Container(
                        decoration: BoxDecoration(
                          color: const Color(0xFF1F2937),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: ListView(
                          shrinkWrap: isMobile,
                          physics: isMobile
                              ? const NeverScrollableScrollPhysics()
                              : null,
                          padding: const EdgeInsets.all(6),
                          children: groupedDocs.entries.map((entry) {
                            final String categoryName = entry.key;
                            final List<dynamic> docsInFolder = entry.value;
                            final bool containsSelected = docsInFolder
                                .any((d) => d['type'] == _selectedDocType);
                            final bool isExpanded =
                                _docFilterQuery.trim().isNotEmpty ||
                                    _expandedCategories.contains(categoryName);

                            return Card(
                              color: const Color(0xFF111827),
                              margin: const EdgeInsets.symmetric(vertical: 4),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8),
                                side: BorderSide(
                                  color: containsSelected
                                      ? const Color(0xFF15803D)
                                      : const Color(0xFF374151),
                                ),
                              ),
                              child: Theme(
                                data: Theme.of(context)
                                    .copyWith(dividerColor: Colors.transparent),
                                child: ExpansionTile(
                                  key: ValueKey(
                                      'folder_${categoryName}_$isExpanded'),
                                  initiallyExpanded: isExpanded,
                                  onExpansionChanged: (open) {
                                    setState(() {
                                      if (open) {
                                        _expandedCategories.add(categoryName);
                                      } else {
                                        _expandedCategories
                                            .remove(categoryName);
                                      }
                                    });
                                  },
                                  leading: Icon(
                                    isExpanded
                                        ? Icons.folder_open
                                        : Icons.folder,
                                    color: const Color(0xFFFDE047),
                                    size: 22,
                                  ),
                                  title: Text(
                                    categoryName,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  childrenPadding:
                                      const EdgeInsets.fromLTRB(8, 0, 8, 8),
                                  children: docsInFolder.map((doc) {
                                    final bool isSelected =
                                        doc['type'] == _selectedDocType;
                                    return Container(
                                      margin: const EdgeInsets.only(top: 4),
                                      decoration: BoxDecoration(
                                        color: isSelected
                                            ? const Color(0xFF15803D)
                                            : const Color(0xFF374151),
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: ListTile(
                                        dense: true,
                                        leading: Icon(
                                          doc['icon'] as IconData,
                                          color: isSelected
                                              ? Colors.white
                                              : const Color(0xFF38BDF8),
                                          size: 18,
                                        ),
                                        title: Text(
                                          doc['title'].toString(),
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 12,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                        onTap: () async {
                                          final type = doc['type'].toString();
                                          if (type ==
                                              'student_mobility_folder') {
                                            final prefs =
                                                await SharedPreferences
                                                    .getInstance();
                                            if (!context.mounted) return;
                                            Navigator.push(
                                              context,
                                              MaterialPageRoute(
                                                builder: (_) =>
                                                    StudentMobilityPage(
                                                  schoolCode: (prefs.getString(
                                                              'school_code') ??
                                                          'XYZ')
                                                      .trim(),
                                                  schoolName: _schoolName,
                                                  regionInfo: _regionInfo,
                                                  academy: prefs.getString(
                                                          'saved_academy') ??
                                                      '',
                                                ),
                                              ),
                                            );
                                            return;
                                          }
                                          if (type == 'grade_entry_tool') {
                                            Navigator.push(
                                              context,
                                              MaterialPageRoute(
                                                builder: (_) =>
                                                    GradeEntryToolPage(
                                                        schoolName:
                                                            _schoolName),
                                              ),
                                            );
                                            return;
                                          }
                                          setState(() {
                                            _selectedDocType = type;
                                            _expandedCategories
                                                .add(categoryName);
                                            if (_selectedDocType ==
                                                'attendance_list_sheet') {
                                              _customTitleController.text =
                                                  'لائحة الحاضرون';
                                            } else if (_selectedDocType ==
                                                'student_list_sheet') {
                                              _customTitleController.text =
                                                  'لائحة التلاميذ';
                                            }
                                            if (_selectedDocType ==
                                                'teacher_gradebook') {
                                              _gradebookIsGeneral = true;
                                              _overrideNumExams = 4;
                                              _overrideHasActivities = true;
                                            } else if (_selectedDocType ==
                                                'teacher_notes_sheet') {
                                              _overrideNumExams = null;
                                              _overrideHasActivities = null;
                                            }
                                          });
                                        },
                                      ),
                                    );
                                  }).toList(),
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                      );

                      final Widget configPanel = Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFF1F2937),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize:
                              isMobile ? MainAxisSize.min : MainAxisSize.max,
                          children: [
                            Row(
                              children: [
                                Icon(currentDoc['icon'] as IconData,
                                    color: const Color(0xFFFDE047), size: 22),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    '📌 إعداد واستخراج: ${currentDoc['title']}',
                                    style: const TextStyle(
                                        color: Color(0xFFFDE047),
                                        fontWeight: FontWeight.bold,
                                        fontSize: 14),
                                  ),
                                ),
                              ],
                            ),
                            const Divider(color: Color(0xFF374151)),

                            if (isStudentList) ...[
                              TextField(
                                controller: _customTitleController,
                                style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold),
                                decoration: InputDecoration(
                                  labelText: 'عنوان الورقة (يدوي)',
                                  labelStyle: const TextStyle(
                                      color: Color(0xFFFDE047), fontSize: 11),
                                  filled: true,
                                  fillColor: const Color(0xFF111827),
                                  isDense: true,
                                  border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(8)),
                                ),
                              ),
                              const SizedBox(height: 8),
                            ],

                            // حالة الغياب الأسبوعي: اختيار هرمي منظم (المستوى ← الشعبة ← الأقسام)
                            if (isWeeklyAbsence) ...[
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 10, vertical: 6),
                                decoration: BoxDecoration(
                                  color: isWeeklyGeneral
                                      ? const Color(0xFF064E3B)
                                      : const Color(0xFF134E4A),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  isWeeklyGeneral
                                      ? '📋 النمط العام: جدول كامل بـ 8 حصص يومياً لجميع الأيام (مستقل عن استعمال الزمن).'
                                      : '📅 النمط المخصص: مرتبط تلقائياً باستعمال الزمن الخاص بكل قسم.',
                                  style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.bold),
                                ),
                              ),
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 8,
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Text(
                                    'الأقسام المختارة: ${_selectedWeeklyClasses.length} من ${allClasses.length}',
                                    style: const TextStyle(
                                        color: Color(0xFF34D399),
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold),
                                  ),
                                  TextButton.icon(
                                    onPressed: () => setState(() =>
                                        _selectedWeeklyClasses
                                            .addAll(allClasses)),
                                    icon: const Icon(Icons.select_all,
                                        size: 15, color: Color(0xFF38BDF8)),
                                    label: const Text('تحديد الكل',
                                        style: TextStyle(
                                            color: Color(0xFF38BDF8),
                                            fontSize: 11)),
                                  ),
                                  TextButton.icon(
                                    onPressed: () => setState(
                                        () => _selectedWeeklyClasses.clear()),
                                    icon: const Icon(Icons.clear_all,
                                        size: 15, color: Color(0xFFF87171)),
                                    label: const Text('تفريغ',
                                        style: TextStyle(
                                            color: Color(0xFFF87171),
                                            fontSize: 11)),
                                  ),
                                ],
                              ),
                              if (isMobile) ...[
                                _buildHierarchicalWeeklyClassesSelector(
                                    allClasses),
                                const SizedBox(height: 8),
                                _buildSuspendedStudentsPanel(),
                              ] else
                                Expanded(
                                  child: SingleChildScrollView(
                                    child: Column(
                                      children: [
                                        _buildHierarchicalWeeklyClassesSelector(
                                            allClasses),
                                        const SizedBox(height: 8),
                                        _buildSuspendedStudentsPanel(),
                                      ],
                                    ),
                                  ),
                                ),
                              const SizedBox(height: 8),
                            ],

                            if (isSupportMinutes) ...[
                              if (isMobile)
                                _buildSupportMinutesPanel(allClasses)
                              else
                                Expanded(
                                  child: SingleChildScrollView(
                                    child:
                                        _buildSupportMinutesPanel(allClasses),
                                  ),
                                ),
                              const SizedBox(height: 8),
                            ],
                            if (isNotesSheet) ...[
                              if (isMobile)
                                _buildNotesSheetPanel(allClasses)
                              else
                                Expanded(
                                  child: SingleChildScrollView(
                                    child: _buildNotesSheetPanel(allClasses),
                                  ),
                                ),
                              const SizedBox(height: 8),
                            ],
                            if (isAiSmartReport) ...[
                              if (isMobile)
                                _buildAiSmartReportPanel()
                              else
                                Expanded(
                                  child: SingleChildScrollView(
                                    child: _buildAiSmartReportPanel(),
                                  ),
                                ),
                              const SizedBox(height: 8),
                            ],
                            // حالة الوثائق المرتبطة بالتلاميذ
                            if (!isDirectDoc) ...[
                              DropdownButtonFormField<String>(
                                initialValue: safeSelectedClass,
                                isExpanded: true,
                                dropdownColor: const Color(0xFF111827),
                                style: const TextStyle(
                                    color: Colors.white, fontSize: 12),
                                decoration: InputDecoration(
                                  labelText: 'تصفية حسب القسم',
                                  labelStyle: const TextStyle(
                                      color: Color(0xFFFDE047), fontSize: 11),
                                  filled: true,
                                  fillColor: const Color(0xFF111827),
                                  isDense: true,
                                  border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(8)),
                                ),
                                items: ['الكل', ...allClasses]
                                    .map((c) => DropdownMenuItem(
                                        value: c,
                                        child: Text(c,
                                            overflow: TextOverflow.ellipsis)))
                                    .toList(),
                                onChanged: (val) {
                                  if (val != null) {
                                    setState(() => _selectedClass = val);
                                  }
                                },
                              ),
                              const SizedBox(height: 8),
                              TextField(
                                controller: _studentSearchController,
                                focusNode: _studentSearchFocusNode,
                                style: const TextStyle(
                                    color: Colors.white, fontSize: 12),
                                decoration: InputDecoration(
                                  labelText: 'بحث سريع (اضغط Space للإضافة)',
                                  labelStyle: const TextStyle(
                                      color: Colors.white70, fontSize: 11),
                                  prefixIcon: const Icon(Icons.search,
                                      color: Color(0xFF38BDF8), size: 18),
                                  filled: true,
                                  fillColor: const Color(0xFF111827),
                                  isDense: true,
                                  border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(8)),
                                ),
                                onChanged: (val) {
                                  if (val.endsWith(' ') &&
                                      val.trim().isNotEmpty) {
                                    final matches = _filterStudentsList(
                                        val.trim(), safeSelectedClass);
                                    if (matches.isNotEmpty) {
                                      final firstMatch =
                                          Map<String, dynamic>.from(
                                              matches.first as Map);
                                      setState(() {
                                        if (!_isStudentSelected(firstMatch)) {
                                          _selectedStudents.add(firstMatch);
                                        }
                                        _studentSearchQuery = '';
                                        _studentSearchController.clear();
                                      });
                                      _studentSearchFocusNode.requestFocus();
                                      return;
                                    }
                                  }
                                  setState(
                                      () => _studentSearchQuery = val.trim());
                                },
                              ),
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 8,
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Text(
                                    'المحددون: ${_selectedStudents.length} تلميذ(ة)',
                                    style: const TextStyle(
                                        color: Color(0xFF34D399),
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold),
                                  ),
                                  TextButton.icon(
                                    onPressed: () {
                                      setState(() {
                                        for (var st in filteredStudents) {
                                          if (!_isStudentSelected(st)) {
                                            _selectedStudents.add(st);
                                          }
                                        }
                                      });
                                    },
                                    icon: const Icon(Icons.select_all,
                                        size: 15, color: Color(0xFF38BDF8)),
                                    label: const Text('تحديد الكل',
                                        style: TextStyle(
                                            color: Color(0xFF38BDF8),
                                            fontSize: 11)),
                                  ),
                                  TextButton.icon(
                                    onPressed: () => setState(
                                        () => _selectedStudents.clear()),
                                    icon: const Icon(Icons.clear_all,
                                        size: 15, color: Color(0xFFF87171)),
                                    label: const Text('تفريغ',
                                        style: TextStyle(
                                            color: Color(0xFFF87171),
                                            fontSize: 11)),
                                  ),
                                ],
                              ),
                              if (isMobile)
                                SizedBox(
                                  height: 230,
                                  child:
                                      _buildStudentsChecklist(filteredStudents),
                                )
                              else
                                Expanded(
                                  child:
                                      _buildStudentsChecklist(filteredStudents),
                                ),
                            ] else if (!isWeeklyAbsence &&
                                !isSupportMinutes &&
                                !isNotesSheet &&
                                !isAiSmartReport)
                              const Padding(
                                padding: EdgeInsets.symmetric(vertical: 24),
                                child: Center(
                                  child: Text(
                                    'هذا المطبوع جاهز للاستخراج المباشر بصيغة PDF.',
                                    style: TextStyle(
                                        color: Colors.white70, fontSize: 13),
                                  ),
                                ),
                              ),

                            const SizedBox(height: 8),

                            if (needsTeacher) ...[
                              Builder(
                                builder: (_) {
                                  final availableTeachers =
                                      _getTeachersForClassAndDate(
                                    safeSelectedClass,
                                    _noticeDate,
                                    filterByDay: !isZeroGrade,
                                  );
                                  final validTeacher =
                                      (_selectedTeacher.isNotEmpty &&
                                              availableTeachers
                                                  .contains(_selectedTeacher))
                                          ? _selectedTeacher
                                          : null;
                                  return Column(
                                    children: [
                                      DropdownButtonFormField<String>(
                                        initialValue: validTeacher,
                                        isExpanded: true,
                                        dropdownColor: const Color(0xFF111827),
                                        style: const TextStyle(
                                            color: Colors.white, fontSize: 12),
                                        decoration: InputDecoration(
                                          labelText:
                                              'الأستاذ(ة) (${availableTeachers.length})',
                                          labelStyle: const TextStyle(
                                              color: Color(0xFFFDE047),
                                              fontSize: 11),
                                          filled: true,
                                          fillColor: const Color(0xFF111827),
                                          isDense: true,
                                          border: OutlineInputBorder(
                                              borderRadius:
                                                  BorderRadius.circular(8)),
                                        ),
                                        items: availableTeachers
                                            .map((t) => DropdownMenuItem(
                                                value: t,
                                                child: Text(t,
                                                    overflow:
                                                        TextOverflow.ellipsis)))
                                            .toList(),
                                        onChanged: (val) => setState(
                                            () => _selectedTeacher = val ?? ''),
                                      ),
                                      if (isZeroGrade) ...[
                                        const SizedBox(height: 8),
                                        DropdownButtonFormField<String>(
                                          initialValue:
                                              _selectedSemester.isEmpty
                                                  ? null
                                                  : _selectedSemester,
                                          isExpanded: true,
                                          dropdownColor:
                                              const Color(0xFF111827),
                                          style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 12),
                                          decoration: InputDecoration(
                                            labelText: 'الأسدوس',
                                            labelStyle: const TextStyle(
                                                color: Color(0xFFFDE047),
                                                fontSize: 11),
                                            filled: true,
                                            fillColor: const Color(0xFF111827),
                                            isDense: true,
                                            border: OutlineInputBorder(
                                                borderRadius:
                                                    BorderRadius.circular(8)),
                                          ),
                                          items: const [
                                            DropdownMenuItem(
                                                value: 'الأسدوس الأول',
                                                child: Text('الأسدوس الأول')),
                                            DropdownMenuItem(
                                                value: 'الأسدوس الثاني',
                                                child: Text('الأسدوس الثاني')),
                                          ],
                                          onChanged: (val) => setState(() =>
                                              _selectedSemester = val ?? ''),
                                        ),
                                      ],
                                    ],
                                  );
                                },
                              ),
                              const SizedBox(height: 8),
                            ],

                            // صف التواريخ وأزرار الاستخراج
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                if (_selectedDocType !=
                                    'blank_admission_permit')
                                  InkWell(
                                    onTap: () async {
                                      final picked = await showDatePicker(
                                        context: context,
                                        initialDate: _noticeDate,
                                        firstDate: DateTime(2020),
                                        lastDate: DateTime(2030),
                                        locale: const Locale('ar', 'MA'),
                                      );
                                      if (picked != null) {
                                        setState(() => _noticeDate = picked);
                                      }
                                    },
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 10, vertical: 8),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF111827),
                                        borderRadius: BorderRadius.circular(8),
                                        border: Border.all(
                                            color: const Color(0xFF38BDF8)),
                                      ),
                                      child: Text(
                                        '📅 التاريخ: ${DateFormat('yyyy/MM/dd').format(_noticeDate)}',
                                        style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 11,
                                            fontWeight: FontWeight.bold),
                                      ),
                                    ),
                                  ),
                                if (needsSecondaryDate)
                                  InkWell(
                                    onTap: () async {
                                      final picked = await showDatePicker(
                                        context: context,
                                        initialDate: _secondaryDate,
                                        firstDate: DateTime(2020),
                                        lastDate: DateTime(2030),
                                        locale: const Locale('ar', 'MA'),
                                      );
                                      if (picked != null) {
                                        setState(() => _secondaryDate = picked);
                                      }
                                    },
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 10, vertical: 8),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF111827),
                                        borderRadius: BorderRadius.circular(8),
                                        border: Border.all(
                                            color: const Color(0xFFF59E0B)),
                                      ),
                                      child: Text(
                                        '${_selectedDocType == 'interruption_notice' ? 'تاريخ الانقطاع:' : 'تاريخ التشطيب:'} ${DateFormat('yyyy/MM/dd').format(_secondaryDate)}',
                                        style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 11,
                                            fontWeight: FontWeight.bold),
                                      ),
                                    ),
                                  ),
                                if (hasBlankButton)
                                  ElevatedButton.icon(
                                    style: ElevatedButton.styleFrom(
                                        backgroundColor:
                                            const Color(0xFF0284C7)),
                                    onPressed: () =>
                                        _generateDocument(isBlank: true),
                                    icon: const Icon(Icons.edit_note,
                                        size: 16, color: Colors.white),
                                    label: const Text('نموذج فارغ (يدوي)',
                                        style: TextStyle(
                                            color: Colors.white,
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.bold)),
                                  ),
                                ElevatedButton.icon(
                                  style: ElevatedButton.styleFrom(
                                      backgroundColor: const Color(0xFF15803D)),
                                  onPressed: () =>
                                      _generateDocument(isBlank: false),
                                  icon: const Icon(Icons.picture_as_pdf,
                                      size: 16, color: Colors.white),
                                  label: const Text('استخراج PDF',
                                      style: TextStyle(
                                          color: Colors.white,
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.bold)),
                                ),
                              ],
                            ),
                          ],
                        ),
                      );

                      if (isMobile) {
                        return SingleChildScrollView(
                          child: Column(
                            children: [
                              foldersPanel,
                              const SizedBox(height: 10),
                              configPanel,
                            ],
                          ),
                        );
                      }

                      return Row(
                        children: [
                          Expanded(flex: 3, child: foldersPanel),
                          const SizedBox(width: 8),
                          Expanded(flex: 7, child: configPanel),
                        ],
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ============================================================================
// ===== بوابة الغياب: مسك الغياب اليومي والأسبوعي ومزامنته مع مسار (بدون تأخرات) =====
// ============================================================================
