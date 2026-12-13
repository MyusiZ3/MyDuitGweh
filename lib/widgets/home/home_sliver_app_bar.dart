import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../../utils/app_theme.dart';
import '../connection_badge.dart';
import '../../utils/tone_dictionary.dart';

class HomeSliverAppBar extends StatelessWidget {
  final User? user;
  final String? greeting;
  final bool isAdmin;
  final bool isSuperAdmin;
  final int unreadBroadcasts;
  final VoidCallback onNotificationsTap;
  final VoidCallback onProfileTap;
  final String uid;

  const HomeSliverAppBar({
    super.key,
    required this.user,
    this.greeting,
    required this.isAdmin,
    required this.isSuperAdmin,
    required this.unreadBroadcasts,
    required this.onNotificationsTap,
    required this.onProfileTap,
    required this.uid,
  });

  // lib/widgets/home/home_sliver_app_bar.dart

  String _getGreetingText() {
    if (greeting != null) return greeting!;
    final hour = DateTime.now().hour;
    if (hour >= 3 && hour < 11) return '${ToneManager.t('greeting_pagi')} ';
    if (hour >= 11 && hour < 15) return '${ToneManager.t('greeting_siang')} ';
    if (hour >= 15 && hour < 18) return '${ToneManager.t('greeting_sore')} ';
    return '${ToneManager.t('greeting_malam')} ';
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textColor = isDark ? Colors.white : const Color(0xFF18181B);
    final subTextColor =
        isDark ? const Color(0xFFA1A1AA) : const Color(0xFF71717A);

    return SliverAppBar(
      pinned: true,
      stretch: true,
      elevation: 0,
      surfaceTintColor: Colors.transparent,
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      expandedHeight: 140,
      collapsedHeight: 70,
      automaticallyImplyLeading: false,
      actions: [
        Padding(
          padding: const EdgeInsets.only(right: 16, top: 8),
          child: Row(
            children: [
              _buildActionButton(
                context,
                icon: CupertinoIcons.bell,
                badgeCount: unreadBroadcasts,
                onTap: onNotificationsTap,
              ),
              const SizedBox(width: 10),
              _buildProfileAvatar(context),
            ],
          ),
        ),
      ],
      flexibleSpace: FlexibleSpaceBar(
        stretchModes: const [
          StretchMode.blurBackground,
        ],
        centerTitle: false,
        titlePadding: EdgeInsets.zero,
        background: Container(
          color: Theme.of(context).scaffoldBackgroundColor,
        ),
        title: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: SafeArea(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.end,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _getGreetingText(),
                  style: TextStyle(
                    fontSize: 14,
                    color: subTextColor,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        _getDisplayName(user),
                        style: TextStyle(
                          fontSize: 28,
                          fontWeight: FontWeight.w800,
                          color: textColor,
                          letterSpacing: -0.8,
                        ),
                        overflow: TextOverflow.ellipsis,
                        maxLines: 1,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _getDisplayName(User? user, {int limit = 20}) {
    String rawName = user?.displayName?.split(' ').first ?? 'Pengguna';
    if (rawName.length > limit) {
      return '${rawName.substring(0, limit)}...';
    }
    return rawName;
  }

  Widget _buildActionButton(
    BuildContext context, {
    required IconData icon,
    required int badgeCount,
    required VoidCallback onTap,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Semantics(
      button: true,
      label: ToneManager.isEnglish ? 'Notifications' : 'Notifikasi',
      child: InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: SizedBox(
          width: 44,
          height: 44,
          child: Center(
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: isDark ? AppColors.surfaceDark : Colors.white,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color:
                          isDark ? AppColors.borderDark : AppColors.borderLight,
                      width: 0.8,
                    ),
                  ),
                  child: Icon(
                    icon,
                    color: isDark
                        ? AppColors.textPrimaryDark
                        : AppColors.textPrimary,
                    size: 19,
                  ),
                ),
                if (badgeCount > 0)
                  Positioned(
                    top: -2,
                    right: -2,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 5, vertical: 2),
                      decoration: const BoxDecoration(
                        color: Color(0xFFEF4444),
                        shape: BoxShape.circle,
                      ),
                      child: Text(
                        badgeCount > 9 ? '9+' : '$badgeCount',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 9,
                          fontWeight: FontWeight.w700,
                        ),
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

  Widget _buildProfileAvatar(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final name = user?.displayName?.trim() ?? '';
    final initial = name.isNotEmpty ? name[0].toUpperCase() : 'U';

    return Semantics(
      button: true,
      label: ToneManager.isEnglish ? 'Open Profile' : 'Buka Profil',
      child: InkWell(
        onTap: onProfileTap,
        customBorder: const CircleBorder(),
        child: ConnectionBadge(
          child: Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: isDark
                  ? AppColors.surfaceVariantDark
                  : const Color(0xFFE4E4E7),
              border: Border.all(
                color: isDark ? AppColors.borderDark : AppColors.borderLight,
                width: 1,
              ),
            ),
            child: ClipOval(
              child: (user?.photoURL != null && user!.photoURL!.isNotEmpty)
                  ? Image(
                      image: ResizeImage(NetworkImage(user!.photoURL!),
                          width: 120),
                      width: 42,
                      height: 42,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => Center(
                        child: Text(
                          initial,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: isDark
                                ? AppColors.textPrimaryDark
                                : AppColors.textPrimary,
                          ),
                        ),
                      ),
                    )
                  : Center(
                      child: Text(
                        initial,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: isDark
                              ? AppColors.textPrimaryDark
                              : AppColors.textPrimary,
                        ),
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}
