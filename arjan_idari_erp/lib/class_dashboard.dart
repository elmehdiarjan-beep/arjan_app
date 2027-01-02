part of 'main.dart';

class DashboardPage extends StatefulWidget {
  const DashboardPage({super.key});

  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> {
  @override
  void initState() {
    super.initState();
    _loadGlobalDataToMemory();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      GitHubInAppUpdater.checkAndInstallUpdate(context, silentIfLatest: true);
    });
  }

// 1. نافذة الانتظار (محدثة لتقبل عنوان ورسالة مخصصة لكل ملف)
  void showLoadingDialog(
    BuildContext context,
    VoidCallback onCancel, {
    String message = 'جاري توليد الملف...',
    String subMessage = 'سيتم حفظ الملف في مجلد Downloads/التدبير الإداري',
  }) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext dialogContext) {
        return Dialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
          child: Padding(
            padding: const EdgeInsets.all(20.0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const CircularProgressIndicator(
                  valueColor: AlwaysStoppedAnimation<Color>(Color(0xFF15803D)),
                ),
                const SizedBox(height: 20),
                Text(
                  message,
                  style: const TextStyle(
                      fontWeight: FontWeight.bold, fontSize: 15),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                Text(
                  subMessage,
                  style: const TextStyle(fontSize: 12, color: Colors.grey),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 15),
                TextButton.icon(
                  onPressed: () {
                    onCancel();
                    if (dialogContext.mounted) {
                      Navigator.of(dialogContext).pop();
                    }
                  },
                  icon: const Icon(Icons.cancel,
                      color: Colors.redAccent, size: 18),
                  label: const Text('إلغاء العملية',
                      style: TextStyle(color: Colors.redAccent)),
                )
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _loadGlobalDataToMemory() async {
    final prefs = await SharedPreferences.getInstance();
    String schoolCode = prefs.getString('school_code') ?? 'XYZ';
    String adminPhone = prefs.getString('admin_phone') ?? 'ADMIN';
    String storageKey = '${schoolCode}_$adminPhone';

    // 1️⃣ التحميل المحلي أولاً
    String? studentsJson = prefs.getString('saved_students_db_$storageKey');
    if (studentsJson != null) {
      try {
        globalStudentsData = jsonDecode(studentsJson);
      } catch (_) {}
    }
    String? tuteursJson = prefs.getString('saved_tuteurs_db_$storageKey');
    if (tuteursJson != null) {
      try {
        var decoded = jsonDecode(tuteursJson) as Map<String, dynamic>;
        globalTuteursDb = decoded
            .map((k, v) => MapEntry(k, Map<String, String>.from(v as Map)));
      } catch (_) {}
    }
    String? teachersJson = prefs.getString('saved_teachers_data');
    if (teachersJson != null) {
      try {
        globalProfsRows = jsonDecode(teachersJson);
      } catch (_) {}
    }
    String? timetableJson = prefs.getString('saved_timetable_data');
    if (timetableJson != null) {
      try {
        globalTimetableRows = jsonDecode(timetableJson);
      } catch (_) {}
    }
    String? notesJson = prefs.getString('saved_notes_data_$storageKey');
    if (notesJson != null) {
      try {
        globalNotesRows = jsonDecode(notesJson);
      } catch (_) {}
    }
    String? monthlyAbsJson =
    prefs.getString('saved_monthly_absence_data_$storageKey');
    if (monthlyAbsJson != null) {
      try {
        globalMonthlyAbsenceRows = jsonDecode(monthlyAbsJson);
      } catch (_) {}
    }
    String? localPendingJson =
        prefs.getString('saved_pending_massar_$storageKey') ??
            prefs.getString('saved_pending_massar_${schoolCode}_') ??
            prefs.getString('saved_pending_massar_$schoolCode') ??
            prefs.getString('backup_pending_massar_$schoolCode');
    if (localPendingJson != null && localPendingJson.isNotEmpty) {
      try {
        globalPendingMassarEdits =
        List<dynamic>.from(jsonDecode(localPendingJson));
      } catch (_) {}
    }
    DocumentPrewarmService.schedulePrewarm();

    // 2️⃣ التحميل والمزامنة من التخزين السحابي المقسم اللانهائي
    if (schoolCode.isNotEmpty) {
      try {
        final cloudData =
            await ScalableSchoolCloudService.loadAllBaseDataPartitioned(
                schoolCode);
        if (cloudData.isNotEmpty) {
          final st = List<dynamic>.from(cloudData['students'] ?? []);
          if (st.isNotEmpty) {
            globalStudentsData = st;
            await prefs.setString('saved_students_db_$storageKey',
                jsonEncode(globalStudentsData));
          }
          final tut = Map<String, dynamic>.from(cloudData['tuteurs'] ?? {});
          if (tut.isNotEmpty) {
            globalTuteursDb = tut
                .map((k, v) => MapEntry(k, Map<String, String>.from(v as Map)));
            await prefs.setString(
                'saved_tuteurs_db_$storageKey', jsonEncode(globalTuteursDb));
          }
          final tr = List<dynamic>.from(cloudData['teachers'] ?? []);
          if (tr.isNotEmpty) {
            globalProfsRows = tr;
            await prefs.setString(
                'saved_teachers_data', jsonEncode(globalProfsRows));
          }
          final tt = List<dynamic>.from(cloudData['timetable'] ?? []);
          if (tt.isNotEmpty) {
            globalTimetableRows = tt;
            await prefs.setString(
                'saved_timetable_data', jsonEncode(globalTimetableRows));
          }
          final nt = List<dynamic>.from(cloudData['notes'] ?? []);
          if (nt.isNotEmpty) {
            globalNotesRows = nt;
            await prefs.setString(
                'saved_notes_data_$storageKey', jsonEncode(globalNotesRows));
          }
          final ma = List<dynamic>.from(cloudData['monthly_absence'] ?? []);
          if (ma.isNotEmpty) {
            globalMonthlyAbsenceRows = ma;
            await prefs.setString('saved_monthly_absence_data_$storageKey',
                jsonEncode(globalMonthlyAbsenceRows));
          }
        }
        if (schoolCode != 'XYZ') {
          try {
            final pendingDoc = await FirebaseFirestore.instance
                .collection('schools')
                .doc(schoolCode)
                .collection('archive')
                .doc('pending_massar')
                .get();
            if (pendingDoc.exists &&
                pendingDoc.data()?['items'] is List &&
                (pendingDoc.data()!['items'] as List).isNotEmpty) {
              globalPendingMassarEdits =
              List<dynamic>.from(pendingDoc.data()!['items']);
              final enc = jsonEncode(globalPendingMassarEdits);
              await prefs.setString('saved_pending_massar_$storageKey', enc);
              await prefs.setString('saved_pending_massar_$schoolCode', enc);
              await prefs.setString('backup_pending_massar_$schoolCode', enc);
            }
          } catch (_) {}
          try {
            final editsSnap = await FirebaseFirestore.instance
                .collection('schools')
                .doc(schoolCode)
                .collection('phone_edits')
                .get();
            for (final d in editsSnap.docs) {
              final ed = d.data();
              final eCode = (ed['code'] ?? d.id).toString().trim().toUpperCase();
              if (eCode.isEmpty) continue;
              final idx = globalStudentsData.indexWhere((s) =>
              s is Map &&
                  (s['code'] ?? '').toString().trim().toUpperCase() == eCode);
              if (idx != -1) {
                final st =
                Map<String, dynamic>.from(globalStudentsData[idx] as Map);
                if (ed['tuteur_phone'] != null) {
                  st['tuteur_phone'] = ed['tuteur_phone'];
                }
                if (ed['father_phone'] != null) {
                  st['father_phone'] = ed['father_phone'];
                }
                if (ed['mother_phone'] != null) {
                  st['mother_phone'] = ed['mother_phone'];
                }
                globalStudentsData[idx] = st;
              }
            }
          } catch (_) {}
        }
      } catch (_) {}
    }

    await _saveLocalSchoolCache(prefs);
    DocumentPrewarmService.schedulePrewarm();
  }

// 🆕 حساب الموسم الدراسي تلقائياً (ينطلق الموسم في شهر شتنبر 9)
  String _getCurrentSchoolYear([DateTime? refDate]) {
    final dt = refDate ?? DateTime.now();
    if (dt.month >= 9) {
      return '${dt.year}/${dt.year + 1}';
    }
    return '${dt.year - 1}/${dt.year}';
  }

  Future<void> _saveLocalSchoolCache(SharedPreferences prefs) async {
    try {
      final Map<String, String> logoPrefs =
      await WeeklyAbsenceBridgeService._collectResolvedLogoPrefs(prefs);

      final String cachePath =
          '${Directory.systemTemp.path}\\arjan_school_db_cache.json';
      final Map<String, dynamic> cachePayload = {
        'students': globalStudentsData,
        'tuteurs': globalTuteursDb,
        'teachers': globalProfsRows,
        'timetable': globalTimetableRows,
        'school_name': prefs.getString('saved_school_name') ??
            prefs.getString('school_name') ??
            '',
        'directorate': (prefs.getString('saved_region_info') ??
                prefs.getString('school_region') ??
                '')
            .replaceAll('إقليم:', '')
            .replaceAll('إقليم :', '')
            .trim(),
        'academy': prefs.getString('saved_academy') ??
            prefs.getString('academy') ??
            '',
        'school_year': _getCurrentSchoolYear(),
        'logo_prefs': logoPrefs,
      };
      await File(cachePath)
          .writeAsString(jsonEncode(cachePayload), encoding: utf8);
    } catch (_) {}
  }

  Widget _buildDashboardItem(BuildContext context,
      {required String title,
      required IconData icon,
      required Color color,
      required VoidCallback onTap}) {
    final bool light = AppThemeHelper.isLight(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(15),
      child: Container(
        decoration: BoxDecoration(
          color: AppThemeHelper.surface(context),
          borderRadius: BorderRadius.circular(15),
          border: Border.all(
              color: color.withValues(alpha: light ? 0.65 : 0.5), width: 1.5),
          boxShadow: [
            BoxShadow(
                color: color.withValues(alpha: light ? 0.16 : 0.2),
                blurRadius: 8,
                offset: const Offset(0, 4)),
          ],
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                  color: color.withValues(alpha: light ? 0.14 : 0.1),
                  shape: BoxShape.circle),
              child: Icon(icon, size: 40, color: color),
            ),
            const SizedBox(height: 12),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                  color: AppThemeHelper.textPrimary(context)),
            ),
          ],
        ),
      ),
    );
  }

  void _showLogoutConfirmationDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (BuildContext context) {
        return Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            backgroundColor: AppThemeHelper.surface(context),
            title: Text('تأكيد الخروج',
                style: TextStyle(
                    color: AppThemeHelper.textPrimary(context),
                    fontWeight: FontWeight.bold)),
            content: Text('هل أنت متأكد أنك تريد تسجيل الخروج؟',
                style: TextStyle(color: AppThemeHelper.textSecondary(context))),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child:
                    const Text('إلغاء', style: TextStyle(color: Colors.grey)),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
                onPressed: () async {
                  final navigator = Navigator.of(context);
                  navigator.pop();
                  final prefs = await SharedPreferences.getInstance();
                  await prefs.setBool('is_app_activated', false);
                  if (!mounted) return;
                  navigator.pushAndRemoveUntil(
                    MaterialPageRoute(
                        builder: (context) => const ActivationWrapper()),
                    (Route<dynamic> route) => false,
                  );
                },
                child:
                    const Text('خروج', style: TextStyle(color: Colors.white)),
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: const Color(0xFF1E40AF),
          title: const Text('لوحة التحكم الرئيسية',
              style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: Colors.white)),
          centerTitle: true,
          elevation: 0,
          actions: [
            IconButton(
              icon: const Icon(Icons.logout, color: Colors.white),
              onPressed: () => _showLogoutConfirmationDialog(context),
              tooltip: 'تسجيل الخروج',
            ),
          ],
        ),
        body: Container(
          decoration: BoxDecoration(
            gradient: AppThemeHelper.pageGradient(context),
          ),
          child: Padding(
            padding: const EdgeInsets.all(20.0),
            child: GridView.count(
              crossAxisCount: MediaQuery.of(context).size.width > 600 ? 4 : 2,
              crossAxisSpacing: 16,
              mainAxisSpacing: 16,
              children: [
                _buildDashboardItem(
                  context,
                  title: 'مركز الاستيراد والبيانات',
                  icon: Icons.move_to_inbox,
                  color: const Color(0xFF8B5CF6),
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (context) => const ImportCenterPage()),
                    );
                  },
                ),
                _buildDashboardItem(
                  context,
                  title: 'إدارة التلاميذ والأولياء',
                  icon: Icons.family_restroom,
                  color: const Color(0xFF3B82F6),
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (context) => const SearchPage()),
                    );
                  },
                ),
                _buildDashboardItem(
                  context,
                  title: 'بوابة الأساتذة',
                  icon: Icons.school,
                  color: const Color(0xFFF59E0B),
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (context) => const TeachersPortalPage()),
                    );
                  },
                ),
                _buildDashboardItem(
                  context,
                  title: 'استعمال الزمن',
                  icon: Icons.calendar_month,
                  color: const Color(0xFF10B981),
                  onTap: () {
                    if (globalTimetableRows.isEmpty) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                              '⚠️ المرجو استيراد ملف استعمال الزمن أولاً من مركز الاستيراد'),
                          backgroundColor: Colors.orange,
                        ),
                      );
                      return;
                    }
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (context) => const TimetablePortalPage()),
                    );
                  },
                ),
                _buildDashboardItem(
                  context,
                  title: 'بوابة الغياب',
                  icon: Icons.fact_check,
                  color: const Color(0xFFEF4444),
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (context) => const AbsenceMassarScreen()),
                    );
                  },
                ),
                _buildDashboardItem(
                  context,
                  title: 'مُولّد الوثائق',
                  icon: Icons.description,
                  color: const Color(0xFF0EA5E9),
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (context) =>
                            const DocumentGeneratorPortalPage(),
                      ),
                    );
                  },
                ),
                _buildDashboardItem(
                  context,
                  title: 'الإحصاءات المتكاملة',
                  icon: Icons.bar_chart,
                  color: const Color(0xFF15803D),
                  onTap: () async {
                    final prefs = await SharedPreferences.getInstance();
                    final sc = (prefs.getString('school_code') ?? 'XYZ').trim();
                    final sName = prefs.getString('saved_school_name') ??
                        prefs.getString('school_name') ??
                        'مؤسسة تعليمية';
                    await ConductBehaviorManager.loadFromStorage(sc);
                    if (!context.mounted) return;
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (context) => StatisticsPortalPage(
                          students: globalStudentsData,
                          notesRows: globalNotesRows,
                          monthlyAbsenceRows: globalMonthlyAbsenceRows,
                          conductRecords: ConductBehaviorManager.records,
                          schoolName: sName,
                          schoolCode: sc,
                        ),
                      ),
                    );
                  },
                ),
                _buildDashboardItem(
                  context,
                  title: 'الإعدادات',
                  icon: Icons.settings,
                  color: const Color(0xFF4B5563),
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (context) => const SettingsPage()),
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
// ==================== 1. نموذج بيانات التعديلات المعلقة بمسار ====================
