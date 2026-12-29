import 'dart:io';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

class UpdateCheckerService {
  static const String currentVersion = '2.0.4';

  static Future<void> checkForUpdate(BuildContext context) async {
    try {
      final packageInfo = await PackageInfo.fromPlatform();
      final installedVersion = packageInfo.version.split('+').first.trim();
      final effectiveVersion =
      installedVersion.isEmpty || _isNewerVersion(currentVersion, installedVersion)
          ? currentVersion
          : installedVersion;

      final doc = await FirebaseFirestore.instance
          .collection('app_config')
          .doc('updates')
          .get(const GetOptions(source: Source.server));

      if (!doc.exists || doc.data() == null) return;
      final data = doc.data()!;

      final latestVersion = (data['latest_version'] ?? effectiveVersion).toString();
      final minRequiredVersion = (data['min_required_version'] ?? '1.0.0').toString();
      final notes = (data['release_notes'] ?? 'يتوفر تحديث جديد للتطبيق.').toString();

      if (!_isNewerVersion(latestVersion, effectiveVersion)) return;

      final isMandatory = _isNewerVersion(minRequiredVersion, effectiveVersion);

      String downloadUrl = '';
      if (Platform.isAndroid) {
        downloadUrl = (data['android_url'] ?? '').toString();
      } else if (Platform.isWindows) {
        downloadUrl = (data['windows_url'] ?? '').toString();
      } else if (Platform.isIOS) {
        downloadUrl = (data['ios_url'] ?? '').toString();
      }

      if (downloadUrl.isEmpty || !context.mounted) return;

      await showDialog(
        context: context,
        barrierDismissible: !isMandatory,
        builder: (ctx) => PopScope(
          canPop: !isMandatory,
          child: AlertDialog(
            title: Text('تحديث جديد متوفر ($latestVersion)'),
            content: Text(notes),
            actions: [
              if (!isMandatory)
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('لاحقاً'),
                ),
              ElevatedButton(
                onPressed: () async {
                  final uri = Uri.parse(downloadUrl);
                  if (await canLaunchUrl(uri)) {
                    await launchUrl(uri, mode: LaunchMode.externalApplication);
                  }
                },
                child: const Text('تحديث الآن'),
              ),
            ],
          ),
        ),
      );
    } catch (_) {}
  }

  static bool _isNewerVersion(String remote, String local) {
    final remoteParts = remote.split('+').first.split('.').map((e) => int.tryParse(e) ?? 0).toList();
    final localParts = local.split('+').first.split('.').map((e) => int.tryParse(e) ?? 0).toList();

    final maxLength = remoteParts.length > localParts.length ? remoteParts.length : localParts.length;
    for (int i = 0; i < maxLength; i++) {
      final r = i < remoteParts.length ? remoteParts[i] : 0;
      final l = i < localParts.length ? localParts[i] : 0;
      if (r > l) return true;
      if (r < l) return false;
    }
    return false;
  }
}
