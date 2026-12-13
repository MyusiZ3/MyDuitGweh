import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/firestore_service.dart';
import '../utils/app_theme.dart';
import '../l10n/app_strings.dart';
import '../utils/ui_helper.dart';
import '../widgets/empty_state_widget.dart';
import '../widgets/loading_widget.dart';

class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  static final DateFormat _dateFormat = DateFormat('dd MMM, HH:mm');
  final uid = FirebaseAuth.instance.currentUser?.uid;
  final FirestoreService _firestoreService = FirestoreService();
  final Set<String> _dismissedBroadcasts = {};
  late final Stream<List<Map<String, dynamic>>> _broadcastsStream;
  late final Stream<QuerySnapshot> _userNotifsStream;

  String get _dismissedKey =>
      uid != null ? '${uid}_dismissed_broadcasts' : 'dismissed_broadcasts';

  @override
  void initState() {
    super.initState();
    _broadcastsStream = _firestoreService.getBroadcastsStream();
    _userNotifsStream = FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .collection('notifications')
        .orderBy('timestamp', descending: true)
        .snapshots();
    _loadDismissed();
  }

  Future<void> _loadDismissed() async {
    final prefs = await SharedPreferences.getInstance();
    final list = prefs.getStringList(_dismissedKey) ??
        prefs.getStringList('dismissed_broadcasts') ??
        [];
    if (mounted) setState(() => _dismissedBroadcasts.addAll(list));
  }

  Future<void> _saveDismissed(String id) async {
    final prefs = await SharedPreferences.getInstance();
    _dismissedBroadcasts.add(id);
    await prefs.setStringList(_dismissedKey, _dismissedBroadcasts.toList());
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _markAllAsRead(uid);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textPrimary =
        isDark ? AppColors.textPrimaryDark : AppColors.textPrimary;

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        centerTitle: true,
        title: Text(
          'notif_title'.tr,
          style: TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 17,
            letterSpacing: -0.4,
            color: textPrimary,
          ),
        ),
        leading: IconButton(
          icon: Icon(CupertinoIcons.back, color: textPrimary),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: StreamBuilder<List<Map<String, dynamic>>>(
        stream: _broadcastsStream,
        builder: (context, broadcastSnap) {
          return StreamBuilder<QuerySnapshot>(
            stream: _userNotifsStream,
            builder: (context, notifSnap) {
              if (notifSnap.connectionState == ConnectionState.waiting &&
                  !notifSnap.hasData) {
                return const Center(child: LoadingWidget());
              }

              final List<Map<String, dynamic>> allNotifications = [];

              // 1. Personal App Notifications
              if (notifSnap.hasData) {
                for (final doc in notifSnap.data!.docs) {
                  final raw = doc.data() as Map<String, dynamic>;
                  final data = Map<String, dynamic>.from(raw);
                  data['id'] = doc.id;
                  data['isGlobal'] = false;
                  allNotifications.add(data);
                }
              }

              // 2. Global Broadcasts
              if (broadcastSnap.hasData) {
                for (final b in broadcastSnap.data!) {
                  final bId = b['id'] as String;
                  if (_dismissedBroadcasts.contains(bId)) continue;

                  final copy = Map<String, dynamic>.from(b);
                  copy['isGlobal'] = true;
                  copy['isRead'] = true;
                  allNotifications.add(copy);
                }
              }

              // Sort newest first
              allNotifications.sort((a, b) {
                final t1 =
                    (a['timestamp'] as Timestamp?)?.toDate() ?? DateTime.now();
                final t2 =
                    (b['timestamp'] as Timestamp?)?.toDate() ?? DateTime.now();
                return t2.compareTo(t1);
              });

              if (allNotifications.isEmpty) {
                return _buildEmptyState();
              }

              return ListView.builder(
                physics: const BouncingScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 40),
                itemCount: allNotifications.length,
                itemBuilder: (context, index) {
                  final data = allNotifications[index];
                  final id = data['id'] as String;
                  final isGlobal = data['isGlobal'] == true;

                  final child = isGlobal
                      ? _buildGlobalNotificationCard(context, id, data)
                      : _buildNotificationCard(context, id, data);

                  return RepaintBoundary(
                    child: _buildSwipeable(
                      id: isGlobal ? 'global_$id' : id,
                      child: child,
                      onDismissed: () {
                        HapticFeedback.lightImpact();
                        if (isGlobal) {
                          _saveDismissed(id);
                        } else {
                          FirebaseFirestore.instance
                              .collection('users')
                              .doc(uid)
                              .collection('notifications')
                              .doc(id)
                              .delete();
                        }
                      },
                    ),
                  );
                },
              );
            },
          );
        },
      ),
    );
  }

  Widget _buildSwipeable({
    required String id,
    required Widget child,
    required VoidCallback onDismissed,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final deleteColor =
        isDark ? AppColors.expense : const Color(0xFFDC2626);

    return Dismissible(
      key: Key(id),
      direction: DismissDirection.endToStart,
      dismissThresholds: const {DismissDirection.endToStart: 0.3},
      movementDuration: const Duration(milliseconds: 200),
      onDismissed: (_) => onDismissed(),
      background: const SizedBox.shrink(),
      secondaryBackground: Container(
        alignment: Alignment.centerRight,
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.only(right: 20),
        decoration: BoxDecoration(
          color: deleteColor.withOpacity(0.14),
          borderRadius: BorderRadius.circular(18),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(CupertinoIcons.delete, color: deleteColor, size: 20),
            const SizedBox(height: 2),
            Text(
              'common_delete'.tr,
              style: TextStyle(
                color: deleteColor,
                fontSize: 10,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
      child: child,
    );
  }

  Widget _buildGlobalNotificationCard(
    BuildContext context,
    String id,
    Map<String, dynamic> data,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final type = data['type'] ?? 'info';
    final timestamp =
        (data['timestamp'] as Timestamp?)?.toDate() ?? DateTime.now();
    final surface = isDark ? AppColors.surfaceDark : AppColors.surface;
    final borderColor = isDark ? AppColors.borderDark : AppColors.borderLight;
    final textPrimary =
        isDark ? AppColors.textPrimaryDark : AppColors.textPrimary;
    final textSecondary =
        isDark ? AppColors.textSecondaryDark : AppColors.textSecondary;

    Color accentColor =
        isDark ? AppColors.pastelLavender : const Color(0xFF5E54C8);
    String badgeLabel = 'notif_badge_info'.tr;
    IconData iconData = CupertinoIcons.speaker_2_fill;

    if (type == 'urgent') {
      accentColor = isDark ? AppColors.expense : const Color(0xFFDC2626);
      badgeLabel = 'notif_badge_urgent'.tr;
      iconData = CupertinoIcons.exclamationmark_triangle_fill;
    } else if (type == 'news') {
      accentColor = isDark ? AppColors.pastelSky : const Color(0xFF0284C7);
      badgeLabel = 'notif_badge_news'.tr;
      iconData = CupertinoIcons.sparkles;
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: type == 'urgent'
              ? accentColor.withOpacity(0.35)
              : borderColor,
          width: 0.8,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(iconData, color: accentColor, size: 20),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        data['title'] ?? 'Pengumuman',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 14.5,
                          letterSpacing: -0.2,
                          color: textPrimary,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 7, vertical: 2.5),
                      decoration: BoxDecoration(
                        color: accentColor.withOpacity(isDark ? 0.14 : 0.12),
                        borderRadius: BorderRadius.circular(100),
                      ),
                      child: Text(
                        badgeLabel,
                        style: TextStyle(
                          fontSize: 9,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.4,
                          color: accentColor,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                Text(
                  data['message'] ?? '',
                  style: TextStyle(
                    color: textSecondary,
                    fontSize: 13,
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  _dateFormat.format(timestamp),
                  style: TextStyle(
                    color: textSecondary.withOpacity(0.75),
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildNotificationCard(
    BuildContext context,
    String docId,
    Map<String, dynamic> data,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final type = data['type'] ?? 'info';
    final isRead = data['isRead'] ?? false;
    final timestamp =
        (data['timestamp'] as Timestamp?)?.toDate() ?? DateTime.now();

    final surface = isDark ? AppColors.surfaceDark : AppColors.surface;
    final borderColor = isDark ? AppColors.borderDark : AppColors.borderLight;
    final textPrimary =
        isDark ? AppColors.textPrimaryDark : AppColors.textPrimary;
    final textSecondary =
        isDark ? AppColors.textSecondaryDark : AppColors.textSecondary;
    final unreadDotColor =
        isDark ? AppColors.pastelLime : const Color(0xFF5E54C8);

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: isRead ? surface.withOpacity(isDark ? 0.65 : 0.85) : surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: !isRead
              ? unreadDotColor.withOpacity(isDark ? 0.35 : 0.25)
              : borderColor,
          width: 0.8,
        ),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () => _handleNotificationTap(context, docId, data),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: _buildIcon(type, isDark),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              data['title'] ?? 'Notifikasi',
                              style: TextStyle(
                                fontWeight:
                                    isRead ? FontWeight.w600 : FontWeight.w700,
                                fontSize: 14.5,
                                letterSpacing: -0.2,
                                color: textPrimary,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (!isRead) ...[
                            const SizedBox(width: 8),
                            Container(
                              width: 7,
                              height: 7,
                              decoration: BoxDecoration(
                                color: unreadDotColor,
                                shape: BoxShape.circle,
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        data['message'] ?? '',
                        style: TextStyle(
                          color: textSecondary,
                          fontSize: 13,
                          height: 1.45,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        _dateFormat.format(timestamp),
                        style: TextStyle(
                          color: textSecondary.withOpacity(0.75),
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      if (type == 'invite' && data['status'] == 'pending') ...[
                        const SizedBox(height: 14),
                        _buildActionButtons(context, docId, data),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildIcon(String type, bool isDark) {
    IconData icon;
    Color color;

    switch (type) {
      case 'invite':
        icon = CupertinoIcons.person_add_solid;
        color = isDark ? AppColors.pastelSky : const Color(0xFF0284C7);
        break;
      case 'transaction':
        icon = CupertinoIcons.doc_text_fill;
        color = isDark ? AppColors.income : const Color(0xFF059669);
        break;
      default:
        icon = CupertinoIcons.bell_fill;
        color = isDark ? AppColors.pastelLavender : const Color(0xFF5E54C8);
    }

    return Icon(icon, color: color, size: 20);
  }

  Widget _buildActionButtons(
    BuildContext context,
    String docId,
    Map<String, dynamic> data,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final borderColor = isDark ? AppColors.borderDark : AppColors.borderLight;
    final textSecondary =
        isDark ? AppColors.textSecondaryDark : AppColors.textSecondary;

    return Row(
      children: [
        Expanded(
          child: SizedBox(
            height: 40,
            child: ElevatedButton(
              onPressed: () => _respondToInvite(context, docId, data, true),
              style: ElevatedButton.styleFrom(
                backgroundColor:
                    isDark ? AppColors.pastelLime : AppColors.textPrimary,
                foregroundColor:
                    isDark ? AppColors.textOnPastel : Colors.white,
                elevation: 0,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                minimumSize: const Size(0, 40),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: Text(
                'notif_accept'.tr,
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: SizedBox(
            height: 40,
            child: OutlinedButton(
              onPressed: () => _respondToInvite(context, docId, data, false),
              style: OutlinedButton.styleFrom(
                side: BorderSide(color: borderColor, width: 1),
                foregroundColor: textSecondary,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                minimumSize: const Size(0, 40),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: Text(
                'notif_reject'.tr,
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildEmptyState() {
    return EmptyStateWidget(
      title: 'notif_empty_title'.tr,
      subtitle: 'notif_empty_sub'.tr,
      icon: CupertinoIcons.bell_fill,
      paddingVertical: 60,
    );
  }

  void _handleNotificationTap(
    BuildContext context,
    String docId,
    Map<String, dynamic> data,
  ) {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .collection('notifications')
        .doc(docId)
        .update({'isRead': true});
  }

  Future<void> _respondToInvite(
    BuildContext context,
    String docId,
    Map<String, dynamic> data,
    bool accept,
  ) async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    final walletId = data['walletId'];

    try {
      if (accept) {
        // Logic tambah user ke wallet dengan bukti docId undangan pending (diverifikasi di Firestore Rules)
        await FirebaseFirestore.instance
            .collection('wallets')
            .doc(walletId)
            .update({
          'members': FieldValue.arrayUnion([uid]),
          'lastJoinInviteId': docId,
        });
        if (!context.mounted) return;
        UIHelper.showSuccessSnackBar(
            context, 'Berhasil bergabung dengan dompet');
      } else {
        UIHelper.showSuccessSnackBar(context, 'Undangan ditolak');
      }

      // Update status notifikasi
      await FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .collection('notifications')
          .doc(docId)
          .update({'status': accept ? 'accepted' : 'rejected', 'isRead': true});
    } catch (e) {
      if (context.mounted) {
        UIHelper.showErrorSnackBar(context, 'Gagal menanggapi undangan');
      }
    }
  }

  void _markAllAsRead(String? uid) async {
    if (uid == null) return;
    final unread = await FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .collection('notifications')
        .where('isRead', isEqualTo: false)
        .get();

    if (unread.docs.isEmpty) return;

    final batch = FirebaseFirestore.instance.batch();
    for (final doc in unread.docs) {
      batch.update(doc.reference, {'isRead': true});
    }
    await batch.commit();
  }
}
