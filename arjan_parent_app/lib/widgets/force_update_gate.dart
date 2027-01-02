import 'dart:convert';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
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
  static const String _githubLatestReleaseApi =
      'https://api.github.com/repos/elmehdiarjan-beep/arjan_app/releases/latest';

  int? _currentBuild;
  String _currentSemVer = '';
  String _currentVersion = '';

  bool _isUpdating = false;
  double? _progress;
  double _downloadedMb = 0;
  double _totalMb = 0;
  String _statusText = '';
  String _errorText = '';

  static String stripBuildSuffix(String version) =>
      version.trim().replaceFirst(RegExp(r'^[vV]'), '').split('+').first.trim();

  static int _parseBuildNumber(dynamic raw) {
    if (raw is int) return raw;
    if (raw is num) return raw.toInt();
    final text = '${raw ?? ''}'.trim();
    if (text.isEmpty) return 0;
    return int.tryParse(text) ?? (double.tryParse(text)?.toInt() ?? 0);
  }

  @override
  void initState() {
    super.initState();
    _loadPackageInfo();
  }

  Future<void> _loadPackageInfo() async {
    final info = await PackageInfo.fromPlatform();
    final rawVersion = info.version.trim();
    final cleanVersion = stripBuildSuffix(rawVersion);
    final rawBuild = info.buildNumber.trim().isNotEmpty
        ? info.buildNumber.trim()
        : (rawVersion.contains('+') ? rawVersion.split('+').last.trim() : '');
    final parsedBuild = _parseBuildNumber(rawBuild);
    if (!mounted) return;
    setState(() {
      _currentBuild = parsedBuild;
      _currentSemVer = cleanVersion;
      _currentVersion =
          parsedBuild > 0 ? '$cleanVersion+$parsedBuild' : cleanVersion;
    });
  }

  bool get _isWindowsDesktop => !kIsWeb && Platform.isWindows;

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

  Future<String?> _resolveWindowsAssetUrl(String fallbackUrl) async {
    final trimmedFallback = fallbackUrl.trim();
    final fallbackPath =
        (Uri.tryParse(trimmedFallback)?.path ?? trimmedFallback).toLowerCase();
    if (fallbackPath.endsWith('.exe')) {
      return trimmedFallback;
    }

    try {
      final res = await http.get(
        Uri.parse(_githubLatestReleaseApi),
        headers: const {'Accept': 'application/vnd.github+json'},
      );
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map && decoded['assets'] is List) {
          final assets = decoded['assets'] as List;
          final keyLower = widget.appKey.toLowerCase();

          // 1. Exact installer match: <appKey>_Setup*.exe
          for (final a in assets) {
            if (a is! Map) continue;
            final nameLower = (a['name'] ?? '').toString().toLowerCase();
            final dlUrl = (a['browser_download_url'] ?? '').toString().trim();
            if (dlUrl.isNotEmpty &&
                nameLower.startsWith('${keyLower}_setup') &&
                nameLower.endsWith('.exe')) {
              return dlUrl;
            }
          }

          // 2. Any installer matching <appKey> and .exe
          for (final a in assets) {
            if (a is! Map) continue;
            final nameLower = (a['name'] ?? '').toString().toLowerCase();
            final dlUrl = (a['browser_download_url'] ?? '').toString().trim();
            if (dlUrl.isNotEmpty &&
                nameLower.contains(keyLower) &&
                nameLower.endsWith('.exe')) {
              return dlUrl;
            }
          }

          // 3. Fallback: <appKey>_Windows*.zip
          for (final a in assets) {
            if (a is! Map) continue;
            final nameLower = (a['name'] ?? '').toString().toLowerCase();
            final dlUrl = (a['browser_download_url'] ?? '').toString().trim();
            if (dlUrl.isNotEmpty &&
                nameLower.startsWith(keyLower) &&
                nameLower.contains('windows') &&
                nameLower.endsWith('.zip')) {
              return dlUrl;
            }
          }

          // 4. Fallback: any asset containing appKey and .zip
          for (final a in assets) {
            if (a is! Map) continue;
            final nameLower = (a['name'] ?? '').toString().toLowerCase();
            final dlUrl = (a['browser_download_url'] ?? '').toString().trim();
            if (dlUrl.isNotEmpty &&
                nameLower.contains(keyLower) &&
                nameLower.endsWith('.zip')) {
              return dlUrl;
            }
          }

          // 5. Final fallback: any *_Windows*.zip
          for (final a in assets) {
            if (a is! Map) continue;
            final nameLower = (a['name'] ?? '').toString().toLowerCase();
            final dlUrl = (a['browser_download_url'] ?? '').toString().trim();
            if (dlUrl.isNotEmpty &&
                nameLower.contains('windows') &&
                nameLower.endsWith('.zip')) {
              return dlUrl;
            }
          }
        }
      }
    } catch (_) {
      // Fall back to configured windows_url below
    }

    return trimmedFallback.isEmpty ? null : trimmedFallback;
  }

  String _psSingleQuote(String value) => value.replaceAll("'", "''");

  Future<void> _startWindowsSelfUpdate(String fallbackUrl) async {
    if (_isUpdating) return;
    setState(() {
      _isUpdating = true;
      _errorText = '';
      _progress = null;
      _downloadedMb = 0;
      _totalMb = 0;
      _statusText = 'جاري البحث عن حزمة التحديث...';
    });

    final client = http.Client();
    IOSink? sink;
    try {
      final assetUrl = await _resolveWindowsAssetUrl(fallbackUrl);
      if (assetUrl == null || assetUrl.isEmpty) {
        throw Exception('تعذر العثور على رابط حزمة التحديث الخاصة بويندوز.');
      }

      final assetPathLower =
          (Uri.tryParse(assetUrl)?.path ?? assetUrl).toLowerCase();
      final isInstaller = assetPathLower.endsWith('.exe');
      final isZip = assetPathLower.endsWith('.zip');

      if (!isInstaller && !isZip) {
        // Not an installer or zip archive (e.g. external page), open externally
        await _openUpdateLink(assetUrl);
        if (mounted) {
          setState(() {
            _isUpdating = false;
            _statusText = '';
          });
        }
        return;
      }

      final workDir = Directory(
        '${Directory.systemTemp.path}${Platform.pathSeparator}arjan_update_${widget.appKey}_${DateTime.now().millisecondsSinceEpoch}',
      );
      await workDir.create(recursive: true);

      final downloadFileName = isInstaller ? 'setup.exe' : 'update.zip';
      final downloadPath =
          '${workDir.path}${Platform.pathSeparator}$downloadFileName';
      final extractDir = '${workDir.path}${Platform.pathSeparator}extracted';
      final psScriptPath =
          '${workDir.path}${Platform.pathSeparator}apply_update.ps1';

      if (mounted) {
        setState(() {
          _statusText = 'جاري تحميل التحديث...';
          _progress = 0;
        });
      }

      final request = http.Request('GET', Uri.parse(assetUrl));
      final response = await client.send(request);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw Exception('فشل تحميل التحديث (رمز الحالة: ${response.statusCode}).');
      }

      final totalBytes = response.contentLength ?? 0;
      int receivedBytes = 0;
      final downloadedFile = File(downloadPath);
      sink = downloadedFile.openWrite();

      await for (final chunk in response.stream) {
        sink.add(chunk);
        receivedBytes += chunk.length;
        if (mounted) {
          setState(() {
            _downloadedMb = receivedBytes / (1024 * 1024);
            if (totalBytes > 0) {
              _totalMb = totalBytes / (1024 * 1024);
              _progress = (receivedBytes / totalBytes).clamp(0.0, 1.0);
            } else {
              _totalMb = 0;
              _progress = null;
            }
          });
        }
      }
      await sink.flush();
      await sink.close();
      sink = null;

      if (mounted) {
        setState(() {
          _statusText = 'جاري تجهيز التثبيت وإعادة التشغيل...';
          _progress = 1.0;
        });
      }

      final exePath = Platform.resolvedExecutable;
      final exeFile = File(exePath);
      final targetDir = exeFile.parent.path;
      final exeName = exePath.split(RegExp(r'[\\/]')).last;
      final exeProcessName = exeName.toLowerCase().endsWith('.exe')
          ? exeName.substring(0, exeName.length - 4)
          : exeName;
      final currentPid = pid;

      final String script;
      if (isInstaller) {
        script = '''
\$ErrorActionPreference = 'SilentlyContinue'
\$oldPid = $currentPid
\$exePath = '${_psSingleQuote(exePath)}'
\$targetDir = '${_psSingleQuote(targetDir)}'
\$workDir = '${_psSingleQuote(workDir.path)}'
\$SetupPath = '${_psSingleQuote(downloadPath)}'

# 1. Wait for current app PID to exit (up to 15s)
for (\$i = 0; \$i -lt 60; \$i++) {
  \$p = Get-Process -Id \$oldPid -ErrorAction SilentlyContinue
  if (-not \$p) { break }
  Start-Sleep -Milliseconds 250
}

# 2. Run Inno Setup installer silently
if (Test-Path -LiteralPath \$SetupPath) {
  Start-Process -FilePath \$SetupPath -ArgumentList '/VERYSILENT','/SUPPRESSMSGBOXES','/NORESTART','/CLOSEAPPLICATIONS' -Wait
}

# 3. Clean up temporary installer and working folder
Remove-Item -LiteralPath \$SetupPath -Force -ErrorAction SilentlyContinue
Remove-Item -LiteralPath \$workDir -Recurse -Force -ErrorAction SilentlyContinue

# 4. Relaunch updated executable cleanly
if (Test-Path -LiteralPath \$exePath) {
  Start-Process -FilePath \$exePath -WorkingDirectory \$targetDir
}
''';
      } else {
        script = '''
\$ErrorActionPreference = 'SilentlyContinue'
\$oldPid = $currentPid
\$exePath = '${_psSingleQuote(exePath)}'
\$exeProcName = '${_psSingleQuote(exeProcessName)}'
\$targetDir = '${_psSingleQuote(targetDir)}'
\$workDir = '${_psSingleQuote(workDir.path)}'
\$zipPath = '${_psSingleQuote(downloadPath)}'
\$extractDir = '${_psSingleQuote(extractDir)}'

# 1. Wait for current app PID to exit (up to 15s)
for (\$i = 0; \$i -lt 60; \$i++) {
  \$p = Get-Process -Id \$oldPid -ErrorAction SilentlyContinue
  if (-not \$p) { break }
  Start-Sleep -Milliseconds 250
}

# 2. Force-stop main app executable and generate_pdf_word.exe if still running
Get-Process -Name \$exeProcName -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
Get-Process -Name 'generate_pdf_word' -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
Start-Sleep -Milliseconds 500

# 3. Extract zip package
if (Test-Path -LiteralPath \$extractDir) {
  Remove-Item -LiteralPath \$extractDir -Recurse -Force -ErrorAction SilentlyContinue
}
Expand-Archive -LiteralPath \$zipPath -DestinationPath \$extractDir -Force

# Handle optional single wrapping subfolder inside zip
\$srcDir = \$extractDir
\$topItems = @(Get-ChildItem -LiteralPath \$extractDir -Force)
if (\$topItems.Count -eq 1 -and \$topItems[0].PSIsContainer) {
  \$srcDir = \$topItems[0].FullName
}

# 4. Copy all new files over target directory with retry loop (10s for AV locks)
\$copied = \$false
for (\$attempt = 0; \$attempt -lt 20; \$attempt++) {
  try {
    \$ErrorActionPreference = 'Stop'
    Copy-Item -Path (Join-Path \$srcDir '*') -Destination \$targetDir -Recurse -Force
    \$copied = \$true
    break
  } catch {
    Get-Process -Name \$exeProcName -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    Get-Process -Name 'generate_pdf_word' -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    Start-Sleep -Milliseconds 500
  }
}

\$ErrorActionPreference = 'SilentlyContinue'

# 5. Clean up temporary files
Remove-Item -LiteralPath \$workDir -Recurse -Force -ErrorAction SilentlyContinue

# 6. Relaunch updated executable
if (Test-Path -LiteralPath \$exePath) {
  Start-Process -FilePath \$exePath -WorkingDirectory \$targetDir
}
''';
      }

      // Write PowerShell script with UTF-8 BOM so PowerShell 5.1 supports Arabic folder paths
      final bom = <int>[0xEF, 0xBB, 0xBF];
      final scriptBytes = <int>[...bom, ...utf8.encode(script)];
      await File(psScriptPath).writeAsBytes(scriptBytes, flush: true);

      await Process.start(
        'powershell.exe',
        [
          '-NoProfile',
          '-ExecutionPolicy',
          'Bypass',
          '-WindowStyle',
          'Hidden',
          '-File',
          psScriptPath,
        ],
        mode: ProcessStartMode.detached,
      );

      await Future<void>.delayed(const Duration(milliseconds: 300));
      exit(0);
    } catch (e) {
      try {
        await sink?.close();
      } catch (_) {}
      if (mounted) {
        setState(() {
          _isUpdating = false;
          _progress = null;
          _statusText = '';
          _errorText = 'حدث خطأ أثناء التحديث: $e';
        });
      }
    } finally {
      client.close();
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

        final minBuild = _parseBuildNumber(rawApp['min_build']);
        final needsUpdate = minBuild > 0 && _currentBuild! < minBuild;
        if (!needsUpdate) {
          return widget.child;
        }

        final latestVersion = (rawApp['latest_version'] ?? '').toString().trim();
        final latestSemVer = stripBuildSuffix(latestVersion);
        final currentDisplayVersion =
            latestVersion.contains('+') || latestSemVer == _currentSemVer
                ? _currentVersion
                : _currentSemVer;
        final latestDisplayVersion =
            latestVersion.isNotEmpty ? latestVersion : 'build $minBuild';
        final notes = (rawApp['release_notes'] ?? '').toString();
        final downloadUrl = _pickPlatformUrl(rawApp);

        final pct = _progress != null
            ? '${(_progress! * 100).toStringAsFixed(0)}%'
            : '';
        final mbText = _totalMb > 0
            ? '${_downloadedMb.toStringAsFixed(1)} / ${_totalMb.toStringAsFixed(1)} MB'
            : '${_downloadedMb.toStringAsFixed(1)} MB';

        return PopScope(
          canPop: false,
          child: Scaffold(
            backgroundColor: const Color(0xFF020617),
            body: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: Card(
                  margin: const EdgeInsets.all(24),
                  color: const Color(0xFF0F172A),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(24),
                    side:
                        const BorderSide(color: Color(0xFF0EA5E9), width: 1.5),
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
                            color:
                                const Color(0xFF0EA5E9).withValues(alpha: 0.15),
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
                          'نسختك الحالية ($currentDisplayVersion) قديمة. المرجو التحديث إلى الإصدار ($latestDisplayVersion) لمواصلة العمل.',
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
                        if (_isUpdating) ...[
                          const SizedBox(height: 18),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: LinearProgressIndicator(
                              value: _progress,
                              minHeight: 10,
                              backgroundColor: const Color(0xFF1E293B),
                              valueColor: const AlwaysStoppedAnimation<Color>(
                                  Color(0xFF38BDF8)),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Text(
                                  _statusText,
                                  style: const TextStyle(
                                    color: Color(0xFFCBD5E1),
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                              if (_downloadedMb > 0)
                                Text(
                                  pct.isNotEmpty ? '$pct  ($mbText)' : mbText,
                                  textDirection: TextDirection.ltr,
                                  style: const TextStyle(
                                    color: Color(0xFF38BDF8),
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                            ],
                          ),
                        ],
                        if (_errorText.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: const Color(0xFF450A0A),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                  color: const Color(0xFFEF4444), width: 1),
                            ),
                            child: Text(
                              _errorText,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                color: Color(0xFFFCA5A5),
                                fontSize: 12,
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
                            onPressed: _isUpdating
                                ? null
                                : _isWindowsDesktop
                                    ? () => _startWindowsSelfUpdate(downloadUrl)
                                    : downloadUrl.isEmpty
                                        ? null
                                        : () => _openUpdateLink(downloadUrl),
                            icon: _isUpdating
                                ? const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                : const Icon(Icons.download_rounded),
                            label: Text(
                              _isUpdating
                                  ? 'جاري التحديث...'
                                  : 'تحديث التطبيق الآن',
                              style: const TextStyle(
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
