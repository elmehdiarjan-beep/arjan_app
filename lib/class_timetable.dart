part of 'main.dart';

class TimetableSlotEntry {
  final String dayKey; // monday .. saturday
  final int slotIndex; // 0..7 (0-3 صباحاً، 4-7 مساءً)
  final String subject;
  final String teacher;
  final String className;
  final String room;

  TimetableSlotEntry({
    required this.dayKey,
    required this.slotIndex,
    required this.subject,
    required this.teacher,
    required this.className,
    required this.room,
  });
}

class SchoolHeaderData {
  final String schoolName;
  final String regionInfo;
  final String academy;
  final Uint8List? schoolLogoBytes;
  final Uint8List? ministryLogoBytes;

  SchoolHeaderData({
    required this.schoolName,
    required this.regionInfo,
    required this.academy,
    this.schoolLogoBytes,
    this.ministryLogoBytes,
  });
}

class PhoneContactOption {
  final String label;
  final String phone;

  const PhoneContactOption({
    required this.label,
    required this.phone,
  });
}

// ============================================================================
// ========== 0. خدمة توحيد الخط (Noto Naskh Arabic / Amiri) للصورة و PDF ======
// ============================================================================

class TimetableFontService {
  static const String unifiedFontFamily = 'TimetableNaskh';
  static bool _flutterFontRegistered = false;
  static Uint8List? _regularBytes;
  static Uint8List? _boldBytes;
  static pw.Font? _pdfRegular;
  static pw.Font? _pdfBold;

  static dynamic ensureUnifiedFontLoaded() async {
    if (_flutterFontRegistered && _pdfRegular != null && _pdfBold != null) {
      return;
    }

    try {
      if (!kIsWeb) {
        final cacheFile =
            await TimetableHelper.getPersistentHeaderCacheFile() as File?;
        final Directory? cacheDir = cacheFile?.parent;
        File? regFile;
        File? boldFile;

        if (cacheDir != null) {
          regFile = File(
              '${cacheDir.path}${Platform.pathSeparator}NotoNaskhArabic-Regular.ttf');
          boldFile = File(
              '${cacheDir.path}${Platform.pathSeparator}NotoNaskhArabic-Bold.ttf');

          if (await regFile.exists() && await boldFile.exists()) {
            final r = await regFile.readAsBytes();
            final b = await boldFile.readAsBytes();
            if (r.length > 10000 && b.length > 10000) {
              _regularBytes = r;
              _boldBytes = b;
            }
          }
        }

        // تحميل خط Noto Naskh Arabic (البديل المحسّن لـ Amiri) وتخزينه محلياً
        if (_regularBytes == null || _boldBytes == null) {
          final client = HttpClient()
            ..connectionTimeout = const Duration(seconds: 6);
          try {
            final reqReg = await client.getUrl(Uri.parse(
                'https://raw.githubusercontent.com/google/fonts/main/ofl/notonaskharabic/NotoNaskhArabic%5Bwght%5D.ttf'));
            final resReg = await reqReg.close();
            if (resReg.statusCode == 200) {
              final List<int> collected = [];
              await for (final chunk in resReg) {
                collected.addAll(chunk);
              }
              final bytes = Uint8List.fromList(collected);
              if (bytes.length > 10000) {
                _regularBytes = bytes;
                _boldBytes = bytes;
                if (regFile != null && boldFile != null) {
                  await regFile.writeAsBytes(bytes, flush: true);
                  await boldFile.writeAsBytes(bytes, flush: true);
                }
              }
            }
          } catch (_) {
          } finally {
            client.close();
          }
        }
      }

      if (_regularBytes != null && _boldBytes != null) {
        if (!_flutterFontRegistered) {
          final loader = FontLoader(unifiedFontFamily);
          loader.addFont(
              Stream.value(ByteData.sublistView(_regularBytes!)).first);
          loader.addFont(Stream.value(ByteData.sublistView(_boldBytes!)).first);
          await loader.load();
          _flutterFontRegistered = true;
        }
        _pdfRegular ??= pw.Font.ttf(ByteData.sublistView(_regularBytes!));
        _pdfBold ??= pw.Font.ttf(ByteData.sublistView(_boldBytes!));
      }
    } catch (_) {}
  }

  static dynamic getPdfFonts() async {
    await ensureUnifiedFontLoaded();
    if (_pdfRegular != null && _pdfBold != null) {
      return <String, pw.Font>{'regular': _pdfRegular!, 'bold': _pdfBold!};
    }
    try {
      final reg = await PdfGoogleFonts.notoNaskhArabicRegular();
      final bld = await PdfGoogleFonts.notoNaskhArabicBold();
      _pdfRegular = reg;
      _pdfBold = bld;
      return <String, pw.Font>{'regular': reg, 'bold': bld};
    } catch (_) {
      try {
        final regAmiri = await PdfGoogleFonts.amiriRegular();
        final bldAmiri = await PdfGoogleFonts.amiriBold();
        _pdfRegular = regAmiri;
        _pdfBold = bldAmiri;
        return <String, pw.Font>{'regular': regAmiri, 'bold': bldAmiri};
      } catch (_) {}

      if (!kIsWeb) {
        final List<String> localPaths = Platform.isWindows
            ? [
                r'C:\Windows\Fonts\tradbdo.ttf',
                r'C:\Windows\Fonts\trado.ttf',
                r'C:\Windows\Fonts\tahomabd.ttf',
                r'C:\Windows\Fonts\arialbd.ttf',
              ]
            : [
                '/system/fonts/NotoNaskhArabic-Bold.ttf',
                '/system/fonts/NotoNaskhArabic-Regular.ttf',
                '/system/fonts/NotoSansArabic-Bold.ttf',
              ];
        pw.Font? found;
        for (final path in localPaths) {
          try {
            final f = File(path);
            if (await f.exists()) {
              final bytes = await f.readAsBytes();
              found = pw.Font.ttf(bytes.buffer.asByteData());
              break;
            }
          } catch (_) {}
        }
        if (found != null) {
          return <String, pw.Font>{'regular': found, 'bold': found};
        }
      }
      return <String, pw.Font>{
        'regular': pw.Font.helvetica(),
        'bold': pw.Font.helveticaBold(),
      };
    }
  }
}

// ============================================================================
// ==================== 1. المساعد والتخزين المحلي والسحابي ====================
// ============================================================================

class TimetableHelper {
  static String? cachedSchoolLogoB64;
  static String? cachedMinistryLogoB64;
  static const List<String> dayKeys = [
    'monday',
    'tuesday',
    'wednesday',
    'thursday',
    'friday',
    'saturday',
  ];

  static const Map<String, String> dayLabelsAr = {
    'monday': 'الإثنين',
    'tuesday': 'الثلاثاء',
    'wednesday': 'الأربعاء',
    'thursday': 'الخميس',
    'friday': 'الجمعة',
    'saturday': 'السبت',
  };

  static const List<String> hourRanges = [
    '08:00-09:00',
    '09:00-10:00',
    '10:00-11:00',
    '11:00-12:00',
    '14:00-15:00',
    '15:00-16:00',
    '16:00-17:00',
    '17:00-18:00',
  ];

  static dynamic getPersistentHeaderCacheFile() async {
    if (kIsWeb) return null;
    try {
      String baseDir;
      if (Platform.isWindows) {
        baseDir = Platform.environment['LOCALAPPDATA'] ??
            Platform.environment['USERPROFILE'] ??
            Directory.systemTemp.path;
      } else {
        baseDir = Directory.systemTemp.path;
      }
      final dir = Directory('$baseDir${Platform.pathSeparator}ArjanSchoolData');
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      return File(
          '${dir.path}${Platform.pathSeparator}school_header_cache.json');
    } catch (_) {
      return null;
    }
  }

  static dynamic saveHeaderToLocalFile(Map<String, dynamic> data) async {
    try {
      final file = await getPersistentHeaderCacheFile() as File?;
      if (file == null) return;
      Map<String, dynamic> existing = {};
      if (await file.exists()) {
        try {
          existing = jsonDecode(await file.readAsString(encoding: utf8))
              as Map<String, dynamic>;
        } catch (_) {}
      }
      existing.addAll(data);
      await file.writeAsString(jsonEncode(existing), encoding: utf8);
    } catch (_) {}
  }

  static dynamic loadSchoolHeaderData() async {
    await TimetableFontService.ensureUnifiedFontLoaded();

    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();

    final String schoolCode = (prefs.getString('school_code') ?? '').trim();

    String schoolName = (prefs.getString('saved_school_name') ??
            prefs.getString('school_name') ??
            prefs.getString('etablissement') ??
            '')
        .trim();
    String regionInfo = (prefs.getString('saved_region_info') ??
            prefs.getString('school_region') ??
            prefs.getString('city_name') ??
            '')
        .replaceAll('إقليم:', '')
        .replaceAll('إقليم :', '')
        .trim();
    String academy =
        (prefs.getString('saved_academy') ?? prefs.getString('academy') ?? '')
            .trim();

    String? schoolLogoB64 =
        cachedSchoolLogoB64 ?? prefs.getString('school_logo_base64');
    String? ministryLogoB64 =
        cachedMinistryLogoB64 ?? prefs.getString('ministry_logo_base64');

    if (!kIsWeb) {
      try {
        final cacheFile = await getPersistentHeaderCacheFile() as File?;
        if (cacheFile != null && await cacheFile.exists()) {
          final Map<String, dynamic> localMap =
              jsonDecode(await cacheFile.readAsString(encoding: utf8))
                  as Map<String, dynamic>;
          if (schoolName.isEmpty || schoolName == 'مؤسسة تعليمية') {
            schoolName = (localMap['school_name'] ?? '').toString().trim();
          }
          if (regionInfo.isEmpty) {
            regionInfo = (localMap['region_info'] ?? '').toString().trim();
          }
          if (academy.isEmpty) {
            academy = (localMap['academy'] ?? '').toString().trim();
          }
          if (schoolLogoB64 == null || schoolLogoB64.isEmpty) {
            schoolLogoB64 = localMap['school_logo_base64']?.toString();
          }
          if (ministryLogoB64 == null || ministryLogoB64.isEmpty) {
            ministryLogoB64 = localMap['ministry_logo_base64']?.toString();
          }
        }
      } catch (_) {}
    }

    if (schoolCode.isNotEmpty &&
        schoolCode != 'XYZ' &&
        (schoolName.isEmpty ||
            schoolName == 'مؤسسة تعليمية' ||
            schoolLogoB64 == null ||
            schoolLogoB64.isEmpty ||
            ministryLogoB64 == null ||
            ministryLogoB64.isEmpty)) {
      try {
        final doc = await FirebaseFirestore.instance
            .collection('schools')
            .doc(schoolCode)
            .get();
        if (doc.exists && doc.data() != null) {
          final d = doc.data()!;
          final cloudName =
              (d['school_name'] ?? d['name'] ?? d['etablissement'] ?? '')
                  .toString()
                  .trim();
          final cloudRegion = (d['region_info'] ??
                  d['region'] ??
                  d['city'] ??
                  d['direction'] ??
                  '')
              .toString()
              .replaceAll('إقليم:', '')
              .replaceAll('إقليم :', '')
              .trim();
          final cloudAcademy =
              (d['academy'] ?? d['academie'] ?? '').toString().trim();
          final cloudSchoolLogo = d['school_logo_base64']?.toString();
          final cloudMinistryLogo = d['ministry_logo_base64']?.toString();

          if ((schoolName.isEmpty || schoolName == 'مؤسسة تعليمية') &&
              cloudName.isNotEmpty) {
            schoolName = cloudName;
            await prefs.setString('saved_school_name', schoolName);
            await prefs.setString('school_name', schoolName);
          }
          if (regionInfo.isEmpty && cloudRegion.isNotEmpty) {
            regionInfo = cloudRegion;
            await prefs.setString('saved_region_info', regionInfo);
          }
          if (academy.isEmpty && cloudAcademy.isNotEmpty) {
            academy = cloudAcademy;
            await prefs.setString('saved_academy', academy);
          }
          if ((schoolLogoB64 == null || schoolLogoB64.isEmpty) &&
              cloudSchoolLogo != null &&
              cloudSchoolLogo.isNotEmpty) {
            schoolLogoB64 = cloudSchoolLogo;
            cachedSchoolLogoB64 = cloudSchoolLogo;
            try {
              await prefs.setString('school_logo_base64', schoolLogoB64);
            } catch (_) {}
          }
          if ((ministryLogoB64 == null || ministryLogoB64.isEmpty) &&
              cloudMinistryLogo != null &&
              cloudMinistryLogo.isNotEmpty) {
            ministryLogoB64 = cloudMinistryLogo;
            cachedMinistryLogoB64 = cloudMinistryLogo;
            try {
              await prefs.setString('ministry_logo_base64', ministryLogoB64);
            } catch (_) {}
          }

          await saveHeaderToLocalFile({
            if (schoolName.isNotEmpty) 'school_name': schoolName,
            if (regionInfo.isNotEmpty) 'region_info': regionInfo,
            if (academy.isNotEmpty) 'academy': academy,
            if (schoolLogoB64 != null && schoolLogoB64.isNotEmpty)
              'school_logo_base64': schoolLogoB64,
            if (ministryLogoB64 != null && ministryLogoB64.isNotEmpty)
              'ministry_logo_base64': ministryLogoB64,
          });
        }
      } catch (_) {}
    }

    if (schoolName.isEmpty) {
      schoolName = 'مؤسسة تعليمية';
    }

    final Uint8List? schoolBytes =
        await _decodeAndNormalizeLogo(schoolLogoB64) as Uint8List?;
    final Uint8List? ministryBytes =
        await _decodeAndNormalizeLogo(ministryLogoB64) as Uint8List?;

    return SchoolHeaderData(
      schoolName: schoolName,
      regionInfo: regionInfo,
      academy: academy,
      schoolLogoBytes: schoolBytes,
      ministryLogoBytes: ministryBytes,
    );
  }

  static dynamic _decodeAndNormalizeLogo(String? rawB64) async {
    if (rawB64 == null || rawB64.trim().isEmpty) return null;
    try {
      String clean = rawB64.trim();
      if (clean.contains(',')) {
        clean = clean.split(',').last.trim();
      }
      clean = clean.replaceAll(RegExp(r'\s+'), '');
      final Uint8List rawBytes = base64Decode(clean);
      try {
        final ui.Codec codec = await ui.instantiateImageCodec(rawBytes);
        final ui.FrameInfo frame = await codec.getNextFrame();
        final pngData =
            await frame.image.toByteData(format: ui.ImageByteFormat.png);
        if (pngData != null) return pngData.buffer.asUint8List();
      } catch (_) {}
      return rawBytes;
    } catch (_) {
      return null;
    }
  }

  static List<TimetableSlotEntry> parseAllRows() {
    final List<TimetableSlotEntry> list = [];
    for (final raw in globalTimetableRows) {
      if (raw is! Map) continue;
      final m = Map<String, dynamic>.from(raw);
      final String dayRaw =
          (m['day'] ?? m['Day'] ?? m['اليوم'] ?? '').toString().trim();
      final String hourRaw =
          (m['hour'] ?? m['Hour'] ?? m['الحصة'] ?? '').toString().trim();
      final String subject =
          (m['subject'] ?? m['Subject'] ?? m['المادة'] ?? '').toString().trim();
      final String teacher =
          (m['teacher'] ?? m['Teachers'] ?? m['الأستاذ'] ?? '')
              .toString()
              .trim();
      final String cls = (m['class'] ?? m['Students Sets'] ?? m['القسم'] ?? '')
          .toString()
          .trim();
      final String room =
          (m['room'] ?? m['Room'] ?? m['القاعة'] ?? '').toString().trim();

      if (dayRaw.isEmpty || hourRaw.isEmpty) continue;

      final String dUp = dayRaw.toUpperCase();
      String dKey = '';
      if (dUp.contains('LUNDI') ||
          dUp.contains('اثنين') ||
          dUp.contains('إثنين')) {
        dKey = 'monday';
      } else if (dUp.contains('MARDI') || dUp.contains('ثلاثاء')) {
        dKey = 'tuesday';
      } else if (dUp.contains('MERCREDI') ||
          dUp.contains('اربعاء') ||
          dUp.contains('أربعاء')) {
        dKey = 'wednesday';
      } else if (dUp.contains('JEUDI') || dUp.contains('خميس')) {
        dKey = 'thursday';
      } else if (dUp.contains('VENDREDI') || dUp.contains('جمعة')) {
        dKey = 'friday';
      } else if (dUp.contains('SAMEDI') || dUp.contains('سبت')) {
        dKey = 'saturday';
      }
      if (dKey.isEmpty) continue;

      final bool isEvening =
          dUp.endsWith('_S') || dUp.contains('SOIR') || dUp.contains('مساء');
      final String hUp = hourRaw.toUpperCase().replaceAll(' ', '');
      int slot = -1;

      if (hUp == 'H1' || hUp.startsWith('08:') || hUp.startsWith('8:')) {
        slot = isEvening ? 4 : 0;
      } else if (hUp == 'H2' || hUp.startsWith('09:') || hUp.startsWith('9:')) {
        slot = isEvening ? 5 : 1;
      } else if (hUp == 'H3' || hUp.startsWith('10:')) {
        slot = isEvening ? 6 : 2;
      } else if (hUp == 'H4' || hUp.startsWith('11:')) {
        slot = isEvening ? 7 : 3;
      } else if (hUp == 'H5' || hUp.startsWith('14:')) {
        slot = 4;
      } else if (hUp == 'H6' || hUp.startsWith('15:')) {
        slot = 5;
      } else if (hUp == 'H7' || hUp.startsWith('16:')) {
        slot = 6;
      } else if (hUp == 'H8' || hUp.startsWith('17:')) {
        slot = 7;
      }

      if (slot < 0 || slot > 7) continue;

      list.add(TimetableSlotEntry(
        dayKey: dKey,
        slotIndex: slot,
        subject: subject,
        teacher: teacher,
        className: cls,
        room: room.isEmpty ? 'بدون قاعة' : room,
      ));
    }
    return list;
  }

  static Color getSubjectColor(String subject) {
    final s = subject.toUpperCase();
    if (s.contains('عربية') || s.contains('ARAB'))
      return const Color(0xFF84CC16);
    if (s.contains('MTH') || s.contains('رياضيات'))
      return const Color(0xFFF87171);
    if (s.contains('PC') || s.contains('فيزياء'))
      return const Color(0xFF38BDF8);
    if (s.contains('SVT') || s.contains('علوم')) return const Color(0xFF2DD4BF);
    if (s.contains('FR') || s.contains('فرنسية'))
      return const Color(0xFFFACC15);
    if (s.contains('ANG') || s.contains('إنجليزية'))
      return const Color(0xFFA855F7);
    if (s.contains('HG') || s.contains('اجتماعيات'))
      return const Color(0xFFFB7185);
    if (s.contains('إسلامية') || s.contains('ISL'))
      return const Color(0xFFFDE047);
    if (s.contains('EPS') || s.contains('بدنية'))
      return const Color(0xFF4ADE80);
    if (s.contains('فلسفة') || s.contains('PHILO'))
      return const Color(0xFF818CF8);
    if (s.contains('INFO') || s.contains('معلوميات'))
      return const Color(0xFF22D3EE);
    return const Color(0xFF60A5FA);
  }

  static PdfColor getSubjectPdfColor(String subject) {
    final s = subject.toUpperCase();
    if (s.contains('عربية') || s.contains('ARAB'))
      return PdfColor.fromHex('#ECFCCB');
    if (s.contains('MTH') || s.contains('رياضيات'))
      return PdfColor.fromHex('#FEE2E2');
    if (s.contains('PC') || s.contains('فيزياء'))
      return PdfColor.fromHex('#E0F2FE');
    if (s.contains('SVT') || s.contains('علوم'))
      return PdfColor.fromHex('#CCFBF1');
    if (s.contains('FR') || s.contains('فرنسية'))
      return PdfColor.fromHex('#FEF9C3');
    if (s.contains('ANG') || s.contains('إنجليزية'))
      return PdfColor.fromHex('#F3E8FF');
    if (s.contains('HG') || s.contains('اجتماعيات'))
      return PdfColor.fromHex('#FCE7F3');
    if (s.contains('إسلامية') || s.contains('ISL'))
      return PdfColor.fromHex('#FEF3C7');
    if (s.contains('EPS') || s.contains('بدنية'))
      return PdfColor.fromHex('#DCFCE7');
    if (s.contains('فلسفة') || s.contains('PHILO'))
      return PdfColor.fromHex('#E0E7FF');
    if (s.contains('INFO') || s.contains('معلوميات'))
      return PdfColor.fromHex('#CFFAFE');
    return PdfColor.fromHex('#DBEAFE');
  }

  static List<PhoneContactOption> extractStudentPhoneOptions(
    Map<String, dynamic> student,
  ) {
    final String code =
        (student['code'] ?? student['massar'] ?? '').toString().trim();
    final tInfo = globalTuteursDb[code] ?? {};

    final List<dynamic> rawSources = [
      {
        'role': 'الوصي',
        'raw':
            (tInfo['tuteur_phone'] ?? student['tuteur_phone'] ?? '').toString(),
      },
      {
        'role': 'الأب',
        'raw':
            (tInfo['father_phone'] ?? student['father_phone'] ?? '').toString(),
      },
      {
        'role': 'الأم',
        'raw':
            (tInfo['mother_phone'] ?? student['mother_phone'] ?? '').toString(),
      },
    ];

    final List<PhoneContactOption> result = [];
    final Set<String> seenNormalized = {};

    for (final src in rawSources) {
      final String role = src['role']!;
      final List<String> nums = extractPhoneNumbers(src['raw']!);
      for (int i = 0; i < nums.length; i++) {
        final String numStr = nums[i].trim();
        final String norm = numStr.replaceAll(RegExp(r'\D'), '');
        if (norm.isEmpty || seenNormalized.contains(norm)) continue;
        seenNormalized.add(norm);
        final String suffix = nums.length > 1 ? ' (${i + 1})' : '';
        result.add(PhoneContactOption(label: '$role$suffix', phone: numStr));
      }
    }
    return result;
  }

  static String buildSmsScheduleText({
    required String targetTitle,
    required String schoolName,
    required List<TimetableSlotEntry> entries,
    required bool isTeacher,
  }) {
    final StringBuffer sb = StringBuffer();
    sb.writeln(schoolName);
    sb.writeln(isTeacher
        ? 'جدول حصص الأستاذ(ة): $targetTitle'
        : 'استعمال الزمن: $targetTitle');

    for (final dKey in dayKeys) {
      final dayName = dayLabelsAr[dKey]!;
      final daySlots = entries.where((e) => e.dayKey == dKey).toList()
        ..sort((a, b) => a.slotIndex.compareTo(b.slotIndex));

      if (daySlots.isEmpty) {
        sb.writeln('$dayName: لا توجد حصص');
        continue;
      }

      final morning = daySlots.where((s) => s.slotIndex < 4).toList();
      final evening = daySlots.where((s) => s.slotIndex >= 4).toList();

      final List<String> parts = [];
      if (morning.isNotEmpty) {
        final startM = hourRanges[morning.first.slotIndex].split('-')[0];
        final endM = hourRanges[morning.last.slotIndex].split('-')[1];
        final subsM = morning
            .map((s) => isTeacher
                ? '${s.className}(${s.room})'
                : '${s.subject}(${s.room})')
            .join('، ');
        parts.add('ص($startM-$endM): $subsM');
      }
      if (evening.isNotEmpty) {
        final startS = hourRanges[evening.first.slotIndex].split('-')[0];
        final endS = hourRanges[evening.last.slotIndex].split('-')[1];
        final subsS = evening
            .map((s) => isTeacher
                ? '${s.className}(${s.room})'
                : '${s.subject}(${s.room})')
            .join('، ');
        parts.add('م($startS-$endS): $subsS');
      }
      sb.writeln('$dayName: ${parts.join(' | ')}');
    }
    return sb.toString();
  }
}

// ============================================================================
// ==================== 2. صورة طبق الأصل لورقة استعمال الزمن ==================
// ============================================================================

class TimetableReplicaSheet extends StatelessWidget {
  final String targetTitle; // القسم (مثل TCSF-1) أو اسم الأستاذ
  final String headerLabel;
  final String? studentName; // اسم التلميذ إن وجد
  final bool isTeacher;
  final List<TimetableSlotEntry> entries;
  final SchoolHeaderData headerData;

  const TimetableReplicaSheet({
    super.key,
    required this.targetTitle,
    required this.headerLabel,
    this.studentName,
    required this.isTeacher,
    required this.entries,
    required this.headerData,
  });

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final String schoolYear = now.month >= 9
        ? '${now.year}/${now.year + 1}'
        : '${now.year - 1}/${now.year}';
    final String printStamp = DateFormat('HH:mm : dd-MM-yyyy').format(now);

    final String headerLine = [
      if (headerData.academy.isNotEmpty) headerData.academy,
      if (headerData.regionInfo.isNotEmpty) 'مديرية ${headerData.regionInfo}',
      headerData.schoolName,
    ].join(' - ');

    final bool hasMinistry = headerData.ministryLogoBytes != null;
    final bool hasSchool = headerData.schoolLogoBytes != null;
    final bool hasStudent =
        studentName != null && studentName!.trim().isNotEmpty;

    const TextHeightBehavior safeTextHeight = TextHeightBehavior(
      applyHeightToFirstAscent: true,
      applyHeightToLastDescent: true,
    );

    return Directionality(
      textDirection: TextDirection.rtl,
      child: DefaultTextStyle.merge(
        style: const TextStyle(
          fontFamily: TimetableFontService.unifiedFontFamily,
          fontFamilyFallback: [
            'Noto Naskh Arabic',
            'Amiri',
            'Traditional Arabic',
            'Tahoma',
            'Arial',
          ],
        ),
        child: Container(
          width: 780,
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
          color: Colors.white,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 1. الترويسة المطابقة للتصميم النهائي
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  if (hasMinistry)
                    SizedBox(
                      height: 68,
                      child: Image.memory(
                        headerData.ministryLogoBytes!,
                        fit: BoxFit.contain,
                        alignment: Alignment.centerRight,
                      ),
                    )
                  else
                    Flexible(
                      flex: 3,
                      child: Text(
                        headerLine,
                        style: const TextStyle(
                          color: Colors.black87,
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  const SizedBox(width: 8),
                  if (hasStudent) ...[
                    Expanded(
                      flex: 3,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text(
                            'جدول حصص التلميذ(ة) :',
                            textAlign: TextAlign.center,
                            textHeightBehavior: safeTextHeight,
                            style: TextStyle(
                              color: Colors.black,
                              fontSize: 13.5,
                              fontWeight: FontWeight.bold,
                              height: 1.3,
                            ),
                          ),
                          Text(
                            studentName!.trim(),
                            textAlign: TextAlign.center,
                            textHeightBehavior: safeTextHeight,
                            style: const TextStyle(
                              color: Colors.black,
                              fontSize: 15,
                              fontWeight: FontWeight.bold,
                              height: 1.3,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      flex: 2,
                      child: Directionality(
                        textDirection: TextDirection.ltr,
                        child: Text(
                          targetTitle,
                          textAlign: TextAlign.center,
                          textHeightBehavior: safeTextHeight,
                          style: const TextStyle(
                            color: Colors.black,
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                            height: 1.3,
                          ),
                        ),
                      ),
                    ),
                  ] else ...[
                    Expanded(
                      flex: 3,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            headerLabel,
                            textAlign: TextAlign.center,
                            textHeightBehavior: safeTextHeight,
                            style: const TextStyle(
                              color: Colors.black,
                              fontSize: 13.5,
                              fontWeight: FontWeight.bold,
                              height: 1.3,
                            ),
                          ),
                          Text(
                            targetTitle,
                            textAlign: TextAlign.center,
                            textHeightBehavior: safeTextHeight,
                            style: const TextStyle(
                              color: Colors.black,
                              fontSize: 15,
                              fontWeight: FontWeight.bold,
                              height: 1.3,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(width: 6),
                  Expanded(
                    flex: 2,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text(
                          'الموسم الدراسي :',
                          textAlign: TextAlign.center,
                          textHeightBehavior: safeTextHeight,
                          style: TextStyle(
                            color: Colors.black,
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                            height: 1.3,
                          ),
                        ),
                        Text(
                          schoolYear,
                          textAlign: TextAlign.center,
                          textHeightBehavior: safeTextHeight,
                          style: const TextStyle(
                            color: Colors.black,
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                            height: 1.3,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (hasSchool)
                    SizedBox(
                      height: 68,
                      child: Image.memory(
                        headerData.schoolLogoBytes!,
                        fit: BoxFit.contain,
                        alignment: Alignment.centerLeft,
                      ),
                    ),
                ],
              ),
              const Divider(color: Colors.black, thickness: 1.2, height: 10),

              // 2. الجدول الأسبوعي الرئيسي
              Table(
                border: TableBorder.all(color: Colors.black, width: 1.0),
                columnWidths: const {
                  0: FlexColumnWidth(1.12),
                  1: FlexColumnWidth(1.0),
                  2: FlexColumnWidth(1.0),
                  3: FlexColumnWidth(1.0),
                  4: FlexColumnWidth(1.0),
                  5: FlexColumnWidth(1.0),
                  6: FlexColumnWidth(1.0),
                  7: FlexColumnWidth(1.0),
                  8: FlexColumnWidth(1.0),
                },
                children: [
                  TableRow(
                    decoration: const BoxDecoration(color: Color(0xFFE5E7EB)),
                    children: [
                      Container(
                        height: 28,
                        alignment: Alignment.center,
                        child: Directionality(
                          textDirection: TextDirection.ltr,
                          child: Text('${entries.length} h',
                              style: const TextStyle(
                                  color: Colors.black,
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold)),
                        ),
                      ),
                      ...TimetableHelper.hourRanges.map((hr) {
                        return Container(
                          height: 28,
                          alignment: Alignment.center,
                          child: Directionality(
                            textDirection: TextDirection.ltr,
                            child: Text(hr,
                                style: const TextStyle(
                                    color: Colors.black,
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.bold)),
                          ),
                        );
                      }),
                    ],
                  ),
                  ...TimetableHelper.dayKeys.map((dKey) {
                    return TableRow(
                      children: [
                        Container(
                          height: 58,
                          alignment: Alignment.center,
                          color: const Color(0xFFF3F4F6),
                          child: Text(
                            TimetableHelper.dayLabelsAr[dKey]!,
                            textHeightBehavior: safeTextHeight,
                            style: const TextStyle(
                                color: Colors.black,
                                fontSize: 13,
                                height: 1.3,
                                fontWeight: FontWeight.bold),
                          ),
                        ),
                        ...List.generate(8, (slotIdx) {
                          final slot = entries
                              .cast<TimetableSlotEntry?>()
                              .firstWhere(
                                (e) =>
                                    e!.dayKey == dKey && e.slotIndex == slotIdx,
                                orElse: () => null,
                              );
                          if (slot == null) {
                            return Container(
                              height: 58,
                              color: Colors.white,
                            );
                          }
                          final bg =
                              TimetableHelper.getSubjectColor(slot.subject);
                          final line2 =
                              isTeacher ? slot.className : slot.teacher;
                          return Container(
                            height: 58,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 2, vertical: 2),
                            color: bg.withValues(alpha: 0.45),
                            alignment: Alignment.center,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Padding(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 2),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Text(
                                      slot.subject,
                                      textAlign: TextAlign.center,
                                      maxLines: 1,
                                      textHeightBehavior: safeTextHeight,
                                      style: const TextStyle(
                                          color: Colors.black,
                                          fontSize: 12,
                                          height: 1.3,
                                          fontWeight: FontWeight.bold),
                                    ),
                                    Text(
                                      line2,
                                      textAlign: TextAlign.center,
                                      maxLines: 1,
                                      textHeightBehavior: safeTextHeight,
                                      style: const TextStyle(
                                          color: Colors.black,
                                          fontSize: 11,
                                          height: 1.3,
                                          fontWeight: FontWeight.w700),
                                    ),
                                    Text(
                                      slot.room,
                                      textAlign: TextAlign.center,
                                      maxLines: 1,
                                      textHeightBehavior: safeTextHeight,
                                      style: const TextStyle(
                                          color: Colors.black,
                                          fontSize: 11,
                                          height: 1.3,
                                          fontWeight: FontWeight.bold),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        }),
                      ],
                    );
                  }),
                ],
              ),

              const SizedBox(height: 10),

              // 3. سطر التذييل
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('توقيع وختم الإدارة :',
                      textHeightBehavior: safeTextHeight,
                      style: TextStyle(
                          color: Colors.black,
                          fontSize: 11.5,
                          fontWeight: FontWeight.bold)),
                  Text(printStamp,
                      textHeightBehavior: safeTextHeight,
                      style: const TextStyle(
                          color: Colors.black87,
                          fontSize: 10,
                          fontWeight: FontWeight.bold)),
                ],
              ),
              const SizedBox(height: 32),
            ],
          ),
        ),
      ),
    );
  }
}

// ============================================================================
// =============== 3. مولّد PDF (بنفس خط النسخ الموحّد والترويسة) ==============
// ============================================================================

class TimetablePdfService {
  static dynamic generateHalfA4Pdf({
    required List<dynamic> items,
    bool twoPerPage = false,
  }) async {
    final SchoolHeaderData headerData =
        await TimetableHelper.loadSchoolHeaderData() as SchoolHeaderData;

    pw.MemoryImage? schoolLogoImg;
    pw.MemoryImage? ministryLogoImg;
    try {
      if (headerData.schoolLogoBytes != null) {
        schoolLogoImg = pw.MemoryImage(headerData.schoolLogoBytes!);
      }
    } catch (_) {}
    try {
      if (headerData.ministryLogoBytes != null) {
        ministryLogoImg = pw.MemoryImage(headerData.ministryLogoBytes!);
      }
    } catch (_) {}

    final fonts =
        await TimetableFontService.getPdfFonts() as Map<String, pw.Font>;
    final pw.Font fontRegular = fonts['regular']!;
    final pw.Font fontBold = fonts['bold']!;

    final now = DateTime.now();
    final String schoolYear = now.month >= 9
        ? '${now.year}/${now.year + 1}'
        : '${now.year - 1}/${now.year}';
    final String printStamp = DateFormat('HH:mm : dd-MM-yyyy').format(now);

    final pdf = pw.Document(
      theme: pw.ThemeData.withFont(base: fontRegular, bold: fontBold),
    );

    final int step = twoPerPage ? 2 : 1;
    final int totalPages = (items.length / step).ceil();

    for (int p = 0; p < totalPages; p++) {
      final firstItem = Map<String, dynamic>.from(items[p * step] as Map);
      final secondItem = (twoPerPage && (p * step + 1) < items.length)
          ? Map<String, dynamic>.from(items[p * step + 1] as Map)
          : null;

      pdf.addPage(
        pw.Page(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.symmetric(horizontal: 18, vertical: 10),
          build: (pw.Context ctx) {
            return pw.Directionality(
              textDirection: pw.TextDirection.rtl,
              child: pw.Column(
                children: [
                  pw.SizedBox(
                    height: 398,
                    child: _buildHalfSheetBlock(
                      item: firstItem,
                      headerData: headerData,
                      schoolYear: schoolYear,
                      printStamp: printStamp,
                      ministryLogo: ministryLogoImg,
                      schoolLogo: schoolLogoImg,
                    ),
                  ),
                  if (secondItem != null) ...[
                    pw.Padding(
                      padding: const pw.EdgeInsets.symmetric(vertical: 4),
                      child: pw.Divider(
                        borderStyle: pw.BorderStyle.dashed,
                        color: PdfColors.grey600,
                        thickness: 0.8,
                      ),
                    ),
                    pw.SizedBox(
                      height: 398,
                      child: _buildHalfSheetBlock(
                        item: secondItem,
                        headerData: headerData,
                        schoolYear: schoolYear,
                        printStamp: printStamp,
                        ministryLogo: ministryLogoImg,
                        schoolLogo: schoolLogoImg,
                      ),
                    ),
                  ],
                ],
              ),
            );
          },
        ),
      );
    }

    return pdf.save();
  }

  static pw.Widget _buildHalfSheetBlock({
    required Map<String, dynamic> item,
    required SchoolHeaderData headerData,
    required String schoolYear,
    required String printStamp,
    required pw.MemoryImage? ministryLogo,
    required pw.MemoryImage? schoolLogo,
  }) {
    final String targetTitle = (item['title'] ?? '').toString();
    final String headerLabel =
        (item['headerLabel'] ?? 'جدول حصص القسم :').toString();
    final String studentName = (item['studentName'] ?? '').toString().trim();
    final bool hasStudent = studentName.isNotEmpty;
    final bool isTeacher = item['isTeacher'] == true;
    final List<TimetableSlotEntry> entries =
        List<TimetableSlotEntry>.from(item['entries'] as Iterable? ?? []);

    final String headerLine = [
      if (headerData.academy.isNotEmpty) headerData.academy,
      if (headerData.regionInfo.isNotEmpty) 'مديرية ${headerData.regionInfo}',
      headerData.schoolName,
    ].join(' - ');

    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: [
        // 1. الترويسة المطابقة تماماً للصورة
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          crossAxisAlignment: pw.CrossAxisAlignment.center,
          children: [
            if (ministryLogo != null)
              pw.Container(
                height: 52,
                child: pw.Image(
                  ministryLogo,
                  fit: pw.BoxFit.contain,
                  alignment: pw.Alignment.centerRight,
                ),
              )
            else
              pw.Expanded(
                flex: 3,
                child: pw.Text(
                  headerLine,
                  style: pw.TextStyle(
                    fontSize: 9,
                    fontWeight: pw.FontWeight.bold,
                    color: PdfColors.black,
                  ),
                ),
              ),
            pw.SizedBox(width: 6),
            if (hasStudent) ...[
              pw.Expanded(
                flex: 3,
                child: pw.Column(
                  mainAxisSize: pw.MainAxisSize.min,
                  crossAxisAlignment: pw.CrossAxisAlignment.center,
                  children: [
                    pw.Text(
                      'جدول حصص التلميذ(ة) :',
                      textAlign: pw.TextAlign.center,
                      style: pw.TextStyle(
                        fontSize: 10.5,
                        fontWeight: pw.FontWeight.bold,
                        color: PdfColors.black,
                        height: 1.25,
                      ),
                    ),
                    pw.Text(
                      studentName,
                      textAlign: pw.TextAlign.center,
                      style: pw.TextStyle(
                        fontSize: 12,
                        fontWeight: pw.FontWeight.bold,
                        color: PdfColors.black,
                        height: 1.25,
                      ),
                    ),
                  ],
                ),
              ),
              pw.SizedBox(width: 4),
              pw.Expanded(
                flex: 2,
                child: pw.Directionality(
                  textDirection: pw.TextDirection.ltr,
                  child: pw.Text(
                    targetTitle,
                    textAlign: pw.TextAlign.center,
                    style: pw.TextStyle(
                      fontSize: 12,
                      fontWeight: pw.FontWeight.bold,
                      color: PdfColors.black,
                      height: 1.25,
                    ),
                  ),
                ),
              ),
            ] else ...[
              pw.Expanded(
                flex: 3,
                child: pw.Column(
                  mainAxisSize: pw.MainAxisSize.min,
                  crossAxisAlignment: pw.CrossAxisAlignment.center,
                  children: [
                    pw.Text(
                      headerLabel,
                      textAlign: pw.TextAlign.center,
                      style: pw.TextStyle(
                        fontSize: 10.5,
                        fontWeight: pw.FontWeight.bold,
                        color: PdfColors.black,
                        height: 1.25,
                      ),
                    ),
                    pw.Text(
                      targetTitle,
                      textAlign: pw.TextAlign.center,
                      style: pw.TextStyle(
                        fontSize: 12,
                        fontWeight: pw.FontWeight.bold,
                        color: PdfColors.black,
                        height: 1.25,
                      ),
                    ),
                  ],
                ),
              ),
            ],
            pw.SizedBox(width: 4),
            pw.Expanded(
              flex: 2,
              child: pw.Column(
                mainAxisSize: pw.MainAxisSize.min,
                crossAxisAlignment: pw.CrossAxisAlignment.center,
                children: [
                  pw.Text(
                    'الموسم الدراسي :',
                    textAlign: pw.TextAlign.center,
                    style: pw.TextStyle(
                      fontSize: 10,
                      fontWeight: pw.FontWeight.bold,
                      color: PdfColors.black,
                      height: 1.25,
                    ),
                  ),
                  pw.Text(
                    schoolYear,
                    textAlign: pw.TextAlign.center,
                    style: pw.TextStyle(
                      fontSize: 11,
                      fontWeight: pw.FontWeight.bold,
                      color: PdfColors.black,
                      height: 1.25,
                    ),
                  ),
                ],
              ),
            ),
            pw.SizedBox(width: 6),
            if (schoolLogo != null)
              pw.Container(
                height: 52,
                child: pw.Image(
                  schoolLogo,
                  fit: pw.BoxFit.contain,
                  alignment: pw.Alignment.centerLeft,
                ),
              ),
          ],
        ),
        pw.Divider(color: PdfColors.black, thickness: 1, height: 6),
        pw.SizedBox(height: 2),

        // 2. الجدول الأسبوعي الرئيسي
        pw.Table(
          border: pw.TableBorder.all(color: PdfColors.black, width: 0.9),
          columnWidths: const {
            0: pw.FlexColumnWidth(1.0), // 17:00-18:00
            1: pw.FlexColumnWidth(1.0), // 16:00-17:00
            2: pw.FlexColumnWidth(1.0), // 15:00-16:00
            3: pw.FlexColumnWidth(1.0), // 14:00-15:00
            4: pw.FlexColumnWidth(1.0), // 11:00-12:00
            5: pw.FlexColumnWidth(1.0), // 10:00-11:00
            6: pw.FlexColumnWidth(1.0), // 09:00-10:00
            7: pw.FlexColumnWidth(1.0), // 08:00-09:00
            8: pw.FlexColumnWidth(1.12), // عمود الأيام
          },
          children: [
            pw.TableRow(
              decoration: pw.BoxDecoration(color: PdfColor.fromHex('#E5E7EB')),
              children: [
                ...List.generate(8, (revIdx) {
                  final int slotIdx = 7 - revIdx;
                  final String hr = TimetableHelper.hourRanges[slotIdx];
                  return pw.Container(
                    height: 20,
                    alignment: pw.Alignment.center,
                    child: pw.Directionality(
                      textDirection: pw.TextDirection.ltr,
                      child: pw.Text(
                        hr,
                        style: pw.TextStyle(
                          color: PdfColors.black,
                          fontSize: 7.8,
                          fontWeight: pw.FontWeight.bold,
                        ),
                      ),
                    ),
                  );
                }),
                pw.Container(
                  height: 20,
                  alignment: pw.Alignment.center,
                  child: pw.Directionality(
                    textDirection: pw.TextDirection.ltr,
                    child: pw.Text(
                      '${entries.length} h',
                      style: pw.TextStyle(
                        color: PdfColors.black,
                        fontSize: 9.5,
                        fontWeight: pw.FontWeight.bold,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            ...TimetableHelper.dayKeys.map((dKey) {
              return pw.TableRow(
                children: [
                  ...List.generate(8, (revIdx) {
                    final int slotIdx = 7 - revIdx;
                    final slot = entries.cast<TimetableSlotEntry?>().firstWhere(
                          (e) => e!.dayKey == dKey && e.slotIndex == slotIdx,
                          orElse: () => null,
                        );
                    if (slot == null) {
                      return pw.Container(
                        height: 43,
                        color: PdfColors.white,
                      );
                    }
                    final bg = TimetableHelper.getSubjectPdfColor(slot.subject);
                    final line2 = isTeacher ? slot.className : slot.teacher;
                    return pw.Container(
                      height: 43,
                      padding: const pw.EdgeInsets.symmetric(
                          horizontal: 1.5, vertical: 1),
                      color: bg,
                      alignment: pw.Alignment.center,
                      child: pw.FittedBox(
                        fit: pw.BoxFit.scaleDown,
                        child: pw.Padding(
                          padding: const pw.EdgeInsets.symmetric(vertical: 1.5),
                          child: pw.Column(
                            mainAxisSize: pw.MainAxisSize.min,
                            mainAxisAlignment: pw.MainAxisAlignment.center,
                            children: [
                              pw.Text(
                                slot.subject,
                                textAlign: pw.TextAlign.center,
                                maxLines: 1,
                                style: pw.TextStyle(
                                  fontSize: 10.2,
                                  height: 1.25,
                                  fontWeight: pw.FontWeight.bold,
                                  color: PdfColors.black,
                                ),
                              ),
                              pw.Text(
                                line2,
                                textAlign: pw.TextAlign.center,
                                maxLines: 1,
                                style: pw.TextStyle(
                                  fontSize: 9.2,
                                  height: 1.25,
                                  fontWeight: pw.FontWeight.bold,
                                  color: PdfColors.black,
                                ),
                              ),
                              pw.Text(
                                slot.room,
                                textAlign: pw.TextAlign.center,
                                maxLines: 1,
                                style: pw.TextStyle(
                                  fontSize: 9.2,
                                  height: 1.25,
                                  fontWeight: pw.FontWeight.bold,
                                  color: PdfColors.black,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  }),
                  pw.Container(
                    height: 43,
                    alignment: pw.Alignment.center,
                    color: PdfColor.fromHex('#F3F4F6'),
                    child: pw.Text(
                      TimetableHelper.dayLabelsAr[dKey]!,
                      style: pw.TextStyle(
                        fontSize: 11,
                        fontWeight: pw.FontWeight.bold,
                        color: PdfColors.black,
                      ),
                    ),
                  ),
                ],
              );
            }),
          ],
        ),

        pw.SizedBox(height: 10),

        // 3. سطر التذييل
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text(
              'توقيع وختم الإدارة :',
              style: pw.TextStyle(
                fontSize: 10,
                fontWeight: pw.FontWeight.bold,
                color: PdfColors.black,
              ),
            ),
            pw.Text(
              printStamp,
              style: pw.TextStyle(
                fontSize: 8.5,
                fontWeight: pw.FontWeight.bold,
                color: PdfColors.black,
              ),
            ),
          ],
        ),
        pw.Spacer(),
      ],
    );
  }

  static dynamic saveBytesToFile({
    required Uint8List bytes,
    required String fileName,
  }) async {
    String saveDirPath;
    if (!kIsWeb && Platform.isWindows) {
      final userProfile =
          Platform.environment['USERPROFILE'] ?? r'C:\Users\Default';
      saveDirPath = '$userProfile\\Downloads\\التدبير الإداري\\استعمال_الزمن';
    } else {
      saveDirPath = '${Directory.systemTemp.path}/arjan_timetables';
    }

    final dir = Directory(saveDirPath);
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }

    final safeName = fileName.replaceAll(RegExp(r'[\\/*?:"<>|]'), '_');
    final filePath = '${dir.path}${Platform.pathSeparator}$safeName';
    final file = File(filePath);
    await file.writeAsBytes(bytes, flush: true);
    return filePath;
  }

  static dynamic exportAndOpenOrShare({
    required BuildContext context,
    required Uint8List pdfBytes,
    required String fileName,
    bool openPrintDialog = false,
  }) async {
    try {
      final safeName = fileName.replaceAll(RegExp(r'[\\/*?:"<>|]'), '_');
      if (kIsWeb) {
        if (openPrintDialog) {
          await Printing.layoutPdf(
            onLayout: (_) async => pdfBytes,
            name: safeName,
          );
        } else {
          await Printing.sharePdf(bytes: pdfBytes, filename: safeName);
        }
        return;
      }

      if (Platform.isAndroid || Platform.isIOS) {
        await Printing.sharePdf(bytes: pdfBytes, filename: safeName);
        return;
      }

      final String filePath =
          await saveBytesToFile(bytes: pdfBytes, fileName: safeName) as String;

      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('✅ تم حفظ الملف في: $filePath'),
            backgroundColor: Colors.green,
          ),
        );
      }

      await OpenFile.open(filePath);
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text('❌ تعذر تصدير PDF: $e'),
              backgroundColor: Colors.red),
        );
      }
    }
  }
}

// ============================================================================
// ==================== 4. الواجهة الموحدة لبوابة استعمال الزمن ================
// ============================================================================
// ============================================================================
// ========== خدمة المواعيد والامتحانات والعطل (المقرر الوزاري 077-26) ==========
// ============================================================================

class SchoolAgendaService {
  /// 1. لائحة العطل المدرسية الرسمية 2026/2027 (الملحق 1 - مقرر 077-26)
  static const List<dynamic> officialHolidays2026_2027 = [
    {
      'id': 'h1',
      'title': 'الفترة البينية الأولى',
      'start': '2026-10-18',
      'end': '2026-10-25',
      'days': 8,
      'type': 'بينية'
    },
    {
      'id': 'h2',
      'title': 'عيد الوحدة',
      'start': '2026-10-31',
      'end': '2026-10-31',
      'days': 1,
      'type': 'وطنية'
    },
    {
      'id': 'h3',
      'title': 'ذكرى المسيرة الخضراء',
      'start': '2026-11-06',
      'end': '2026-11-06',
      'days': 1,
      'type': 'وطنية'
    },
    {
      'id': 'h4',
      'title': 'عيد الاستقلال',
      'start': '2026-11-18',
      'end': '2026-11-18',
      'days': 1,
      'type': 'وطنية'
    },
    {
      'id': 'h5',
      'title': 'الفترة البينية الثانية',
      'start': '2026-12-06',
      'end': '2026-12-13',
      'days': 8,
      'type': 'بينية'
    },
    {
      'id': 'h6',
      'title': 'فاتح السنة الميلادية',
      'start': '2027-01-01',
      'end': '2027-01-01',
      'days': 1,
      'type': 'وطنية'
    },
    {
      'id': 'h7',
      'title': 'ذكرى تقديم وثيقة الاستقلال',
      'start': '2027-01-11',
      'end': '2027-01-11',
      'days': 1,
      'type': 'وطنية'
    },
    {
      'id': 'h8',
      'title': 'فاتح السنة الأمازيغية',
      'start': '2027-01-14',
      'end': '2027-01-14',
      'days': 1,
      'type': 'وطنية'
    },
    {
      'id': 'h9',
      'title': 'عطلة منتصف السنة الدراسية',
      'start': '2027-01-24',
      'end': '2027-01-31',
      'days': 8,
      'type': 'بينية'
    },
    {
      'id': 'h10',
      'title': 'عيد الفطر (29 رمضان - 2 شوال 1448)',
      'start': '2027-03-09',
      'end': '2027-03-12',
      'days': 4,
      'type': 'دينية'
    },
    {
      'id': 'h11',
      'title': 'الفترة البينية الثالثة',
      'start': '2027-03-21',
      'end': '2027-03-28',
      'days': 8,
      'type': 'بينية'
    },
    {
      'id': 'h12',
      'title': 'عيد الشغل',
      'start': '2027-05-01',
      'end': '2027-05-01',
      'days': 1,
      'type': 'وطنية'
    },
    {
      'id': 'h13',
      'title': 'الفترة البينية الرابعة',
      'start': '2027-05-09',
      'end': '2027-05-16',
      'days': 8,
      'type': 'بينية'
    },
    {
      'id': 'h14',
      'title': 'عيد الأضحى (9 - 11 ذي الحجة 1448)',
      'start': '2027-05-16',
      'end': '2027-05-18',
      'days': 3,
      'type': 'دينية'
    },
    {
      'id': 'h15',
      'title': 'فاتح محرم 1449',
      'start': '2027-06-06',
      'end': '2027-06-06',
      'days': 1,
      'type': 'دينية'
    },
  ];

  /// 2. المحطات والامتحانات الإشهادية الرسمية 2026/2027 (الملحق 2 - مقرر 077-26)
  static const List<dynamic> officialMilestones2026_2027 = [
    // الثانية بكالوريا
    {
      'id': 'm_2b_1',
      'cycle': '2bac',
      'cycleLabel': 'الثانية بكالوريا',
      'semester': 'الأسدوس 1',
      'title': 'إجراء آخر فروض المراقبة المستمرة (2 باك)',
      'start': '2027-01-04',
      'end': '2027-01-09',
      'notes': 'آخر أجل لمسك النقط: 16 يناير 2027'
    },
    {
      'id': 'm_2b_2',
      'cycle': '2bac',
      'cycleLabel': 'الثانية بكالوريا',
      'semester': 'الأسدوس 1',
      'title': 'مجالس الأقسام وتوزيع النقط (الأسدوس 1)',
      'start': '2027-01-21',
      'end': '2027-01-23',
      'notes': 'استصدار البيانات ابتداء من 21 يناير'
    },
    {
      'id': 'm_2b_3',
      'cycle': '2bac',
      'cycleLabel': 'الثانية بكالوريا',
      'semester': 'الأسدوس 2',
      'title': 'إجراء آخر فروض المراقبة المستمرة (2 باك)',
      'start': '2027-05-17',
      'end': '2027-05-22',
      'notes': 'مسك النقط يومي 28 و29 ماي 2027'
    },
    {
      'id': 'm_2b_4',
      'cycle': '2bac',
      'cycleLabel': 'الثانية بكالوريا',
      'semester': 'الأسدوس 2',
      'title': 'الامتحان الوطني الموحد للبكالوريا (الدورة العادية)',
      'start': '2027-06-01',
      'end': '2027-06-03',
      'notes': 'الإعلان عن النتائج: 19 يونيو 2027'
    },
    {
      'id': 'm_2b_5',
      'cycle': '2bac',
      'cycleLabel': 'الثانية بكالوريا',
      'semester': 'الأسدوس 2',
      'title': 'الامتحان الوطني الموحد للبكالوريا (الدورة الاستدراكية)',
      'start': '2027-07-01',
      'end': '2027-07-03',
      'notes': 'الإعلان عن النتائج: 10 يوليوز 2027'
    },
    // الأولى بكالوريا
    {
      'id': 'm_1b_1',
      'cycle': '1bac',
      'cycleLabel': 'الأولى بكالوريا',
      'semester': 'الأسدوس 1',
      'title': 'إجراء آخر فروض المراقبة المستمرة (1 باك)',
      'start': '2027-01-04',
      'end': '2027-01-09',
      'notes': 'مسك النقط: 16 يناير | المجالس: 21-22 يناير'
    },
    {
      'id': 'm_1b_2',
      'cycle': '1bac',
      'cycleLabel': 'الأولى بكالوريا',
      'semester': 'الأسدوس 2',
      'title': 'الامتحان الجهوي الموحد (الدورة العادية - 1 باك)',
      'start': '2027-05-28',
      'end': '2027-05-29',
      'notes': 'الإعداد الجماعي من 24 إلى 27 ماي 2027'
    },
    {
      'id': 'm_1b_3',
      'cycle': '1bac',
      'cycleLabel': 'الأولى بكالوريا',
      'semester': 'الأسدوس 2',
      'title': 'إجراء آخر فروض المراقبة المستمرة (1 باك)',
      'start': '2027-06-14',
      'end': '2027-06-19',
      'notes': 'انتهاء مسك النقط: 26 يونيو 2027'
    },
    {
      'id': 'm_1b_4',
      'cycle': '1bac',
      'cycleLabel': 'الأولى بكالوريا',
      'semester': 'الأسدوس 2',
      'title': 'الامتحان الجهوي الموحد (الدورة الاستدراكية - 1 باك)',
      'start': '2027-06-28',
      'end': '2027-06-29',
      'notes': 'الإعلان عن النتائج: 2 يوليوز | المجالس: 9-10 يوليوز'
    },
    // الجذع المشترك
    {
      'id': 'm_tc_1',
      'cycle': 'tc',
      'cycleLabel': 'الجذع المشترك',
      'semester': 'الأسدوس 1',
      'title': 'آخر فروض الأسدوس 1 ومجالس الأقسام (الجذع المشترك)',
      'start': '2027-01-04',
      'end': '2027-01-23',
      'notes': 'الفروض: 4-9 يناير | توزيع النقط: 23 يناير 2027'
    },
    {
      'id': 'm_tc_2',
      'cycle': 'tc',
      'cycleLabel': 'الجذع المشترك',
      'semester': 'الأسدوس 2',
      'title': 'إجراء آخر فروض المراقبة المستمرة (الجذع المشترك)',
      'start': '2027-06-14',
      'end': '2027-06-19',
      'notes': 'مجالس الأقسام والتوجيه: 1-2 يوليوز 2027'
    },
    // الثانوي الإعدادي والابتدائي
    {
      'id': 'm_col_1',
      'cycle': 'college',
      'cycleLabel': 'الثانوي الإعدادي',
      'semester': 'الأسدوس 1',
      'title': 'الامتحان الموحد المحلي للسنة الثالثة إعدادي',
      'start': '2027-01-18',
      'end': '2027-01-19',
      'notes': 'آخر الفروض: 4-9 يناير 2027'
    },
    {
      'id': 'm_col_2',
      'cycle': 'college',
      'cycleLabel': 'الثانوي الإعدادي',
      'semester': 'الأسدوس 2',
      'title': 'الامتحان الموحد الجهوي للسنة الثالثة إعدادي',
      'start': '2027-06-23',
      'end': '2027-06-24',
      'notes': 'آخر الفروض: 14-19 يونيو 2027'
    },
    {
      'id': 'm_pri_1',
      'cycle': 'primaire',
      'cycleLabel': 'التعليم الابتدائي',
      'semester': 'الأسدوس 1',
      'title': 'الامتحان الموحد المحلي للسادس ابتدائي',
      'start': '2027-01-18',
      'end': '2027-01-19',
      'notes': 'توزيع النقط: 23 يناير 2027'
    },
    {
      'id': 'm_pri_2',
      'cycle': 'primaire',
      'cycleLabel': 'التعليم الابتدائي',
      'semester': 'الأسدوس 2',
      'title': 'الامتحان الموحد الإقليمي للسادس ابتدائي',
      'start': '2027-06-25',
      'end': '2027-06-26',
      'notes': 'توزيع النقط: 3 يوليوز 2027'
    },
  ];

  /// تحميل جدولة الفروض المحلية للمؤسسة (من الذاكرة المحلية أو السحابة)
  static Future<List<dynamic>> loadCustomExams() async {
    final prefs = await SharedPreferences.getInstance();
    final String schoolCode = (prefs.getString('school_code') ?? '').trim();
    final String key = 'school_custom_exams_$schoolCode';

    List<dynamic> result = [];
    final String? rawLocal = prefs.getString(key);
    if (rawLocal != null && rawLocal.isNotEmpty) {
      try {
        final list = jsonDecode(rawLocal) as List;
        result = list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
      } catch (_) {}
    }

    if (result.isEmpty && schoolCode.isNotEmpty && schoolCode != 'XYZ') {
      try {
        final doc = await FirebaseFirestore.instance
            .collection('schools')
            .doc(schoolCode)
            .collection('agenda_data')
            .doc('exams_schedule')
            .get();
        if (doc.exists && doc.data()?['items'] is List) {
          result = (doc.data()!['items'] as List)
              .map((e) => Map<String, dynamic>.from(e as Map))
              .toList();
          await prefs.setString(key, jsonEncode(result));
        }
      } catch (_) {}
    }
    return result;
  }

  /// حفظ ومزامنة جدولة الفروض المحلية (للربط التلقائي مع الغياب وتطبيق الأولياء والأساتذة)
  static Future<void> saveCustomExams(List<dynamic> items) async {
    final prefs = await SharedPreferences.getInstance();
    final String schoolCode = (prefs.getString('school_code') ?? '').trim();
    final String key = 'school_custom_exams_$schoolCode';
    await prefs.setString(key, jsonEncode(items));

    if (schoolCode.isNotEmpty && schoolCode != 'XYZ') {
      try {
        await FirebaseFirestore.instance
            .collection('schools')
            .doc(schoolCode)
            .collection('agenda_data')
            .doc('exams_schedule')
            .set({
          'items': items,
          'updated_at': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      } catch (_) {}
    }
  }

  /// التحقق هل التاريخ عطلة رسمية (جاهز للاستدعاء من بوابة الغياب)
  static Map<String, dynamic>? getHolidayForDate(DateTime date) {
    final dOnly = DateTime(date.year, date.month, date.day);
    for (final h in officialHolidays2026_2027) {
      final s = DateTime.tryParse(h['start'].toString());
      final e = DateTime.tryParse(h['end'].toString());
      if (s != null && e != null && !dOnly.isBefore(s) && !dOnly.isAfter(e)) {
        return h;
      }
    }
    return null;
  }

  /// جلب المواد المبرمجة للفرض في أسبوع معين لقسم أو مستوى (جاهز للغياب والأولياء والأساتذة)
  static Future<List<dynamic>> getExamsForClassAndDate(
      String className, DateTime date) async {
    final all = await loadCustomExams();
    final dOnly = DateTime(date.year, date.month, date.day);
    final clsNorm = className.trim().toLowerCase();
    return all.where((row) {
      final s = DateTime.tryParse((row['start'] ?? '').toString());
      final e = DateTime.tryParse((row['end'] ?? '').toString());
      if (s == null || e == null || dOnly.isBefore(s) || dOnly.isAfter(e))
        return false;
      final target =
          (row['level_or_class'] ?? '').toString().trim().toLowerCase();
      return target.isEmpty ||
          target == 'الكل' ||
          clsNorm.contains(target) ||
          target.contains(clsNorm);
    }).toList();
  }
}

class TimetablePortalPage extends StatefulWidget {
  const TimetablePortalPage({super.key});

  @override
  State<TimetablePortalPage> createState() => _TimetablePortalPageState();
}

class _TimetablePortalPageState extends State<TimetablePortalPage>
    with TickerProviderStateMixin {
  late AnimationController _pulseController;
  late List<TimetableSlotEntry> _allEntries;
  late List<String> _allClasses;
  late List<String> _allTeachers;
  late List<String> _allRooms;
  final List<dynamic> _staffRecords = [];
  List<dynamic> _generatedTeachersCache = [];

  SchoolHeaderData _headerData = SchoolHeaderData(
    schoolName: 'مؤسسة تعليمية',
    regionInfo: '',
    academy: '',
  );

  // الوضع النشط (0: التلاميذ والأولياء، 1: الأقسام، 2: الأساتذة، 3: القاعات والدعم، 4: الرادار الآن)
  int _activeSectionIndex = 0;

  String _spotDayKey = 'monday';
  int _spotSlotIdx = 0;
  DateTime _selectedWeekDate = DateTime.now();

  // التلاميذ والأولياء
  String _studentQuery = '';
  String _studentClassFilter = 'الكل';
  Map<String, dynamic>? _selectedStudent;
  String _selectedStudentPhone = '';

  // الأقسام
  String _classQuery = '';
  String _selectedClass = '';
  bool _twoPerPageClass = false;

  // الأساتذة
  String _teacherQuery = '';
  String _selectedTeacher = '';
  String _selectedTeacherPhone = '';
  bool _twoPerPageTeacher = false;

  // أساتذة القسم
  String _classTeachersSelectedClass = '';
  String _classTeachersDayKey = 'monday';

  // القاعات والدعم
  String _roomSubMode = 'match';
  String _freeDayKey = 'monday';
  int _freeSlotIdx = 0;
  String _roomDayMatrixKey = 'monday';
  String _supportTeacher = '';
  String _supportClass = 'ALL';

  // الرادار الآن
  String _radarDayKey = 'monday';
  int _radarSlotIdx = 0;

  bool _isSendingMedia = false;

  // المواعيد والامتحانات والعطل
  Timer? _countdownTimer;
  String _agendaFilter =
      'all'; // 'all' | 'this_week' | 'local_exams' | 'holidays' | '2bac' | '1bac' | 'tc' | 'college' | 'primaire'
  String _agendaSearchQuery = '';
  String? _selectedMilestoneId;
  List<dynamic> _customExamWeeks = [];

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 850),
    )..repeat(reverse: true);

    _reloadAllTimetableData();
    _initCurrentDayAndSlot();
    _loadHeader();
    _ensureTeachersDataLoaded();
    _loadAgendaData();
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && _activeSectionIndex == 5) {
        setState(() {});
      }
    });
  }

  Future<void> _loadAgendaData() async {
    final loaded = await SchoolAgendaService.loadCustomExams();
    if (mounted) {
      setState(() => _customExamWeeks = loaded);
    }
  }

  Future<void> _showTeacherLeaveDialog(String teacherName) async {
    final prefs = await SharedPreferences.getInstance();
    final schoolCode = (prefs.getString('school_code') ?? '').trim();
    await TeacherLeaveService.load(schoolCode);
    final startCtrl = TextEditingController(
      text: DateFormat('yyyy-MM-dd').format(_selectedWeekDate),
    );
    final endCtrl = TextEditingController(
      text: DateFormat('yyyy-MM-dd')
          .format(_selectedWeekDate.add(const Duration(days: 3))),
    );
    final reasonCtrl = TextEditingController(text: 'رخصة إدارية / مرضية');
    if (!mounted) return;
    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (dCtx, setDState) {
          final normKey =
              teacherName.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
          final leaves = TeacherLeaveService.leavesByTeacher[normKey] ?? [];
          return Directionality(
            textDirection: TextDirection.rtl,
            child: AlertDialog(
              backgroundColor: AppThemeHelper.surface(dCtx),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(color: AppThemeHelper.border(dCtx)),
              ),
              title: Row(
                children: [
                  const Icon(Icons.event_busy, color: Color(0xFFF59E0B)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'رخصة الأستاذ(ة): $teacherName',
                      style: TextStyle(
                        color: AppThemeHelper.textPrimary(dCtx),
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
              content: SizedBox(
                width: 430,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: startCtrl,
                      readOnly: true,
                      style: TextStyle(
                        color: AppThemeHelper.textPrimary(dCtx),
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                      ),
                      decoration: InputDecoration(
                        labelText: 'من تاريخ (اضغط للاختيار)',
                        filled: true,
                        fillColor: AppThemeHelper.surfaceAlt(dCtx),
                        suffixIcon: const Icon(Icons.calendar_today,
                            color: Color(0xFF0EA5E9), size: 18),
                      ),
                      onTap: () async {
                        final initDt = DateTime.tryParse(startCtrl.text) ??
                            _selectedWeekDate;
                        final picked = await showDatePicker(
                          context: dCtx,
                          initialDate: initDt,
                          firstDate: DateTime(2024),
                          lastDate: DateTime(2030),
                        );
                        if (picked != null) {
                          setDState(() {
                            startCtrl.text =
                                DateFormat('yyyy-MM-dd').format(picked);
                            final endDt = DateTime.tryParse(endCtrl.text);
                            if (endDt == null || endDt.isBefore(picked)) {
                              endCtrl.text = startCtrl.text;
                            }
                          });
                        }
                      },
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: endCtrl,
                      readOnly: true,
                      style: TextStyle(
                        color: AppThemeHelper.textPrimary(dCtx),
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                      ),
                      decoration: InputDecoration(
                        labelText: 'إلى تاريخ (اضغط للاختيار)',
                        filled: true,
                        fillColor: AppThemeHelper.surfaceAlt(dCtx),
                        suffixIcon: const Icon(Icons.calendar_today,
                            color: Color(0xFF0EA5E9), size: 18),
                      ),
                      onTap: () async {
                        final initDt = DateTime.tryParse(endCtrl.text) ??
                            _selectedWeekDate;
                        final picked = await showDatePicker(
                          context: dCtx,
                          initialDate: initDt,
                          firstDate: DateTime(2024),
                          lastDate: DateTime(2030),
                        );
                        if (picked != null) {
                          setDState(() {
                            endCtrl.text =
                                DateFormat('yyyy-MM-dd').format(picked);
                          });
                        }
                      },
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: reasonCtrl,
                      style: TextStyle(
                        color: AppThemeHelper.textPrimary(dCtx),
                        fontSize: 13,
                      ),
                      decoration: InputDecoration(
                        labelText: 'سبب / نوع الرخصة',
                        filled: true,
                        fillColor: AppThemeHelper.surfaceAlt(dCtx),
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (leaves.isNotEmpty) ...[
                      Align(
                        alignment: Alignment.centerRight,
                        child: Text(
                          'الرخص المسجلة (${leaves.length}):',
                          style: TextStyle(
                            color: AppThemeHelper.accentTitle(dCtx),
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 160),
                        child: ListView.builder(
                          shrinkWrap: true,
                          itemCount: leaves.length,
                          itemBuilder: (_, i) {
                            final item = leaves[i];
                            return Card(
                              color: AppThemeHelper.cardMuted(dCtx),
                              margin: const EdgeInsets.only(bottom: 4),
                              child: ListTile(
                                dense: true,
                                title: Text(
                                  '${item['start']} ← ${item['end']}',
                                  style: TextStyle(
                                    color: AppThemeHelper.textPrimary(dCtx),
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                subtitle: Text(
                                  item['reason'] ?? '',
                                  style: TextStyle(
                                    color: AppThemeHelper.textSecondary(dCtx),
                                    fontSize: 11,
                                  ),
                                ),
                                trailing: IconButton(
                                  icon: const Icon(Icons.delete_outline,
                                      color: Color(0xFFEF4444), size: 18),
                                  onPressed: () async {
                                    await TeacherLeaveService.removeLeave(
                                      schoolCode: schoolCode,
                                      teacherName: teacherName,
                                      index: i,
                                    );
                                    setDState(() {});
                                    if (mounted) setState(() {});
                                  },
                                ),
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
                  child:
                      const Text('إغلاق', style: TextStyle(color: Colors.grey)),
                ),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF15803D),
                  ),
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
                  icon: const Icon(Icons.save, size: 16, color: Colors.white),
                  label: const Text(
                    'حفظ الرخصة',
                    style: TextStyle(
                        color: Colors.white, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  void _reloadAllTimetableData() {
    _allEntries = TimetableHelper.parseAllRows();

    _allClasses = _allEntries
        .map((e) => e.className)
        .where((c) => c.isNotEmpty)
        .toSet()
        .toList()
      ..sort();
    _allTeachers = _allEntries
        .map((e) => e.teacher)
        .where((t) => t.isNotEmpty)
        .toSet()
        .toList()
      ..sort();
    _allRooms = _allEntries
        .map((e) => e.room)
        .where((r) => r.isNotEmpty && r != 'بدون قاعة')
        .toSet()
        .toList()
      ..sort();

    if (_allClasses.isNotEmpty && !_allClasses.contains(_selectedClass)) {
      _selectedClass = _allClasses.first;
    }
    if (_allClasses.isNotEmpty &&
        !_allClasses.contains(_classTeachersSelectedClass)) {
      _classTeachersSelectedClass = _allClasses.first;
    }
    if (_allTeachers.isNotEmpty && !_allTeachers.contains(_selectedTeacher)) {
      _selectedTeacher = _allTeachers.first;
      _supportTeacher = _allTeachers.first;
    }
    if (_selectedStudent == null && globalStudentsData.isNotEmpty) {
      _selectedStudent =
          Map<String, dynamic>.from(globalStudentsData.first as Map);
    }
  }

  /// تطبيع أرقام الهواتف المغربية (إزالة .0 وتحويل +212/212 وإضافة 0 للأرقام ذات 9 أرقام)
  String _normalizeMoroccanPhone(String raw) {
    String cleaned = raw.trim();
    if (cleaned.isEmpty ||
        cleaned == 'غير متوفر' ||
        cleaned.toLowerCase() == 'null' ||
        cleaned.toLowerCase() == 'nan') {
      return '';
    }
    cleaned = cleaned.replaceAll(RegExp(r'\.0+$'), '');
    cleaned = cleaned.replaceAll(RegExp(r'[\s.()-]'), '');

    final intlMatch =
        RegExp(r'^(?:\+?212|00212)([567]\d{8})$').firstMatch(cleaned);
    if (intlMatch != null) {
      return '0${intlMatch.group(1)}';
    }

    if (RegExp(r'^[567]\d{8}$').hasMatch(cleaned)) {
      return '0$cleaned';
    }

    final standard = extractPhoneNumbers(cleaned);
    if (standard.isNotEmpty) {
      return standard.first;
    }
    return '';
  }

  List<String> _extractAllNormalizedPhones(String raw) {
    if (raw.isEmpty || raw == 'غير متوفر') return [];
    final parts = raw.split(RegExp(r'[/\\|,;،\n]+'));
    final List<String> out = [];
    for (final part in parts) {
      final norm = _normalizeMoroccanPhone(part);
      if (norm.isNotEmpty && !out.contains(norm)) {
        out.add(norm);
      }
    }
    if (out.isEmpty) {
      final single = _normalizeMoroccanPhone(raw);
      if (single.isNotEmpty) out.add(single);
    }
    return out;
  }

  /// دمج جميع مصادر الأطر (الذاكرة، التخزين المحلي، و Firestore) لضمان جلب أرقام الهواتف
  Future<void> _ensureTeachersDataLoaded() async {
    _staffRecords.clear();
    for (final item in globalProfsRows) {
      if (item is Map) {
        _staffRecords.add(Map<String, dynamic>.from(item));
      }
    }

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();

      final Set<String> candidateKeys = {
        'saved_teachers_data',
        'teachers_data',
        'saved_profs_data',
        'profs_data',
        'profs_rows',
        'teachers_rows',
        'staff_data',
        'saved_staff_data',
        'teachers_db',
        'profs_db',
      };

      for (final k in prefs.getKeys()) {
        final lk = k.toLowerCase();
        if (lk.contains('prof') ||
            lk.contains('teacher') ||
            lk.contains('staff') ||
            lk.contains('cadre') ||
            lk.contains('personnel')) {
          candidateKeys.add(k);
        }
      }

      for (final key in candidateKeys) {
        final String? rawJson = prefs.getString(key);
        if (rawJson != null && rawJson.trim().startsWith('[')) {
          try {
            final decoded = jsonDecode(rawJson);
            if (decoded is List) {
              for (final row in decoded) {
                if (row is Map) {
                  _staffRecords.add(Map<String, dynamic>.from(row));
                }
              }
            }
          } catch (_) {}
        }
      }

      final String schoolCode = (prefs.getString('school_code') ?? '').trim();
      await TeacherLeaveService.load(schoolCode);
      if (schoolCode.isNotEmpty && schoolCode != 'XYZ') {
        final doc = await FirebaseFirestore.instance
            .collection('schools')
            .doc(schoolCode)
            .get();
        if (doc.exists && doc.data() != null) {
          final data = doc.data()!;
          const cloudKeys = [
            'teachers_db',
            'profs_db',
            'staff_db',
            'teachers_data',
            'profs_data',
            'teachers',
            'profs',
          ];
          for (final ck in cloudKeys) {
            if (data[ck] is List) {
              for (final row in (data[ck] as List)) {
                if (row is Map) {
                  _staffRecords.add(Map<String, dynamic>.from(row));
                }
              }
            }
          }
        }
      }

      if (_staffRecords.isNotEmpty && globalProfsRows.isEmpty) {
        globalProfsRows = List<dynamic>.from(_staffRecords);
      }

      _generatedTeachersCache =
          generateTeachersPortalData(globalTimetableRows, _staffRecords);
    } catch (_) {}

    if (mounted) {
      setState(() {
        final tPhones = _getTeacherPhoneOptions(_selectedTeacher);
        if (tPhones.isNotEmpty) {
          _selectedTeacherPhone = tPhones.first.phone;
        }
      });
    }
  }

  void _initCurrentDayAndSlot() {
    final now = DateTime.now();
    const mapWd = {
      DateTime.monday: 'monday',
      DateTime.tuesday: 'tuesday',
      DateTime.wednesday: 'wednesday',
      DateTime.thursday: 'thursday',
      DateTime.friday: 'friday',
      DateTime.saturday: 'saturday',
    };
    final d = mapWd[now.weekday] ?? 'monday';
    _radarDayKey = d;
    _freeDayKey = d;
    _spotDayKey = d;
    _roomDayMatrixKey = d;
    _classTeachersDayKey = d;

    final h = now.hour;
    int s = 0;
    if (h == 8) {
      s = 0;
    } else if (h == 9) {
      s = 1;
    } else if (h == 10) {
      s = 2;
    } else if (h == 11) {
      s = 3;
    } else if (h == 14) {
      s = 4;
    } else if (h == 15) {
      s = 5;
    } else if (h == 16) {
      s = 6;
    } else if (h >= 17) {
      s = 7;
    }

    _radarSlotIdx = s;
    _freeSlotIdx = s;
    _spotSlotIdx = s;
  }

  Future<void> _loadHeader() async {
    final SchoolHeaderData data =
        await TimetableHelper.loadSchoolHeaderData() as SchoolHeaderData;
    if (mounted) {
      setState(() {
        _headerData = data;
      });
    }
  }

  @override
  void dispose() {
    _countdownTimer?.cancel();
    _pulseController.dispose();
    super.dispose();
  }

  String _formatPhoneForWa(String rawPhone) {
    final norm = _normalizeMoroccanPhone(rawPhone);
    String clean =
        norm.isNotEmpty ? norm : rawPhone.replaceAll(RegExp(r'\D'), '');
    if (clean.startsWith('0')) {
      clean = '212${clean.substring(1)}';
    }
    return clean;
  }

  Future<void> _launchWhatsApp(String rawPhone, String message) async {
    final clean = _formatPhoneForWa(rawPhone);
    if (clean.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content: Text('⚠️ رقم الهاتف غير متوفر أو غير صالح'),
              backgroundColor: Colors.orange),
        );
      }
      return;
    }
    final uri =
        Uri.parse('https://wa.me/$clean?text=${Uri.encodeComponent(message)}');
    try {
      final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!ok) {
        await launchUrl(uri, mode: LaunchMode.platformDefault);
      }
    } catch (_) {}
  }

  Future<void> _launchSms(String rawPhone, String message) async {
    final norm = _normalizeMoroccanPhone(rawPhone);
    final String clean =
        norm.isNotEmpty ? norm : rawPhone.replaceAll(RegExp(r'\D'), '');
    if (clean.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content: Text('⚠️ رقم الهاتف غير متوفر لإرسال SMS'),
              backgroundColor: Colors.orange),
        );
      }
      return;
    }
    final uri = Uri(
      scheme: 'sms',
      path: clean,
      queryParameters: {'body': message},
    );
    try {
      await launchUrl(uri);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text('❌ تعذر فتح تطبيق الرسائل SMS: $e'),
              backgroundColor: Colors.red),
        );
      }
    }
  }

  /// مشاركة استعمال الزمن كملف PDF مباشرة عبر قائمة المشاركة على الهاتف، أو حفظه وفتحه على الحاسوب
  Future<void> _shareTimetablePdfFile({
    required String targetTitle,
    required String headerLabel,
    String? studentName,
    required bool isTeacher,
    required List<TimetableSlotEntry> entries,
  }) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _isSendingMedia = true);
    try {
      final Uint8List pdfBytes = await TimetablePdfService.generateHalfA4Pdf(
        items: [
          {
            'title': targetTitle,
            'headerLabel': headerLabel,
            if (studentName != null) 'studentName': studentName,
            'isTeacher': isTeacher,
            'entries': entries,
          }
        ],
      ) as Uint8List;

      final String displayTitle =
          (studentName != null && studentName.isNotEmpty)
              ? '$studentName - $targetTitle'
              : targetTitle;
      final String fileName = 'استعمال_الزمن_$displayTitle.pdf'
          .replaceAll(RegExp(r'[\\/*?:"<>|]'), '_');

      if (kIsWeb || Platform.isAndroid || Platform.isIOS) {
        await Printing.sharePdf(bytes: pdfBytes, filename: fileName);
      } else {
        final String savedPath = await TimetablePdfService.saveBytesToFile(
          bytes: pdfBytes,
          fileName: fileName,
        ) as String;
        if (Platform.isWindows) {
          await Process.run('explorer.exe', ['/select,', savedPath]);
        } else {
          await OpenFile.open(savedPath);
        }
      }
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
            content: Text('❌ تعذر مشاركة PDF: $e'),
            backgroundColor: Colors.red),
      );
    } finally {
      if (mounted) setState(() => _isSendingMedia = false);
    }
  }

  /// أزرار موحدة ونظيفة على الهاتف والحاسوب بدون تكرار رقم الهاتف
  Widget _buildCleanActionButtons({
    required String targetTitle,
    required String headerLabel,
    String? studentName,
    required bool isTeacher,
    required List<TimetableSlotEntry> entries,
    required String selectedPhone,
    required List<PhoneContactOption> phoneOptions,
    required String recipientLabel,
  }) {
    final String displayTitle = (studentName != null && studentName.isNotEmpty)
        ? '$studentName - $targetTitle'
        : targetTitle;
    final String scheduleText = TimetableHelper.buildSmsScheduleText(
      targetTitle: displayTitle,
      schoolName: _headerData.schoolName,
      entries: entries,
      isTeacher: isTeacher,
    );

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        ElevatedButton.icon(
          onPressed: _isSendingMedia
              ? null
              : () => _shareTimetablePdfFile(
                    targetTitle: targetTitle,
                    headerLabel: headerLabel,
                    studentName: studentName,
                    isTeacher: isTeacher,
                    entries: entries,
                  ),
          icon: const Icon(Icons.picture_as_pdf, size: 16, color: Colors.white),
          label: const Text('مشاركة PDF',
              style: TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.bold)),
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF7C3AED),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          ),
        ),
        ElevatedButton.icon(
          onPressed: () => _openReplicaShareDialog(
            targetTitle: targetTitle,
            headerLabel: headerLabel,
            studentName: studentName,
            isTeacher: isTeacher,
            entries: entries,
            phoneOptions: phoneOptions,
            initialSelectedPhone: selectedPhone,
            recipientLabel: recipientLabel,
          ),
          icon: const Icon(Icons.image, size: 16, color: Colors.white),
          label: const Text('صور PNG / PDF',
              style: TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.bold)),
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF16A34A),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          ),
        ),
        if (selectedPhone.isNotEmpty)
          ElevatedButton.icon(
            onPressed: () => _launchSms(selectedPhone, scheduleText),
            icon: const Icon(Icons.sms, size: 16, color: Colors.white),
            label: const Text('رسالة SMS',
                style: TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.bold)),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF0284C7),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8)),
            ),
          ),
        ElevatedButton.icon(
          onPressed: () => _openReplicaShareDialog(
            targetTitle: targetTitle,
            headerLabel: headerLabel,
            studentName: studentName,
            isTeacher: isTeacher,
            entries: entries,
            phoneOptions: phoneOptions,
            initialSelectedPhone: selectedPhone,
            recipientLabel: recipientLabel,
          ),
          icon: const Icon(Icons.print, size: 16, color: Colors.white),
          label: const Text('معاينة / طباعة',
              style: TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.bold)),
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF374151),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          ),
        ),
      ],
    );
  }

  /// توحيد الحروف العربية لمطابقة أسماء FET مع ملف الأطر
  String _normalizeArabicName(String input) {
    return input
        .replaceAll(RegExp(r'[\u064B-\u065F\u0670]'), '')
        .replaceAll('أ', 'ا')
        .replaceAll('إ', 'ا')
        .replaceAll('آ', 'ا')
        .replaceAll('ى', 'ي')
        .replaceAll('ة', 'ه')
        .replaceAll(
            RegExp(
                r'^(ذ\.|ذ/|الأستاذة|الاستاذة|الأستاذ|الاستاذ|Prof\.?|Mr\.?|Mme\.?)\s*',
                caseSensitive: false),
            '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim()
        .toLowerCase();
  }

  String _extractNameFromProfMap(Map<String, dynamic> p) {
    const nameKeys = [
      'اسم الاستاذ',
      'اسم الأستاذ',
      'الأستاذ',
      'الاستاذ',
      'الاسم الكامل',
      'الإسم الكامل',
      'الاسم والنسب',
      'الإسم والنسب',
      'النسب والاسم',
      'name',
      'full_name',
      'fullName',
      'teacher',
      'prof',
      'nom',
      'nom_complet',
    ];
    for (final k in nameKeys) {
      final val = (p[k] ?? '').toString().trim();
      if (val.isNotEmpty && val != 'null') return val;
    }
    final lastName = (p['النسب'] ?? p['nom'] ?? '').toString().trim();
    final firstName =
        (p['الاسم'] ?? p['الإسم'] ?? p['prenom'] ?? '').toString().trim();
    if (lastName.isNotEmpty || firstName.isNotEmpty) {
      return '$lastName $firstName'.trim();
    }
    return '';
  }

  List<String> _extractPhonesFromProfMap(Map<String, dynamic> p) {
    final List<String> found = [];
    const phoneKeys = [
      'رقم الهاتف',
      'الهاتف',
      'هاتف الأستاذ',
      'هاتف الاستاذ',
      'رقم هاتف الأستاذ',
      'هاتف',
      'الهاتف النقال',
      'النقال',
      'رقم الجوال',
      'phone',
      'phone1',
      'phone2',
      'phone_number',
      'tel',
      'telephone',
      'mobile',
      'gsm',
      'whatsapp',
    ];

    for (final k in phoneKeys) {
      if (p.containsKey(k)) {
        found.addAll(_extractAllNormalizedPhones((p[k] ?? '').toString()));
      }
    }

    if (found.isEmpty) {
      for (final entry in p.entries) {
        final lk = entry.key.toLowerCase();
        if (lk.contains('هاتف') ||
            lk.contains('phone') ||
            lk.contains('tel') ||
            lk.contains('gsm') ||
            lk.contains('mobile')) {
          found.addAll(
              _extractAllNormalizedPhones((entry.value ?? '').toString()));
        }
      }
    }

    if (found.isEmpty) {
      for (final val in p.values) {
        final norm = _normalizeMoroccanPhone((val ?? '').toString());
        if (norm.isNotEmpty && !found.contains(norm)) {
          found.add(norm);
        }
      }
    }

    return found.toSet().toList();
  }

  bool _isTeacherNameMatch(String targetNorm, String candidateNorm) {
    if (targetNorm.isEmpty || candidateNorm.isEmpty) return false;
    if (targetNorm == candidateNorm) return true;

    final targetCompact = targetNorm.replaceAll(' ', '');
    final candCompact = candidateNorm.replaceAll(' ', '');
    if (targetCompact == candCompact) return true;

    if (targetNorm.length >= 4 &&
        candidateNorm.length >= 4 &&
        (targetNorm.contains(candidateNorm) ||
            candidateNorm.contains(targetNorm))) {
      return true;
    }

    final targetTokens =
        targetNorm.split(' ').where((t) => t.length >= 2).toList();
    final candTokens =
        candidateNorm.split(' ').where((t) => t.length >= 2).toList();

    if (targetTokens.isEmpty || candTokens.isEmpty) return false;

    if (targetTokens.length == 1 && candTokens.contains(targetTokens.first)) {
      return true;
    }
    if (candTokens.length == 1 && targetTokens.contains(candTokens.first)) {
      return true;
    }

    if (targetTokens.every((t) => candTokens.contains(t)) ||
        candTokens.every((t) => targetTokens.contains(t))) {
      return true;
    }
    return false;
  }

  List<PhoneContactOption> _getTeacherPhoneOptions(String teacherName) {
    final List<PhoneContactOption> options = [];
    final Set<String> seen = {};
    final String targetNorm = _normalizeArabicName(teacherName);

    final Iterable<dynamic> allSources = [
      ..._staffRecords,
      ...globalProfsRows,
      ..._generatedTeachersCache,
    ];

    for (int pass = 0; pass < 2; pass++) {
      for (final p in allSources) {
        if (p is Map) {
          final mapP = Map<String, dynamic>.from(p);
          final rawName = _extractNameFromProfMap(mapP);
          final candNorm = _normalizeArabicName(rawName);
          final bool matched = pass == 0
              ? (candNorm == targetNorm)
              : _isTeacherNameMatch(targetNorm, candNorm);

          if (matched) {
            final nums = _extractPhonesFromProfMap(mapP);
            for (final numStr in nums) {
              if (numStr.isNotEmpty && !seen.contains(numStr)) {
                seen.add(numStr);
                options.add(PhoneContactOption(
                  label: options.isEmpty
                      ? 'الأستاذ(ة)'
                      : 'الأستاذ(ة) (${options.length + 1})',
                  phone: numStr,
                ));
              }
            }
          }
        }
      }
      if (options.isNotEmpty) break;
    }
    return options;
  }

  String _getTeacherSubjectFromFile(
      String teacherName, List<TimetableSlotEntry> teacherEntries) {
    final String targetNorm = _normalizeArabicName(teacherName);
    final Iterable<dynamic> allSources = [
      ..._staffRecords,
      ...globalProfsRows,
      ..._generatedTeachersCache,
    ];

    for (final p in allSources) {
      if (p is Map) {
        final mapP = Map<String, dynamic>.from(p);
        final candNorm = _normalizeArabicName(_extractNameFromProfMap(mapP));
        if (_isTeacherNameMatch(targetNorm, candNorm)) {
          final subj = (mapP['المادة المدرّسة'] ??
                  mapP['المادة المدرسة'] ??
                  mapP['المادة'] ??
                  mapP['التخصص'] ??
                  mapP['subject'] ??
                  mapP['matiere'] ??
                  '')
              .toString()
              .trim();
          if (subj.isNotEmpty && subj != 'غير محدد' && subj != 'null') {
            return subj;
          }
        }
      }
    }
    if (teacherEntries.isNotEmpty) {
      return teacherEntries.map((e) => e.subject).toSet().join(' / ');
    }
    return '—';
  }

  /// نافذة معاينة «صورة طبق الأصل» مع خيارات الإرسال كصورة PNG أو كملف PDF أو SMS
  Future<void> _openReplicaShareDialog({
    required String targetTitle,
    required String headerLabel,
    String? studentName,
    required bool isTeacher,
    required List<TimetableSlotEntry> entries,
    List<PhoneContactOption> phoneOptions = const [],
    String? initialSelectedPhone,
    String? recipientLabel,
  }) async {
    final messenger = ScaffoldMessenger.of(context);
    await _loadHeader();
    if (!mounted) return;
    final GlobalKey boundaryKey = GlobalKey();
    bool isExporting = false;
    String chosenPhone = initialSelectedPhone ??
        (phoneOptions.isNotEmpty ? phoneOptions.first.phone : '');

    final String displayTitle = (studentName != null && studentName.isNotEmpty)
        ? '$studentName - $targetTitle'
        : targetTitle;

    showDialog(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (dialogCtx, setDialogState) {
            Future<void> captureAndSendImage({required bool openWa}) async {
              setDialogState(() => isExporting = true);
              try {
                final renderObj =
                    boundaryKey.currentContext?.findRenderObject();
                if (renderObj is! RenderRepaintBoundary) {
                  throw 'تعذر التقاط صورة الجدول';
                }
                final image = await renderObj.toImage(pixelRatio: 2.5);
                final byteData =
                    await image.toByteData(format: ui.ImageByteFormat.png);
                if (byteData == null) {
                  throw 'تعذر تحويل الصورة إلى PNG';
                }
                final pngBytes = byteData.buffer.asUint8List();
                final fileName = 'استعمال_الزمن_$displayTitle.png'
                    .replaceAll(RegExp(r'[\\/*?:"<>|]'), '_');

                final String savedPath =
                    await TimetablePdfService.saveBytesToFile(
                  bytes: pngBytes,
                  fileName: fileName,
                ) as String;

                if (!kIsWeb &&
                    Platform.isAndroid &&
                    openWa &&
                    chosenPhone.isNotEmpty) {
                  final String waPhone = _formatPhoneForWa(chosenPhone);
                  const channel = MethodChannel('com.arjan.app/whatsapp_share');
                  try {
                    await channel.invokeMethod('sendFileToWhatsApp', {
                      'filePath': savedPath,
                      'mimeType': 'image/png',
                      'phone': waPhone,
                      'text':
                          'السلام عليكم، مرفق طيه استعمال الزمن الخاص بـ $displayTitle (${_headerData.schoolName}).',
                    });
                    return;
                  } catch (_) {
                    // بديل احتياطي إذا لم يُضف كود MainActivity.kt بعد
                    await Clipboard.setData(ClipboardData(text: chosenPhone));
                    await Printing.sharePdf(
                        bytes: pngBytes, filename: fileName);
                    messenger.showSnackBar(
                      SnackBar(
                        content: Text(
                            '📋 تم نسخ رقم الولي ($chosenPhone)، اختره في واتساب لإرسال الصورة'),
                        backgroundColor: Colors.green,
                      ),
                    );
                    return;
                  }
                }

                if (kIsWeb || Platform.isIOS) {
                  await Printing.sharePdf(bytes: pngBytes, filename: fileName);
                } else if (Platform.isWindows) {
                  await Process.run('explorer.exe', ['/select,', savedPath]);
                } else {
                  await OpenFile.open(savedPath);
                }
              } catch (e) {
                messenger.showSnackBar(
                  SnackBar(
                      content: Text('❌ خطأ أثناء تجهيز الصورة: $e'),
                      backgroundColor: Colors.red),
                );
              } finally {
                if (dialogCtx.mounted) {
                  setDialogState(() => isExporting = false);
                }
              }
            }

            Future<void> exportAndSendPdf({required bool openWa}) async {
              setDialogState(() => isExporting = true);
              try {
                final Uint8List pdfBytes =
                    await TimetablePdfService.generateHalfA4Pdf(
                  items: [
                    {
                      'title': targetTitle,
                      'headerLabel': headerLabel,
                      if (studentName != null) 'studentName': studentName,
                      'isTeacher': isTeacher,
                      'entries': entries,
                    }
                  ],
                ) as Uint8List;

                final fileName = 'استعمال_الزمن_$displayTitle.pdf'
                    .replaceAll(RegExp(r'[\\/*?:"<>|]'), '_');

                if (!openWa) {
                  if (!dialogCtx.mounted) return;
                  await TimetablePdfService.exportAndOpenOrShare(
                    context: dialogCtx,
                    pdfBytes: pdfBytes,
                    fileName: fileName,
                    openPrintDialog: true,
                  );
                  return;
                }

                if (kIsWeb || Platform.isAndroid || Platform.isIOS) {
                  await Printing.sharePdf(bytes: pdfBytes, filename: fileName);
                } else {
                  final String savedPath =
                      await TimetablePdfService.saveBytesToFile(
                    bytes: pdfBytes,
                    fileName: fileName,
                  ) as String;
                  if (Platform.isWindows) {
                    await Process.run('explorer.exe', ['/select,', savedPath]);
                  } else {
                    await OpenFile.open(savedPath);
                  }
                }

                messenger.showSnackBar(
                  SnackBar(
                    content: Text(
                      (!kIsWeb && Platform.isWindows)
                          ? '✅ تم حفظ ملف PDF وتحديده في المجلد، اسحبه الآن إلى محادثة واتساب!'
                          : '✅ تم تجهيز ملف PDF: $fileName',
                    ),
                    backgroundColor: Colors.green,
                    duration: const Duration(seconds: 5),
                  ),
                );

                if (chosenPhone.isNotEmpty &&
                    _normalizeMoroccanPhone(chosenPhone).isNotEmpty) {
                  await _launchWhatsApp(
                    chosenPhone,
                    'السلام عليكم، مرفق طيه ملف PDF الخاص باستعمال الزمن لـ $displayTitle (${_headerData.schoolName}).',
                  );
                }
              } catch (e) {
                messenger.showSnackBar(
                  SnackBar(
                      content: Text('❌ خطأ أثناء تجهيز PDF: $e'),
                      backgroundColor: Colors.red),
                );
              } finally {
                if (dialogCtx.mounted) {
                  setDialogState(() => isExporting = false);
                }
              }
            }

            return Directionality(
              textDirection: TextDirection.rtl,
              child: AlertDialog(
                backgroundColor: const Color(0xFF1F2937),
                title: Row(
                  children: [
                    const Icon(Icons.image, color: Color(0xFFFDE047)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'نسخة طبق الأصل — $displayTitle',
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 15,
                            fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                ),
                content: SizedBox(
                  width: 820,
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (recipientLabel != null)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: Text(
                              'المستلم: $recipientLabel',
                              style: const TextStyle(
                                  color: Color(0xFF34D399),
                                  fontWeight: FontWeight.bold,
                                  fontSize: 12.5),
                            ),
                          ),
                        if (phoneOptions.isNotEmpty) ...[
                          Container(
                            width: double.infinity,
                            margin: const EdgeInsets.only(bottom: 10),
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: const Color(0xFF111827),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                  color: const Color(0xFF34D399)
                                      .withValues(alpha: 0.5)),
                            ),
                            child: Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  phoneOptions.length > 1
                                      ? '📱 اختر الرقم المراد الإرسال إليه:'
                                      : '📱 رقم الإرسال:',
                                  style: const TextStyle(
                                      color: Color(0xFFFDE047),
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold),
                                ),
                                ...phoneOptions.map((opt) {
                                  final bool isSelected =
                                      chosenPhone == opt.phone;
                                  return ChoiceChip(
                                    label: Text(
                                      '${opt.label}: ${opt.phone}',
                                      style: TextStyle(
                                        color: isSelected
                                            ? Colors.black
                                            : Colors.white,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 11.5,
                                      ),
                                    ),
                                    selected: isSelected,
                                    selectedColor: const Color(0xFF34D399),
                                    backgroundColor: const Color(0xFF1F2937),
                                    onSelected: (_) {
                                      setDialogState(() {
                                        chosenPhone = opt.phone;
                                      });
                                    },
                                  );
                                }),
                              ],
                            ),
                          ),
                        ],
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: RepaintBoundary(
                            key: boundaryKey,
                            child: TimetableReplicaSheet(
                              targetTitle: targetTitle,
                              headerLabel: headerLabel,
                              studentName: studentName,
                              isTeacher: isTeacher,
                              entries: entries,
                              headerData: _headerData,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                actions: [
                  if (isExporting)
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 12),
                      child: SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ),
                  ElevatedButton.icon(
                    onPressed: isExporting
                        ? null
                        : () => captureAndSendImage(openWa: true),
                    icon:
                        const Icon(Icons.image, size: 16, color: Colors.white),
                    label: Text(
                      chosenPhone.isNotEmpty
                          ? 'إرسال الصورة PNG واتساب ($chosenPhone)'
                          : 'تحميل صورة الجدول PNG',
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.bold),
                    ),
                    style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF16A34A)),
                  ),
                  ElevatedButton.icon(
                    onPressed: isExporting
                        ? null
                        : () =>
                            exportAndSendPdf(openWa: chosenPhone.isNotEmpty),
                    icon: const Icon(Icons.picture_as_pdf,
                        size: 16, color: Colors.white),
                    label: Text(
                      chosenPhone.isNotEmpty
                          ? 'إرسال PDF واتساب ($chosenPhone)'
                          : 'طبع / تحميل PDF',
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.bold),
                    ),
                    style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF7C3AED)),
                  ),
                  if (chosenPhone.isNotEmpty &&
                      _normalizeMoroccanPhone(chosenPhone).isNotEmpty)
                    ElevatedButton.icon(
                      onPressed: isExporting
                          ? null
                          : () {
                              final smsText =
                                  TimetableHelper.buildSmsScheduleText(
                                targetTitle: displayTitle,
                                schoolName: _headerData.schoolName,
                                entries: entries,
                                isTeacher: isTeacher,
                              );
                              _launchSms(chosenPhone, smsText);
                            },
                      icon:
                          const Icon(Icons.sms, size: 16, color: Colors.white),
                      label: Text(
                        'SMS ($chosenPhone)',
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.bold),
                      ),
                      style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF0284C7)),
                    ),
                  TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('إغلاق',
                        style: TextStyle(color: Colors.grey)),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  DateTime _getWeekMonday(DateTime ref) {
    final diff = ref.weekday - DateTime.monday;
    final monday = ref.subtract(Duration(days: diff >= 0 ? diff : 0));
    return DateTime(monday.year, monday.month, monday.day);
  }

  Widget _buildWeekCalendarBar() {
    final bool light = AppThemeHelper.isLight(context);
    final weekMon = _getWeekMonday(_selectedWeekDate);
    final weekSat = weekMon.add(const Duration(days: 5));
    final monStr = DateFormat('dd/MM/yyyy').format(weekMon);
    final satStr = DateFormat('dd/MM/yyyy').format(weekSat);
    final selHoliday = SchoolAgendaService.getHolidayForDate(_selectedWeekDate);

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: AppThemeHelper.surface(context),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: selHoliday != null
              ? const Color(0xFF10B981)
              : AppThemeHelper.border(context),
        ),
      ),
      child: Wrap(
        spacing: 8,
        runSpacing: 6,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.calendar_month,
                  size: 18, color: AppThemeHelper.accentLink(context)),
              const SizedBox(width: 6),
              Text(
                'الأسبوع: $monStr  ←  $satStr',
                style: TextStyle(
                  color: AppThemeHelper.textPrimary(context),
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                ),
              ),
              if (selHoliday != null) ...[
                const SizedBox(width: 8),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: light
                        ? const Color(0xFFD1FAE5)
                        : const Color(0xFF065F46),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '🏖️ ${selHoliday['title']}',
                    style: TextStyle(
                      color: light
                          ? const Color(0xFF065F46)
                          : const Color(0xFF6EE7B7),
                      fontSize: 10.5,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ],
          ),
          Wrap(
            spacing: 4,
            children: [
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  minimumSize: const Size(0, 30),
                  side: BorderSide(color: AppThemeHelper.border(context)),
                ),
                onPressed: () => setState(() {
                  _selectedWeekDate =
                      _selectedWeekDate.subtract(const Duration(days: 7));
                }),
                icon: Icon(Icons.chevron_right,
                    size: 16, color: AppThemeHelper.textPrimary(context)),
                label: Text('السابق',
                    style: TextStyle(
                        fontSize: 11,
                        color: AppThemeHelper.textPrimary(context))),
              ),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF0284C7),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  minimumSize: const Size(0, 30),
                ),
                onPressed: () async {
                  final picked = await showDatePicker(
                    context: context,
                    initialDate: _selectedWeekDate,
                    firstDate: DateTime(2024),
                    lastDate: DateTime(2030),
                  );
                  if (picked != null && mounted) {
                    setState(() => _selectedWeekDate = picked);
                  }
                },
                icon:
                    const Icon(Icons.date_range, size: 15, color: Colors.white),
                label: const Text('اختر تاريخاً',
                    style: TextStyle(
                        fontSize: 11,
                        color: Colors.white,
                        fontWeight: FontWeight.bold)),
              ),
              OutlinedButton(
                style: OutlinedButton.styleFrom(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  minimumSize: const Size(0, 30),
                  side: BorderSide(color: AppThemeHelper.border(context)),
                ),
                onPressed: () => setState(() {
                  _selectedWeekDate = DateTime.now();
                }),
                child: Text('اليوم',
                    style: TextStyle(
                        fontSize: 11,
                        color: AppThemeHelper.accentLink(context),
                        fontWeight: FontWeight.bold)),
              ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  minimumSize: const Size(0, 30),
                  side: BorderSide(color: AppThemeHelper.border(context)),
                ),
                onPressed: () => setState(() {
                  _selectedWeekDate =
                      _selectedWeekDate.add(const Duration(days: 7));
                }),
                icon: Icon(Icons.chevron_left,
                    size: 16, color: AppThemeHelper.textPrimary(context)),
                label: Text('التالي',
                    style: TextStyle(
                        fontSize: 11,
                        color: AppThemeHelper.textPrimary(context))),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// شبكة عرض استعمال الزمن المتجاوبة بعرض الشاشة الكامل مع ربط العطل ورخص الأساتذة والحصة الحالية
  Widget _buildTimetableGrid({
    required List<TimetableSlotEntry> entries,
    required bool isTeacher,
  }) {
    final bool light = AppThemeHelper.isLight(context);
    final DateTime weekMonday = _getWeekMonday(_selectedWeekDate);
    final DateTime todayNow = DateTime.now();
    final DateTime todayOnly =
        DateTime(todayNow.year, todayNow.month, todayNow.day);
    final bool isCurrentWeek = _getWeekMonday(todayOnly) == weekMonday;

    return LayoutBuilder(
      builder: (context, constraints) {
        final bool isWide = constraints.maxWidth >= 780;
        final double dayColWidth = isWide ? 84 : 68;
        final double availableForCells = constraints.maxWidth - dayColWidth - 4;
        final double cellWidth =
            isWide ? (availableForCells / 8).clamp(96.0, 160.0) : 92.0;

        return AnimatedBuilder(
          animation: _pulseController,
          builder: (context, _) {
            final double glowVal = _pulseController.value;

            final Widget tableContent = Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // صف الساعات
                Row(
                  children: [
                    Container(
                      width: dayColWidth,
                      height: 38,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: light
                            ? const Color(0xFF1E40AF)
                            : const Color(0xFF312E81),
                        border: Border.all(
                          color: light ? Colors.white30 : Colors.white24,
                          width: 0.5,
                        ),
                        borderRadius: const BorderRadius.only(
                            topRight: Radius.circular(8)),
                      ),
                      child: Text(
                        '${entries.length} h',
                        style: const TextStyle(
                            color: Color(0xFFFDE047),
                            fontWeight: FontWeight.bold,
                            fontSize: 12),
                      ),
                    ),
                    ...List.generate(8, (idx) {
                      final bool isSpotCol =
                          isCurrentWeek && idx == _spotSlotIdx;
                      return Container(
                        width: cellWidth,
                        height: 38,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          gradient: isSpotCol
                              ? const LinearGradient(
                                  colors: [
                                    Color(0xFFD97706),
                                    Color(0xFFB45309)
                                  ],
                                )
                              : null,
                          color: isSpotCol
                              ? null
                              : (light
                                  ? const Color(0xFF2563EB)
                                  : const Color(0xFF4338CA)),
                          border: Border.all(
                            color: isSpotCol
                                ? const Color(0xFFFDE047)
                                : (light ? Colors.white38 : Colors.white24),
                            width: isSpotCol ? 1.5 : 0.5,
                          ),
                        ),
                        child: Text(
                          TimetableHelper.hourRanges[idx],
                          style: TextStyle(
                            color: isSpotCol
                                ? const Color(0xFFFEF08A)
                                : Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 10.5,
                          ),
                        ),
                      );
                    }),
                  ],
                ),

                // صفوف الأيام
                ...TimetableHelper.dayKeys.asMap().entries.map((dayEntry) {
                  final int dIdx = dayEntry.key;
                  final String dKey = dayEntry.value;
                  final DateTime dayDate = weekMonday.add(Duration(days: dIdx));
                  final String dayDateStr =
                      DateFormat('yyyy-MM-dd').format(dayDate);
                  final String dayShortDate =
                      DateFormat('dd/MM').format(dayDate);
                  final Map<String, dynamic>? holiday =
                      SchoolAgendaService.getHolidayForDate(dayDate);
                  final bool isSpotRow = isCurrentWeek && dKey == _spotDayKey;

                  return Row(
                    children: [
                      Container(
                        width: dayColWidth,
                        height: 70,
                        alignment: Alignment.center,
                        padding: const EdgeInsets.symmetric(horizontal: 2),
                        decoration: BoxDecoration(
                          gradient: isSpotRow
                              ? const LinearGradient(
                                  colors: [
                                    Color(0xFFD97706),
                                    Color(0xFFB45309)
                                  ],
                                )
                              : null,
                          color: isSpotRow
                              ? null
                              : (holiday != null
                                  ? const Color(0xFF065F46)
                                  : (light
                                      ? const Color(0xFF1E3A8A)
                                      : const Color(0xFF3730A3))),
                          border: Border.all(
                            color: isSpotRow
                                ? const Color(0xFFFDE047)
                                : Colors.white24,
                            width: isSpotRow ? 1.5 : 0.5,
                          ),
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              TimetableHelper.dayLabelsAr[dKey]!,
                              style: TextStyle(
                                color: isSpotRow
                                    ? const Color(0xFFFEF08A)
                                    : Colors.white,
                                fontWeight: FontWeight.bold,
                                fontSize: 11.5,
                              ),
                            ),
                            Text(
                              dayShortDate,
                              style: TextStyle(
                                color: holiday != null
                                    ? const Color(0xFF6EE7B7)
                                    : Colors.white70,
                                fontSize: 9.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                      ...List.generate(8, (slotIdx) {
                        final bool isSpotlight = isCurrentWeek &&
                            (dKey == _spotDayKey && slotIdx == _spotSlotIdx);

                        TimetableSlotEntry? slot;
                        for (final e in entries) {
                          if (e.dayKey == dKey && e.slotIndex == slotIdx) {
                            slot = e;
                            break;
                          }
                        }

                        // 1. إذا صادف اليوم عطلة رسمية أو عيداً -> تظهر العطلة داخل الخانة تلقائياً
                        if (holiday != null) {
                          final holTitle =
                              (holiday['title'] ?? 'عطلة رسمية').toString();
                          return Container(
                            width: cellWidth,
                            height: 70,
                            padding: const EdgeInsets.all(3),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: light
                                  ? const Color(0xFFD1FAE5)
                                  : const Color(0xFF064E3B)
                                      .withValues(alpha: 0.75),
                              border: Border.all(
                                color: const Color(0xFF10B981)
                                    .withValues(alpha: 0.7),
                                width: 0.8,
                              ),
                            ),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Text(
                                    '🏖️ عطلة',
                                    style: TextStyle(
                                      color: light
                                          ? const Color(0xFF065F46)
                                          : const Color(0xFF6EE7B7),
                                      fontWeight: FontWeight.bold,
                                      fontSize: 10.5,
                                    ),
                                  ),
                                  Text(
                                    holTitle,
                                    textAlign: TextAlign.center,
                                    maxLines: 2,
                                    style: TextStyle(
                                      color: light
                                          ? const Color(0xFF047857)
                                          : Colors.white,
                                      fontWeight: FontWeight.w600,
                                      fontSize: 9.0,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        }

                        // 2. الخانة الفارغة
                        if (slot == null) {
                          return Transform.scale(
                            scale: isSpotlight ? (1.0 + 0.03 * glowVal) : 1.0,
                            child: Container(
                              width: cellWidth,
                              height: 70,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                gradient: isSpotlight
                                    ? LinearGradient(
                                        colors: [
                                          Color.lerp(
                                              const Color(0xFF78350F),
                                              const Color(0xFFB45309),
                                              glowVal)!,
                                          const Color(0xFF451A03),
                                        ],
                                        begin: Alignment.topLeft,
                                        end: Alignment.bottomRight,
                                      )
                                    : null,
                                color: isSpotlight
                                    ? null
                                    : (light
                                        ? const Color(0xFFF8FAFC)
                                        : const Color(0xFF111827)
                                            .withValues(alpha: 0.7)),
                                boxShadow: isSpotlight
                                    ? [
                                        BoxShadow(
                                          color: const Color(0xFFFACC15)
                                              .withValues(
                                                  alpha: 0.45 + 0.45 * glowVal),
                                          blurRadius: 10 + 12 * glowVal,
                                          spreadRadius: 1 + 2.5 * glowVal,
                                        ),
                                      ]
                                    : null,
                                border: Border.all(
                                  color: isSpotlight
                                      ? Color.lerp(const Color(0xFFFDE047),
                                          Colors.white, glowVal)!
                                      : (light
                                          ? const Color(0xFFCBD5E1)
                                          : Colors.white12),
                                  width:
                                      isSpotlight ? (2.8 + 1.0 * glowVal) : 0.6,
                                ),
                              ),
                              child: null,
                            ),
                          );
                        }

                        // 3. التحقق من رخصة الأستاذ في هذا التاريخ
                        final String? leaveReason =
                            TeacherLeaveService.getLeaveReasonOnDate(
                          slot.teacher,
                          dayDateStr,
                        );

                        if (leaveReason != null) {
                          return Container(
                            width: cellWidth,
                            height: 70,
                            padding: const EdgeInsets.all(3),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: light
                                  ? const Color(0xFFFEE2E2)
                                  : const Color(0xFF7F1D1D)
                                      .withValues(alpha: 0.78),
                              border: Border.all(
                                color: const Color(0xFFEF4444),
                                width: 1.2,
                              ),
                            ),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 6, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFDC2626),
                                      borderRadius: BorderRadius.circular(5),
                                    ),
                                    child: const Text(
                                      'في رخصة',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 10.5,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    isTeacher ? slot.className : slot.teacher,
                                    maxLines: 1,
                                    style: TextStyle(
                                      color: light
                                          ? const Color(0xFF7F1D1D)
                                          : const Color(0xFFFECACA),
                                      fontWeight: FontWeight.bold,
                                      fontSize: 9.5,
                                    ),
                                  ),
                                  Text(
                                    leaveReason,
                                    maxLines: 1,
                                    style: TextStyle(
                                      color: light
                                          ? const Color(0xFF991B1B)
                                          : Colors.white70,
                                      fontSize: 8.5,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        }

                        // 4. الخانة الممتلئة بالحصة العادية
                        final bg =
                            TimetableHelper.getSubjectColor(slot.subject);
                        return Transform.scale(
                          scale: isSpotlight ? (1.0 + 0.035 * glowVal) : 1.0,
                          child: Container(
                            width: cellWidth,
                            height: 70,
                            decoration: BoxDecoration(
                              gradient: isSpotlight
                                  ? LinearGradient(
                                      colors: [
                                        Color.lerp(const Color(0xFF92400E),
                                            const Color(0xFFD97706), glowVal)!,
                                        Color.lerp(const Color(0xFF451A03),
                                            const Color(0xFF78350F), glowVal)!,
                                      ],
                                      begin: Alignment.topRight,
                                      end: Alignment.bottomLeft,
                                    )
                                  : null,
                              color: isSpotlight
                                  ? null
                                  : bg.withValues(alpha: light ? 0.24 : 0.25),
                              boxShadow: isSpotlight
                                  ? [
                                      BoxShadow(
                                        color: const Color(0xFFFACC15)
                                            .withValues(
                                                alpha: 0.55 + 0.45 * glowVal),
                                        blurRadius: 12 + 14 * glowVal,
                                        spreadRadius: 1.5 + 3.0 * glowVal,
                                      ),
                                      BoxShadow(
                                        color: const Color(0xFFFB923C)
                                            .withValues(alpha: 0.4 * glowVal),
                                        blurRadius: 24,
                                        spreadRadius: 2,
                                      ),
                                    ]
                                  : null,
                              border: Border.all(
                                color: isSpotlight
                                    ? Color.lerp(const Color(0xFFFDE047),
                                        Colors.white, glowVal)!
                                    : bg.withValues(alpha: light ? 0.9 : 0.85),
                                width:
                                    isSpotlight ? (3.0 + 1.2 * glowVal) : 1.0,
                              ),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                  vertical: 2, horizontal: 4),
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Text(
                                      slot.subject,
                                      maxLines: 1,
                                      style: TextStyle(
                                          color: isSpotlight
                                              ? Colors.white
                                              : (light
                                                  ? const Color(0xFF0F172A)
                                                  : const Color(0xFFFDE047)),
                                          fontWeight: FontWeight.bold,
                                          fontSize: 11.5),
                                    ),
                                    Text(
                                      isTeacher ? slot.className : slot.teacher,
                                      maxLines: 1,
                                      style: TextStyle(
                                          color: isSpotlight
                                              ? Colors.white
                                              : (light
                                                  ? const Color(0xFF1E293B)
                                                  : Colors.white),
                                          fontWeight: FontWeight.w700,
                                          fontSize: 10),
                                    ),
                                    const SizedBox(height: 1),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 5, vertical: 1),
                                      decoration: BoxDecoration(
                                        color: isSpotlight
                                            ? Colors.black87
                                            : (light
                                                ? const Color(0xFF1E3A8A)
                                                : Colors.black54),
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                      child: Text(
                                        slot.room,
                                        maxLines: 1,
                                        style: const TextStyle(
                                            color: Color(0xFF7DD3FC),
                                            fontWeight: FontWeight.bold,
                                            fontSize: 9.5),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        );
                      }),
                    ],
                  );
                }),
              ],
            );

            return SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: tableContent,
            );
          },
        );
      },
    );
  }

  // ============================================================================
  // =============== الواجهة الموحدة لبوابة استعمال الزمن ======================
  // ============================================================================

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
                  onPressed: () async {
                    final path =
                        await WeeklyAbsenceBridgeService.buildSafeOutputPath(
                            'استعمال_الزمن');
                    if (!kIsWeb) {
                      final dir = Directory(path);
                      if (!await dir.exists()) {
                        await dir.create(recursive: true);
                      }
                      if (Platform.isWindows) {
                        await Process.run('explorer.exe', [dir.path]);
                        return;
                      }
                    }
                    await OpenFile.open(path);
                  },
                  icon: const Icon(Icons.folder_shared,
                      size: 14, color: Colors.white),
                  label: const Text('مجلد الجداول',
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
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                children: [
                  // 1. الترويسة الزرقاء الموحدة
                  Container(
                    padding: const EdgeInsets.symmetric(
                        vertical: 12, horizontal: 10),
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
                            icon: const Icon(Icons.arrow_back,
                                color: Colors.white),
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
                            const Text('بوابة استعمال الزمن',
                                style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold,
                                    color: Colors.white)),
                            const SizedBox(height: 3),
                            Text(
                              _headerData.regionInfo.isNotEmpty
                                  ? '${_headerData.schoolName}\n${_headerData.regionInfo}'
                                  : _headerData.schoolName,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                  fontSize: 11,
                                  color: Color(0xFFE0E7FF),
                                  height: 1.15),
                            ),
                          ],
                        ),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                icon: const Icon(Icons.refresh,
                                    color: Colors.white),
                                onPressed: () async {
                                  final messenger =
                                      ScaffoldMessenger.of(context);
                                  _reloadAllTimetableData();
                                  await _loadHeader();
                                  await _ensureTeachersDataLoaded();
                                  messenger.showSnackBar(
                                    const SnackBar(
                                      content: Text(
                                          '🔄 تم تحديث بيانات استعمال الزمن وأرقام الأساتذة'),
                                      backgroundColor: Colors.blue,
                                      duration: Duration(seconds: 2),
                                    ),
                                  );
                                },
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),

                  // 2. أزرار التبديل بين الأقسام
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    alignment: WrapAlignment.center,
                    children: [
                      _buildModeButton(
                          0, 'التلاميذ والأولياء', Icons.family_restroom),
                      _buildModeButton(1, 'الأقسام', Icons.groups),
                      _buildModeButton(2, 'الأساتذة', Icons.school),
                      _buildModeButton(
                          6, 'أساتذة القسم', Icons.person_pin_circle),
                      _buildModeButton(3, 'القاعات والدعم', Icons.meeting_room),
                      _buildModeButton(4, 'الرادار الآن', Icons.radar),
                      _buildModeButton(5, 'المواعيد والامتحانات والعطل',
                          Icons.event_available),
                    ],
                  ),

                  const SizedBox(height: 8),

                  if (_activeSectionIndex == 0 ||
                      _activeSectionIndex == 1 ||
                      _activeSectionIndex == 2)
                    _buildWeekCalendarBar(),

                  // 3. محتوى البوابة
                  Expanded(
                    child: _buildActiveSectionBody(),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildModeButton(int index, String label, IconData icon) {
    final bool isActive = _activeSectionIndex == index;
    final bool light = AppThemeHelper.isLight(context);
    return ElevatedButton.icon(
      onPressed: () => setState(() => _activeSectionIndex = index),
      icon: Icon(
        icon,
        size: 15,
        color: isActive ? Colors.white : AppThemeHelper.textPrimary(context),
      ),
      label: Text(
        label,
        style: TextStyle(
          color: isActive ? Colors.white : AppThemeHelper.textPrimary(context),
          fontSize: 11.5,
          fontWeight: FontWeight.bold,
        ),
      ),
      style: ElevatedButton.styleFrom(
        backgroundColor: isActive
            ? const Color(0xFF15803D)
            : (light ? Colors.white : const Color(0xFF374151)),
        elevation: isActive ? 3 : (light ? 1 : 0),
        side:
            isActive ? null : BorderSide(color: AppThemeHelper.border(context)),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
    );
  }

  Widget _buildActiveSectionBody() {
    switch (_activeSectionIndex) {
      case 0:
        return _buildStudentsSplitSection();
      case 1:
        return _buildClassesSplitSection();
      case 2:
        return _buildTeachersSplitSection();
      case 3:
        return _buildRoomsAndSupportSection();
      case 4:
        return _buildRadarNowSection();
      case 6:
        return _buildClassTeachersScheduleSection();
      case 5:
      default:
        return _buildAgendaAndExamsSection();
    }
  }

  // ==================== 0. التلاميذ والأولياء (متجاوب للهاتف والحاسوب) ====================
  Widget _buildStudentsSplitSection() {
    final bool light = AppThemeHelper.isLight(context);
    final List<dynamic> allStudents = globalStudentsData
        .whereType()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();

    final allClasses = allStudents
        .map((s) => (s['class'] ?? '').toString().trim())
        .where((c) => c.isNotEmpty)
        .toSet()
        .toList()
      ..sort();

    final String activeClassFilter = (_studentClassFilter == 'الكل' ||
            allClasses.contains(_studentClassFilter))
        ? _studentClassFilter
        : 'الكل';

    final filteredStudents = allStudents.where((st) {
      final cls = (st['class'] ?? '').toString().trim();
      final name = (st['full_name'] ?? st['name'] ?? '').toString().trim();
      final code = (st['code'] ?? st['massar'] ?? '').toString().trim();
      if (activeClassFilter != 'الكل' && cls != activeClassFilter) {
        return false;
      }
      if (_studentQuery.trim().isNotEmpty) {
        final q = _studentQuery.trim().toLowerCase();
        if (!name.toLowerCase().contains(q) &&
            !code.toLowerCase().contains(q) &&
            !cls.toLowerCase().contains(q)) {
          return false;
        }
      }
      return true;
    }).toList();

    Map<String, dynamic>? activeStudent = _selectedStudent;
    if (filteredStudents.isNotEmpty) {
      final currentKey = activeStudent != null
          ? '${activeStudent['code'] ?? activeStudent['massar']}_${activeStudent['full_name'] ?? activeStudent['name']}'
          : '';
      final existsInFiltered = filteredStudents.any((s) =>
          '${s['code'] ?? s['massar']}_${s['full_name'] ?? s['name']}' ==
          currentKey);
      if (!existsInFiltered) {
        activeStudent = filteredStudents.first;
      }
    } else if (_studentQuery.trim().isNotEmpty || activeClassFilter != 'الكل') {
      activeStudent = null;
    }

    final String activeKey = activeStudent != null
        ? '${activeStudent['code'] ?? activeStudent['massar']}_${activeStudent['full_name'] ?? activeStudent['name']}'
        : '';

    final String stName = activeStudent != null
        ? (activeStudent['full_name'] ?? activeStudent['name'] ?? '').toString()
        : '';
    final String stClass = activeStudent != null
        ? (activeStudent['class'] ?? '').toString().trim()
        : '';
    final String stCode = activeStudent != null
        ? (activeStudent['code'] ?? activeStudent['massar'] ?? '')
            .toString()
            .trim()
        : '';

    final List<PhoneContactOption> phoneOptions = activeStudent != null
        ? TimetableHelper.extractStudentPhoneOptions(activeStudent)
        : [];
    if (phoneOptions.isNotEmpty &&
        !phoneOptions.any((p) => p.phone == _selectedStudentPhone)) {
      _selectedStudentPhone = phoneOptions.first.phone;
    } else if (phoneOptions.isEmpty) {
      _selectedStudentPhone = '';
    }

    final classEntries =
        _allEntries.where((e) => e.className == stClass).toList();

    return Column(
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final bool isMobile = constraints.maxWidth < 680;
            final searchField = TextField(
              onChanged: (val) {
                setState(() {
                  _studentQuery = val;
                  if (val.trim().isNotEmpty) {
                    final q = val.trim().toLowerCase();
                    for (final st in allStudents) {
                      final cls = (st['class'] ?? '').toString().trim();
                      if (activeClassFilter != 'الكل' &&
                          cls != activeClassFilter) {
                        continue;
                      }
                      final n = (st['full_name'] ?? st['name'] ?? '')
                          .toString()
                          .toLowerCase();
                      final c = (st['code'] ?? st['massar'] ?? '')
                          .toString()
                          .toLowerCase();
                      if (n.contains(q) || c.contains(q)) {
                        _selectedStudent = st;
                        final opts =
                            TimetableHelper.extractStudentPhoneOptions(st);
                        _selectedStudentPhone =
                            opts.isNotEmpty ? opts.first.phone : '';
                        break;
                      }
                    }
                  }
                });
              },
              style: TextStyle(
                  color: AppThemeHelper.textPrimary(context), fontSize: 13),
              decoration: InputDecoration(
                hintText: 'ابحث باسم التلميذ أو رمز مسار...',
                hintStyle: TextStyle(
                    color: AppThemeHelper.textSecondary(context), fontSize: 12),
                prefixIcon: const Icon(Icons.search,
                    color: Color(0xFF10B981), size: 20),
                filled: true,
                fillColor: AppThemeHelper.surface(context),
                isDense: true,
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                border:
                    OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
              ),
            );

            final classDropdown = DropdownButtonFormField<String>(
              key: ValueKey('st_cls_$activeClassFilter'),
              initialValue: activeClassFilter,
              isExpanded: true,
              dropdownColor: AppThemeHelper.surface(context),
              style: TextStyle(
                  color: AppThemeHelper.textPrimary(context), fontSize: 12),
              decoration: InputDecoration(
                labelText: 'القسم',
                labelStyle: TextStyle(
                    color: AppThemeHelper.accentTitle(context), fontSize: 11),
                filled: true,
                fillColor: AppThemeHelper.surface(context),
                isDense: true,
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                border:
                    OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
              ),
              items: ['الكل', ...allClasses]
                  .map((c) => DropdownMenuItem(
                      value: c,
                      child: Text(c, overflow: TextOverflow.ellipsis)))
                  .toList(),
              onChanged: (val) {
                if (val == null) return;
                setState(() {
                  _studentClassFilter = val;
                  for (final st in allStudents) {
                    if (val == 'الكل' ||
                        (st['class'] ?? '').toString().trim() == val) {
                      _selectedStudent = st;
                      final opts =
                          TimetableHelper.extractStudentPhoneOptions(st);
                      _selectedStudentPhone =
                          opts.isNotEmpty ? opts.first.phone : '';
                      break;
                    }
                  }
                });
              },
            );

            final studentDropdown = DropdownButtonFormField<String>(
              key: ValueKey('st_pick_${activeClassFilter}_$activeKey'),
              initialValue: filteredStudents.any((s) =>
                      '${s['code'] ?? s['massar']}_${s['full_name'] ?? s['name']}' ==
                      activeKey)
                  ? activeKey
                  : null,
              isExpanded: true,
              dropdownColor: AppThemeHelper.surface(context),
              style: TextStyle(
                  color: AppThemeHelper.textPrimary(context), fontSize: 12),
              decoration: InputDecoration(
                labelText: 'التلميذ(ة) (${filteredStudents.length})',
                labelStyle: TextStyle(
                    color: AppThemeHelper.accentLink(context), fontSize: 11),
                filled: true,
                fillColor: AppThemeHelper.surface(context),
                isDense: true,
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                border:
                    OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
              ),
              items: filteredStudents.map((st) {
                final k =
                    '${st['code'] ?? st['massar']}_${st['full_name'] ?? st['name']}';
                final n = (st['full_name'] ?? st['name'] ?? '').toString();
                final c = (st['class'] ?? '').toString();
                return DropdownMenuItem<String>(
                  value: k,
                  child: Text('$n ($c)', overflow: TextOverflow.ellipsis),
                );
              }).toList(),
              onChanged: (val) {
                if (val == null) return;
                final found = filteredStudents.firstWhere(
                  (s) =>
                      '${s['code'] ?? s['massar']}_${s['full_name'] ?? s['name']}' ==
                      val,
                );
                setState(() {
                  _selectedStudent = found;
                  final opts =
                      TimetableHelper.extractStudentPhoneOptions(found);
                  _selectedStudentPhone =
                      opts.isNotEmpty ? opts.first.phone : '';
                });
              },
            );

            if (isMobile) {
              return Column(
                children: [
                  searchField,
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(flex: 2, child: classDropdown),
                      const SizedBox(width: 8),
                      Expanded(flex: 3, child: studentDropdown),
                    ],
                  ),
                ],
              );
            }
            return Row(
              children: [
                Expanded(flex: 3, child: searchField),
                const SizedBox(width: 8),
                Expanded(flex: 2, child: classDropdown),
                const SizedBox(width: 8),
                Expanded(flex: 3, child: studentDropdown),
              ],
            );
          },
        ),
        const SizedBox(height: 10),
        Expanded(
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppThemeHelper.surface(context),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppThemeHelper.border(context)),
            ),
            child: activeStudent == null
                ? Center(
                    child: Text('لا توجد بيانات تلاميذ مطابقة',
                        style: TextStyle(
                            color: AppThemeHelper.textSecondary(context))),
                  )
                : SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Icon(Icons.person,
                                color: Color(0xFFA855F7), size: 20),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                'التلميذ(ة): $stName ($stClass)  |  مسار: $stCode',
                                style: TextStyle(
                                    color: AppThemeHelper.accentTitle(context),
                                    fontWeight: FontWeight.bold,
                                    fontSize: 14),
                              ),
                            ),
                            if (_isSendingMedia)
                              const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                      strokeWidth: 2)),
                          ],
                        ),
                        Divider(color: AppThemeHelper.border(context)),
                        if (phoneOptions.isEmpty)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Text(
                              '⚠️ لا يوجد رقم هاتف مسجل لولي أمر هذا التلميذ',
                              style: TextStyle(
                                  color: light
                                      ? const Color(0xFFC2410C)
                                      : Colors.orangeAccent,
                                  fontSize: 12),
                            ),
                          )
                        else
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text('📞 رقم الولي:',
                                    style: TextStyle(
                                        color: AppThemeHelper.textSecondary(
                                            context),
                                        fontSize: 12)),
                                ...phoneOptions.map((opt) {
                                  final isSel =
                                      _selectedStudentPhone == opt.phone;
                                  return ChoiceChip(
                                    label: Text('${opt.label}: ${opt.phone}',
                                        style: TextStyle(
                                            color: isSel
                                                ? Colors.white
                                                : AppThemeHelper.textPrimary(
                                                    context),
                                            fontWeight: FontWeight.bold,
                                            fontSize: 11.5)),
                                    selected: isSel,
                                    selectedColor: const Color(0xFF059669),
                                    backgroundColor:
                                        AppThemeHelper.cardMuted(context),
                                    onSelected: (_) => setState(() =>
                                        _selectedStudentPhone = opt.phone),
                                  );
                                }),
                              ],
                            ),
                          ),
                        _buildCleanActionButtons(
                          targetTitle: stClass,
                          headerLabel: 'جدول حصص التلميذ(ة) :',
                          studentName: stName,
                          isTeacher: false,
                          entries: classEntries,
                          selectedPhone: _selectedStudentPhone,
                          phoneOptions: phoneOptions,
                          recipientLabel: 'ولي أمر $stName',
                        ),
                        const SizedBox(height: 10),
                        _buildTimetableGrid(
                          entries: classEntries,
                          isTeacher: false,
                        ),
                      ],
                    ),
                  ),
          ),
        ),
      ],
    );
  }

  // ==================== 1. الأقسام (متجاوب للهاتف والحاسوب) ====================
  Widget _buildClassesSplitSection() {
    final filteredClasses = _classQuery.trim().isEmpty
        ? _allClasses
        : _allClasses
            .where((c) =>
                c.toLowerCase().contains(_classQuery.trim().toLowerCase()))
            .toList();

    final String activeClass = filteredClasses.contains(_selectedClass)
        ? _selectedClass
        : (filteredClasses.isNotEmpty ? filteredClasses.first : '');

    final classEntries =
        _allEntries.where((e) => e.className == activeClass).toList();

    return Column(
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final bool isMobile = constraints.maxWidth < 680;
            final searchField = TextField(
              onChanged: (val) {
                setState(() {
                  _classQuery = val;
                  if (val.trim().isNotEmpty) {
                    final q = val.trim().toLowerCase();
                    for (final c in _allClasses) {
                      if (c.toLowerCase().contains(q)) {
                        _selectedClass = c;
                        break;
                      }
                    }
                  }
                });
              },
              style: TextStyle(
                  color: AppThemeHelper.textPrimary(context), fontSize: 13),
              decoration: InputDecoration(
                hintText: 'ابحث باسم القسم (${_allClasses.length} قسم)...',
                hintStyle: TextStyle(
                    color: AppThemeHelper.textSecondary(context), fontSize: 12),
                prefixIcon: const Icon(Icons.search,
                    color: Color(0xFF10B981), size: 20),
                filled: true,
                fillColor: AppThemeHelper.surface(context),
                isDense: true,
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                border:
                    OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
              ),
            );

            final classDropdown = DropdownButtonFormField<String>(
              key: ValueKey('cls_dropdown_$activeClass'),
              initialValue: activeClass.isEmpty ? null : activeClass,
              isExpanded: true,
              dropdownColor: AppThemeHelper.surface(context),
              style: TextStyle(
                  color: AppThemeHelper.textPrimary(context),
                  fontSize: 13,
                  fontWeight: FontWeight.bold),
              decoration: InputDecoration(
                labelText: 'اختر القسم (${filteredClasses.length})',
                labelStyle: TextStyle(
                    color: AppThemeHelper.accentLink(context), fontSize: 11),
                filled: true,
                fillColor: AppThemeHelper.surface(context),
                isDense: true,
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                border:
                    OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
              ),
              items: filteredClasses
                  .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                  .toList(),
              onChanged: (val) {
                if (val != null) setState(() => _selectedClass = val);
              },
            );

            if (isMobile) {
              return Column(
                children: [
                  searchField,
                  const SizedBox(height: 8),
                  classDropdown,
                ],
              );
            }
            return Row(
              children: [
                Expanded(flex: 3, child: searchField),
                const SizedBox(width: 8),
                Expanded(flex: 2, child: classDropdown),
              ],
            );
          },
        ),
        const SizedBox(height: 10),
        Expanded(
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppThemeHelper.surface(context),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppThemeHelper.border(context)),
            ),
            child: activeClass.isEmpty
                ? Center(
                    child: Text('لا توجد أقسام مطابقة',
                        style: TextStyle(
                            color: AppThemeHelper.textSecondary(context))),
                  )
                : SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 10,
                          runSpacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              '🏫 جدول حصص القسم: $activeClass',
                              style: TextStyle(
                                  color: AppThemeHelper.accentTitle(context),
                                  fontWeight: FontWeight.bold,
                                  fontSize: 15),
                            ),
                            ElevatedButton.icon(
                              onPressed: () => _openReplicaShareDialog(
                                targetTitle: activeClass,
                                headerLabel: 'جدول حصص القسم :',
                                isTeacher: false,
                                entries: classEntries,
                              ),
                              icon: const Icon(Icons.image,
                                  size: 16, color: Colors.white),
                              label: const Text('صورة PNG / PDF القسم',
                                  style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold)),
                              style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFF7C3AED)),
                            ),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Checkbox(
                                  value: _twoPerPageClass,
                                  activeColor: const Color(0xFF0284C7),
                                  onChanged: (v) => setState(
                                      () => _twoPerPageClass = v ?? false),
                                ),
                                Text('جدولين في A4',
                                    style: TextStyle(
                                        color:
                                            AppThemeHelper.textPrimary(context),
                                        fontSize: 12)),
                              ],
                            ),
                            ElevatedButton.icon(
                              onPressed: () async {
                                final allItems = _allClasses.map((cls) {
                                  return {
                                    'title': cls,
                                    'headerLabel': 'جدول حصص القسم :',
                                    'isTeacher': false,
                                    'entries': _allEntries
                                        .where((e) => e.className == cls)
                                        .toList(),
                                  };
                                }).toList();
                                final Uint8List bytes =
                                    await TimetablePdfService.generateHalfA4Pdf(
                                  items: allItems,
                                  twoPerPage: _twoPerPageClass,
                                ) as Uint8List;
                                if (mounted) {
                                  await TimetablePdfService
                                      .exportAndOpenOrShare(
                                    context: context,
                                    pdfBytes: bytes,
                                    fileName: 'جميع_جداول_الأقسام.pdf',
                                    openPrintDialog: true,
                                  );
                                }
                              },
                              icon: const Icon(Icons.print,
                                  size: 16, color: Colors.white),
                              label: const Text('طبع كل الأقسام PDF',
                                  style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold)),
                              style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFF0284C7)),
                            ),
                          ],
                        ),
                        Divider(color: AppThemeHelper.border(context)),
                        _buildTimetableGrid(
                          entries: classEntries,
                          isTeacher: false,
                        ),
                      ],
                    ),
                  ),
          ),
        ),
      ],
    );
  }

  // ==================== 2. الأساتذة (متجاوب للهاتف والحاسوب) ====================
  Widget _buildTeachersSplitSection() {
    final bool light = AppThemeHelper.isLight(context);
    final filteredTeachers = _teacherQuery.trim().isEmpty
        ? _allTeachers
        : _allTeachers
            .where((t) => _normalizeArabicName(t)
                .contains(_normalizeArabicName(_teacherQuery)))
            .toList();

    final String activeTeacher = filteredTeachers.contains(_selectedTeacher)
        ? _selectedTeacher
        : (filteredTeachers.isNotEmpty ? filteredTeachers.first : '');

    final teacherEntries =
        _allEntries.where((e) => e.teacher == activeTeacher).toList();
    final List<PhoneContactOption> teacherPhones = activeTeacher.isNotEmpty
        ? _getTeacherPhoneOptions(activeTeacher)
        : <PhoneContactOption>[];
    final String teacherSubject = activeTeacher.isNotEmpty
        ? _getTeacherSubjectFromFile(activeTeacher, teacherEntries)
        : '—';

    if (teacherPhones.isNotEmpty &&
        !teacherPhones.any((p) => p.phone == _selectedTeacherPhone)) {
      _selectedTeacherPhone = teacherPhones.first.phone;
    } else if (teacherPhones.isEmpty) {
      _selectedTeacherPhone = '';
    }

    return Column(
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final bool isMobile = constraints.maxWidth < 680;
            final searchField = TextField(
              onChanged: (val) {
                setState(() {
                  _teacherQuery = val;
                  if (val.trim().isNotEmpty) {
                    final normQ = _normalizeArabicName(val);
                    for (final t in _allTeachers) {
                      if (_normalizeArabicName(t).contains(normQ)) {
                        _selectedTeacher = t;
                        final opts = _getTeacherPhoneOptions(t);
                        _selectedTeacherPhone =
                            opts.isNotEmpty ? opts.first.phone : '';
                        break;
                      }
                    }
                  }
                });
              },
              style: TextStyle(
                  color: AppThemeHelper.textPrimary(context), fontSize: 13),
              decoration: InputDecoration(
                hintText: 'ابحث باسم الأستاذ(ة) (${_allTeachers.length})...',
                hintStyle: TextStyle(
                    color: AppThemeHelper.textSecondary(context), fontSize: 12),
                prefixIcon: const Icon(Icons.search,
                    color: Color(0xFF10B981), size: 20),
                filled: true,
                fillColor: AppThemeHelper.surface(context),
                isDense: true,
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                border:
                    OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
              ),
            );

            final teacherDropdown = DropdownButtonFormField<String>(
              key: ValueKey('teacher_dropdown_$activeTeacher'),
              initialValue: activeTeacher.isEmpty ? null : activeTeacher,
              isExpanded: true,
              dropdownColor: AppThemeHelper.surface(context),
              style: TextStyle(
                  color: AppThemeHelper.textPrimary(context),
                  fontSize: 13,
                  fontWeight: FontWeight.bold),
              decoration: InputDecoration(
                labelText: 'اختر الأستاذ(ة) (${filteredTeachers.length})',
                labelStyle: TextStyle(
                    color: AppThemeHelper.accentLink(context), fontSize: 11),
                filled: true,
                fillColor: AppThemeHelper.surface(context),
                isDense: true,
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                border:
                    OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
              ),
              items: filteredTeachers.map((t) {
                final phones = _getTeacherPhoneOptions(t);
                final label =
                    phones.isNotEmpty ? '$t  (${phones.first.phone})' : t;
                return DropdownMenuItem(
                  value: t,
                  child: Text(label, overflow: TextOverflow.ellipsis),
                );
              }).toList(),
              onChanged: (val) {
                if (val == null) return;
                setState(() {
                  _selectedTeacher = val;
                  final opts = _getTeacherPhoneOptions(val);
                  _selectedTeacherPhone =
                      opts.isNotEmpty ? opts.first.phone : '';
                });
              },
            );

            if (isMobile) {
              return Column(
                children: [
                  searchField,
                  const SizedBox(height: 8),
                  teacherDropdown,
                ],
              );
            }
            return Row(
              children: [
                Expanded(flex: 3, child: searchField),
                const SizedBox(width: 8),
                Expanded(flex: 2, child: teacherDropdown),
              ],
            );
          },
        ),
        const SizedBox(height: 10),
        Expanded(
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppThemeHelper.surface(context),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppThemeHelper.border(context)),
            ),
            child: activeTeacher.isEmpty
                ? Center(
                    child: Text('لا يوجد أساتذة مطابقون',
                        style: TextStyle(
                            color: AppThemeHelper.textSecondary(context))),
                  )
                : SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Icon(Icons.school,
                                color: Color(0xFF10B981), size: 20),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                'الأستاذ(ة): $activeTeacher  |  المادة: $teacherSubject (${teacherEntries.length}h)',
                                style: TextStyle(
                                    color: AppThemeHelper.accentTitle(context),
                                    fontWeight: FontWeight.bold,
                                    fontSize: 14),
                              ),
                            ),
                            ElevatedButton.icon(
                              onPressed: () =>
                                  _showTeacherLeaveDialog(activeTeacher),
                              icon: const Icon(Icons.event_busy,
                                  size: 16, color: Colors.white),
                              label: const Text('رخصة',
                                  style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold)),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFFDC2626),
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 12, vertical: 8),
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(8)),
                              ),
                            ),
                            const SizedBox(width: 6),
                            if (_isSendingMedia)
                              const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                      strokeWidth: 2)),
                          ],
                        ),
                        Builder(builder: (_) {
                          final selDateStr = DateFormat('yyyy-MM-dd')
                              .format(_selectedWeekDate);
                          final leaveReason =
                              TeacherLeaveService.getLeaveReasonOnDate(
                                  activeTeacher, selDateStr);
                          if (leaveReason == null) {
                            return const SizedBox.shrink();
                          }
                          return Container(
                            margin: const EdgeInsets.only(top: 6),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 6),
                            decoration: BoxDecoration(
                              color: light
                                  ? const Color(0xFFFEE2E2)
                                  : const Color(0xFF7F1D1D)
                                      .withValues(alpha: 0.45),
                              borderRadius: BorderRadius.circular(8),
                              border:
                                  Border.all(color: const Color(0xFFEF4444)),
                            ),
                            child: Row(
                              children: [
                                Icon(Icons.warning_amber_rounded,
                                    color: light
                                        ? const Color(0xFFDC2626)
                                        : const Color(0xFFFCA5A5),
                                    size: 16),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    'الأستاذ(ة) في رخصة ($leaveReason) بتاريخ ($selDateStr)',
                                    style: TextStyle(
                                        color: light
                                            ? const Color(0xFF7F1D1D)
                                            : const Color(0xFFFECACA),
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold),
                                  ),
                                ),
                              ],
                            ),
                          );
                        }),
                        Divider(color: AppThemeHelper.border(context)),
                        if (teacherPhones.isEmpty)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Text(
                              '⚠️ رقم هاتف الأستاذ غير مسجل في ملف الأطر (يمكنك تحديث البيانات من زر 🔄 أعلى اليسار)',
                              style: TextStyle(
                                  color: light
                                      ? const Color(0xFFC2410C)
                                      : Colors.orangeAccent,
                                  fontSize: 11.5),
                            ),
                          )
                        else
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text('📞 هاتف الأستاذ(ة):',
                                    style: TextStyle(
                                        color: AppThemeHelper.textSecondary(
                                            context),
                                        fontSize: 12)),
                                ...teacherPhones.map((opt) {
                                  final isSel =
                                      _selectedTeacherPhone == opt.phone;
                                  return ChoiceChip(
                                    label: Text('${opt.label}: ${opt.phone}',
                                        style: TextStyle(
                                            color: isSel
                                                ? Colors.white
                                                : AppThemeHelper.textPrimary(
                                                    context),
                                            fontWeight: FontWeight.bold,
                                            fontSize: 11.5)),
                                    selected: isSel,
                                    selectedColor: const Color(0xFF059669),
                                    backgroundColor:
                                        AppThemeHelper.cardMuted(context),
                                    onSelected: (_) => setState(() =>
                                        _selectedTeacherPhone = opt.phone),
                                  );
                                }),
                              ],
                            ),
                          ),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            _buildCleanActionButtons(
                              targetTitle: activeTeacher,
                              headerLabel: 'جدول حصص الأستاذ(ة) :',
                              isTeacher: true,
                              entries: teacherEntries,
                              selectedPhone: _selectedTeacherPhone,
                              phoneOptions: teacherPhones,
                              recipientLabel: 'الأستاذ(ة) $activeTeacher',
                            ),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Checkbox(
                                  value: _twoPerPageTeacher,
                                  activeColor: const Color(0xFF0284C7),
                                  onChanged: (v) => setState(
                                      () => _twoPerPageTeacher = v ?? false),
                                ),
                                Text('جدولين في A4',
                                    style: TextStyle(
                                        color:
                                            AppThemeHelper.textPrimary(context),
                                        fontSize: 12)),
                              ],
                            ),
                            ElevatedButton.icon(
                              onPressed: () async {
                                final allItems = _allTeachers.map((t) {
                                  return {
                                    'title': t,
                                    'headerLabel': 'جدول حصص الأستاذ(ة) :',
                                    'isTeacher': true,
                                    'entries': _allEntries
                                        .where((e) => e.teacher == t)
                                        .toList(),
                                  };
                                }).toList();
                                final Uint8List bytes =
                                    await TimetablePdfService.generateHalfA4Pdf(
                                  items: allItems,
                                  twoPerPage: _twoPerPageTeacher,
                                ) as Uint8List;
                                if (mounted) {
                                  await TimetablePdfService
                                      .exportAndOpenOrShare(
                                    context: context,
                                    pdfBytes: bytes,
                                    fileName: 'جميع_جداول_الأساتذة.pdf',
                                    openPrintDialog: true,
                                  );
                                }
                              },
                              icon: const Icon(Icons.print,
                                  size: 15, color: Colors.white),
                              label: const Text('طبع الكل PDF',
                                  style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold)),
                              style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFF0284C7)),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        _buildTimetableGrid(
                          entries: teacherEntries,
                          isTeacher: true,
                        ),
                      ],
                    ),
                  ),
          ),
        ),
      ],
    );
  }

  // ==================== 3. القاعات والدعم ====================
  Widget _buildRoomsAndSupportSection() {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF1F2937),
        borderRadius: BorderRadius.circular(10),
      ),
      child: ListView(
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ChoiceChip(
                label: const Text('🤝 توافق حصص الدعم (أستاذ + قسم + قاعة)',
                    style:
                        TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                selected: _roomSubMode == 'match',
                selectedColor: const Color(0xFF15803D),
                labelStyle: const TextStyle(color: Colors.white),
                onSelected: (_) => setState(() => _roomSubMode = 'match'),
              ),
              ChoiceChip(
                label: const Text('🟢 القاعات الشاغرة والمشغولة',
                    style:
                        TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                selected: _roomSubMode == 'free',
                selectedColor: const Color(0xFF15803D),
                labelStyle: const TextStyle(color: Colors.white),
                onSelected: (_) => setState(() => _roomSubMode = 'free'),
              ),
              ChoiceChip(
                label: const Text('📅 جدول القاعات في اليوم كله',
                    style:
                        TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                selected: _roomSubMode == 'day',
                selectedColor: const Color(0xFF15803D),
                labelStyle: const TextStyle(color: Colors.white),
                onSelected: (_) => setState(() => _roomSubMode = 'day'),
              ),
            ],
          ),
          const Divider(color: Color(0xFF374151), height: 20),
          if (_roomSubMode == 'match')
            _buildSupportCompatibilitySection()
          else if (_roomSubMode == 'free')
            _buildSingleSlotRoomsSection()
          else
            _buildFullDayRoomsMatrixSection(),
        ],
      ),
    );
  }

  Widget _buildSupportCompatibilitySection() {
    final teacherEntries =
        _allEntries.where((e) => e.teacher == _supportTeacher).toList();
    final List<String> teacherClasses = teacherEntries
        .map((e) => e.className)
        .where((c) => c.isNotEmpty)
        .toSet()
        .toList()
      ..sort();

    if (_supportClass != 'ALL' && !teacherClasses.contains(_supportClass)) {
      _supportClass = 'ALL';
    }

    final targetClasses =
        _supportClass == 'ALL' ? teacherClasses : <String>[_supportClass];
    final List<dynamic> compatibleSlots = [];

    for (final cls in targetClasses) {
      final clsEntries = _allEntries.where((e) => e.className == cls).toList();
      final String subj = teacherEntries
          .firstWhere((e) => e.className == cls,
              orElse: () => teacherEntries.first)
          .subject;

      for (final dKey in TimetableHelper.dayKeys) {
        for (int sIdx = 0; sIdx < 8; sIdx++) {
          final bool teacherBusy = teacherEntries
              .any((e) => e.dayKey == dKey && e.slotIndex == sIdx);
          final bool classBusy =
              clsEntries.any((e) => e.dayKey == dKey && e.slotIndex == sIdx);

          if (!teacherBusy && !classBusy) {
            final busyRoomsInSlot = _allEntries
                .where((e) => e.dayKey == dKey && e.slotIndex == sIdx)
                .map((e) => e.room)
                .toSet();
            final freeClassrooms = _allRooms
                .where(
                    (r) => !busyRoomsInSlot.contains(r) && !r.startsWith('T-'))
                .toList();

            if (freeClassrooms.isNotEmpty) {
              final bool isMorning = sIdx < 4;
              final bool classPresentHalfDay = clsEntries.any((e) =>
                  e.dayKey == dKey &&
                  (isMorning ? e.slotIndex < 4 : e.slotIndex >= 4));
              final bool teacherPresentHalfDay = teacherEntries.any((e) =>
                  e.dayKey == dKey &&
                  (isMorning ? e.slotIndex < 4 : e.slotIndex >= 4));

              compatibleSlots.add({
                'className': cls,
                'subject': subj,
                'dayKey': dKey,
                'slotIndex': sIdx,
                'freeRooms': freeClassrooms,
                'ideal': classPresentHalfDay && teacherPresentHalfDay,
              });
            }
          }
        }
      }
    }

    compatibleSlots.sort((a, b) {
      final int idealCmp =
          (b['ideal'] == true ? 1 : 0).compareTo(a['ideal'] == true ? 1 : 0);
      if (idealCmp != 0) return idealCmp;
      final int dayCmp = TimetableHelper.dayKeys
          .indexOf(a['dayKey'])
          .compareTo(TimetableHelper.dayKeys.indexOf(b['dayKey']));
      if (dayCmp != 0) return dayCmp;
      return (a['slotIndex'] as int).compareTo(b['slotIndex'] as int);
    });

    final List<PhoneContactOption> teacherPhones =
        _getTeacherPhoneOptions(_supportTeacher);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            SizedBox(
              width: 220,
              child: DropdownButtonFormField<String>(
                initialValue: _allTeachers.contains(_supportTeacher)
                    ? _supportTeacher
                    : null,
                dropdownColor: const Color(0xFF111827),
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.bold),
                decoration: InputDecoration(
                  labelText: '1. اختر الأستاذ(ة)',
                  labelStyle:
                      const TextStyle(color: Color(0xFFFDE047), fontSize: 11),
                  filled: true,
                  fillColor: const Color(0xFF111827),
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8)),
                ),
                items: _allTeachers
                    .map((t) => DropdownMenuItem(value: t, child: Text(t)))
                    .toList(),
                onChanged: (v) {
                  if (v != null) {
                    setState(() {
                      _supportTeacher = v;
                      _supportClass = 'ALL';
                    });
                  }
                },
              ),
            ),
            SizedBox(
              width: 220,
              child: DropdownButtonFormField<String>(
                initialValue: _supportClass,
                dropdownColor: const Color(0xFF111827),
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.bold),
                decoration: InputDecoration(
                  labelText: '2. القسم (${teacherClasses.length})',
                  labelStyle:
                      const TextStyle(color: Color(0xFF34D399), fontSize: 11),
                  filled: true,
                  fillColor: const Color(0xFF111827),
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8)),
                ),
                items: [
                  const DropdownMenuItem(
                      value: 'ALL', child: Text('جميع أقسام الأستاذ(ة)')),
                  ...teacherClasses
                      .map((c) => DropdownMenuItem(value: c, child: Text(c))),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _supportClass = v);
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Text(
          '✅ تم العثور على ${compatibleSlots.length} فترة متوافقة:',
          style: const TextStyle(
              color: Color(0xFF34D399),
              fontWeight: FontWeight.bold,
              fontSize: 13),
        ),
        const SizedBox(height: 8),
        ...compatibleSlots.map((item) {
          final String dName = TimetableHelper.dayLabelsAr[item['dayKey']]!;
          final int sIdx = item['slotIndex'] as int;
          final String hRange = TimetableHelper.hourRanges[sIdx];
          final String cls = item['className'] as String;
          final String subj = item['subject'] as String;
          final List<String> rooms = List<String>.from(item['freeRooms']);
          return Card(
            color: const Color(0xFF374151),
            margin: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              title: Text(
                '📅 $dName  |  ⏰ $hRange  |  🎓 $cls ($subj)',
                style: const TextStyle(
                    color: Color(0xFFFDE047),
                    fontWeight: FontWeight.bold,
                    fontSize: 12.5),
              ),
              subtitle: Text('القاعات الشاغرة: ${rooms.join(' ، ')}',
                  style: const TextStyle(color: Colors.white, fontSize: 11.5)),
              trailing: teacherPhones.isEmpty
                  ? null
                  : ElevatedButton.icon(
                      onPressed: () {
                        final msg =
                            'السلام عليكم أستاذ(ة) $_supportTeacher، بخصوص حصة الدعم لقسم $cls ($subj)، يتوفر توافق يوم $dName من $hRange في إحدى القاعات الشاغرة: ${rooms.take(4).join(' أو ')}.';
                        _launchWhatsApp(teacherPhones.first.phone, msg);
                      },
                      icon:
                          const Icon(Icons.send, size: 13, color: Colors.white),
                      label: const Text('إرسال للأستاذ',
                          style: TextStyle(color: Colors.white, fontSize: 11)),
                      style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF16A34A)),
                    ),
            ),
          );
        }),
      ],
    );
  }

  Widget _buildSingleSlotRoomsSection() {
    final busyEntries = _allEntries
        .where((e) => e.dayKey == _freeDayKey && e.slotIndex == _freeSlotIdx)
        .toList()
      ..sort((a, b) => a.room.compareTo(b.room));
    final busyRooms = busyEntries.map((e) => e.room).toSet();
    final freeRooms = _allRooms.where((r) => !busyRooms.contains(r)).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: 170,
              child: DropdownButtonFormField<String>(
                initialValue: _freeDayKey,
                dropdownColor: const Color(0xFF111827),
                style: const TextStyle(color: Colors.white, fontSize: 12),
                decoration: InputDecoration(
                  labelText: 'اليوم',
                  labelStyle:
                      const TextStyle(color: Color(0xFFFDE047), fontSize: 11),
                  filled: true,
                  fillColor: const Color(0xFF111827),
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8)),
                ),
                items: TimetableHelper.dayKeys
                    .map((k) => DropdownMenuItem(
                        value: k, child: Text(TimetableHelper.dayLabelsAr[k]!)))
                    .toList(),
                onChanged: (v) {
                  if (v != null) setState(() => _freeDayKey = v);
                },
              ),
            ),
            SizedBox(
              width: 195,
              child: DropdownButtonFormField<int>(
                initialValue: _freeSlotIdx,
                dropdownColor: const Color(0xFF111827),
                style: const TextStyle(color: Colors.white, fontSize: 12),
                decoration: InputDecoration(
                  labelText: 'الحصة الزمنية',
                  labelStyle:
                      const TextStyle(color: Color(0xFFFDE047), fontSize: 11),
                  filled: true,
                  fillColor: const Color(0xFF111827),
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8)),
                ),
                items: List.generate(
                  8,
                  (i) => DropdownMenuItem(
                    value: i,
                    child: Text(
                        '${TimetableHelper.hourRanges[i]} (${i < 4 ? 'صباحاً' : 'مساءً'})'),
                  ),
                ),
                onChanged: (v) {
                  if (v != null) setState(() => _freeSlotIdx = v);
                },
              ),
            ),
            ElevatedButton.icon(
              onPressed: () => setState(_initCurrentDayAndSlot),
              icon:
                  const Icon(Icons.my_location, size: 15, color: Colors.white),
              label: const Text('الوقت الحالي',
                  style: TextStyle(color: Colors.white, fontSize: 12)),
              style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF0284C7)),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Text(
          '🟢 القاعات الشاغرة (${freeRooms.length}): ${freeRooms.join(' ، ')}',
          style: const TextStyle(
              color: Color(0xFF34D399),
              fontWeight: FontWeight.bold,
              fontSize: 13),
        ),
        const SizedBox(height: 12),
        Text(
          '🔴 القاعات المشغولة (${busyEntries.length}):',
          style: const TextStyle(
              color: Color(0xFFF87171),
              fontWeight: FontWeight.bold,
              fontSize: 13),
        ),
        const SizedBox(height: 6),
        ...busyEntries.map((e) => Card(
              color: const Color(0xFF374151),
              margin: const EdgeInsets.only(bottom: 5),
              child: ListTile(
                dense: true,
                title: Text('${e.room}  ←  ${e.className} (${e.subject})',
                    style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 12)),
                subtitle: Text('الأستاذ(ة): ${e.teacher}',
                    style: const TextStyle(
                        color: Color(0xFF38BDF8), fontSize: 11)),
              ),
            )),
      ],
    );
  }

  Widget _buildFullDayRoomsMatrixSection() {
    final dayEntries =
        _allEntries.where((e) => e.dayKey == _roomDayMatrixKey).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 210,
          child: DropdownButtonFormField<String>(
            initialValue: _roomDayMatrixKey,
            dropdownColor: const Color(0xFF111827),
            style: const TextStyle(
                color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold),
            decoration: InputDecoration(
              labelText: 'اختر اليوم',
              labelStyle:
                  const TextStyle(color: Color(0xFFFDE047), fontSize: 11),
              filled: true,
              fillColor: const Color(0xFF111827),
              border:
                  OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
            ),
            items: TimetableHelper.dayKeys
                .map((k) => DropdownMenuItem(
                    value: k, child: Text(TimetableHelper.dayLabelsAr[k]!)))
                .toList(),
            onChanged: (v) {
              if (v != null) setState(() => _roomDayMatrixKey = v);
            },
          ),
        ),
        const SizedBox(height: 10),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 80,
                    height: 34,
                    alignment: Alignment.center,
                    color: const Color(0xFF312E81),
                    child: const Text('القاعة',
                        style: TextStyle(
                            color: Color(0xFFFDE047),
                            fontWeight: FontWeight.bold,
                            fontSize: 12)),
                  ),
                  ...TimetableHelper.hourRanges.map((hr) => Container(
                        width: 95,
                        height: 34,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: const Color(0xFF4338CA),
                          border: Border.all(color: Colors.white24, width: 0.5),
                        ),
                        child: Text(hr,
                            style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                                fontSize: 10.5)),
                      )),
                ],
              ),
              ..._allRooms.map((roomName) {
                return Row(
                  children: [
                    Container(
                      width: 80,
                      height: 44,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: const Color(0xFF111827),
                        border: Border.all(color: Colors.white24, width: 0.5),
                      ),
                      child: Text(roomName,
                          style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                              fontSize: 12)),
                    ),
                    ...List.generate(8, (slotIdx) {
                      TimetableSlotEntry? occ;
                      for (final e in dayEntries) {
                        if (e.room == roomName && e.slotIndex == slotIdx) {
                          occ = e;
                          break;
                        }
                      }
                      if (occ == null) {
                        return Container(
                          width: 95,
                          height: 44,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color:
                                const Color(0xFF065F46).withValues(alpha: 0.65),
                            border:
                                Border.all(color: Colors.white12, width: 0.5),
                          ),
                          child: const Text('شاغرة',
                              style: TextStyle(
                                  color: Color(0xFF6EE7B7),
                                  fontWeight: FontWeight.bold,
                                  fontSize: 11)),
                        );
                      }
                      return Container(
                        width: 95,
                        height: 44,
                        padding: const EdgeInsets.all(2),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color:
                              const Color(0xFF7F1D1D).withValues(alpha: 0.75),
                          border: Border.all(color: Colors.white12, width: 0.5),
                        ),
                        child: Text(
                          '${occ.className}\n${occ.teacher}',
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              color: Colors.white, fontSize: 9.5),
                        ),
                      );
                    }),
                  ],
                );
              }),
            ],
          ),
        ),
      ],
    );
  }

  // ==================== 4. الرادار الآن ====================
  Widget _buildRadarNowSection() {
    final activeEntries = _allEntries
        .where((e) => e.dayKey == _radarDayKey && e.slotIndex == _radarSlotIdx)
        .toList()
      ..sort((a, b) => a.room.compareTo(b.room));

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF1F2937),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 170,
                child: DropdownButtonFormField<String>(
                  initialValue: _radarDayKey,
                  dropdownColor: const Color(0xFF111827),
                  style: const TextStyle(color: Colors.white, fontSize: 12),
                  decoration: InputDecoration(
                    labelText: 'اليوم',
                    labelStyle:
                        const TextStyle(color: Color(0xFFFDE047), fontSize: 11),
                    filled: true,
                    fillColor: const Color(0xFF111827),
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8)),
                  ),
                  items: TimetableHelper.dayKeys
                      .map((k) => DropdownMenuItem(
                          value: k,
                          child: Text(TimetableHelper.dayLabelsAr[k]!)))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setState(() => _radarDayKey = v);
                  },
                ),
              ),
              SizedBox(
                width: 195,
                child: DropdownButtonFormField<int>(
                  initialValue: _radarSlotIdx,
                  dropdownColor: const Color(0xFF111827),
                  style: const TextStyle(color: Colors.white, fontSize: 12),
                  decoration: InputDecoration(
                    labelText: 'الحصة الزمنية',
                    labelStyle:
                        const TextStyle(color: Color(0xFFFDE047), fontSize: 11),
                    filled: true,
                    fillColor: const Color(0xFF111827),
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8)),
                  ),
                  items: List.generate(
                    8,
                    (i) => DropdownMenuItem(
                      value: i,
                      child: Text(
                          '${TimetableHelper.hourRanges[i]} (${i < 4 ? 'صباحاً' : 'مساءً'})'),
                    ),
                  ),
                  onChanged: (v) {
                    if (v != null) setState(() => _radarSlotIdx = v);
                  },
                ),
              ),
              ElevatedButton.icon(
                onPressed: () => setState(_initCurrentDayAndSlot),
                icon: const Icon(Icons.my_location,
                    size: 15, color: Colors.white),
                label: const Text('الآن',
                    style: TextStyle(color: Colors.white, fontSize: 12)),
                style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF15803D)),
              ),
              Text(
                '📡 الحصص الجارية حالياً: ${activeEntries.length}',
                style: const TextStyle(
                    color: Color(0xFF34D399),
                    fontWeight: FontWeight.bold,
                    fontSize: 13),
              ),
            ],
          ),
          const Divider(color: Color(0xFF374151), height: 18),
          Expanded(
            child: activeEntries.isEmpty
                ? const Center(
                    child: Text('لا توجد حصص مبرمجة في هذه الفترة الزمنية',
                        style: TextStyle(color: Colors.grey)))
                : ListView.builder(
                    itemCount: activeEntries.length,
                    itemBuilder: (_, i) {
                      final e = activeEntries[i];
                      final phones = _getTeacherPhoneOptions(e.teacher);
                      return Card(
                        color: const Color(0xFF374151),
                        margin: const EdgeInsets.only(bottom: 6),
                        child: ListTile(
                          dense: true,
                          leading: CircleAvatar(
                            backgroundColor: const Color(0xFF1E40AF),
                            child: Text(e.room,
                                style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 10,
                                    fontWeight: FontWeight.bold)),
                          ),
                          title: Text(
                              '${e.teacher}  —  ${e.className} (${e.subject})',
                              style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 12)),
                          subtitle: phones.isNotEmpty
                              ? Wrap(
                                  spacing: 4,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    const Text('📱 ',
                                        style: TextStyle(
                                            color: Color(0xFF38BDF8),
                                            fontSize: 11)),
                                    SmartPhoneText(
                                      phone: phones.first.phone,
                                      copyLabel: 'هاتف ${e.teacher}',
                                      style: const TextStyle(
                                        color: Color(0xFF38BDF8),
                                        fontSize: 11,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    Text('|  القاعة: ${e.room}',
                                        style: const TextStyle(
                                            color: Color(0xFF38BDF8),
                                            fontSize: 11)),
                                  ],
                                )
                              : Text(
                                  'القاعة: ${e.room}',
                                  style: const TextStyle(
                                      color: Color(0xFF38BDF8), fontSize: 11),
                                ),
                          trailing: phones.isEmpty
                              ? null
                              : IconButton(
                                  icon: const Icon(Icons.chat,
                                      color: Color(0xFF25D366), size: 20),
                                  onPressed: () => _launchWhatsApp(
                                      phones.first.phone,
                                      'السلام عليكم أستاذ(ة) ${e.teacher}، تذكير بحصتكم الجارية الآن مع قسم ${e.className} بالقاعة ${e.room}.'),
                                ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  // ==================== 5. المواعيد والامتحانات والعطل ====================
  Widget _buildAgendaAndExamsSection() {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    // تجميع المحطات القادمة للعد التنازلي (العطل + الامتحانات الإشهادية)
    final List<dynamic> countdownTargets = [
      ...SchoolAgendaService.officialHolidays2026_2027.map((h) => {
            'id': h['id'],
            'label': '🏖️ ${h['title']} (${h['start']})',
            'title': h['title'],
            'start': h['start'],
            'end': h['end'],
            'category': 'لائحة العطل المدرسية',
          }),
      ...SchoolAgendaService.officialMilestones2026_2027.map((m) => {
            'id': m['id'],
            'label': '🎓 ${m['title']} (${m['start']})',
            'title': m['title'],
            'start': m['start'],
            'end': m['end'],
            'category': m['cycleLabel'],
          }),
    ]..sort((a, b) => a['start'].toString().compareTo(b['start'].toString()));

    final upcomingTargets = countdownTargets.where((item) {
      final endDt = DateTime.tryParse(item['end'].toString());
      return endDt != null && !endDt.isBefore(today);
    }).toList();

    final activeList =
        upcomingTargets.isNotEmpty ? upcomingTargets : countdownTargets;
    Map<String, dynamic> selectedTarget = activeList.first;
    if (_selectedMilestoneId != null) {
      selectedTarget = activeList.firstWhere(
        (e) => e['id'] == _selectedMilestoneId,
        orElse: () => activeList.first,
      );
    }

    final targetStart =
        DateTime.tryParse(selectedTarget['start'].toString()) ?? now;
    Duration diff = targetStart.difference(now);
    if (diff.isNegative) diff = Duration.zero;
    final int remDays = diff.inDays;
    final int remHours = diff.inHours % 24;
    final int remMinutes = diff.inMinutes % 60;
    final int remSeconds = diff.inSeconds % 60;

    // فروض هذا الأسبوع
    final thisWeekExams = _customExamWeeks.where((row) {
      final s = DateTime.tryParse((row['start'] ?? '').toString());
      final e = DateTime.tryParse((row['end'] ?? '').toString());
      if (s == null || e == null) return false;
      return !today.isBefore(s.subtract(const Duration(days: 2))) &&
          !today.isAfter(e.add(const Duration(days: 1)));
    }).toList();

    final String q = _agendaSearchQuery.trim().toLowerCase();

    final filteredLocalExams = _customExamWeeks.where((row) {
      if (_agendaFilter == 'this_week') return thisWeekExams.contains(row);
      if (_agendaFilter != 'all' && _agendaFilter != 'local_exams')
        return false;
      if (q.isEmpty) return true;
      return row.values.any((v) => v.toString().toLowerCase().contains(q));
    }).toList();

    final filteredMilestones =
        SchoolAgendaService.officialMilestones2026_2027.where((m) {
      if (_agendaFilter == 'holidays' ||
          _agendaFilter == 'local_exams' ||
          _agendaFilter == 'this_week') {
        return false;
      }
      if (_agendaFilter != 'all' && m['cycle'] != _agendaFilter) return false;
      if (q.isEmpty) return true;
      return m.values.any((v) => v.toString().toLowerCase().contains(q));
    }).toList();

    final filteredHolidays =
        SchoolAgendaService.officialHolidays2026_2027.where((h) {
      if (_agendaFilter != 'all' && _agendaFilter != 'holidays') return false;
      if (q.isEmpty) return true;
      return h.values.any((v) => v.toString().toLowerCase().contains(q));
    }).toList();

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF1F2937),
        borderRadius: BorderRadius.circular(12),
      ),
      child: ListView(
        children: [
          // 1. بطاقة العد التنازلي الحية للمحطة القادمة
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF1E3A8A), Color(0xFF312E81)],
                begin: Alignment.topRight,
                end: Alignment.bottomLeft,
              ),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFF60A5FA), width: 1),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Row(
                  children: [
                    Icon(Icons.timer, color: Color(0xFFFDE047), size: 18),
                    SizedBox(width: 6),
                    Text(
                      'العد التنازلي للمحطة القادمة (مقرر 077-26):',
                      style: TextStyle(
                          color: Color(0xFFFDE047),
                          fontWeight: FontWeight.bold,
                          fontSize: 13),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  initialValue: selectedTarget['id'].toString(),
                  isExpanded: true,
                  dropdownColor: const Color(0xFF111827),
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.bold),
                  decoration: InputDecoration(
                    filled: true,
                    fillColor: const Color(0xFF111827),
                    isDense: true,
                    contentPadding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8)),
                  ),
                  items: activeList
                      .map((item) => DropdownMenuItem<String>(
                            value: item['id'].toString(),
                            child: Text(item['label'].toString(),
                                overflow: TextOverflow.ellipsis),
                          ))
                      .toList(),
                  onChanged: (val) =>
                      setState(() => _selectedMilestoneId = val),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    _buildCountdownBox(
                        '$remDays', 'يوم', const Color(0xFF0D9488)),
                    const SizedBox(width: 6),
                    _buildCountdownBox(remHours.toString().padLeft(2, '0'),
                        'ساعة', const Color(0xFF0284C7)),
                    const SizedBox(width: 6),
                    _buildCountdownBox(remMinutes.toString().padLeft(2, '0'),
                        'دقيقة', const Color(0xFF4F46E5)),
                    const SizedBox(width: 6),
                    _buildCountdownBox(remSeconds.toString().padLeft(2, '0'),
                        'ثانية', const Color(0xFF7C3AED)),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  '${selectedTarget['category']} • من ${selectedTarget['start']} إلى ${selectedTarget['end']}',
                  textAlign: TextAlign.center,
                  style:
                      const TextStyle(color: Color(0xFFBAE6FD), fontSize: 11.5),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),

          // 2. شريط البحث وأزرار الفلترة الذكية
          TextField(
            onChanged: (v) => setState(() => _agendaSearchQuery = v),
            style: const TextStyle(color: Colors.white, fontSize: 12.5),
            decoration: InputDecoration(
              hintText:
                  '🔍 ابحث عن عطلة، امتحان، قسم، مادة (PC, FR, MTH...) أو تاريخ...',
              hintStyle: const TextStyle(color: Colors.white54, fontSize: 11.5),
              prefixIcon:
                  const Icon(Icons.search, color: Color(0xFF38BDF8), size: 19),
              filled: true,
              fillColor: const Color(0xFF111827),
              isDense: true,
              border:
                  OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _buildAgendaFilterChip('all', 'الكل'),
              _buildAgendaFilterChip(
                  'this_week', '🔥 فروض هذا الأسبوع (${thisWeekExams.length})'),
              _buildAgendaFilterChip('local_exams',
                  '📝 جدولة فروض المؤسسة (${_customExamWeeks.length})'),
              _buildAgendaFilterChip('holidays', '🏖️ لائحة العطل (15)'),
              _buildAgendaFilterChip('2bac', 'الثانية باك'),
              _buildAgendaFilterChip('1bac', 'الأولى باك'),
              _buildAgendaFilterChip('tc', 'الجذع المشترك'),
              _buildAgendaFilterChip('college', 'الثالثة إعدادي'),
              _buildAgendaFilterChip('primaire', 'السادس ابتدائي'),
            ],
          ),
          const SizedBox(height: 10),

          // 3. أزرار إدارة جدولة فروض المؤسسة والاستيراد والطباعة PDF
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ElevatedButton.icon(
                onPressed: _showAddOrEditExamWeekDialog,
                icon:
                    const Icon(Icons.add_circle, size: 16, color: Colors.white),
                label: const Text('إضافة أسبوع فروض',
                    style: TextStyle(
                        color: Colors.white,
                        fontSize: 11.5,
                        fontWeight: FontWeight.bold)),
                style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF15803D)),
              ),
              ElevatedButton.icon(
                onPressed: _importExamsFromCsvOrPasteDialog,
                icon: const Icon(Icons.upload_file,
                    size: 16, color: Colors.white),
                label: const Text('استيراد جدولة الفروض (CSV/لصق)',
                    style: TextStyle(
                        color: Colors.white,
                        fontSize: 11.5,
                        fontWeight: FontWeight.bold)),
                style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFD97706)),
              ),
              ElevatedButton.icon(
                onPressed: _exportAgendaPdf,
                icon: const Icon(Icons.picture_as_pdf,
                    size: 16, color: Colors.white),
                label: const Text('طباعة / تصدير PDF رسمي',
                    style: TextStyle(
                        color: Colors.white,
                        fontSize: 11.5,
                        fontWeight: FontWeight.bold)),
                style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF7C3AED)),
              ),
            ],
          ),
          const Divider(color: Color(0xFF374151), height: 20),

          // 4. قسم جدولة فروض المراقبة المستمرة الخاصة بالمؤسسة
          if (_agendaFilter == 'all' ||
              _agendaFilter == 'this_week' ||
              _agendaFilter == 'local_exams') ...[
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  _agendaFilter == 'this_week'
                      ? '🔥 فروض المراقبة المستمرة المبرمجة هذا الأسبوع:'
                      : '📝 جدولة فروض المراقبة المستمرة بالمؤسسة (${filteredLocalExams.length}):',
                  style: const TextStyle(
                      color: Color(0xFFFDE047),
                      fontWeight: FontWeight.bold,
                      fontSize: 13.5),
                ),
              ],
            ),
            const SizedBox(height: 6),
            if (filteredLocalExams.isEmpty)
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                    color: const Color(0xFF111827),
                    borderRadius: BorderRadius.circular(8)),
                child: const Text(
                  'لا توجد فروض مبرمجة في هذا النطاق. اضغط على «إضافة أسبوع فروض» أو «استيراد جدولة الفروض» لإضافتها ومزامنتها تلقائياً مع الغياب والأولياء والأساتذة.',
                  style: TextStyle(color: Colors.white70, fontSize: 11.5),
                ),
              )
            else
              ...filteredLocalExams.asMap().entries.map((entry) {
                final idx = entry.key;
                final row = entry.value;
                final List<String> subjects =
                    List<String>.from(row['subjects'] ?? []);
                return Card(
                  color: const Color(0xFF374151),
                  margin: const EdgeInsets.only(bottom: 6),
                  child: ListTile(
                    dense: true,
                    leading: const CircleAvatar(
                      backgroundColor: Color(0xFFD97706),
                      child:
                          Icon(Icons.assignment, color: Colors.white, size: 18),
                    ),
                    title: Text(
                      '${row['level_or_class']}  |  ${row['semester'] ?? 'الأسدوس 1'}',
                      style: const TextStyle(
                          color: Color(0xFFFDE047),
                          fontWeight: FontWeight.bold,
                          fontSize: 12.5),
                    ),
                    subtitle: Text(
                      '📅 من ${row['start']} إلى ${row['end']}\n📚 المواد: ${subjects.join('  •  ')}',
                      style: const TextStyle(
                          color: Colors.white, fontSize: 11.5, height: 1.35),
                    ),
                    trailing: IconButton(
                      icon: const Icon(Icons.delete_outline,
                          color: Color(0xFFF87171), size: 20),
                      onPressed: () async {
                        setState(() => _customExamWeeks.removeAt(idx));
                        await SchoolAgendaService.saveCustomExams(
                            _customExamWeeks);
                      },
                    ),
                  ),
                );
              }),
            const SizedBox(height: 12),
          ],

          // 5. قسم الامتحانات الإشهادية ومحطات المراقبة المستمرة (مقرر 077-26)
          if (filteredMilestones.isNotEmpty) ...[
            const Text(
              '🎓 الامتحانات الإشهادية وآخر الفروض ومجالس الأقسام (2026/2027):',
              style: TextStyle(
                  color: Color(0xFF38BDF8),
                  fontWeight: FontWeight.bold,
                  fontSize: 13.5),
            ),
            const SizedBox(height: 6),
            ...filteredMilestones.map((m) {
              final startDt = DateTime.tryParse(m['start'].toString());
              final int? daysLeft = startDt?.difference(today).inDays;
              final String badge = daysLeft == null
                  ? ''
                  : (daysLeft < 0
                      ? 'انتهى'
                      : (daysLeft == 0 ? 'اليوم' : 'بعد $daysLeft يوم'));
              return Card(
                color: const Color(0xFF111827),
                margin: const EdgeInsets.only(bottom: 6),
                child: ListTile(
                  dense: true,
                  title: Text(
                    '${m['title']} (${m['cycleLabel']})',
                    style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 12),
                  ),
                  subtitle: Text(
                    '📅 من ${m['start']} إلى ${m['end']} • ${m['notes']}',
                    style:
                        const TextStyle(color: Color(0xFF93C5FD), fontSize: 11),
                  ),
                  trailing: badge.isEmpty
                      ? null
                      : Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: daysLeft! < 0
                                ? Colors.white12
                                : const Color(0xFF15803D),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(badge,
                              style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold)),
                        ),
                ),
              );
            }),
            const SizedBox(height: 12),
          ],

          // 6. قسم لائحة العطل المدرسية (الملحق 1)
          if (filteredHolidays.isNotEmpty) ...[
            const Text(
              '🏖️ لائحة العطل المدرسية الرسمية 2026/2027 (مقرر 077-26):',
              style: TextStyle(
                  color: Color(0xFF34D399),
                  fontWeight: FontWeight.bold,
                  fontSize: 13.5),
            ),
            const SizedBox(height: 6),
            ...filteredHolidays.map((h) {
              final startDt = DateTime.tryParse(h['start'].toString());
              final int? daysLeft = startDt?.difference(today).inDays;
              return Card(
                color: const Color(0xFF111827),
                margin: const EdgeInsets.only(bottom: 5),
                child: ListTile(
                  dense: true,
                  leading: CircleAvatar(
                    radius: 15,
                    backgroundColor: const Color(0xFF065F46),
                    child: Text('${h['days']}ي',
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.bold)),
                  ),
                  title: Text(h['title'].toString(),
                      style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 12)),
                  subtitle: Text(
                      'من ${h['start']} إلى ${h['end']} (${h['type']})',
                      style: const TextStyle(
                          color: Color(0xFF6EE7B7), fontSize: 11)),
                  trailing: (daysLeft != null && daysLeft >= 0)
                      ? Text('⏳ بعد $daysLeft يوم',
                          style: const TextStyle(
                              color: Color(0xFFFDE047),
                              fontSize: 10.5,
                              fontWeight: FontWeight.bold))
                      : null,
                ),
              );
            }),
          ],
        ],
      ),
    );
  }

  Widget _buildCountdownBox(String value, String unit, Color bg) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          children: [
            Text(value,
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.bold)),
            Text(unit,
                style: const TextStyle(color: Colors.white70, fontSize: 10.5)),
          ],
        ),
      ),
    );
  }

  Widget _buildAgendaFilterChip(String key, String label) {
    final bool selected = _agendaFilter == key;
    return ChoiceChip(
      label: Text(label,
          style: TextStyle(
              color: selected ? Colors.black : Colors.white,
              fontSize: 11,
              fontWeight: FontWeight.bold)),
      selected: selected,
      selectedColor: const Color(0xFFFDE047),
      backgroundColor: const Color(0xFF111827),
      onSelected: (_) => setState(() => _agendaFilter = key),
    );
  }

  Future<void> _showAddOrEditExamWeekDialog() async {
    String semester = 'الأسدوس 1';
    final levelCtrl = TextEditingController(
        text: _allClasses.isNotEmpty
            ? _allClasses.first
            : 'الجذع المشترك علوم - خيار فرنسية');
    final startCtrl = TextEditingController(
        text: DateFormat('yyyy-MM-dd').format(DateTime.now()));
    final endCtrl = TextEditingController(
        text: DateFormat('yyyy-MM-dd')
            .format(DateTime.now().add(const Duration(days: 5))));
    final subjectsCtrl = TextEditingController(text: 'FR, PC, MTH, SVT');

    await showDialog(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: const Color(0xFF1F2937),
          title: const Text('➕ برمجة أسبوع فروض المراقبة المستمرة',
              style: TextStyle(
                  color: Color(0xFFFDE047),
                  fontSize: 14,
                  fontWeight: FontWeight.bold)),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: semester,
                  dropdownColor: const Color(0xFF111827),
                  style: const TextStyle(color: Colors.white, fontSize: 12),
                  decoration: const InputDecoration(
                      labelText: 'الأسدوس',
                      filled: true,
                      fillColor: Color(0xFF111827),
                      border: OutlineInputBorder(),
                      isDense: true),
                  items: const [
                    DropdownMenuItem(
                        value: 'الأسدوس 1', child: Text('الأسدوس الأول')),
                    DropdownMenuItem(
                        value: 'الأسدوس 2', child: Text('الأسدوس الثاني')),
                  ],
                  onChanged: (v) => semester = v ?? 'الأسدوس 1',
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: levelCtrl,
                  style: const TextStyle(color: Colors.white, fontSize: 12),
                  decoration: const InputDecoration(
                      labelText: 'المستوى أو القسم (مثال: 1SMF أو TCSF-1)',
                      filled: true,
                      fillColor: Color(0xFF111827),
                      border: OutlineInputBorder(),
                      isDense: true),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: startCtrl,
                        style:
                            const TextStyle(color: Colors.white, fontSize: 12),
                        decoration: const InputDecoration(
                            labelText: 'من تاريخ (YYYY-MM-DD)',
                            filled: true,
                            fillColor: Color(0xFF111827),
                            border: OutlineInputBorder(),
                            isDense: true),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: endCtrl,
                        style:
                            const TextStyle(color: Colors.white, fontSize: 12),
                        decoration: const InputDecoration(
                            labelText: 'إلى تاريخ (YYYY-MM-DD)',
                            filled: true,
                            fillColor: Color(0xFF111827),
                            border: OutlineInputBorder(),
                            isDense: true),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: subjectsCtrl,
                  style: const TextStyle(color: Colors.white, fontSize: 12),
                  decoration: const InputDecoration(
                      labelText: 'المواد (افصل بينها بفاصلة: FR, PC, MTH...)',
                      filled: true,
                      fillColor: Color(0xFF111827),
                      border: OutlineInputBorder(),
                      isDense: true),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child:
                    const Text('إلغاء', style: TextStyle(color: Colors.grey))),
            ElevatedButton(
              onPressed: () async {
                final subs = subjectsCtrl.text
                    .split(RegExp(r'[,،/|]+'))
                    .map((e) => e.trim())
                    .where((e) => e.isNotEmpty && e != '***')
                    .toList();
                if (levelCtrl.text.trim().isEmpty || subs.isEmpty) return;
                setState(() {
                  _customExamWeeks.add({
                    'semester': semester,
                    'level_or_class': levelCtrl.text.trim(),
                    'start': startCtrl.text.trim(),
                    'end': endCtrl.text.trim(),
                    'subjects': subs,
                  });
                });
                await SchoolAgendaService.saveCustomExams(_customExamWeeks);
                if (ctx.mounted) Navigator.pop(ctx);
              },
              style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF15803D)),
              child: const Text('حفظ ومزامنة',
                  style: TextStyle(
                      color: Colors.white, fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _importExamsFromCsvOrPasteDialog() async {
    final pasteCtrl = TextEditingController();
    String semester = 'الأسدوس 1';

    void parseAndSaveLines(String rawText) async {
      final lines = rawText
          .split(RegExp(r'\r\n|\n|\r'))
          .where((l) => l.trim().isNotEmpty)
          .toList();
      int added = 0;
      for (final line in lines) {
        final parts =
            line.split(RegExp(r'[;\t,،]+')).map((e) => e.trim()).toList();
        if (parts.length >= 4 &&
            RegExp(r'\d{4}-\d{2}-\d{2}').hasMatch(parts[1])) {
          final subs = parts
              .sublist(3)
              .where((s) => s.isNotEmpty && s != '***')
              .toList();
          if (subs.isNotEmpty) {
            _customExamWeeks.add({
              'semester': semester,
              'level_or_class': parts[0],
              'start': parts[1],
              'end': parts[2],
              'subjects': subs,
            });
            added++;
          }
        }
      }
      if (added > 0) {
        await SchoolAgendaService.saveCustomExams(_customExamWeeks);
        if (mounted) {
          setState(() {});
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
                content: Text('✅ تم استيراد ومزامنة $added أسبوع فروض بنجاح!'),
                backgroundColor: Colors.green),
          );
        }
      }
    }

    await showDialog(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: const Color(0xFF1F2937),
          title: const Text('📥 استيراد جدولة الفروض الأسبوعية',
              style: TextStyle(
                  color: Color(0xFFFDE047),
                  fontSize: 14,
                  fontWeight: FontWeight.bold)),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'الصيغة المطلوبة لكل سطر:\nالقسم أو المستوى ; من_تاريخ ; إلى_تاريخ ; المادة1 ; المادة2 ; المادة3\nمثال: 1SMF ; 2026-11-02 ; 2026-11-07 ; MTH ; EPS',
                  style: TextStyle(
                      color: Color(0xFF93C5FD), fontSize: 11, height: 1.4),
                ),
                const SizedBox(height: 8),
                ElevatedButton.icon(
                  onPressed: () async {
                    final XFile? file = await openFile(acceptedTypeGroups: [
                      const XTypeGroup(
                          label: 'CSV / TXT', extensions: ['csv', 'txt'])
                    ]);
                    if (file == null) return;
                    final bytes = await file.readAsBytes();
                    String content;
                    try {
                      content = utf8.decode(bytes, allowMalformed: true);
                    } catch (_) {
                      content = latin1.decode(bytes);
                    }
                    parseAndSaveLines(content);
                    if (ctx.mounted) Navigator.pop(ctx);
                  },
                  icon: const Icon(Icons.folder_open,
                      color: Colors.white, size: 16),
                  label: const Text('اختيار ملف CSV / TXT',
                      style: TextStyle(color: Colors.white, fontSize: 12)),
                  style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF0284C7)),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: pasteCtrl,
                  maxLines: 5,
                  style: const TextStyle(color: Colors.white, fontSize: 11.5),
                  decoration: const InputDecoration(
                    hintText: 'أو الصق الجدول هنا مباشرة...',
                    hintStyle: TextStyle(color: Colors.white38, fontSize: 11),
                    filled: true,
                    fillColor: Color(0xFF111827),
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child:
                    const Text('إغلاق', style: TextStyle(color: Colors.grey))),
            ElevatedButton(
              onPressed: () {
                parseAndSaveLines(pasteCtrl.text);
                Navigator.pop(ctx);
              },
              style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF15803D)),
              child: const Text('استيراد النص',
                  style: TextStyle(
                      color: Colors.white, fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _exportAgendaPdf() async {
    final fonts =
        await TimetableFontService.getPdfFonts() as Map<String, pw.Font>;
    final pdf = pw.Document(
      theme:
          pw.ThemeData.withFont(base: fonts['regular']!, bold: fonts['bold']!),
    );

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(20),
        build: (ctx) => [
          pw.Directionality(
            textDirection: pw.TextDirection.rtl,
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.stretch,
              children: [
                pw.Text(_headerData.schoolName,
                    textAlign: pw.TextAlign.center,
                    style: pw.TextStyle(
                        fontSize: 14, fontWeight: pw.FontWeight.bold)),
                pw.SizedBox(height: 4),
                pw.Text(
                    'جدولة فروض المراقبة المستمرة والامتحانات والعطل — 2026/2027',
                    textAlign: pw.TextAlign.center,
                    style: pw.TextStyle(
                        fontSize: 12, fontWeight: pw.FontWeight.bold)),
                pw.Divider(),
                if (_customExamWeeks.isNotEmpty) ...[
                  pw.Text('1. جدولة فروض المراقبة المستمرة بالمؤسسة:',
                      style: pw.TextStyle(
                          fontSize: 11, fontWeight: pw.FontWeight.bold)),
                  pw.SizedBox(height: 4),
                  pw.Table(
                    border: pw.TableBorder.all(width: 0.7),
                    children: [
                      pw.TableRow(
                        decoration: pw.BoxDecoration(
                            color: PdfColor.fromHex('#E5E7EB')),
                        children: ['المواد', 'إلى', 'من', 'المستوى / القسم']
                            .map((h) => pw.Padding(
                                padding: const pw.EdgeInsets.all(4),
                                child: pw.Text(h,
                                    textAlign: pw.TextAlign.center,
                                    style: pw.TextStyle(
                                        fontSize: 9.5,
                                        fontWeight: pw.FontWeight.bold))))
                            .toList(),
                      ),
                      ..._customExamWeeks.map((r) => pw.TableRow(
                            children: [
                              (r['subjects'] as List).join(' - '),
                              r['end'].toString(),
                              r['start'].toString(),
                              r['level_or_class'].toString(),
                            ]
                                .map((c) => pw.Padding(
                                    padding: const pw.EdgeInsets.all(4),
                                    child: pw.Text(c,
                                        textAlign: pw.TextAlign.center,
                                        style:
                                            const pw.TextStyle(fontSize: 9))))
                                .toList(),
                          )),
                    ],
                  ),
                  pw.SizedBox(height: 12),
                ],
                pw.Text('2. لائحة العطل المدرسية (المقرر الوزاري 077-26):',
                    style: pw.TextStyle(
                        fontSize: 11, fontWeight: pw.FontWeight.bold)),
                pw.SizedBox(height: 4),
                pw.Table(
                  border: pw.TableBorder.all(width: 0.7),
                  children: [
                    pw.TableRow(
                      decoration:
                          pw.BoxDecoration(color: PdfColor.fromHex('#E5E7EB')),
                      children: ['الأيام', 'إلى', 'من', 'العطلة المدرسية']
                          .map((h) => pw.Padding(
                              padding: const pw.EdgeInsets.all(4),
                              child: pw.Text(h,
                                  textAlign: pw.TextAlign.center,
                                  style: pw.TextStyle(
                                      fontSize: 9.5,
                                      fontWeight: pw.FontWeight.bold))))
                          .toList(),
                    ),
                    ...SchoolAgendaService.officialHolidays2026_2027
                        .map((h) => pw.TableRow(
                              children: [
                                '${h['days']}',
                                h['end'].toString(),
                                h['start'].toString(),
                                h['title'].toString(),
                              ]
                                  .map((c) => pw.Padding(
                                      padding: const pw.EdgeInsets.all(4),
                                      child: pw.Text(c,
                                          textAlign: pw.TextAlign.center,
                                          style:
                                              const pw.TextStyle(fontSize: 9))))
                                  .toList(),
                            )),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );

    final bytes = await pdf.save();
    if (mounted) {
      await TimetablePdfService.exportAndOpenOrShare(
        context: context,
        pdfBytes: bytes,
        fileName: 'اجندة_الفروض_والامتحانات_والعطل_2026_2027.pdf',
        openPrintDialog: true,
      );
    }
  }

  Widget _buildClassTeachersScheduleSection() {
    final activeClass = _allClasses.contains(_classTeachersSelectedClass)
        ? _classTeachersSelectedClass
        : (_allClasses.isNotEmpty ? _allClasses.first : '');
    final classTeachers = _allEntries
        .where((e) => e.className == activeClass && e.teacher.isNotEmpty)
        .map((e) => e.teacher)
        .toSet()
        .toList()
      ..sort();

    final isAllWeek = _classTeachersDayKey == 'ALL_WEEK';
    final dayLabel = isAllWeek
        ? 'الأسبوع كامل'
        : (TimetableHelper.dayLabelsAr[_classTeachersDayKey] ?? '');
    String shortHr(int i) =>
        '${TimetableHelper.hourRanges[i].split('-')[0].split(':')[0]}-${TimetableHelper.hourRanges[i].split('-')[1].split(':')[0]}';

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
          color: const Color(0xFF1F2937),
          borderRadius: BorderRadius.circular(12)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 205,
                child: DropdownButtonFormField<String>(
                  key: ValueKey('ct_cls_$activeClass'),
                  initialValue: activeClass.isEmpty ? null : activeClass,
                  isExpanded: true,
                  dropdownColor: const Color(0xFF111827),
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 13,
                      fontWeight: FontWeight.bold),
                  decoration: InputDecoration(
                    labelText: 'القسم (مثال: TCSF-1)',
                    labelStyle:
                        const TextStyle(color: Color(0xFFFDE047), fontSize: 11),
                    filled: true,
                    fillColor: const Color(0xFF111827),
                    isDense: true,
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8)),
                  ),
                  items: _allClasses
                      .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                      .toList(),
                  onChanged: (v) {
                    if (v != null)
                      setState(() => _classTeachersSelectedClass = v);
                  },
                ),
              ),
              ElevatedButton.icon(
                onPressed: () => setState(() {
                  _initCurrentDayAndSlot();
                  _classTeachersDayKey = _spotDayKey;
                }),
                icon: const Icon(Icons.my_location,
                    size: 15, color: Colors.white),
                label: Text(
                    'الآن (${TimetableHelper.dayLabelsAr[_spotDayKey]} ${shortHr(_spotSlotIdx)})',
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11.5,
                        fontWeight: FontWeight.bold)),
                style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF0284C7)),
              ),
              ElevatedButton.icon(
                onPressed: classTeachers.isEmpty
                    ? null
                    : () async {
                        final fonts = await TimetableFontService.getPdfFonts()
                            as Map<String, pw.Font>;
                        final pdf = pw.Document(
                            theme: pw.ThemeData.withFont(
                                base: fonts['regular']!, bold: fonts['bold']!));
                        final printDay =
                            isAllWeek ? _spotDayKey : _classTeachersDayKey;
                        final printDayName =
                            TimetableHelper.dayLabelsAr[printDay] ?? '';
                        pdf.addPage(pw.Page(
                          pageFormat: PdfPageFormat.a4.landscape,
                          margin: const pw.EdgeInsets.all(14),
                          build: (_) => pw.Directionality(
                            textDirection: pw.TextDirection.rtl,
                            child: pw.Column(
                              crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                              children: [
                                pw.Text(
                                    '${_headerData.schoolName} — أساتذة القسم: $activeClass ($printDayName)',
                                    textAlign: pw.TextAlign.center,
                                    style: pw.TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: pw.FontWeight.bold)),
                                pw.SizedBox(height: 8),
                                pw.Table(
                                  border: pw.TableBorder.all(width: 0.7),
                                  children: [
                                    pw.TableRow(
                                      decoration: pw.BoxDecoration(
                                          color: PdfColor.fromHex('#E5E7EB')),
                                      children: [
                                        ...List.generate(
                                            8,
                                            (rev) => pw.Padding(
                                                padding:
                                                    const pw.EdgeInsets.all(3),
                                                child: pw.Text(
                                                    TimetableHelper
                                                        .hourRanges[7 - rev],
                                                    textAlign:
                                                        pw.TextAlign.center,
                                                    style: pw.TextStyle(
                                                        fontSize: 8,
                                                        fontWeight: pw
                                                            .FontWeight
                                                            .bold)))),
                                        pw.Padding(
                                            padding: const pw.EdgeInsets.all(3),
                                            child: pw.Text('الأستاذ(ة)',
                                                textAlign: pw.TextAlign.center,
                                                style: pw.TextStyle(
                                                    fontSize: 9,
                                                    fontWeight:
                                                        pw.FontWeight.bold))),
                                      ],
                                    ),
                                    ...classTeachers.map((t) {
                                      final tAll = _allEntries
                                          .where((e) => e.teacher == t)
                                          .toList();
                                      final subj = _getTeacherSubjectFromFile(
                                          t,
                                          tAll
                                              .where((e) =>
                                                  e.className == activeClass)
                                              .toList());
                                      return pw.TableRow(
                                        children: [
                                          ...List.generate(8, (rev) {
                                            final slot = tAll
                                                .cast<TimetableSlotEntry?>()
                                                .firstWhere(
                                                    (e) =>
                                                        e!.dayKey == printDay &&
                                                        e.slotIndex ==
                                                            (7 - rev),
                                                    orElse: () => null);
                                            if (slot == null)
                                              return pw.Container(height: 28);
                                            return pw.Container(
                                              height: 28,
                                              color: slot.className ==
                                                      activeClass
                                                  ? PdfColor.fromHex('#DCFCE7')
                                                  : PdfColor.fromHex('#DBEAFE'),
                                              alignment: pw.Alignment.center,
                                              child: pw.Text(
                                                  '${slot.className}\n(${slot.room})',
                                                  textAlign:
                                                      pw.TextAlign.center,
                                                  style: pw.TextStyle(
                                                      fontSize: 7.5,
                                                      fontWeight:
                                                          pw.FontWeight.bold)),
                                            );
                                          }),
                                          pw.Padding(
                                              padding:
                                                  const pw.EdgeInsets.all(3),
                                              child: pw.Text('$t\n($subj)',
                                                  style: pw.TextStyle(
                                                      fontSize: 8,
                                                      fontWeight:
                                                          pw.FontWeight.bold))),
                                        ],
                                      );
                                    }),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ));
                        final bytes = await pdf.save();
                        if (mounted)
                          await TimetablePdfService.exportAndOpenOrShare(
                              context: context,
                              pdfBytes: bytes,
                              fileName:
                                  'اساتذة_القسم_${activeClass}_$printDayName.pdf',
                              openPrintDialog: true);
                      },
                icon: const Icon(Icons.picture_as_pdf,
                    size: 15, color: Colors.white),
                label: const Text('PDF',
                    style: TextStyle(
                        color: Colors.white,
                        fontSize: 11.5,
                        fontWeight: FontWeight.bold)),
                style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF7C3AED)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                ...TimetableHelper.dayKeys.map((dk) {
                  final sel = _classTeachersDayKey == dk;
                  return Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: ChoiceChip(
                      label: Text(
                          dk == _spotDayKey
                              ? '${TimetableHelper.dayLabelsAr[dk]} (اليوم)'
                              : TimetableHelper.dayLabelsAr[dk]!,
                          style: TextStyle(
                              color: sel ? Colors.black : Colors.white,
                              fontWeight: FontWeight.bold,
                              fontSize: 11)),
                      selected: sel,
                      selectedColor: const Color(0xFFFDE047),
                      backgroundColor: const Color(0xFF111827),
                      onSelected: (_) =>
                          setState(() => _classTeachersDayKey = dk),
                    ),
                  );
                }),
                ChoiceChip(
                  label: Text('📅 الأسبوع كامل (ص/م)',
                      style: TextStyle(
                          color: isAllWeek ? Colors.black : Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 11)),
                  selected: isAllWeek,
                  selectedColor: const Color(0xFF34D399),
                  backgroundColor: const Color(0xFF111827),
                  onSelected: (_) =>
                      setState(() => _classTeachersDayKey = 'ALL_WEEK'),
                ),
              ],
            ),
          ),
          const Divider(color: Color(0xFF374151), height: 14),
          Expanded(
            child: activeClass.isEmpty || classTeachers.isEmpty
                ? const Center(
                    child: Text('لا يوجد أساتذة مسجلون لهذا القسم',
                        style: TextStyle(color: Colors.grey)))
                : ListView(
                    children: [
                      Text(
                        isAllWeek
                            ? '📅 جدول حضور أساتذة ($activeClass) طوال الأسبوع:'
                            : '📍 جدول تموقع أساتذة ($activeClass) يوم $dayLabel:',
                        style: const TextStyle(
                            color: Color(0xFFFDE047),
                            fontWeight: FontWeight.bold,
                            fontSize: 12),
                      ),
                      const SizedBox(height: 6),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Container(
                                    width: 150,
                                    height: 32,
                                    alignment: Alignment.center,
                                    color: const Color(0xFF312E81),
                                    child: const Text('الأستاذ(ة)',
                                        style: TextStyle(
                                            color: Color(0xFFFDE047),
                                            fontWeight: FontWeight.bold,
                                            fontSize: 11))),
                                if (isAllWeek)
                                  ...TimetableHelper.dayKeys.map((dk) =>
                                      Container(
                                          width: 108,
                                          height: 32,
                                          alignment: Alignment.center,
                                          decoration: BoxDecoration(
                                              color: dk == _spotDayKey
                                                  ? const Color(0xFFD97706)
                                                  : const Color(0xFF4338CA),
                                              border: Border.all(
                                                  color: Colors.white24,
                                                  width: 0.5)),
                                          child: Text(
                                              TimetableHelper.dayLabelsAr[dk]!,
                                              style: const TextStyle(
                                                  color: Colors.white,
                                                  fontWeight: FontWeight.bold,
                                                  fontSize: 11))))
                                else
                                  ...List.generate(8, (i) {
                                    final isNow =
                                        (_classTeachersDayKey == _spotDayKey &&
                                            i == _spotSlotIdx);
                                    return Container(
                                        width: 86,
                                        height: 32,
                                        alignment: Alignment.center,
                                        decoration: BoxDecoration(
                                            color: isNow
                                                ? const Color(0xFFD97706)
                                                : const Color(0xFF4338CA),
                                            border: Border.all(
                                                color: isNow
                                                    ? const Color(0xFFFDE047)
                                                    : Colors.white24,
                                                width: isNow ? 1.5 : 0.5)),
                                        child: Text(
                                            '${shortHr(i)} ${i < 4 ? "☀️" : "🌙"}',
                                            style: const TextStyle(
                                                color: Colors.white,
                                                fontWeight: FontWeight.bold,
                                                fontSize: 10)));
                                  }),
                              ],
                            ),
                            ...classTeachers.map((t) {
                              final tAll = _allEntries
                                  .where((e) => e.teacher == t)
                                  .toList();
                              final subj = _getTeacherSubjectFromFile(
                                  t,
                                  tAll
                                      .where((e) => e.className == activeClass)
                                      .toList());
                              return Row(
                                children: [
                                  Container(
                                      width: 150,
                                      height: 46,
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 6),
                                      alignment: Alignment.centerRight,
                                      decoration: BoxDecoration(
                                          color: const Color(0xFF111827),
                                          border: Border.all(
                                              color: Colors.white24,
                                              width: 0.5)),
                                      child: Text('$t\n$subj',
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                              color: Colors.white,
                                              fontWeight: FontWeight.bold,
                                              fontSize: 10))),
                                  if (isAllWeek)
                                    ...TimetableHelper.dayKeys.map((dk) {
                                      final ds = tAll
                                          .where((e) => e.dayKey == dk)
                                          .toList();
                                      final hasM =
                                          ds.any((e) => e.slotIndex < 4);
                                      final hasS =
                                          ds.any((e) => e.slotIndex >= 4);
                                      final hasTarget = ds.any(
                                          (e) => e.className == activeClass);
                                      return Container(
                                          width: 108,
                                          height: 46,
                                          alignment: Alignment.center,
                                          decoration: BoxDecoration(
                                              color: ds.isEmpty
                                                  ? const Color(0xFF111827)
                                                      .withValues(alpha: 0.5)
                                                  : (hasTarget
                                                      ? const Color(0xFF065F46)
                                                      : const Color(0xFF1E3A8A)
                                                          .withValues(
                                                              alpha: 0.65)),
                                              border: Border.all(
                                                  color: Colors.white12,
                                                  width: 0.5)),
                                          child: Text(
                                              ds.isEmpty
                                                  ? '—'
                                                  : '${[
                                                      if (hasM) "☀️ ص",
                                                      if (hasS) "🌙 م"
                                                    ].join(" | ")}${hasTarget ? "\n⭐ $activeClass" : ""}',
                                              textAlign: TextAlign.center,
                                              style: const TextStyle(
                                                  color: Colors.white,
                                                  fontSize: 9.5,
                                                  fontWeight:
                                                      FontWeight.bold)));
                                    })
                                  else
                                    ...List.generate(8, (i) {
                                      final isNow = (_classTeachersDayKey ==
                                              _spotDayKey &&
                                          i == _spotSlotIdx);
                                      final slot = tAll
                                          .cast<TimetableSlotEntry?>()
                                          .firstWhere(
                                              (e) =>
                                                  e!.dayKey ==
                                                      _classTeachersDayKey &&
                                                  e.slotIndex == i,
                                              orElse: () => null);
                                      if (slot == null) {
                                        return Container(
                                            width: 86,
                                            height: 46,
                                            alignment: Alignment.center,
                                            decoration: BoxDecoration(
                                                color: const Color(0xFF111827)
                                                    .withValues(alpha: 0.5),
                                                border: Border.all(
                                                    color: isNow
                                                        ? const Color(
                                                            0xFFFDE047)
                                                        : Colors.white12,
                                                    width: isNow ? 1.5 : 0.5)),
                                            child: const Text('—',
                                                style: TextStyle(
                                                    color: Colors.white24)));
                                      }
                                      final isSame =
                                          slot.className == activeClass;
                                      return Container(
                                          width: 86,
                                          height: 46,
                                          padding: const EdgeInsets.all(2),
                                          alignment: Alignment.center,
                                          decoration: BoxDecoration(
                                              color: isSame
                                                  ? const Color(0xFF065F46)
                                                  : const Color(0xFF1E3A8A)
                                                      .withValues(alpha: 0.75),
                                              border: Border.all(
                                                  color: isNow
                                                      ? const Color(0xFFFDE047)
                                                      : Colors.white24,
                                                  width: isNow ? 2 : 0.6)),
                                          child: Text(
                                              '${slot.className}\n${slot.room}',
                                              textAlign: TextAlign.center,
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                  color: isSame
                                                      ? const Color(0xFFFDE047)
                                                      : Colors.white,
                                                  fontWeight: FontWeight.bold,
                                                  fontSize: 9.5)));
                                    }),
                                ],
                              );
                            }),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                          '👨‍🏫 أين يوجد أساتذة ($activeClass) الآن وفي الصباح/المساء:',
                          style: const TextStyle(
                              color: Color(0xFF38BDF8),
                              fontWeight: FontWeight.bold,
                              fontSize: 12)),
                      const SizedBox(height: 6),
                      ...classTeachers.map((tName) {
                        final tAll = _allEntries
                            .where((e) => e.teacher == tName)
                            .toList();
                        final subj = _getTeacherSubjectFromFile(
                            tName,
                            tAll
                                .where((e) => e.className == activeClass)
                                .toList());
                        final phones = _getTeacherPhoneOptions(tName);
                        final phone =
                            phones.isNotEmpty ? phones.first.phone : '';
                        final checkDay =
                            isAllWeek ? _spotDayKey : _classTeachersDayKey;
                        final ds = tAll
                            .where((e) => e.dayKey == checkDay)
                            .toList()
                          ..sort((a, b) => a.slotIndex.compareTo(b.slotIndex));
                        final mList = ds.where((e) => e.slotIndex < 4).toList();
                        final eList =
                            ds.where((e) => e.slotIndex >= 4).toList();
                        final nowSlot = tAll
                            .cast<TimetableSlotEntry?>()
                            .firstWhere(
                                (e) =>
                                    e!.dayKey == _spotDayKey &&
                                    e.slotIndex == _spotSlotIdx,
                                orElse: () => null);
                        final sameHalf = tAll.any((e) =>
                            e.dayKey == _spotDayKey &&
                            ((_spotSlotIdx < 4)
                                ? e.slotIndex < 4
                                : e.slotIndex >= 4));

                        final String badgeText;
                        final Color badgeColor;
                        if (nowSlot != null &&
                            nowSlot.className == activeClass) {
                          badgeText =
                              '🟢 مع قسم $activeClass الآن — القاعة ${nowSlot.room}';
                          badgeColor = const Color(0xFF10B981);
                        } else if (nowSlot != null) {
                          badgeText =
                              '🔵 يدرّس ${nowSlot.className} الآن — القاعة ${nowSlot.room}';
                          badgeColor = const Color(0xFF38BDF8);
                        } else if (sameHalf) {
                          badgeText =
                              '🟡 ساعة فراغ الآن (متواجد بالمؤسسة هذه الفترة)';
                          badgeColor = const Color(0xFFF59E0B);
                        } else {
                          badgeText = '⚫ غير مبرمج في هذه الفترة الآن';
                          badgeColor = Colors.grey;
                        }
                        String fmt(List<TimetableSlotEntry> l) => l.isEmpty
                            ? 'غير موجود'
                            : l
                                .map((s) =>
                                    '${shortHr(s.slotIndex)}: ${s.className} (${s.room})')
                                .join(' • ');

                        return Card(
                          color: const Color(0xFF111827),
                          margin: const EdgeInsets.only(bottom: 6),
                          child: ListTile(
                            dense: true,
                            title: Text('$tName ($subj)',
                                style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 12.5)),
                            subtitle: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                    '$badgeText\n☀️ الصباح: ${fmt(mList)}\n🌙 المساء: ${fmt(eList)}',
                                    style: TextStyle(
                                        color: badgeColor,
                                        fontSize: 11,
                                        height: 1.35)),
                                if (phone.isNotEmpty)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 2),
                                    child: SmartPhoneText(
                                      phone: phone,
                                      copyLabel: 'هاتف $tName',
                                      style: const TextStyle(
                                        color: Color(0xFF38BDF8),
                                        fontSize: 11,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            trailing: phone.isEmpty
                                ? null
                                : IconButton(
                                    icon: const Icon(Icons.chat,
                                        color: Color(0xFF25D366), size: 18),
                                    onPressed: () => _launchWhatsApp(phone,
                                        'السلام عليكم أستاذ(ة) $tName، '),
                                  ),
                          ),
                        );
                      }),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

// ============================================================================
// =============== بوابة مولد الوثائق المدرسية (بالتنسيق الموحد) ================
// ============================================================================
