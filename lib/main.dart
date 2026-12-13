import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:camera_android/camera_android.dart';
// ignore: depend_on_referenced_packages
import 'package:camera_platform_interface/camera_platform_interface.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'firebase_options.dart';
import 'services/security_service.dart';
import 'services/security_listener_service.dart';
import 'package:my_duit_gweh/services/notification_service.dart';
import 'services/connectivity_service.dart';
import 'utils/app_theme.dart';
import 'utils/theme_manager.dart';
import 'utils/tone_dictionary.dart';
import 'utils/navigator_key.dart';
import 'screens/onboarding_screen.dart';
import 'screens/login_screen.dart';
import 'screens/main_nav.dart';
import 'screens/maintenance_gate_screen.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'services/auth_service.dart';
import 'services/update_service.dart';
import 'screens/security_gate_screen.dart';
import 'services/notif_sync_service.dart';
import 'services/notif_listener_bridge.dart';
import 'screens/suspension_gate_screen.dart';
import 'widgets/loading_widget.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'services/performance_service.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  
  // FIX: Force Camera2 implementation to avoid CameraX "Unsupported value" crash on some devices (like Xiaomi)
  if (defaultTargetPlatform == TargetPlatform.android) {
    CameraPlatform.instance = AndroidCamera();
  }

  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.dark,
    ),
  );

  // Parallelize independent local startup tasks for faster cold start on low-end devices
  await Future.wait([
    initializeDateFormatting('id_ID', null),
    initializeDateFormatting('id', null),
    Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    ),
    ToneManager.loadTone(),
    ThemeManager.init(),
    PerformanceService.init(),
  ]);

  // Start checking internet connection
  ConnectivityService().startMonitoring();

  runApp(const MyDuitGwehApp());

  // Defer non-critical background services until after the first frame renders
  WidgetsBinding.instance.addPostFrameCallback((_) {
    Future(() async {
      await NotifSyncService.init();
      await NotificationService().init();
      await NotifListenerBridge.initOnAppStart();
    });
  });
}

class MyDuitGwehApp extends StatelessWidget {
  const MyDuitGwehApp({super.key});

  @override
  Widget build(BuildContext context) {
    // Keajaiban terjadi di sini: Jika Tone berubah, SELURUH App ikut berubah otomatis!
    return ValueListenableBuilder<AppTone>(
      valueListenable: ToneManager.notifier,
      builder: (context, activeTone, child) {
        return ValueListenableBuilder<ThemeMode>(
          valueListenable: ThemeManager.notifier,
          builder: (context, mode, child) {
            return MaterialApp(
              navigatorKey: navigatorKey,
              title: 'My Duit Gweh',
              debugShowCheckedModeBanner: false,
              theme: AppTheme.lightTheme,
              darkTheme: AppTheme.darkTheme,
              themeMode: mode,
              home: const AuthGate(),
            );
          },
        );
      },
    );
  }
}

class AuthGate extends StatefulWidget {
  const AuthGate({super.key});

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  late Stream<User?> _authStream;
  late final Future<bool> _isSafeFuture;
  Future<bool>? _onboardingFuture;
  String? _lastUserId;

  @override
  void initState() {
    super.initState();
    _authStream = FirebaseAuth.instance.authStateChanges();
    _isSafeFuture = SecurityService.isDeviceSafe();
    _onboardingFuture = _checkOnboarding();
    _lastUserId = FirebaseAuth.instance.currentUser?.uid;
  }

  /// Dipanggil oleh OnboardingScreen saat user selesai onboarding
  void _onOnboardingComplete() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('onboarding_completed', true);
    setState(() {
      _onboardingFuture = Future.value(true);
    });
  }

  Future<bool> _checkOnboarding() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool('onboarding_completed') ?? false;
    } catch (_) {
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<bool>(
      future: _isSafeFuture,
      builder: (context, safetySnapshot) {
        if (safetySnapshot.connectionState == ConnectionState.waiting) {
          return const SplashView();
        }

        if (safetySnapshot.data == false) {
          return const SecurityGateScreen();
        }

        return StreamBuilder<User?>(
          stream: _authStream,
          initialData: FirebaseAuth.instance.currentUser,
          builder: (context, snapshot) {
            final user = snapshot.data;
            debugPrint('--- AUTH GATE LOG: user=$user, connState=${snapshot.connectionState} ---');

            if (snapshot.connectionState == ConnectionState.waiting &&
                user == null) {
              return const SplashView();
            }

            // Jika user berhasil login -> langsung ke dashboard utama tanpa onboarding
            if (user != null) {
              _lastUserId = user.uid;
              debugPrint('--- NAVIGATING TO USER STATUS WRAPPER ---');
              return UserGateWrapper(user: user);
            }

            // Jika user baru saja logout -> reset cache onboarding
            if (_lastUserId != null) {
              _lastUserId = null;
              _onboardingFuture = _checkOnboarding();
            }

            // User belum login (awal masuk atau setelah logout) -> Cek apakah perlu onboarding
            return FutureBuilder<bool>(
              future: _onboardingFuture ??= _checkOnboarding(),
              builder: (context, onbSnapshot) {
                if (onbSnapshot.connectionState == ConnectionState.waiting) {
                  return const SplashView();
                }

                final onboardingDone = onbSnapshot.data ?? false;
                if (!onboardingDone) {
                  debugPrint('--- NAVIGATING TO ONBOARDING ---');
                  return OnboardingScreen(
                    onComplete: _onOnboardingComplete,
                  );
                }

                debugPrint('--- NAVIGATING TO LOGIN SCREEN ---');
                return const LoginScreen();
              },
            );
          },
        );
      },
    );
  }
}

class UserGateWrapper extends StatefulWidget {
  final User user;
  const UserGateWrapper({super.key, required this.user});

  @override
  State<UserGateWrapper> createState() => _UserGateWrapperState();
}

class _UserGateWrapperState extends State<UserGateWrapper> {
  late final Stream<DocumentSnapshot> _userStream;

  @override
  void initState() {
    super.initState();
    _userStream = FirebaseFirestore.instance
        .collection('users')
        .doc(widget.user.uid)
        .snapshots();
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<DocumentSnapshot>(
      stream: _userStream,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const SplashView();
        }

        if (snapshot.hasError || !snapshot.hasData || !snapshot.data!.exists) {
          return MaintenanceGateWrapper(user: widget.user);
        }

        final data = snapshot.data!.data() as Map<String, dynamic>;
        final isDeactivated = data['isDeactivated'] ?? false;
        final untilTimestamp = data['deactivatedUntil'] as Timestamp?;
        final reason =
            data['deactivatedReason'] ?? 'Melanggar Kebijakan Platform.';

        if (isDeactivated) {
          if (untilTimestamp != null) {
            final DateTime until = untilTimestamp.toDate();
            if (DateTime.now().isAfter(until)) {
              return MaintenanceGateWrapper(user: widget.user);
            }
          }

          return SuspensionGateScreen(
            reason: reason,
            until: untilTimestamp?.toDate(),
          );
        }

        return MaintenanceGateWrapper(user: widget.user);
      },
    );
  }
}

class MaintenanceGateWrapper extends StatefulWidget {
  final User user;
  const MaintenanceGateWrapper({super.key, required this.user});

  @override
  State<MaintenanceGateWrapper> createState() => _MaintenanceGateWrapperState();
}

class _MaintenanceGateWrapperState extends State<MaintenanceGateWrapper> {
  late final Stream<DocumentSnapshot> _configStream;
  Future<bool>? _adminFuture;

  @override
  void initState() {
    super.initState();
    _configStream = FirebaseFirestore.instance
        .collection('app_config')
        .doc('global')
        .snapshots();
    _adminFuture = AuthService().isAdmin(uid: widget.user.uid);
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<DocumentSnapshot>(
      stream: _configStream,
      builder: (context, snapshot) {
        debugPrint(
            '--- MAINTENANCE GATE: connState=${snapshot.connectionState}, hasData=${snapshot.hasData}, hasError=${snapshot.hasError} ---');

        if (snapshot.connectionState == ConnectionState.waiting) {
          return const SplashView();
        }

        // Jika error atau dokumen tidak ada, kita harus hati-hati
        if (snapshot.hasError || !snapshot.hasData || !snapshot.data!.exists) {
          final error = snapshot.error?.toString().toLowerCase() ?? '';
          debugPrint(
              '--- MAINTENANCE GATE: Handling error/missing data: $error ---');
          
          // Fallback to MainNav instead of being stuck in SplashView
          return BiometricLockGate(
            uid: widget.user.uid,
            child: const MainNav(),
          );
        }

        final data = snapshot.data!.data() as Map<String, dynamic>;
        final isMaintenance = data['isMaintenance'] ?? false;
        final maintenanceMsg = data['maintenanceMessage'] ??
            'Aplikasi sedang dalam pemeliharaan rutin.';
            
        // Selalu cek admin untuk menyalakan Security Listener di background
        return FutureBuilder<bool>(
          future: _adminFuture,
          builder: (context, adminSnapshot) {
            final isAdmin = adminSnapshot.data ?? false;
            debugPrint('--- AUTH GATE: User=${widget.user.email}, isAdmin=$isAdmin');
            
            if (isAdmin) {
              SecurityListenerService().startListening(widget.user.uid);
            }

            if (!isMaintenance) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                UpdateService.syncUpdateDialog(context, data);
              });
              return BiometricLockGate(
                uid: widget.user.uid,
                child: const MainNav(),
              );
            }

            if (isAdmin) {
              return BiometricLockGate(
                uid: widget.user.uid,
                child: const MainNav(),
              );
            } else {
              return MaintenanceGateScreen(message: maintenanceMsg);
            }
          },
        );
      },
    );
  }
}

class BiometricLockGate extends StatefulWidget {
  final String uid;
  final Widget child;

  const BiometricLockGate({
    super.key,
    required this.uid,
    required this.child,
  });

  @override
  State<BiometricLockGate> createState() => _BiometricLockGateState();
}

class _BiometricLockGateState extends State<BiometricLockGate>
    with WidgetsBindingObserver {
  final SecurityService _securityService = SecurityService();
  bool _isChecking = true;
  bool _isLocked = false;
  bool _isAuthenticating = false;
  bool _wasBackgrounded = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _evaluateLock(triggerPrompt: true);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused && !_isAuthenticating) {
      _wasBackgrounded = true;
    } else if (state == AppLifecycleState.resumed &&
        _wasBackgrounded &&
        !_isAuthenticating) {
      _wasBackgrounded = false;
      _evaluateLock(triggerPrompt: true);
    }
  }

  Future<void> _evaluateLock({required bool triggerPrompt}) async {
    final enabled = await _securityService.isBiometricEnabled(uid: widget.uid);
    if (!mounted) return;
    if (!enabled) {
      setState(() {
        _isChecking = false;
        _isLocked = false;
      });
      return;
    }

    setState(() {
      _isChecking = false;
      _isLocked = true;
    });

    if (triggerPrompt) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _isLocked) _promptUnlock();
      });
    }
  }

  Future<void> _promptUnlock() async {
    if (_isAuthenticating || !mounted) return;
    _isAuthenticating = true;
    try {
      final success = await _securityService.authenticate(
        context,
        failClosedIfUnavailable: true,
      );
      if (mounted && success) {
        setState(() => _isLocked = false);
      }
    } finally {
      _isAuthenticating = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isChecking) {
      return const SplashView();
    }
    if (!_isLocked) {
      return widget.child;
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  width: 88,
                  height: 88,
                  decoration: BoxDecoration(
                    color: AppColors.primary.withOpacity(0.12),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    CupertinoIcons.lock_shield_fill,
                    color: AppColors.primary,
                    size: 42,
                  ),
                ),
                const SizedBox(height: 24),
                Text(
                  'MyDuitGweh Terkunci',
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    color: isDark ? Colors.white : const Color(0xFF18181B),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Verifikasi sidik jari, wajah, atau PIN perangkat untuk mengakses data keuangan Anda.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13.5,
                    color: Theme.of(context).hintColor,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 32),
                SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: ElevatedButton.icon(
                    onPressed: _promptUnlock,
                    icon: const Icon(CupertinoIcons.lock_open_fill, size: 18),
                    label: const Text(
                      'Buka Kunci',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                TextButton(
                  onPressed: () => AuthService().signOut(),
                  child: Text(
                    'Keluar Akun',
                    style: TextStyle(
                      color: Theme.of(context).hintColor,
                      fontWeight: FontWeight.w600,
                    ),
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

class SplashView extends StatelessWidget {
  const SplashView({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: const LoadingWidget(),
    );
  }
}


