import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:intl/intl.dart';
import '../utils/app_theme.dart';
import '../utils/ui_helper.dart';
import '../services/firestore_service.dart';
import '../utils/tone_dictionary.dart';
import '../l10n/app_strings.dart';

class EditProfileScreen extends StatefulWidget {
  const EditProfileScreen({super.key});

  @override
  State<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends State<EditProfileScreen> {
  final _firestoreService = FirestoreService();
  final _nameController = TextEditingController();
  final _occupationController = TextEditingController();

  bool _isLoading = false;
  bool _isEditing = false;
  String _gender = 'Prefer not to say'; // Default value
  DateTime? _dateOfBirth;

  @override
  void initState() {
    super.initState();
    _loadUserProfile();
  }

  Future<void> _loadUserProfile() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user != null) {
      // Langsung munculin data lokal dari FirebaseAuth tanpa loading
      setState(() {
        _nameController.text = user.displayName ?? '';
      });

      // Ambil sisa data (gender, pekerjaan, tgl lahir) dari Firestore di latar
      try {
        final userInfo = await _firestoreService.getUserInfo(user.uid);
        if (userInfo != null && mounted) {
          setState(() {
            if (userInfo.containsKey('gender')) {
              _gender = userInfo['gender'];
            }
            if (userInfo.containsKey('occupation')) {
              _occupationController.text = userInfo['occupation'];
            }
            if (userInfo.containsKey('dateOfBirth')) {
              final dobData = userInfo['dateOfBirth'];
              if (dobData != null) {
                if (dobData is String) {
                  _dateOfBirth = DateTime.tryParse(dobData);
                } else {
                  _dateOfBirth = dobData.toDate();
                }
              }
            }
          });
        }
      } catch (e) {
        debugPrint('Error loading profile: $e');
      }
    }
  }

  Future<void> _pickDateOfBirth() async {
    if (!_isEditing) return;

    final picked = await showDatePicker(
      context: context,
      initialDate: _dateOfBirth ??
          DateTime.now().subtract(const Duration(days: 365 * 20)),
      firstDate: DateTime(1900),
      lastDate: DateTime.now(),
      builder: (context, child) {
        final isDark = Theme.of(context).brightness == Brightness.dark;
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: Theme.of(context).colorScheme.copyWith(
                  primary: isDark ? AppColors.pastelLime : AppColors.textPrimary,
                  onPrimary: isDark ? AppColors.textOnPastel : Colors.white,
                ),
          ),
          child: child!,
        );
      },
    );

    if (picked != null) {
      setState(() {
        _dateOfBirth = picked;
      });
    }
  }

  Future<void> _saveProfile() async {
    final newName = _nameController.text.trim();
    final newOccupation = _occupationController.text.trim();
    if (newName.isEmpty) {
      UIHelper.showErrorSnackBar(context, ToneManager.t('error_empty_field'));
      return;
    }

    setState(() => _isLoading = true);
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user != null) {
        await user.updateDisplayName(newName);

        final data = {
          'displayName': newName,
          'gender': _gender,
          'occupation': newOccupation,
        };

        if (_dateOfBirth != null) {
          data['dateOfBirth'] = _dateOfBirth!.toIso8601String();
        }

        await _firestoreService.updateUserProfile(user.uid, data);

        if (mounted) {
          setState(() {
            _isEditing = false;
          });
          UIHelper.showSuccessSnackBar(
              context, ToneManager.t('success_update_profile'));
        }
      }
    } catch (e) {
      if (mounted) {
        UIHelper.showErrorSnackBar(
          context,
          'toast_profile_update_failed'.trParams({'error': '$e'}),
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Widget _buildCupertinoTile({
    required IconData icon,
    required String title,
    required Widget child,
    required Color iconColor,
    bool showBorder = true,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      decoration: BoxDecoration(
        border: showBorder
            ? Border(
                bottom: BorderSide(
                  color: isDark ? AppColors.borderDark : AppColors.borderLight,
                  width: 0.8,
                ),
              )
            : null,
      ),
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        children: [
          Icon(icon, color: iconColor, size: 19),
          const SizedBox(width: 14),
          SizedBox(
            width: 105,
            child: Text(
              title,
              style: TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w600,
                color:
                    isDark ? AppColors.textPrimaryDark : AppColors.textPrimary,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Align(
              alignment: Alignment.centerRight,
              child: child,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFormField(TextEditingController controller, String hint) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final focusColor =
        isDark ? AppColors.pastelLime : AppColors.textPrimary;

    return TextFormField(
      controller: controller,
      readOnly: !_isEditing,
      textAlign: TextAlign.right,
      style: TextStyle(
        fontSize: 14.5,
        fontWeight: FontWeight.w500,
        color: _isEditing
            ? (isDark ? AppColors.textPrimaryDark : AppColors.textPrimary)
            : (isDark ? AppColors.textSecondaryDark : AppColors.textSecondary),
      ),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: TextStyle(
          color: (isDark
                  ? AppColors.textSecondaryDark
                  : AppColors.textSecondary)
              .withOpacity(0.6),
        ),
        filled: _isEditing,
        fillColor: _isEditing
            ? (isDark ? AppColors.surfaceVariantDark : const Color(0xFFF4F4F5))
            : Colors.transparent,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: focusColor, width: 1.4),
        ),
        isDense: true,
        contentPadding: EdgeInsets.symmetric(
          horizontal: _isEditing ? 12 : 0,
          vertical: _isEditing ? 8 : 4,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textPrimary =
        isDark ? AppColors.textPrimaryDark : AppColors.textPrimary;
    final textSecondary =
        isDark ? AppColors.textSecondaryDark : AppColors.textSecondary;
    final surface = isDark ? AppColors.surfaceDark : AppColors.surface;
    final borderColor = isDark ? AppColors.borderDark : AppColors.borderLight;
    final actionColor = isDark ? AppColors.pastelLime : AppColors.textPrimary;
    final photoUrl = FirebaseAuth.instance.currentUser?.photoURL;

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        title: Text(
          ToneManager.t('profile_title'),
          style: TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 17,
            letterSpacing: -0.4,
            color: textPrimary,
          ),
        ),
        backgroundColor: Colors.transparent,
        elevation: 0,
        centerTitle: true,
        leading: IconButton(
          icon: Icon(CupertinoIcons.back, color: textPrimary),
          onPressed: () => Navigator.pop(context),
        ),
        actions: [
          if (!_isEditing)
            CupertinoButton(
              padding: const EdgeInsets.only(right: 16),
              onPressed: () => setState(() => _isEditing = true),
              child: Text(
                ToneManager.t('profile_edit_btn'),
                style: TextStyle(
                  color: actionColor,
                  fontWeight: FontWeight.w700,
                  fontSize: 15,
                ),
              ),
            ),
          if (_isEditing)
            CupertinoButton(
              padding: const EdgeInsets.only(right: 16),
              onPressed: () {
                setState(() => _isEditing = false);
                _loadUserProfile();
              },
              child: Text(
                ToneManager.t('profile_cancel_btn'),
                style: TextStyle(
                  color: isDark ? AppColors.expense : const Color(0xFFDC2626),
                  fontWeight: FontWeight.w600,
                  fontSize: 15,
                ),
              ),
            ),
        ],
      ),
      body: _isLoading
          ? Center(
              child: CircularProgressIndicator(color: actionColor))
          : SingleChildScrollView(
              physics: const BouncingScrollPhysics(),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
                child: Column(
                  children: [
                    // Profile Header section
                    Center(
                      child: Column(
                        children: [
                          Container(
                            width: 88,
                            height: 88,
                            decoration: BoxDecoration(
                              color: isDark
                                  ? AppColors.surfaceVariantDark
                                  : const Color(0xFFE4E4E7),
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: borderColor,
                                width: 1.2,
                              ),
                            ),
                            child: photoUrl != null && photoUrl.isNotEmpty
                                ? ClipOval(
                                    child: Image(
                                      image: ResizeImage(
                                        NetworkImage(photoUrl),
                                        width: 240,
                                      ),
                                      width: 88,
                                      height: 88,
                                      fit: BoxFit.cover,
                                    ),
                                  )
                                : Icon(
                                    CupertinoIcons.person_fill,
                                    size: 40,
                                    color: textSecondary,
                                  ),
                          ),
                          const SizedBox(height: 16),
                          Text(
                            _nameController.text.isNotEmpty
                                ? _nameController.text
                                : ToneManager.t('nav_profile'),
                            style: TextStyle(
                              fontSize: 21,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.5,
                              color: textPrimary,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            FirebaseAuth.instance.currentUser?.email ?? '',
                            style: TextStyle(
                              fontSize: 13.5,
                              color: textSecondary,
                            ),
                          ),
                          const SizedBox(height: 24),
                        ],
                      ),
                    ),

                    // Information Card
                    Container(
                      decoration: BoxDecoration(
                        color: surface,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: borderColor, width: 0.8),
                      ),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 4),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _buildCupertinoTile(
                            icon: CupertinoIcons.person_fill,
                            title: ToneManager.t('profile_label_name'),
                            iconColor: isDark
                                ? AppColors.pastelSky
                                : const Color(0xFF0284C7),
                            child: _buildFormField(_nameController,
                                ToneManager.t('profile_hint_name')),
                          ),
                          _buildCupertinoTile(
                            icon: CupertinoIcons.person_2_fill,
                            title: ToneManager.t('profile_label_gender'),
                            iconColor: isDark
                                ? AppColors.pastelLavender
                                : const Color(0xFF5E54C8),
                            child: _isEditing
                                ? DropdownButtonHideUnderline(
                                    child: DropdownButton<String>(
                                      value: _gender,
                                      isExpanded: false,
                                      alignment: Alignment.centerRight,
                                      icon: Icon(
                                        CupertinoIcons.chevron_down,
                                        size: 14,
                                        color: textSecondary,
                                      ),
                                      style: TextStyle(
                                        fontSize: 14.5,
                                        fontWeight: FontWeight.w500,
                                        color: textPrimary,
                                      ),
                                      dropdownColor: isDark
                                          ? AppColors.surfaceVariantDark
                                          : Colors.white,
                                      borderRadius: BorderRadius.circular(14),
                                      items: const [
                                        DropdownMenuItem(
                                          value: 'Prefer not to say',
                                          child: Text('Tidak ditentukan'),
                                        ),
                                        DropdownMenuItem(
                                          value: 'Laki-laki',
                                          child: Text('Laki-laki'),
                                        ),
                                        DropdownMenuItem(
                                          value: 'Perempuan',
                                          child: Text('Perempuan'),
                                        ),
                                      ],
                                      onChanged: (val) {
                                        if (val != null) {
                                          setState(() => _gender = val);
                                        }
                                      },
                                    ),
                                  )
                                : Padding(
                                    padding:
                                        const EdgeInsets.symmetric(vertical: 6),
                                    child: Text(
                                      _gender == 'Prefer not to say'
                                          ? 'Tidak ditentukan'
                                          : _gender,
                                      textAlign: TextAlign.right,
                                      style: TextStyle(
                                        fontSize: 14.5,
                                        fontWeight: FontWeight.w500,
                                        color: textSecondary,
                                      ),
                                    ),
                                  ),
                          ),
                          _buildCupertinoTile(
                            icon: CupertinoIcons.calendar,
                            title: ToneManager.t('profile_label_dob'),
                            iconColor: isDark
                                ? AppColors.pastelAmber
                                : const Color(0xFFD97706),
                            child: InkWell(
                              onTap: _pickDateOfBirth,
                              borderRadius: BorderRadius.circular(8),
                              child: Padding(
                                padding: EdgeInsets.symmetric(
                                  horizontal: _isEditing ? 10 : 0,
                                  vertical: 6,
                                ),
                                child: Text(
                                  _dateOfBirth != null
                                      ? DateFormat('dd MMM yyyy')
                                          .format(_dateOfBirth!)
                                      : ToneManager.t('profile_hint_dob'),
                                  textAlign: TextAlign.right,
                                  style: TextStyle(
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w500,
                                    color: _dateOfBirth == null
                                        ? textSecondary.withOpacity(0.6)
                                        : (_isEditing
                                            ? actionColor
                                            : textSecondary),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          _buildCupertinoTile(
                            icon: CupertinoIcons.briefcase_fill,
                            title: ToneManager.t('profile_label_job'),
                            iconColor: isDark
                                ? AppColors.pastelMint
                                : const Color(0xFF059669),
                            showBorder: false,
                            child: _buildFormField(_occupationController,
                                ToneManager.t('profile_hint_job')),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 24),

                    if (_isEditing)
                      SizedBox(
                        width: double.infinity,
                        height: 50,
                        child: ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: isDark
                                ? AppColors.pastelLime
                                : AppColors.textPrimary,
                            foregroundColor:
                                isDark ? AppColors.textOnPastel : Colors.white,
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          onPressed: _isLoading ? null : _saveProfile,
                          child: _isLoading
                              ? SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.2,
                                    color: isDark
                                        ? AppColors.textOnPastel
                                        : Colors.white,
                                  ),
                                )
                              : Text(
                                  ToneManager.t('profile_save_btn'),
                                  style: const TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: -0.2,
                                  ),
                                ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
    );
  }
}
