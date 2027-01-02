import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'zero_cost_cloud_services.dart';

/// بروفايل تلميذ مرتبط محفوظ محلياً في جلسة دائمة (Persistent Session)
class VerifiedStudentItem {
  final String schoolCode;
  final String schoolName;
  final String massarCode;
  final String studentName;
  final String className;
  final String guardianId;
  final String cycle;
  final Map<String, dynamic>? firebaseConfig;

  const VerifiedStudentItem({
    required this.schoolCode,
    required this.schoolName,
    required this.massarCode,
    required this.studentName,
    required this.className,
    this.guardianId = '',
    this.cycle = 'lycee',
    this.firebaseConfig,
  });
}

/// نتيجة التحقق من تسجيل الدخول (بدون رقم هاتف)
class StudentLoginResult {
  final bool success;
  final String errorMessage;
  final String mode; // 'student_pin' | 'guardian_pin' | 'qr'
  final List<VerifiedStudentItem> students;

  const StudentLoginResult({
    required this.success,
    this.errorMessage = '',
    this.mode = 'student_pin',
    this.students = const [],
  });
}

/// حزمة البيانات الكاملة لملف الابن(ة)
class ChildDataBundle {
  final double unjustifiedHours;
  final double justifiedHours;
  final double liveTeacherAbsentHours;
  final int consecutiveDays;
  final int tardinessCount;
  final int reportsIndividual;
  final int reportsCollective;
  final int reportsOrg;
  final int reportsSevere;
  final int incidentReports;
  final int commitmentsCount;
  final String conductLabel;
  final double? behaviorScore;
  final bool referredToAdmin;
  final bool loadedFromCompactArchive;

  /// النقط (من الإدارة + الأرشيف السنوي المضغوط + التحيين الفوري من teacher_marks)
  final List<Map<String, dynamic>> grades;

  /// ملاحظات الأساتذة (منزوعة تماماً من أي اسم أستاذ)
  final List<Map<String, dynamic>> teacherRemarks;

  /// التقارير التأديبية
  final List<Map<String, dynamic>> disciplinaryItems;

  /// جميع الإشعارات العامة بدون أسماء الأساتذة
  final List<Map<String, dynamic>> notifications;

  const ChildDataBundle({
    required this.unjustifiedHours,
    required this.justifiedHours,
    required this.liveTeacherAbsentHours,
    required this.consecutiveDays,
    required this.tardinessCount,
    required this.reportsIndividual,
    required this.reportsCollective,
    required this.reportsOrg,
    required this.reportsSevere,
    required this.incidentReports,
    required this.commitmentsCount,
    required this.conductLabel,
    required this.behaviorScore,
    this.referredToAdmin = false,
    this.loadedFromCompactArchive = false,
    required this.grades,
    required this.teacherRemarks,
    required this.disciplinaryItems,
    required this.notifications,
  });

  int get totalReports =>
      reportsIndividual + reportsCollective + reportsOrg + reportsSevere;

  double get totalUnjustifiedDisplay =>
      unjustifiedHours > 0 ? unjustifiedHours : liveTeacherAbsentHours;

  bool get needsAdminAppointment =>
      referredToAdmin || totalUnjustifiedDisplay >= 6 || totalReports >= 2;

  double? get averageGrade {
    final vals = grades
        .where((g) => (int.tryParse('${g['exam_number'] ?? 1}') ?? 1) > 0)
        .map((g) => double.tryParse('${g['note']}'.replaceAll(',', '.')))
        .whereType<double>()
        .where((v) => v >= 0 && v <= 20)
        .toList();
    if (vals.isEmpty) return null;
    return vals.reduce((a, b) => a + b) / vals.length;
  }
}

/// خدمة البيانات الموحدة لولي الأمر (Multi-Project Sharding + Compact Annual Archive + Live Streams)
class ParentDataService {
  ParentDataService._();

  static FirebaseFirestore get _centralDb => MultiProjectFirestoreRouter.centralDb;

  /// إخفاء أي اسم أستاذ من نص الملاحظة أو الإشعار قبل عرضه لولي الأمر
  static String anonymizeTeacherName(String raw) {
    if (raw.trim().isEmpty) return raw.trim();
    var text = raw;
    text = text.replaceAll(
      RegExp(
          r'(?:من طرف|بواسطة|حسب تقرير|ملاحظة)?\s*الأستاذ(?:\(ة\)|ة)?\s*[:\-]?\s*[\u0600-\u06FF]+(?:\s+[\u0600-\u06FF]+){0,2}'),
      'هيئة التدريس',
    );
    text = text.replaceAll(
      RegExp(
          r'(?:أستاذ|أستاذة)\s+(?:مادة\s+[\u0600-\u06FF]+\s+)?[\u0600-\u06FF]+(?:\s+[\u0600-\u06FF]+){0,1}'),
      'هيئة التدريس',
    );
    text = text.replaceAll(
      RegExp(
          r'\b(?:Prof|Mr|M|Mme|Mlle)\.?\s+[A-Za-zÀ-ÿ\-]+(?:\s+[A-Za-zÀ-ÿ\-]+)?',
          caseSensitive: false),
      'هيئة التدريس',
    );
    text = text.replaceAll(
      RegExp(r'\(\s*الأستاذ[^)]*\)'),
      '(هيئة التدريس)',
    );
    return text.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  /// أ) الدخول بالقن السري للتلميذ (رقم مسار + القن السري للتلميذ)
  /// يبحث في `global_student_index/{massar_code}` ثم يوجه لمؤسسته `schools/{school_code}/students/{massar_code}`
  static Future<StudentLoginResult> loginWithStudentPin({
    required String massarCode,
    required String studentPin,
  }) async {
    final mc = massarCode.trim().toUpperCase();
    final pin = studentPin.trim();
    if (mc.isEmpty || pin.isEmpty) {
      return const StudentLoginResult(
        success: false,
        errorMessage: 'المرجو إدخال رقم مسار والقن السري للتلميذ.',
      );
    }

    try {
      final idxSnap =
          await _centralDb.collection('global_student_index').doc(mc).get();
      if (!idxSnap.exists || idxSnap.data() == null) {
        return StudentLoginResult(
          success: false,
          errorMessage:
              'لم يتم العثور على رقم المسار ($mc) في الثانويات التأهيلية المنخرطة حالياً.',
        );
      }

      final idx = idxSnap.data()!;
      final expectedPin = (idx['student_pin'] ?? '').toString().trim();
      final schoolCode =
          (idx['school_code'] ?? '').toString().trim().toUpperCase();
      final fbCfg =
          MultiProjectFirestoreRouter.normalizeConfig(idx['firebase_config']);

      if (expectedPin.isEmpty || expectedPin != pin) {
        return const StudentLoginResult(
          success: false,
          errorMessage:
              'القن السري للتلميذ غير صحيح. يمكنك أيضاً الدخول بالقن السري للولي أو مسح البطاقة التربوية (QR).',
        );
      }

      if (schoolCode.isEmpty) {
        return const StudentLoginResult(
          success: false,
          errorMessage: 'بيانات المؤسسة غير مكتملة لهذا التلميذ.',
        );
      }

      if (fbCfg != null) {
        await MultiProjectFirestoreRouter.saveSchoolConfig(schoolCode, fbCfg);
      }

      // قراءة بيانات التلميذ من مؤسسته (أو مشروعه المخصص إن وجد)
      final schoolDb = await MultiProjectFirestoreRouter.dbForSchool(
        schoolCode,
        firebaseConfig: fbCfg,
      );
      Map<String, dynamic> stData = {};
      try {
        final stSnap = await schoolDb
            .collection('schools')
            .doc(schoolCode)
            .collection('students')
            .doc(mc)
            .get();
        if (stSnap.exists && stSnap.data() != null) {
          stData = stSnap.data()!;
        }
      } catch (_) {}

      final item = VerifiedStudentItem(
        schoolCode: schoolCode,
        schoolName: (stData['school_name'] ?? idx['school_name'] ?? 'المؤسسة التعليمية')
            .toString()
            .trim(),
        massarCode: mc,
        studentName: (stData['student_name'] ?? idx['student_name'] ?? mc)
            .toString()
            .trim(),
        className:
            (stData['class_name'] ?? idx['class_name'] ?? '').toString().trim(),
        guardianId: (idx['guardian_id'] ?? '').toString().trim(),
        cycle: (idx['cycle'] ?? 'lycee').toString(),
        firebaseConfig: fbCfg,
      );

      await _persistGuardianSession(
        mode: 'student_pin',
        guardianId: item.guardianId,
      );

      return StudentLoginResult(
        success: true,
        mode: 'student_pin',
        students: [item],
      );
    } catch (_) {
      return const StudentLoginResult(
        success: false,
        errorMessage: 'تعذر الاتصال بالسحابة حالياً. تحقق من اتصال الأنترنت.',
      );
    }
  }

  /// ب) الدخول بالقن السري للولي (أي رقم مسار لأحد الأبناء + القن السري للولي)
  /// يجلب جميع الأبناء المرتبطين بنفس `guardian_id` عبر مختلف الثانويات التأهيلية المنخرطة!
  static Future<StudentLoginResult> loginWithGuardianPin({
    required String massarCode,
    required String guardianPin,
  }) async {
    final mc = massarCode.trim().toUpperCase();
    final pin = guardianPin.trim();
    if (mc.isEmpty || pin.isEmpty) {
      return const StudentLoginResult(
        success: false,
        errorMessage: 'المرجو إدخال رقم مسار أحد الأبناء والقن السري للولي.',
      );
    }

    try {
      final idxSnap =
          await _centralDb.collection('global_student_index').doc(mc).get();
      if (!idxSnap.exists || idxSnap.data() == null) {
        return StudentLoginResult(
          success: false,
          errorMessage:
              'لم يتم العثور على رقم المسار ($mc) في الثانويات التأهيلية المنخرطة حالياً.',
        );
      }

      final idx = idxSnap.data()!;
      final expectedGuardianPin = (idx['guardian_pin'] ?? '').toString().trim();
      final guardianId = (idx['guardian_id'] ?? '').toString().trim();
      if (expectedGuardianPin.isEmpty || expectedGuardianPin != pin) {
        return const StudentLoginResult(
          success: false,
          errorMessage:
              'القن السري للولي غير صحيح. المرجو التأكد من الورقة المسلّمة من إدارة المؤسسة.',
        );
      }

      final results = <VerifiedStudentItem>[];
      final seenKeys = <String>{};

      Future<void> addFromIndexDoc(String docId, Map<String, dynamic> d) async {
        final sc = (d['school_code'] ?? '').toString().trim().toUpperCase();
        final code = (d['massar_code'] ?? docId).toString().trim().toUpperCase();
        if (sc.isEmpty || code.isEmpty) return;
        final dedup = '$sc::$code';
        if (!seenKeys.add(dedup)) return;
        final fbCfg =
            MultiProjectFirestoreRouter.normalizeConfig(d['firebase_config']);
        if (fbCfg != null) {
          await MultiProjectFirestoreRouter.saveSchoolConfig(sc, fbCfg);
        }
        results.add(VerifiedStudentItem(
          schoolCode: sc,
          schoolName:
              (d['school_name'] ?? 'المؤسسة التعليمية').toString().trim(),
          massarCode: code,
          studentName: (d['student_name'] ?? code).toString().trim(),
          className: (d['class_name'] ?? '').toString().trim(),
          guardianId: (d['guardian_id'] ?? '').toString().trim(),
          cycle: (d['cycle'] ?? 'lycee').toString(),
          firebaseConfig: fbCfg,
        ));
      }

      // إضافة الابن الأساسي أولاً
      await addFromIndexDoc(mc, idx);

      // جلب جميع الإخوة المرتبطين بنفس guardian_id عبر مختلف المؤسسات المنخرطة
      if (guardianId.isNotEmpty) {
        try {
          final sibSnap = await _centralDb
              .collection('global_student_index')
              .where('guardian_id', isEqualTo: guardianId)
              .get();
          for (final doc in sibSnap.docs) {
            await addFromIndexDoc(doc.id, doc.data());
          }
        } catch (_) {}
      }

      await _persistGuardianSession(
        mode: 'guardian_pin',
        guardianId: guardianId,
      );

      return StudentLoginResult(
        success: true,
        mode: 'guardian_pin',
        students: results,
      );
    } catch (_) {
      return const StudentLoginResult(
        success: false,
        errorMessage: 'تعذر الاتصال بالسحابة حالياً. تحقق من اتصال الأنترنت.',
      );
    }
  }

  /// ج) الربط الفوري عبر مسح البطاقة التربوية (QR Code)
  static Future<StudentLoginResult> loginWithQrPayload(String rawQr) async {
    final decoded = QrCardCodec.decode(rawQr);
    if (decoded == null) {
      return const StudentLoginResult(
        success: false,
        errorMessage: 'رمز QR غير صالح أو ليس صادراً من البطاقة التربوية لمنظومة أرجان.',
      );
    }

    final sc = (decoded['school_code'] ?? '').toString().trim().toUpperCase();
    final mc = (decoded['massar_code'] ?? '').toString().trim().toUpperCase();
    final tk = (decoded['qr_token'] ?? '').toString().trim().toUpperCase();
    final fbCfg =
        MultiProjectFirestoreRouter.normalizeConfig(decoded['firebase_config']);

    if (fbCfg != null) {
      await MultiProjectFirestoreRouter.saveSchoolConfig(sc, fbCfg);
    }

    // التحقق الأمني من رمز التفعيل السريع إن توفر اتصال
    String schoolName =
        (decoded['school_name'] ?? 'المؤسسة التعليمية').toString();
    String studentName = (decoded['student_name'] ?? mc).toString();
    String className = (decoded['class_name'] ?? '').toString();
    String guardianId = '';
    Map<String, dynamic>? effectiveCfg = fbCfg;

    try {
      final idxSnap =
          await _centralDb.collection('global_student_index').doc(mc).get();
      if (idxSnap.exists && idxSnap.data() != null) {
        final d = idxSnap.data()!;
        final storedTk = (d['qr_token'] ?? '').toString().trim().toUpperCase();
        if (storedTk.isNotEmpty && storedTk != tk) {
          return const StudentLoginResult(
            success: false,
            errorMessage: 'انتهت صلاحية رمز QR لهذه البطاقة. المرجو طلب بطاقة محينة من الإدارة.',
          );
        }
        schoolName = (d['school_name'] ?? schoolName).toString();
        studentName = (d['student_name'] ?? studentName).toString();
        className = (d['class_name'] ?? className).toString();
        guardianId = (d['guardian_id'] ?? '').toString();
        final idxCfg =
            MultiProjectFirestoreRouter.normalizeConfig(d['firebase_config']);
        if (idxCfg != null) {
          effectiveCfg = idxCfg;
          await MultiProjectFirestoreRouter.saveSchoolConfig(sc, idxCfg);
        }
      }
    } catch (_) {}

    await _persistGuardianSession(mode: 'qr', guardianId: guardianId);

    return StudentLoginResult(
      success: true,
      mode: 'qr',
      students: [
        VerifiedStudentItem(
          schoolCode: sc,
          schoolName: schoolName,
          massarCode: mc,
          studentName: studentName,
          className: className,
          guardianId: guardianId,
          firebaseConfig: effectiveCfg,
        ),
      ],
    );
  }

  static Future<void> _persistGuardianSession({
    required String mode,
    required String guardianId,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('arjan_parent_persistent_session', true);
      await prefs.setString('arjan_parent_login_mode', mode);
      if (guardianId.isNotEmpty) {
        await prefs.setString('arjan_parent_guardian_id', guardianId);
      }
    } catch (_) {}
  }

  /// بث لحظي (StreamBuilder) لملف التلميذ: يستجيب فورياً لأي تغيير في النقط أو الغياب أو السلوك أو الإشعارات
  static Stream<ChildDataBundle> watchChildData({
    required String schoolCode,
    required String massarCode,
    required String className,
  }) async* {
    final sc = schoolCode.trim().toUpperCase();
    final mc = massarCode.trim().toUpperCase();
    final schoolDb = await MultiProjectFirestoreRouter.dbForSchool(sc);
    final schoolRef = schoolDb.collection('schools').doc(sc);

    // قراءة فورية أولية (من الكاش/الأرشيف المضغوط إن وجد)
    yield await fetchChildData(
      schoolCode: sc,
      massarCode: mc,
      className: className,
    );

    final controller = StreamController<ChildDataBundle>.broadcast();
    Timer? debounce;
    void scheduleRefresh() {
      debounce?.cancel();
      debounce = Timer(const Duration(milliseconds: 350), () async {
        final next = await fetchChildData(
          schoolCode: sc,
          massarCode: mc,
          className: className,
        );
        if (!controller.isClosed) controller.add(next);
      });
    }

    final subs = <StreamSubscription>[
      schoolRef.collection('students').doc(mc).snapshots().listen((_) => scheduleRefresh(), onError: (_) {}),
      schoolRef.collection('student_archive').doc(mc).snapshots().listen((_) => scheduleRefresh(), onError: (_) {}),
      schoolRef.collection('archive').doc('conduct_behavior').snapshots().listen((_) => scheduleRefresh(), onError: (_) {}),
      schoolRef.collection('teacher_marks').where('student_codes', arrayContains: mc).snapshots().listen((_) => scheduleRefresh(), onError: (_) {}),
      schoolRef.collection('teacher_app_archive').where('massar_code', isEqualTo: mc).snapshots().listen((_) => scheduleRefresh(), onError: (_) {}),
      schoolRef.collection('absence_daily').snapshots().listen((_) => scheduleRefresh(), onError: (_) {}),
    ];

    controller.onCancel = () {
      debounce?.cancel();
      for (final s in subs) {
        s.cancel();
      }
    };

    yield* controller.stream;
  }

  /// جلب جميع بيانات الابن(ة) مع إعطاء الأولوية للأرشيف السنوي المضغوط (`1 Read`) + دمج التحيينات الفورية
  static Future<ChildDataBundle> fetchChildData({
    required String schoolCode,
    required String massarCode,
    required String className,
  }) async {
    final cleanSchool = schoolCode.trim().toUpperCase();
    final cleanCode = massarCode.trim().toUpperCase();
    final schoolDb = await MultiProjectFirestoreRouter.dbForSchool(cleanSchool);
    final schoolRef = schoolDb.collection('schools').doc(cleanSchool);

    double unjHours = 0;
    double jusHours = 0;
    double liveTeacherAbsentHours = 0;
    int consecutiveDays = 0;
    int tardiness = 0;
    int repInd = 0;
    int repCol = 0;
    int repOrg = 0;
    int repSev = 0;
    int incRep = 0;
    int commits = 0;
    String conductLabel = '';
    double? behaviorScore;
    bool referredToAdmin = false;
    bool loadedFromCompactArchive = false;

    final List<Map<String, dynamic>> grades = [];
    final Set<String> gradeKeys = {};
    final List<Map<String, dynamic>> notifications = [];
    final List<Map<String, dynamic>> remarks = [];
    final List<Map<String, dynamic>> disciplinary = [];
    final Set<String> seenNotifs = {};

    void registerNotification({
      required String date,
      required String category,
      required String rawText,
      required String channel,
      required String sourceType,
    }) {
      final cleanText = anonymizeTeacherName(rawText);
      if (cleanText.isEmpty || date == 'سجل مسترجع') return;
      final dedup = '$date|${cleanText.toLowerCase()}';
      if (!seenNotifs.add(dedup)) return;

      final entry = {
        'date': date,
        'category': anonymizeTeacherName(
            category.isEmpty ? 'إشعار مدرسي' : category),
        'text': cleanText,
        'channel': channel.isEmpty ? 'إشعار' : channel,
      };
      notifications.add(entry);

      final lower = '$category $cleanText'.toLowerCase();
      if (lower.contains('موجه للإدارة') ||
          lower.contains('توجيه للإدارة') ||
          lower.contains('استدعاء ولي') ||
          lower.contains('مجلس الانضباط')) {
        referredToAdmin = true;
      }
      if (sourceType == 'remark' ||
          lower.contains('ملاحظ') ||
          lower.contains('هيئة التدريس') ||
          lower.contains('مستوى') ||
          lower.contains('الواجبات') ||
          lower.contains('الدروس') ||
          lower.contains('المشاركة') ||
          lower.contains('التشويش')) {
        remarks.add(entry);
      }
      if (lower.contains('تقرير') ||
          lower.contains('تأديب') ||
          lower.contains('تاذيب') ||
          lower.contains('سلوك') ||
          lower.contains('إنذار') ||
          lower.contains('انذار') ||
          lower.contains('توبيخ') ||
          lower.contains('التزام') ||
          lower.contains('مجلس')) {
        disciplinary.add(entry);
      }
    }

    // 0. القراءة الفورية للأرشيف السنوي المضغوط (`1 Read`) من schools/{school_code}/students/{massar_code}
    try {
      final stSnap = await schoolRef.collection('students').doc(cleanCode).get();
      if (stSnap.exists && stSnap.data() != null) {
        final d = stSnap.data()!;
        if (d['referred_to_admin'] == true) referredToAdmin = true;
        final arch = d['annual_archive'];
        if (arch is Map) {
          loadedFromCompactArchive = true;
          final unpacked = CompactArchiveService.unpackStudentAnnualArchive(arch);
          final s = unpacked.summary;
          unjHours = (s['unjustified_hours'] as num?)?.toDouble() ?? unjHours;
          jusHours = (s['justified_hours'] as num?)?.toDouble() ?? jusHours;
          tardiness = (s['tardiness'] as num?)?.toInt() ?? tardiness;
          repInd = (s['rep_ind'] as num?)?.toInt() ?? repInd;
          repCol = (s['rep_col'] as num?)?.toInt() ?? repCol;
          repOrg = (s['rep_org'] as num?)?.toInt() ?? repOrg;
          repSev = (s['rep_sev'] as num?)?.toInt() ?? repSev;
          behaviorScore = (s['behavior_score'] as num?)?.toDouble() ?? behaviorScore;

          for (final g in unpacked.grades) {
            final subj = (g['subject'] ?? '').toString().trim();
            final ex = int.tryParse('${g['exam_number'] ?? 1}') ?? 1;
            final key = '${subj.toLowerCase()}__$ex';
            if (subj.isNotEmpty && gradeKeys.add(key)) {
              grades.add(g);
            }
          }
          for (final h in unpacked.history) {
            registerNotification(
              date: (h['date'] ?? '').toString(),
              category: (h['category'] ?? 'إشعار مدرسي').toString(),
              rawText: (h['violation'] ?? '').toString(),
              channel: (h['communication_type'] ?? 'إشعار').toString(),
              sourceType: 'admin',
            );
          }
          if (arch['has_overflow'] == true) {
            final ovSnap = await schoolRef
                .collection('students')
                .doc(cleanCode)
                .collection('archive_overflow')
                .get();
            for (final doc in ovSnap.docs) {
              final items = doc.data()['items'];
              if (items is List) {
                for (final it in items.whereType<Map>()) {
                  registerNotification(
                    date: (it['date'] ?? '').toString(),
                    category: (it['category'] ?? 'أرشيف سنوي').toString(),
                    rawText: (it['text'] ?? '').toString(),
                    channel: (it['channel'] ?? 'إشعار').toString(),
                    sourceType: 'admin',
                  );
                }
              }
            }
          }
        }
      }
    } catch (_) {}

    // 1. المواظبة والسلوك والتقارير التأديبية (schools/{school}/archive/conduct_behavior)
    try {
      final conductSnap =
          await schoolRef.collection('archive').doc('conduct_behavior').get();
      if (conductSnap.exists && conductSnap.data() != null) {
        final d = conductSnap.data()!;
        conductLabel = (d['label'] ?? '').toString();
        if (d['items'] is Map) {
          final items = Map<String, dynamic>.from(d['items'] as Map);
          Map<String, dynamic>? rec;
          items.forEach((k, v) {
            if (k.trim().toUpperCase() == cleanCode && v is Map) {
              rec = Map<String, dynamic>.from(v);
            }
          });
          if (rec != null) {
            unjHours = (rec!['unjustified_hours'] as num?)?.toDouble() ?? unjHours;
            jusHours = (rec!['justified_hours'] as num?)?.toDouble() ?? jusHours;
            consecutiveDays =
                (rec!['consecutive_days'] as num?)?.toInt() ?? 0;
            tardiness = (rec!['tardiness_count'] as num?)?.toInt() ?? tardiness;
            repInd = (rec!['reports_individual'] as num?)?.toInt() ?? repInd;
            repCol = (rec!['reports_collective'] as num?)?.toInt() ?? repCol;
            repOrg = (rec!['reports_org'] as num?)?.toInt() ?? repOrg;
            repSev = (rec!['reports_severe'] as num?)?.toInt() ?? repSev;
            incRep = (rec!['incident_reports_count'] as num?)?.toInt() ?? 0;
            commits = (rec!['commitments_count'] as num?)?.toInt() ?? 0;
            behaviorScore =
                (rec!['behavior_score'] as num?)?.toDouble() ?? behaviorScore;
            if (rec!['referred_to_admin'] == true) referredToAdmin = true;
          }
        }
      }
    } catch (_) {}

    // 2. الغياب اليومي المباشر من الأساتذة (schools/{school}/absence_daily)
    try {
      final absSnap = await schoolRef.collection('absence_daily').get();
      for (final doc in absSnap.docs) {
        final recs = doc.data()['records'];
        if (recs is! Map) continue;
        recs.forEach((k, v) {
          if (k.toString().trim().toUpperCase() == cleanCode && v is Map) {
            final hrs = v['hours'];
            if (hrs is List) {
              final count = hrs.where((h) => h == true).length;
              if (v['justifie'] != true) {
                liveTeacherAbsentHours += count;
              } else {
                jusHours += count;
              }
            }
          }
        });
      }
    } catch (_) {}

    // 3. النقط من الإدارة base_data/notes_* (+ legacy notes_db)
    try {
      final schoolSnap = await schoolRef.get();
      final meta = schoolSnap.data() ?? {};
      final int ntChunks = (meta['notes_chunks'] as num?)?.toInt() ?? 0;
      if (ntChunks > 0) {
        final baseCol = schoolRef.collection('base_data');
        final snaps = await Future.wait(
          List.generate(ntChunks, (i) => baseCol.doc('notes_$i').get()),
        );
        for (final s in snaps) {
          if (!s.exists || s.data() == null) continue;
          final rows = s.data()!['rows'];
          if (rows is List) {
            for (final r in rows) {
              if (r is Map &&
                  (r['code'] ?? '').toString().trim().toUpperCase() ==
                      cleanCode) {
                final m = Map<String, dynamic>.from(r);
                final subj = (m['subject'] ?? '').toString().trim();
                final ex = int.tryParse('${m['exam_number'] ?? 1}') ?? 1;
                final key = '${subj.toLowerCase()}__$ex';
                if (gradeKeys.add(key)) {
                  grades.add({
                    'subject': subj,
                    'exam_number': ex,
                    'note': '${m['note'] ?? ''}',
                    'source': 'admin',
                    'imported_at': '${m['imported_at'] ?? ''}',
                  });
                }
              }
            }
          }
        }
      }
    } catch (_) {}

    // 4. النقط الفورية من ورقة التنقيط لدى الأستاذ (teacher_marks)
    try {
      final tmSnap = await schoolRef
          .collection('teacher_marks')
          .where('student_codes', arrayContains: cleanCode)
          .get();
      for (final doc in tmSnap.docs) {
        final d = doc.data();
        final subj = (d['subject'] ?? '').toString().trim();
        final hasAct = d['has_integrated_activities'] == true;
        final rows = d['rows'];
        if (rows is! List) continue;
        for (final r in rows) {
          if (r is! Map) continue;
          if ((r['code'] ?? '').toString().trim().toUpperCase() != cleanCode) {
            continue;
          }
          for (final exPair in [
            (1, r['exam1']),
            (2, r['exam2']),
            (3, r['exam3']),
          ]) {
            if (exPair.$2 == null) continue;
            final key = '${subj.toLowerCase()}__${exPair.$1}';
            grades.removeWhere(
                (g) => '${g['subject']}'.toLowerCase() == subj.toLowerCase() && g['exam_number'] == exPair.$1);
            gradeKeys.add(key);
            grades.add({
              'subject': subj,
              'exam_number': exPair.$1,
              'note': '${exPair.$2}',
              'source': 'teacher_mark_sheet',
              'activities_total': hasAct ? r['activities_total'] : null,
              'imported_at': (d['updated_at_iso'] ?? '').toString(),
            });
          }
          if (hasAct && r['activities_total'] != null) {
            final actKey = '${subj.toLowerCase()}__0';
            if (gradeKeys.add(actKey)) {
              grades.add({
                'subject': '$subj (الأنشطة المندمجة)',
                'exam_number': 0,
                'note': '${r['activities_total']}',
                'source': 'teacher_mark_sheet',
                'imported_at': (d['updated_at_iso'] ?? '').toString(),
              });
            }
          }
        }
      }
    } catch (_) {}

    // 5. أرشيف التلميذ الرسمي (schools/{school}/student_archive/{code})
    try {
      final archSnap =
          await schoolRef.collection('student_archive').doc(cleanCode).get();
      if (archSnap.exists && archSnap.data() != null) {
        final hist = archSnap.data()!['history'];
        if (hist is List) {
          for (final h in hist) {
            if (h is Map) {
              registerNotification(
                date: (h['date'] ?? h['sent_at'] ?? '').toString().trim(),
                category: (h['category'] ?? 'إشعار مدرسي').toString().trim(),
                rawText: (h['violation'] ?? h['title'] ?? '').toString().trim(),
                channel: (h['communication_type'] ?? 'إشعار').toString().trim(),
                sourceType:
                    (h['source_app'] == 'teacher_app') ? 'remark' : 'admin',
              );
            }
          }
        }
      }
    } catch (_) {}

    // 6. أرشيف تطبيق الأساتذة (teacher_app_archive — بدون إظهار اسم الأستاذ)
    try {
      final tArchSnap = await schoolRef
          .collection('teacher_app_archive')
          .where('massar_code', isEqualTo: cleanCode)
          .get();
      for (final doc in tArchSnap.docs) {
        final d = doc.data();
        if ((d['type'] ?? '').toString() == 'document') continue;
        registerNotification(
          date: '${d['date'] ?? ''} ${d['time'] ?? ''}'.trim(),
          category: (d['category'] ?? 'ملاحظات هيئة التدريس').toString(),
          rawText: (d['message'] ?? d['title'] ?? '').toString(),
          channel: (d['channel'] ?? 'إشعار').toString(),
          sourceType:
              (d['type'] ?? '').toString() == 'remark' ? 'remark' : 'teacher',
        );
      }
    } catch (_) {}

    notifications.sort((a, b) =>
        (b['date'] ?? '').toString().compareTo((a['date'] ?? '').toString()));
    remarks.sort((a, b) =>
        (b['date'] ?? '').toString().compareTo((a['date'] ?? '').toString()));
    disciplinary.sort((a, b) =>
        (b['date'] ?? '').toString().compareTo((a['date'] ?? '').toString()));

    return ChildDataBundle(
      unjustifiedHours: unjHours,
      justifiedHours: jusHours,
      liveTeacherAbsentHours: liveTeacherAbsentHours,
      consecutiveDays: consecutiveDays,
      tardinessCount: tardiness,
      reportsIndividual: repInd,
      reportsCollective: repCol,
      reportsOrg: repOrg,
      reportsSevere: repSev,
      incidentReports: incRep,
      commitmentsCount: commits,
      conductLabel: conductLabel,
      behaviorScore: behaviorScore,
      referredToAdmin: referredToAdmin,
      loadedFromCompactArchive: loadedFromCompactArchive,
      grades: grades,
      teacherRemarks: remarks,
      disciplinaryItems: disciplinary,
      notifications: notifications,
    );
  }
}
