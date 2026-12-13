import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'firestore_service.dart';
import 'notif_recognition_service.dart';

enum AutoRecordMode {
  auto,   // Immediately record to Firestore
  manual, // Hold in pending ACC queue on Home until user approves
}

class PendingAutoTx {
  final String id;
  final double amount;
  final bool isIncome;
  final String sourceApp;
  final String description;
  final String category;
  final String? walletId;
  final String? refId;
  final DateTime timestamp;

  PendingAutoTx({
    required this.id,
    required this.amount,
    required this.isIncome,
    required this.sourceApp,
    required this.description,
    required this.category,
    this.walletId,
    this.refId,
    required this.timestamp,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'amount': amount,
        'isIncome': isIncome,
        'sourceApp': sourceApp,
        'description': description,
        'category': category,
        'walletId': walletId,
        'refId': refId,
        'timestamp': timestamp.millisecondsSinceEpoch,
      };

  factory PendingAutoTx.fromJson(Map<String, dynamic> json) {
    return PendingAutoTx(
      id: json['id']?.toString() ?? '',
      amount: (json['amount'] as num?)?.toDouble() ?? 0,
      isIncome: json['isIncome'] == true,
      sourceApp: json['sourceApp']?.toString() ?? 'Bank',
      description: json['description']?.toString() ?? '',
      category: json['category']?.toString() ?? 'Belanja',
      walletId: json['walletId']?.toString(),
      refId: json['refId']?.toString(),
      timestamp: DateTime.fromMillisecondsSinceEpoch(
        (json['timestamp'] as int?) ?? DateTime.now().millisecondsSinceEpoch,
      ),
    );
  }
}

/// Central ingestion, deduplication, wallet-mapping, and Auto/Manual ACC manager
/// for automatic bank & e-wallet transactions.
class AutoTransactionService {
  static final ValueNotifier<List<PendingAutoTx>> pendingNotifier =
      ValueNotifier<List<PendingAutoTx>>([]);

  // In-memory recent fingerprints: key -> epochMillis
  static final Map<String, int> _recentFingerprints = {};
  static const int _dedupWindowMs = 5 * 60 * 1000; // 5 minutes

  static String _enabledKey(String uid) => 'auto_bank_enabled_$uid';
  static String _modeKey(String uid) => 'auto_bank_mode_$uid';
  static String _mappingKey(String uid) => 'auto_bank_wallet_map_$uid';
  static String _pendingKey(String uid) => 'auto_bank_pending_$uid';
  static String _dedupKey(String uid) => 'auto_bank_dedup_$uid';

  static Future<bool> isEnabled(String uid) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_enabledKey(uid)) ?? true;
  }

  static Future<void> setEnabled(String uid, bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_enabledKey(uid), enabled);
  }

  static Future<AutoRecordMode> getMode(String uid) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_modeKey(uid));
    return raw == 'manual' ? AutoRecordMode.manual : AutoRecordMode.auto;
  }

  static Future<void> setMode(String uid, AutoRecordMode mode) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _modeKey(uid),
      mode == AutoRecordMode.manual ? 'manual' : 'auto',
    );
  }

  static Future<Map<String, String>> getWalletMapping(String uid) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_mappingKey(uid));
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      return decoded.map((k, v) => MapEntry(k, v.toString()));
    } catch (_) {
      return {};
    }
  }

  static Future<void> setWalletForBank(
    String uid,
    String bankName,
    String? walletId,
  ) async {
    final map = await getWalletMapping(uid);
    if (walletId == null || walletId.isEmpty) {
      map.remove(bankName);
    } else {
      map[bankName] = walletId;
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_mappingKey(uid), jsonEncode(map));
  }

  static Future<void> loadPending(String uid) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_pendingKey(uid));
    if (raw == null || raw.isEmpty) {
      pendingNotifier.value = [];
      return;
    }
    try {
      final list = (jsonDecode(raw) as List)
          .whereType<Map<String, dynamic>>()
          .map(PendingAutoTx.fromJson)
          .toList();
      pendingNotifier.value = list;
    } catch (_) {
      pendingNotifier.value = [];
    }
  }

  static Future<void> _savePending(String uid, List<PendingAutoTx> list) async {
    pendingNotifier.value = List<PendingAutoTx>.from(list);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _pendingKey(uid),
      jsonEncode(list.map((e) => e.toJson()).toList()),
    );
  }

  /// Checks 2-layer deduplication (Ref ID + ±5 min fingerprint)
  static Future<bool> _isDuplicate(
    String uid,
    TransactionData tx,
  ) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final prefs = await SharedPreferences.getInstance();

    if (_recentFingerprints.isEmpty) {
      final savedRaw = prefs.getString(_dedupKey(uid));
      if (savedRaw != null && savedRaw.isNotEmpty) {
        try {
          final map = jsonDecode(savedRaw) as Map<String, dynamic>;
          map.forEach((k, v) {
            if (v is int && now - v < _dedupWindowMs) {
              _recentFingerprints[k] = v;
            }
          });
        } catch (_) {}
      }
    }

    // Prune expired fingerprints
    _recentFingerprints.removeWhere((_, ts) => now - ts >= _dedupWindowMs);

    final fuzzyKey =
        '${tx.sourceApp.toLowerCase()}_${tx.isIncome ? 'in' : 'out'}_${tx.amount.round()}';
    final refKey =
        (tx.refId != null && tx.refId!.isNotEmpty) ? 'ref_${tx.refId}' : null;

    if ((refKey != null && _recentFingerprints.containsKey(refKey)) ||
        _recentFingerprints.containsKey(fuzzyKey)) {
      debugPrint('AutoTransactionService: Duplicate skipped ($fuzzyKey)');
      return true;
    }

    _recentFingerprints[fuzzyKey] = now;
    if (refKey != null) _recentFingerprints[refKey] = now;
    await prefs.setString(_dedupKey(uid), jsonEncode(_recentFingerprints));
    return false;
  }

  /// Main ingestion entry point from Notification Listener (Track A)
  static Future<void> ingestFromNotification({
    required String uid,
    required TransactionData tx,
  }) async {
    final enabled = await isEnabled(uid);
    if (!enabled) {
      debugPrint('AutoTransactionService: Disabled by user preference.');
      return;
    }

    if (await _isDuplicate(uid, tx)) return;

    final mapping = await getWalletMapping(uid);
    final mappedWalletId = mapping[tx.sourceApp];
    final mode = await getMode(uid);

    if (mode == AutoRecordMode.manual) {
      await loadPending(uid);
      final current = List<PendingAutoTx>.from(pendingNotifier.value);
      final pending = PendingAutoTx(
        id: 'pending_${DateTime.now().millisecondsSinceEpoch}',
        amount: tx.amount,
        isIncome: tx.isIncome,
        sourceApp: tx.sourceApp,
        description: tx.description,
        category: tx.category,
        walletId: mappedWalletId,
        refId: tx.refId,
        timestamp: DateTime.now(),
      );
      current.insert(0, pending);
      if (current.length > 25) current.removeRange(25, current.length);
      await _savePending(uid, current);
      debugPrint(
          'AutoTransactionService: Queued pending ACC for ${tx.sourceApp} (${tx.amount})');
      return;
    }

    // Mode == Auto: record directly to Firestore
    await FirestoreService().addAutoTransaction(
      uid: uid,
      amount: tx.amount,
      isIncome: tx.isIncome,
      title: tx.sourceApp,
      description: tx.description,
      walletId: mappedWalletId,
      category: tx.category,
    );
    debugPrint(
        'AutoTransactionService: Auto-recorded ${tx.sourceApp} (${tx.amount})');
  }

  static Future<void> approvePending({
    required String uid,
    required PendingAutoTx item,
    String? overrideWalletId,
    String? overrideCategory,
  }) async {
    await FirestoreService().addAutoTransaction(
      uid: uid,
      amount: item.amount,
      isIncome: item.isIncome,
      title: item.sourceApp,
      description: item.description,
      walletId: overrideWalletId ?? item.walletId,
      category: overrideCategory ?? item.category,
    );
    await dismissPending(uid: uid, pendingId: item.id);
  }

  static Future<void> dismissPending({
    required String uid,
    required String pendingId,
  }) async {
    final updated =
        pendingNotifier.value.where((e) => e.id != pendingId).toList();
    await _savePending(uid, updated);
  }
}
