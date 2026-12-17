import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'dart:ui';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:open_file_plus/open_file_plus.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'performance_service.dart';
import '../utils/ui_helper.dart';
import '../utils/app_theme.dart';
import '../l10n/app_strings.dart';

class UpdateService {
  static final ValueNotifier<double> downloadProgress = ValueNotifier(0);
  static final ValueNotifier<bool> isDownloading = ValueNotifier(false);
  static final ValueNotifier<String> _activeVersion = ValueNotifier('');
  static final ValueNotifier<String> _activeDownloadUrl = ValueNotifier('');
  static final ValueNotifier<bool> _activeIsForce = ValueNotifier(false);
  static bool _isUpdateDialogOpen = false;
  static BuildContext? _currentDialogContext;
  static bool _sessionUpdateSkipped = false;
  static String? _skippedVersion;

  static const Set<String> _allowedDownloadHosts = {
    'github.com',
    'objects.githubusercontent.com',
    'release-assets.githubusercontent.com',
    'myduitgweh.web.app',
    'myusiz3.github.io',
  };

  static String _formatCurrentVersion(PackageInfo info) {
    return info.buildNumber.isNotEmpty
        ? '${info.version}+${info.buildNumber}'
        : info.version;
  }

  /// Cek update secara manual dari UI (misal: About Screen)
  static Future<void> checkUpdateManual(BuildContext context) async {
    UIHelper.showLoadingDialog(context, message: 'toast_update_checking'.tr);

    try {
      final doc = await FirebaseFirestore.instance
          .collection('app_config')
          .doc('global')
          .get();
      if (!doc.exists) {
        if (context.mounted) {
          Navigator.pop(context); // close loading
          UIHelper.showInfoSnackBar(context, 'toast_update_server_fail'.tr);
        }
        return;
      }

      final config = doc.data()!;
      final packageInfo = await PackageInfo.fromPlatform();
      final currentVersion = _formatCurrentVersion(packageInfo);
      final latestVersion = config['latestVersion'] ?? currentVersion;
      final downloadUrl = config['downloadUrl'] ?? '';

      if (context.mounted) {
        Navigator.pop(context); // close loading

        if (_isVersionLower(currentVersion, latestVersion) &&
            downloadUrl.isNotEmpty) {
          final minVersion = config['minVersion'] ?? currentVersion;
          final isForceUpdate = config['isForceUpdate'] ?? false;
          final bool isForce =
              isForceUpdate || _isVersionLower(currentVersion, minVersion);

          _showUpdateDialog(context, latestVersion, downloadUrl,
              isForce: isForce);
        } else {
          UIHelper.showSuccessSnackBar(context, 'toast_update_latest'.tr);
        }
      }
    } catch (e) {
      if (context.mounted) {
        Navigator.pop(context); // close loading
        UIHelper.showErrorSnackBar(context, 'toast_update_error'.tr);
      }
    }
  }

  /// Fungsi sinkronisasi real-time untuk menutup/membuka dialog berdasarkan data Firestore
  static void syncUpdateDialog(
      BuildContext context, Map<String, dynamic> config) async {
    try {
      final packageInfo = await PackageInfo.fromPlatform();
      final currentVersion = _formatCurrentVersion(packageInfo);

      final latestVersion = config['latestVersion'] ?? currentVersion;
      final minVersion = config['minVersion'] ?? currentVersion;
      final downloadUrl = config['downloadUrl'] ?? '';
      final isForceUpdate = config['isForceUpdate'] ?? false;

      final bool isForce =
          isForceUpdate || _isVersionLower(currentVersion, minVersion);

      final isUpdateNeeded = _isVersionLower(currentVersion, latestVersion);

      if (isUpdateNeeded && downloadUrl.isNotEmpty) {
        // Selalu sinkronkan URL, versi, dan status force secara live
        // meskipun dialog update sudah terbuka sebelumnya
        _activeVersion.value = latestVersion;
        _activeDownloadUrl.value = downloadUrl;
        _activeIsForce.value = isForce;

        // Jangan tampilkan jika sudah di-skip di sesi ini untuk versi yang sama
        // kecuali jika itu FORCE update
        if (_sessionUpdateSkipped &&
            _skippedVersion == latestVersion &&
            !isForce) {
          debugPrint('--- UpdateService: Update skipped for this session.');
          return;
        }

        if (!_isUpdateDialogOpen) {
          if (context.mounted) {
            _showUpdateDialog(context, latestVersion, downloadUrl,
                isForce: isForce);
          }
        }
      } else {
        // Jika update tidak lagi dibutuhkan (admin menarik/disable update), tutup dialog bila sedang terbuka
        if (_isUpdateDialogOpen &&
            _currentDialogContext != null &&
            _currentDialogContext!.mounted) {
          Navigator.of(_currentDialogContext!).pop();
          _isUpdateDialogOpen = false;
          _currentDialogContext = null;
        }
      }
    } catch (e) {
      debugPrint('Sync update failed: $e');
    }
  }

  /// Menghitung apakah versi saat ini sudah yang terbaru (Legacy Check)
  static bool _isVersionLower(String current, String latest) {
    if (current == latest) return false;

    // Bersihkan versi dari build number (+...) untuk perbandingan dasar
    String cClean = current.split('+')[0];
    String lClean = latest.split('+')[0];

    List<String> cParts = cClean.split('.');
    List<String> lParts = lClean.split('.');

    for (int i = 0; i < 3; i++) {
      int cVal = i < cParts.length ? (int.tryParse(cParts[i]) ?? 0) : 0;
      int lVal = i < lParts.length ? (int.tryParse(lParts[i]) ?? 0) : 0;

      if (lVal > cVal) return true;
      if (lVal < cVal) return false;
    }

    // Bandingkan build number hanya jika keduanya mencantumkan build number
    if (current.contains('+') && latest.contains('+')) {
      int cBuild = int.tryParse(current.split('+')[1]) ?? 0;
      int lBuild = int.tryParse(latest.split('+')[1]) ?? 0;
      return lBuild > cBuild;
    }

    return false;
  }

  /// Memulai proses download & install APK
  static Future<void> startUpdate(BuildContext context, String url) async {
    if (isDownloading.value) return;

    try {
      final parsedUri = Uri.tryParse(url.trim());
      final isTrustedHost = parsedUri != null &&
          parsedUri.scheme.toLowerCase() == 'https' &&
          _allowedDownloadHosts.contains(parsedUri.host.toLowerCase());
      if (!isTrustedHost) {
        if (context.mounted) {
          UIHelper.showErrorSnackBar(context, 'toast_update_invalid_url'.tr);
        }
        return;
      }

      if (!Platform.isAndroid) {
        UIHelper.showInfoSnackBar(context, 'toast_update_android_only'.tr);
        return;
      }

      var status = await Permission.requestInstallPackages.status;
      if (status.isDenied) {
        status = await Permission.requestInstallPackages.request();
      }

      if (!status.isGranted) {
        if (context.mounted) {
          UIHelper.showErrorSnackBar(context, 'toast_update_perm_needed'.tr);
          if (status.isPermanentlyDenied) {
            openAppSettings();
          }
        }
        return;
      }

      isDownloading.value = true;
      downloadProgress.value = 0;

      // Gunakan Temporary Directory agar lebih bersih dan aman di Android 11+
      final directory = await getTemporaryDirectory();
      // Bersihkan seluruh file APK update lama agar tidak tertukar cache OS
      try {
        for (final entity in directory.listSync()) {
          if (entity is File && entity.path.endsWith('.apk')) {
            await entity.delete();
          }
        }
      } catch (_) {}

      final safeVersionTag =
          _activeVersion.value.replaceAll(RegExp(r'[^0-9A-Za-z._-]'), '_');
      final fileName = safeVersionTag.isNotEmpty
          ? 'myduitgweh_update_v$safeVersionTag.apk'
          : 'myduitgweh_update_${DateTime.now().millisecondsSinceEpoch}.apk';
      final savePath = '${directory.path}/$fileName';

      final dio = Dio();
      // Tambahkan cache breaker agar tidak mengambil file lama dari cache CDN
      final downloadUrl = url.contains('?')
          ? '$url&t=${DateTime.now().millisecondsSinceEpoch}'
          : '$url?t=${DateTime.now().millisecondsSinceEpoch}';

      await dio.download(
        downloadUrl,
        savePath,
        onReceiveProgress: (received, total) {
          if (total != -1) {
            downloadProgress.value = received / total;
          } else {
            downloadProgress.value = -1.0;
          }
        },
      );

      final downloadedFile = File(savePath);
      final fileBytes =
          await downloadedFile.exists() ? await downloadedFile.length() : 0;
      if (fileBytes < 500 * 1024) {
        if (await downloadedFile.exists()) {
          await downloadedFile.delete();
        }
        throw Exception('Invalid APK file downloaded ($fileBytes bytes)');
      }

      isDownloading.value = false;

      // 2. Buka Installer secara langsung dengan MIME type yang spesifik
      final result = await OpenFile.open(
        savePath,
        type: 'application/vnd.android.package-archive',
      );

      if (result.type != ResultType.done) {
        if (context.mounted) {
          UIHelper.showErrorSnackBar(
            context,
            'toast_update_install_fail'.trParams({'msg': result.message}),
          );
        }
      }
    } catch (e) {
      isDownloading.value = false;
      if (context.mounted) {
        UIHelper.showErrorSnackBar(context, 'toast_update_download_fail'.tr);
      }
      debugPrint('Update failed: $e');
    }
  }

  static void _showUpdateDialog(
      BuildContext context, String version, String url,
      {bool isForce = false}) {
    _activeVersion.value = version;
    _activeDownloadUrl.value = url;
    _activeIsForce.value = isForce;
    _isUpdateDialogOpen = true;
    showGeneralDialog(
      context: context,
      barrierDismissible: false,
      barrierLabel: '',
      barrierColor: Colors.black.withOpacity(0.55),
      transitionDuration: const Duration(milliseconds: 260),
      pageBuilder: (context, anim1, anim2) => Center(
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 28),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.24),
                blurRadius: 24,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(24),
            child: Builder(
              builder: (context) {
                final isDark = Theme.of(context).brightness == Brightness.dark;
                final surfaceColor = isDark
                    ? (PerformanceService.isBlurEnabled
                        ? const Color(0xEB141416)
                        : const Color(0xFF141416))
                    : (PerformanceService.isBlurEnabled
                        ? Colors.white.withOpacity(0.96)
                        : Colors.white);
                final borderColor =
                    isDark ? AppColors.borderDark : AppColors.borderLight;
                final textPrimary =
                    isDark ? AppColors.textPrimaryDark : AppColors.textPrimary;
                final textSecondary = isDark
                    ? AppColors.textSecondaryDark
                    : AppColors.textSecondary;
                final primaryBg = isForce
                    ? AppColors.expense
                    : (isDark ? AppColors.pastelLime : AppColors.textPrimary);
                final primaryFg = isForce
                    ? Colors.white
                    : (isDark ? AppColors.textOnPastel : Colors.white);

                final content = Container(
                  padding: const EdgeInsets.all(24),
                  decoration: BoxDecoration(
                    color: surfaceColor,
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(color: borderColor, width: 0.9),
                  ),
                  child: Material(
                    color: Colors.transparent,
                    child: ValueListenableBuilder<bool>(
                      valueListenable: isDownloading,
                      builder: (context, downloading, child) {
                        return Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 56,
                              height: 56,
                              decoration: BoxDecoration(
                                color: isForce
                                    ? AppColors.expense.withOpacity(0.14)
                                    : (isDark
                                        ? Colors.white.withOpacity(0.08)
                                        : Colors.black.withOpacity(0.06)),
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                isForce
                                    ? CupertinoIcons
                                        .exclamationmark_triangle_fill
                                    : CupertinoIcons.arrow_down_circle_fill,
                                color: isForce
                                    ? AppColors.expense
                                    : (isDark
                                        ? AppColors.pastelLime
                                        : AppColors.textPrimary),
                                size: 28,
                              ),
                            ),
                            const SizedBox(height: 18),
                            Text(
                              isForce
                                  ? 'update_force_title'.tr
                                  : 'update_avail_title'
                                      .trParams({'version': version}),
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 19,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.4,
                                color: textPrimary,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              downloading
                                  ? 'update_downloading_desc'.tr
                                  : isForce
                                      ? 'update_force_desc'
                                          .trParams({'version': version})
                                      : 'update_avail_desc'.tr,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: textSecondary,
                                fontSize: 13.5,
                                height: 1.45,
                              ),
                            ),
                            const SizedBox(height: 24),
                            if (downloading)
                              ValueListenableBuilder<double>(
                                  valueListenable: downloadProgress,
                                  builder: (context, progress, child) {
                                    return Column(
                                      children: [
                                        ClipRRect(
                                          borderRadius:
                                              BorderRadius.circular(10),
                                          child: LinearProgressIndicator(
                                            value:
                                                progress < 0 ? null : progress,
                                            backgroundColor: borderColor,
                                            valueColor:
                                                AlwaysStoppedAnimation<Color>(
                                              isDark
                                                  ? AppColors.pastelLime
                                                  : AppColors.textPrimary,
                                            ),
                                            minHeight: 8,
                                          ),
                                        ),
                                        const SizedBox(height: 12),
                                        Row(
                                          mainAxisAlignment:
                                              MainAxisAlignment.spaceBetween,
                                          children: [
                                            Text(
                                              progress < 0
                                                  ? 'update_downloading_label'
                                                      .tr
                                                  : 'update_progress_label'.tr,
                                              style: TextStyle(
                                                fontSize: 10.5,
                                                fontWeight: FontWeight.w700,
                                                letterSpacing: 0.8,
                                                color: textSecondary,
                                              ),
                                            ),
                                            Text(
                                              progress < 0
                                                  ? '...'
                                                  : '${(progress * 100).toStringAsFixed(0)}%',
                                              style: TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w800,
                                                color: textPrimary,
                                                fontFeatures: const [
                                                  FontFeature.tabularFigures()
                                                ],
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                    );
                                  })
                            else
                              Row(
                                children: [
                                  if (!isForce) ...[
                                    Expanded(
                                      child: SizedBox(
                                        height: 46,
                                        child: OutlinedButton(
                                          onPressed: () {
                                            _sessionUpdateSkipped = true;
                                            _skippedVersion = version;
                                            Navigator.pop(context);
                                          },
                                          style: OutlinedButton.styleFrom(
                                            foregroundColor: textPrimary,
                                            side: BorderSide(
                                                color: borderColor, width: 1),
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(14),
                                            ),
                                          ),
                                          child: Text(
                                            'update_later'.tr,
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w600,
                                              fontSize: 13.5,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                  ],
                                  Expanded(
                                    child: SizedBox(
                                      height: 46,
                                      child: ElevatedButton(
                                        onPressed: () {
                                          final liveUrl = _activeDownloadUrl
                                                  .value.isNotEmpty
                                              ? _activeDownloadUrl.value
                                              : url;
                                          startUpdate(context, liveUrl);
                                        },
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: primaryBg,
                                          foregroundColor: primaryFg,
                                          elevation: 0,
                                          shape: RoundedRectangleBorder(
                                            borderRadius:
                                                BorderRadius.circular(14),
                                          ),
                                        ),
                                        child: Text(
                                          isForce
                                              ? 'update_force_btn'.tr
                                              : 'update_now'.tr,
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w700,
                                            fontSize: 13.5,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                          ],
                        );
                      },
                    ),
                  ),
                );

                if (!PerformanceService.isBlurEnabled) return content;
                return BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
                  child: content,
                );
              },
            ),
          ),
        ),
      ),
      transitionBuilder: (context, anim1, anim2, child) {
        _currentDialogContext = context;
        return ScaleTransition(
          scale: CurvedAnimation(parent: anim1, curve: Curves.easeOutBack),
          child: FadeTransition(opacity: anim1, child: child),
        );
      },
    ).then((_) {
      _isUpdateDialogOpen = false;
      _currentDialogContext = null;
    });
  }
}
