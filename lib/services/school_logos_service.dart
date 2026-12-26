import 'dart:convert';
import 'dart:io';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// خدمة تخزين واسترجاع الشعارات (الوزارة والمؤسسة) سحابياً ومحلياً
/// تدعم تقسيم الصور الكبيرة إلى أجزاء (Chunks) لتفادي حد 1MB في Firestore
/// مع الاحتفاظ بالجودة الأصلية الكاملة وتوفير مسار ملف محلي للـ Python engine.
class SchoolLogosService {
  SchoolLogosService._();

  static const int _chunkSize = 400000; // 400KB per Firestore doc (safe under 1MB)

  static Future<void> saveLogo({
    required String schoolCode,
    required bool isSchoolLogo,
    required String base64Image,
  }) async {
    final fieldKey =
        isSchoolLogo ? 'school_logo_base64' : 'ministry_logo_base64';

    // 1. الحفظ المحلي في ملف مستقل (أكثر موثوقية من SharedPreferences للصور الكبيرة)
    await _writeLocalLogoFile(fieldKey, base64Image);
    try {
      final prefs = await SharedPreferences.getInstance();
      if (base64Image.length < 1500000) {
        await prefs.setString(fieldKey, base64Image);
      }
    } catch (_) {}

    // 2. الحفظ السحابي المقسّم إلى أجزاء في Firestore
    if (schoolCode.isEmpty || schoolCode == 'XYZ') return;
    final schoolRef =
        FirebaseFirestore.instance.collection('schools').doc(schoolCode);
    final metaDocRef = schoolRef.collection('settings_assets').doc(fieldKey);
    final chunksCol = metaDocRef.collection('chunks');

    // حذف الأجزاء القديمة إن وجدت
    try {
      final oldChunks = await chunksCol.get();
      for (final d in oldChunks.docs) {
        await d.reference.delete();
      }
    } catch (_) {}

    if (base64Image.length <= _chunkSize) {
      await metaDocRef.set({
        'data': base64Image,
        'chunked': false,
        'chunks_count': 0,
        'total_length': base64Image.length,
        'updated_at': FieldValue.serverTimestamp(),
      });
    } else {
      final totalChunks = (base64Image.length / _chunkSize).ceil();
      final batch = FirebaseFirestore.instance.batch();
      for (int i = 0; i < totalChunks; i++) {
        final start = i * _chunkSize;
        final end = (start + _chunkSize < base64Image.length)
            ? start + _chunkSize
            : base64Image.length;
        final part = base64Image.substring(start, end);
        batch.set(
          chunksCol.doc('part_${i.toString().padLeft(4, '0')}'),
          {'index': i, 'data': part},
        );
      }
      batch.set(metaDocRef, {
        'data': '',
        'chunked': true,
        'chunks_count': totalChunks,
        'total_length': base64Image.length,
        'updated_at': FieldValue.serverTimestamp(),
      });
      await batch.commit();
    }

    await schoolRef.set({
      'has_$fieldKey': true,
      'logos_updated_at': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  static Future<String?> loadLogo({
    required String schoolCode,
    required bool isSchoolLogo,
    bool forceRemote = false,
  }) async {
    final fieldKey =
        isSchoolLogo ? 'school_logo_base64' : 'ministry_logo_base64';

    // 1. محاولة القراءة السريعة من الملف المحلي أو SharedPreferences
    if (!forceRemote) {
      final fileB64 = await _readLocalLogoFile(fieldKey);
      if (fileB64 != null && fileB64.isNotEmpty) return fileB64;

      try {
        final prefs = await SharedPreferences.getInstance();
        final p = prefs.getString(fieldKey);
        if (p != null && p.isNotEmpty) {
          await _writeLocalLogoFile(fieldKey, p);
          return p;
        }
      } catch (_) {}
    }

    // 2. الجلب من السحابة (يدعم الصور المفردة والمقسمة)
    if (schoolCode.isEmpty || schoolCode == 'XYZ') return null;
    try {
      final metaDocRef = FirebaseFirestore.instance
          .collection('schools')
          .doc(schoolCode)
          .collection('settings_assets')
          .doc(fieldKey);
      final metaSnap = await metaDocRef.get();
      if (!metaSnap.exists || metaSnap.data() == null) return null;
      final meta = metaSnap.data()!;

      String? assembled;
      if (meta['chunked'] == true) {
        final chunksSnap =
            await metaDocRef.collection('chunks').orderBy('index').get();
        if (chunksSnap.docs.isEmpty) return null;
        final sb = StringBuffer();
        for (final doc in chunksSnap.docs) {
          sb.write((doc.data()['data'] ?? '').toString());
        }
        assembled = sb.toString();
      } else {
        final d = (meta['data'] ?? '').toString();
        if (d.isNotEmpty) assembled = d;
      }

      if (assembled != null && assembled.isNotEmpty) {
        await _writeLocalLogoFile(fieldKey, assembled);
        try {
          final prefs = await SharedPreferences.getInstance();
          if (assembled.length < 1500000) {
            await prefs.setString(fieldKey, assembled);
          }
        } catch (_) {}
        return assembled;
      }
    } catch (e) {
      debugPrint('SchoolLogosService loadLogo error: $e');
    }
    return null;
  }

  static Future<void> deleteLogo({
    required String schoolCode,
    required bool isSchoolLogo,
  }) async {
    final fieldKey =
        isSchoolLogo ? 'school_logo_base64' : 'ministry_logo_base64';

    await _deleteLocalLogoFile(fieldKey);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(fieldKey);
    } catch (_) {}

    if (schoolCode.isEmpty || schoolCode == 'XYZ') return;
    try {
      final schoolRef =
          FirebaseFirestore.instance.collection('schools').doc(schoolCode);
      final metaDocRef = schoolRef.collection('settings_assets').doc(fieldKey);
      final chunksSnap = await metaDocRef.collection('chunks').get();
      for (final d in chunksSnap.docs) {
        await d.reference.delete();
      }
      await metaDocRef.delete();
      await schoolRef.set({'has_$fieldKey': false}, SetOptions(merge: true));
    } catch (_) {}
  }

  /// إرجاع مسار ملف صورة محلي لتمريره مباشرة لمحرك Python دون تضخيم JSON
  static Future<String?> getLocalLogoFilePath(bool isSchoolLogo) async {
    if (kIsWeb) return null;
    final fieldKey =
        isSchoolLogo ? 'school_logo_base64' : 'ministry_logo_base64';
    try {
      final dir = await getApplicationSupportDirectory();
      final f = File('${dir.path}${Platform.pathSeparator}$fieldKey.img');
      if (await f.exists() && await f.length() > 100) return f.path;
    } catch (_) {}
    return null;
  }

  static Future<void> _writeLocalLogoFile(String fieldKey, String b64) async {
    if (kIsWeb) return;
    try {
      final dir = await getApplicationSupportDirectory();
      final f = File('${dir.path}${Platform.pathSeparator}$fieldKey.b64');
      await f.writeAsString(b64, flush: true);
      final imgF = File('${dir.path}${Platform.pathSeparator}$fieldKey.img');
      await imgF.writeAsBytes(base64Decode(b64), flush: true);
    } catch (_) {}
  }

  static Future<String?> _readLocalLogoFile(String fieldKey) async {
    if (kIsWeb) return null;
    try {
      final dir = await getApplicationSupportDirectory();
      final f = File('${dir.path}${Platform.pathSeparator}$fieldKey.b64');
      if (await f.exists()) {
        final s = await f.readAsString();
        if (s.isNotEmpty) return s;
      }
    } catch (_) {}
    return null;
  }

  static Future<void> _deleteLocalLogoFile(String fieldKey) async {
    if (kIsWeb) return;
    try {
      final dir = await getApplicationSupportDirectory();
      final f = File('${dir.path}${Platform.pathSeparator}$fieldKey.b64');
      if (await f.exists()) await f.delete();
      final imgF = File('${dir.path}${Platform.pathSeparator}$fieldKey.img');
      if (await imgF.exists()) await imgF.delete();
    } catch (_) {}
  }
}
