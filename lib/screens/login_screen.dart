import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'dart:ui';
import '../services/auth_service.dart';
import '../utils/ui_helper.dart';
import '../utils/tone_dictionary.dart';
import '../widgets/loading_widget.dart';
import '../services/performance_service.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen>
    with TickerProviderStateMixin {
  final AuthService _authService = AuthService();
  bool _isLoading = false;
  bool _isLogin = true;

  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();
  final _nameController = TextEditingController();

  bool _obscurePassword = true;
  bool _obscureConfirmPassword = true;

  late AnimationController _animController;
  late Animation<double> _fadeAnim;
  late Animation<Offset> _slideAnim;

  // Pulse / breathing animation for element_logo
  late AnimationController _pulseController;
  late Animation<double> _pulseOpacity;
  late Animation<double> _pulseScale;

  @override
  void initState() {
    super.initState();
    _animController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 700),
    );
    _fadeAnim = CurvedAnimation(
      parent: _animController,
      curve: Curves.easeOutCubic,
    );
    _slideAnim = Tween<Offset>(
      begin: const Offset(0, 0.05),
      end: Offset.zero,
    ).animate(CurvedAnimation(
      parent: _animController,
      curve: Curves.easeOutCubic,
    ));
    _animController.forward();

    // Relaxed, gentle pulsing / blinking loop for element_logo
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2000),
    )..repeat(reverse: true);

    _pulseOpacity = Tween<double>(begin: 0.25, end: 1.0).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );
    _pulseScale = Tween<double>(begin: 0.96, end: 1.04).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _animController.dispose();
    _pulseController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    _nameController.dispose();
    super.dispose();
  }

  void _submit() async {
    final email = _emailController.text.trim();
    final password = _passwordController.text.trim();
    final confirmPassword = _confirmPasswordController.text.trim();
    final name = _nameController.text.trim();

    if (email.isEmpty ||
        password.isEmpty ||
        (!_isLogin && (name.isEmpty || confirmPassword.isEmpty))) {
      UIHelper.showErrorSnackBar(context, ToneManager.t('snack_login_err'));
      return;
    }

    if (password.length < 6) {
      UIHelper.showErrorSnackBar(context, 'Password minimal 6 karakter!');
      return;
    }

    if (!_isLogin && password != confirmPassword) {
      UIHelper.showErrorSnackBar(context, 'Konfirmasi password tidak sesuai.');
      return;
    }

    setState(() => _isLoading = true);
    try {
      if (_isLogin) {
        await _authService.signInWithEmail(email, password);
        if (mounted) {
          // ignore: use_build_context_synchronously
          UIHelper.showSuccessSnackBar(context, 'Berhasil Masuk!');
        }
      } else {
        await _authService.signUpWithEmail(email, password, name);
        if (mounted) {
          // ignore: use_build_context_synchronously
          UIHelper.showSuccessSnackBar(context, 'Akun berhasil dibuat!');
        }
      }
    } catch (e) {
      if (mounted) UIHelper.showErrorSnackBar(context, e.toString());
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _handleGoogleSignIn() async {
    setState(() => _isLoading = true);
    try {
      final user = await _authService.signInWithGoogle();
      if (user != null && mounted) {
        UIHelper.showSuccessSnackBar(context, 'Login Google Berhasil!');
      }
    } catch (e) {
      if (mounted) {
        UIHelper.showErrorSnackBar(context, 'Gagal terhubung ke Google');
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primaryBg =
        isDark ? const Color(0xFF111113) : const Color(0xFFFAFAFA);

    return Scaffold(
      backgroundColor: primaryBg,
      body: Stack(
        children: [
          SafeArea(
            child: LayoutBuilder(builder: (context, constraints) {
              return SingleChildScrollView(
                physics: const BouncingScrollPhysics(),
                padding:
                    const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                child: ConstrainedBox(
                  constraints:
                      BoxConstraints(minHeight: constraints.maxHeight - 24),
                  child: FadeTransition(
                    opacity: _fadeAnim,
                    child: SlideTransition(
                      position: _slideAnim,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const SizedBox(height: 12),
                              // Frameless enlarged Cat Logo with Pulsing Element & Single-line Headline
                              _buildHeroSection(isDark),
                              const SizedBox(height: 32),
                              // Form Input Fields
                              _buildFormFields(isDark),
                              const SizedBox(height: 24),
                              // Primary Action Button (Solid White / High Contrast Pill)
                              _buildPrimaryButton(isDark),
                              const SizedBox(height: 20),
                              // Or Divider
                              _buildDividerRow(isDark),
                              const SizedBox(height: 20),
                              // Sign in with Google Button matching Image 2
                              _buildGoogleButton(isDark),
                            ],
                          ),
                          // Bottom Switch Row
                          Padding(
                            padding: const EdgeInsets.only(top: 28, bottom: 8),
                            child: _buildSwitchRow(isDark),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            }),
          ),
          // Clean Blur / Performance Loading Overlay
          if (_isLoading)
            Positioned.fill(
              child: PerformanceService.isBlurEnabled
                  ? BackdropFilter(
                      filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                      child: Container(
                        color: isDark
                            ? Colors.black.withOpacity(0.65)
                            : Colors.white.withOpacity(0.65),
                        child: const Center(child: LoadingWidget()),
                      ),
                    )
                  : Container(
                      color: isDark
                          ? Colors.black.withOpacity(0.75)
                          : Colors.white.withOpacity(0.75),
                      child: const Center(child: LoadingWidget()),
                    ),
            ),
        ],
      ),
    );
  }

  // --- HERO SECTION: Frameless Big Cat Logo + Pulsing Element & Single-Line Headline ---
  Widget _buildHeroSection(bool isDark) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Stacked Logo with gentle pulsing element_logo accent
        SizedBox(
          width: 96,
          height: 96,
          child: Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.center,
            children: [
              // Main Cat Logo
              Image.asset(
                'assets/images/logo_app.png',
                width: 96,
                height: 96,
                cacheWidth: 192,
                cacheHeight: 192,
                fit: BoxFit.contain,
                errorBuilder: (context, error, stackTrace) => Icon(
                  CupertinoIcons.sparkles,
                  size: 48,
                  color: isDark ? Colors.white : Colors.black,
                ),
              ),
              // Relaxed Pulsing / Blinking Element Accent (Optimized with ScaleTransition & FadeTransition)
              ScaleTransition(
                scale: _pulseScale,
                child: FadeTransition(
                  opacity: _pulseOpacity,
                  child: Image.asset(
                    'assets/images/element_logo_aligned.png',
                    width: 96,
                    height: 96,
                    cacheWidth: 192,
                    cacheHeight: 192,
                    fit: BoxFit.contain,
                    errorBuilder: (context, error, stackTrace) => Image.asset(
                      'assets/images/element_logo.png',
                      width: 96,
                      height: 96,
                      cacheWidth: 192,
                      cacheHeight: 192,
                      fit: BoxFit.contain,
                      errorBuilder: (c, e, s) => const SizedBox.shrink(),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        // Single line headline as requested ("Hey, Welcome Back" / "Create Your Account")
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 300),
          transitionBuilder: (child, anim) =>
              FadeTransition(opacity: anim, child: child),
          child: Text(
            _isLogin ? 'Hey, Welcome Back' : 'Create Your Account',
            key: ValueKey(_isLogin ? 'login_header' : 'register_header'),
            style: TextStyle(
              fontSize: 26,
              fontWeight: FontWeight.w900,
              color: isDark ? Colors.white : const Color(0xFF18181B),
              letterSpacing: -0.6,
            ),
          ),
        ),
      ],
    );
  }

  // --- FORM FIELDS ---
  Widget _buildFormFields(bool isDark) {
    return AnimatedSize(
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOutCubic,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Name field (Register only)
          if (!_isLogin) ...[
            _buildInput(
              controller: _nameController,
              hint: 'Full Name',
              icon: CupertinoIcons.person,
              isDark: isDark,
            ),
            const SizedBox(height: 14),
          ],
          // Email field
          _buildInput(
            controller: _emailController,
            hint: 'Email ID',
            icon: CupertinoIcons.mail,
            keyboardType: TextInputType.emailAddress,
            isDark: isDark,
          ),
          const SizedBox(height: 14),
          // Password field
          _buildInput(
            controller: _passwordController,
            hint: 'Password',
            icon: CupertinoIcons.lock,
            isPassword: true,
            obscureText: _obscurePassword,
            onToggleVisibility: () =>
                setState(() => _obscurePassword = !_obscurePassword),
            isDark: isDark,
          ),
          // Confirm Password field (Register only)
          if (!_isLogin) ...[
            const SizedBox(height: 14),
            _buildInput(
              controller: _confirmPasswordController,
              hint: 'Confirm Password',
              icon: CupertinoIcons.lock_shield,
              isPassword: true,
              obscureText: _obscureConfirmPassword,
              onToggleVisibility: () => setState(
                  () => _obscureConfirmPassword = !_obscureConfirmPassword),
              isDark: isDark,
            ),
          ],
          // Forgot Password Link
          if (_isLogin) ...[
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerRight,
              child: GestureDetector(
                onTap: _showForgotPass,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Text(
                    'Forgot password?',
                    style: TextStyle(
                      color: isDark
                          ? const Color(0xFFA1A1AA)
                          : const Color(0xFF71717A),
                      fontWeight: FontWeight.w500,
                      fontSize: 13,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildInput({
    required TextEditingController controller,
    required String hint,
    required IconData icon,
    required bool isDark,
    bool isPassword = false,
    bool? obscureText,
    VoidCallback? onToggleVisibility,
    TextInputType? keyboardType,
  }) {
    final inputBg = isDark ? const Color(0xFF1E1E22) : const Color(0xFFF4F4F5);
    final borderColor =
        isDark ? const Color(0xFF2C2C32) : const Color(0xFFE4E4E7);

    return Container(
      height: 54,
      decoration: BoxDecoration(
        color: inputBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: borderColor, width: 1.0),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Icon(
            icon,
            color: isDark ? const Color(0xFF71717A) : const Color(0xFFA1A1AA),
            size: 20,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: TextField(
              controller: controller,
              obscureText: obscureText ?? false,
              keyboardType: keyboardType,
              cursorColor: isDark ? Colors.white : const Color(0xFF18181B),
              style: TextStyle(
                fontWeight: FontWeight.w500,
                fontSize: 15,
                color: isDark ? Colors.white : const Color(0xFF18181B),
              ),
              decoration: InputDecoration(
                filled: false,
                fillColor: Colors.transparent,
                hintText: hint,
                hintStyle: TextStyle(
                  color: isDark
                      ? const Color(0xFF71717A)
                      : const Color(0xFFA1A1AA),
                  fontSize: 14,
                  fontWeight: FontWeight.w400,
                ),
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                disabledBorder: InputBorder.none,
                errorBorder: InputBorder.none,
                focusedErrorBorder: InputBorder.none,
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(vertical: 14),
              ),
            ),
          ),
          if (isPassword)
            GestureDetector(
              onTap: onToggleVisibility,
              behavior: HitTestBehavior.opaque,
              child: Padding(
                padding: const EdgeInsets.only(left: 8),
                child: Icon(
                  obscureText! ? CupertinoIcons.eye_slash : CupertinoIcons.eye,
                  color: isDark
                      ? const Color(0xFF71717A)
                      : const Color(0xFFA1A1AA),
                  size: 20,
                ),
              ),
            ),
        ],
      ),
    );
  }

  // --- PRIMARY ACTION BUTTON (Solid Pill) ---
  Widget _buildPrimaryButton(bool isDark) {
    final btnBg = isDark ? Colors.white : const Color(0xFF18181B);
    final textColor = isDark ? const Color(0xFF18181B) : Colors.white;

    return SizedBox(
      width: double.infinity,
      height: 54,
      child: ElevatedButton(
        onPressed: _isLoading ? null : _submit,
        style: ElevatedButton.styleFrom(
          backgroundColor: btnBg,
          foregroundColor: textColor,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(28),
          ),
        ),
        child: Text(
          _isLogin ? 'Sign In' : 'Sign Up',
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.3,
            color: textColor,
          ),
        ),
      ),
    );
  }

  // --- OR DIVIDER ---
  Widget _buildDividerRow(bool isDark) {
    final lineDividerColor = isDark
        ? Colors.white.withOpacity(0.08)
        : Colors.black.withOpacity(0.08);

    return Row(
      children: [
        Expanded(child: Divider(color: lineDividerColor, thickness: 1)),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(
            'or',
            style: TextStyle(
              color: isDark ? const Color(0xFF71717A) : const Color(0xFFA1A1AA),
              fontSize: 13,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
        Expanded(child: Divider(color: lineDividerColor, thickness: 1)),
      ],
    );
  }

  // --- GOOGLE SIGN IN BUTTON (Matching Image 2) ---
  Widget _buildGoogleButton(bool isDark) {
    final btnBg = isDark ? const Color(0xFF19191C) : Colors.white;
    final borderColor = isDark
        ? Colors.white.withOpacity(0.12)
        : Colors.black.withOpacity(0.08);

    return SizedBox(
      width: double.infinity,
      height: 54,
      child: OutlinedButton(
        onPressed: _isLoading ? null : _handleGoogleSignIn,
        style: OutlinedButton.styleFrom(
          backgroundColor: btnBg,
          side: BorderSide(color: borderColor, width: 1.2),
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(28),
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Image.asset(
              'assets/images/google_logo.png',
              width: 20,
              height: 20,
              fit: BoxFit.contain,
              errorBuilder: (context, error, stackTrace) => Icon(
                CupertinoIcons.globe,
                size: 20,
                color: isDark ? Colors.white : Colors.black,
              ),
            ),
            const SizedBox(width: 12),
            Text(
              'Sign in with Google',
              style: TextStyle(
                color: isDark ? Colors.white : const Color(0xFF18181B),
                fontSize: 15,
                fontWeight: FontWeight.w600,
                letterSpacing: -0.2,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // --- SWITCH FOOTER ROW ---
  Widget _buildSwitchRow(bool isDark) {
    return Center(
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            _isLogin ? "Don't have an account?" : 'Already have an account?',
            style: TextStyle(
              color: isDark ? const Color(0xFF71717A) : const Color(0xFFA1A1AA),
              fontSize: 14,
              fontWeight: FontWeight.w400,
            ),
          ),
          const SizedBox(width: 6),
          GestureDetector(
            onTap: () {
              HapticFeedback.selectionClick();
              setState(() => _isLogin = !_isLogin);
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
              child: Text(
                _isLogin ? 'Sign up' : 'Sign in',
                style: TextStyle(
                  color: isDark ? Colors.white : const Color(0xFF18181B),
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  decoration: TextDecoration.underline,
                  decorationColor:
                      isDark ? Colors.white : const Color(0xFF18181B),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _showForgotPass() {
    final emailController =
        TextEditingController(text: _emailController.text.trim());
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accentPastel = const Color(0xFF6366F1); // Brand Periwinkle Blue

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: isDark ? const Color(0xFF18181B) : Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (context) {
        final viewInsetsBottom = MediaQuery.of(context).viewInsets.bottom;
        final safeBottom = MediaQuery.of(context).padding.bottom;

        return Padding(
          padding: EdgeInsets.fromLTRB(
            24,
            12,
            24,
            viewInsetsBottom +
                (viewInsetsBottom > 0
                    ? 16
                    : (safeBottom > 0 ? safeBottom + 16 : 24)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Top drag indicator handle
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: isDark
                        ? const Color(0xFF3F3F46)
                        : const Color(0xFFE4E4E7),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              // Header Row with Icon Badge
              Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: accentPastel.withOpacity(0.12),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      CupertinoIcons.lock_shield_fill,
                      color: accentPastel,
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Reset Password',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color:
                                isDark ? Colors.white : const Color(0xFF18181B),
                            letterSpacing: -0.4,
                          ),
                        ),
                        Text(
                          'Kirim tautan pemulihan ke email kamu',
                          style: TextStyle(
                            fontSize: 12,
                            color: isDark
                                ? const Color(0xFFA1A1AA)
                                : const Color(0xFF71717A),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              Text(
                'Email Akun',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: isDark
                      ? const Color(0xFFE4E4E7)
                      : const Color(0xFF3F3F46),
                ),
              ),
              const SizedBox(height: 6),
              Container(
                decoration: BoxDecoration(
                  color: isDark
                      ? const Color(0xFF27272A)
                      : const Color(0xFFF4F4F5),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: isDark
                        ? Colors.white.withOpacity(0.08)
                        : Colors.black.withOpacity(0.06),
                  ),
                ),
                child: TextField(
                  controller: emailController,
                  keyboardType: TextInputType.emailAddress,
                  style: TextStyle(
                    fontWeight: FontWeight.w500,
                    fontSize: 15,
                    color: isDark ? Colors.white : const Color(0xFF18181B),
                  ),
                  decoration: InputDecoration(
                    filled: false,
                    fillColor: Colors.transparent,
                    hintText: 'nama@email.com',
                    hintStyle: TextStyle(
                      color: isDark
                          ? const Color(0xFF71717A)
                          : const Color(0xFFA1A1AA),
                      fontSize: 14,
                    ),
                    prefixIcon: Icon(
                      CupertinoIcons.mail,
                      color: isDark
                          ? const Color(0xFFA1A1AA)
                          : const Color(0xFF71717A),
                      size: 18,
                    ),
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    contentPadding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                ),
              ),
              const SizedBox(height: 24),
              SizedBox(
                width: double.infinity,
                height: 52,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor:
                        isDark ? Colors.white : const Color(0xFF18181B),
                    foregroundColor:
                        isDark ? const Color(0xFF18181B) : Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(28),
                    ),
                  ),
                  onPressed: () async {
                    final targetEmail = emailController.text.trim();
                    if (targetEmail.isEmpty) {
                      UIHelper.showErrorSnackBar(
                          context, 'Masukkan alamat email Anda.');
                      return;
                    }
                    final nav = Navigator.of(context);
                    nav.pop();

                    if (!mounted) return;
                    setState(() => _isLoading = true);
                    try {
                      await _authService.sendPasswordResetEmail(targetEmail);
                      if (!mounted) return;
                      // ignore: use_build_context_synchronously
                      UIHelper.showSuccessSnackBar(this.context,
                          'Tautan reset password dikirim ke $targetEmail');
                    } catch (e) {
                      if (!mounted) return;
                      // ignore: use_build_context_synchronously
                      UIHelper.showErrorSnackBar(this.context, e.toString());
                    } finally {
                      if (mounted) setState(() => _isLoading = false);
                    }
                  },
                  child: Text(
                    'Kirim Link Reset Password',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.3,
                      color: isDark ? const Color(0xFF18181B) : Colors.white,
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
