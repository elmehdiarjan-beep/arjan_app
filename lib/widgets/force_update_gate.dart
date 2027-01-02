import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

class ForceUpdateGate extends StatefulWidget {
  final String appKey;
  final Widget child;

  const ForceUpdateGate({
    super.key,
    required this.appKey,
    required this.child,
  });

  @override
  State<ForceUpdateGate> createState() => _ForceUpdateGateState();
}

class _ForceUpdateGateState extends State<ForceUpdateGate> {
  int? _currentBuild;
  String _currentVersion = '';

  @override
  void initState() {
    super.initState();
    _loadPackageInfo();
  }

  Future<void> _loadPackageInfo() async {
    final info = await PackageInfo.fromPlatform();
    if (!mounted) return;
    setState(() {
      _currentBuild = int.tryParse(info.buildNumber) ?? 0;
      _currentVersion = '${info.version}+${info.buildNumber}';
    });
  }

  String _pickPlatformUrl(Map cfg) {
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return (cfg['android_url'] ?? '').toString().trim();
      case TargetPlatform.iOS:
        return (cfg['ios_url'] ?? '').toString().trim();
      case TargetPlatform.windows:
        return (cfg['windows_url'] ?? '').toString().trim();
      default:
        return (cfg['windows_url'] ?? cfg['android_url'] ?? '')
            .toString()
            .trim();
    }
  }

  Future<void> _openUpdateLink(String url) async {
    if (url.isEmpty) return;
    final uri = Uri.tryParse(url);
    if (uri != null) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_currentBuild == null) {
      return widget.child;
    }

    return StreamBuilder<DocumentSnapshot>(
      stream: FirebaseFirestore.instance
          .collection('system_config')
          .doc('app_versions')
          .snapshots(),
      builder: (context, snap) {
        final root = snap.data?.data() as Map?;
        final rawApp = root?[widget.appKey];
        if (rawApp is! Map) {
          return widget.child;
        }

        final minBuild = int.tryParse('${rawApp['min_build'] ?? 0}') ?? 0;
        if (_currentBuild! >= minBuild) {
          return widget.child;
        }

        final latestVersion = (rawApp['latest_version'] ?? '').toString();
        final notes = (rawApp['release_notes'] ?? '').toString();
        final downloadUrl = _pickPlatformUrl(rawApp);

        return PopScope(
          canPop: false,
          child: Scaffold(
            backgroundColor: const Color(0xFF020617),
            body: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Card(
                  margin: const EdgeInsets.all(24),
                  color: const Color(0xFF0F172A),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(24),
                    side: const BorderSide(color: Color(0xFF0EA5E9), width: 1.5),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(26),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 68,
                          height: 68,
                          decoration: BoxDecoration(
                            color: const Color(0xFF0EA5E9).withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: const Icon(
                            Icons.system_update_alt_rounded,
                            color: Color(0xFF38BDF8),
                            size: 36,
                          ),
                        ),
                        const SizedBox(height: 16),
                        const Text(
                          'تحديث إجباري جديد متوفر',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'نسختك الحالية ($_currentVersion) قديمة. المرجو التحديث إلى الإصدار ($latestVersion) لمواصلة العمل.',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Color(0xFFCBD5E1),
                            fontSize: 13.5,
                            height: 1.5,
                          ),
                        ),
                        if (notes.isNotEmpty) ...[
                          const SizedBox(height: 14),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: const Color(0xFF1E293B),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              'ما الجديد:\n$notes',
                              style: const TextStyle(
                                color: Color(0xFF94A3B8),
                                fontSize: 12.5,
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(height: 22),
                        SizedBox(
                          width: double.infinity,
                          height: 48,
                          child: ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF0EA5E9),
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            onPressed: downloadUrl.isEmpty
                                ? null
                                : () => _openUpdateLink(downloadUrl),
                            icon: const Icon(Icons.download_rounded),
                            label: const Text(
                              'تحديث التطبيق الآن',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 15,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}