import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum GraphicMode {
  auto,        // Otomatis sesuai spek HP (Helio G90T dll -> mode hemat)
  quality,     // Kualitas Penuh (Blur & Glassmorphic)
  performance, // Performa Maksimal (Tanpa Blur, Hemat Baterai & Mulus)
}

class PerformanceService {
  static const MethodChannel _channel =
      MethodChannel('com.myduitgweh/performance');
  static const String _prefGraphicMode = 'app_graphic_mode';

  static GraphicMode _currentMode = GraphicMode.auto;
  static bool _isLowMidEndDetected = false;
  static int _totalRamMb = 0;
  static String _detectedChipName = 'Standar';
  static String _deviceModel = '';

  static final ValueNotifier<bool> isBlurEnabledNotifier =
      ValueNotifier<bool>(true);

  static GraphicMode get currentMode => _currentMode;
  static bool get isBlurEnabled => isBlurEnabledNotifier.value;
  static bool get isLowMidEndDetected => _isLowMidEndDetected;
  static int get totalRamMb => _totalRamMb;
  static String get detectedChipName => _detectedChipName;
  static String get deviceModel => _deviceModel;

  /// Inisialisasi awal saat aplikasi dibuka
  static Future<void> init() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedMode = prefs.getString(_prefGraphicMode) ?? 'auto';

      switch (savedMode) {
        case 'quality':
          _currentMode = GraphicMode.quality;
          break;
        case 'performance':
          _currentMode = GraphicMode.performance;
          break;
        default:
          _currentMode = GraphicMode.auto;
      }

      if (!kIsWeb && Platform.isAndroid) {
        try {
          final result = await _channel
              .invokeMapMethod<String, dynamic>('getDevicePerformanceInfo');
          if (result != null) {
            _isLowMidEndDetected = result['isLowMidEnd'] as bool? ?? false;
            _totalRamMb = result['totalRamMb'] as int? ?? 0;
            _detectedChipName =
                result['detectedChipName'] as String? ?? 'Standar';
            _deviceModel = result['deviceModel'] as String? ?? '';
          }
        } catch (e) {
          debugPrint('Performance profiling error: $e');
        }
      }

      _updateBlurState();
      debugPrint(
          'PerformanceService: Mode=$_currentMode, isLowMidEnd=$_isLowMidEndDetected, Chip=$_detectedChipName, Blur=$isBlurEnabled');
    } catch (e) {
      debugPrint('PerformanceService init error: $e');
    }
  }

  /// Ubah mode grafis (disimpan ke SharedPreferences)
  static Future<void> setGraphicMode(GraphicMode mode) async {
    _currentMode = mode;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefGraphicMode, mode.name);
    _updateBlurState();
  }

  static void _updateBlurState() {
    switch (_currentMode) {
      case GraphicMode.quality:
        isBlurEnabledNotifier.value = true;
        break;
      case GraphicMode.performance:
        isBlurEnabledNotifier.value = false;
        break;
      case GraphicMode.auto:
        isBlurEnabledNotifier.value = !_isLowMidEndDetected;
        break;
    }
  }

  /// Label informatif untuk ditampilkan di UI menu profil
  static String getStatusLabel() {
    if (_currentMode == GraphicMode.auto) {
      if (_isLowMidEndDetected) {
        return 'Otomatis: Mode Ringan ($detectedChipName)';
      } else {
        return 'Otomatis: Efek Penuh ($detectedChipName)';
      }
    } else if (_currentMode == GraphicMode.quality) {
      return 'Kualitas Tinggi (Efek Blur Aktif)';
    } else {
      return 'Performa Tinggi (Tanpa Blur)';
    }
  }
}

