import 'dart:math';
import 'dart:async';
import '../models/survey_config_model.dart';
import '../models/feedback_model.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import '../models/wallet_model.dart';
import '../models/transaction_model.dart';
import '../models/chat_message_model.dart';

class FirestoreService {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  static final Map<String, ({Map<String, dynamic>? data, DateTime fetchedAt})>
      _userInfoCache = {};
  static const Duration _userCacheTtl = Duration(minutes: 5);

  static void clearUserInfoCache() => _userInfoCache.clear();

  String _generateProfessionalId(String prefix) {
    return TransactionModel.generateId(prefix: prefix);
  }

  Stream<List<WalletModel>> getWalletsStream(String uid) {
    return _firestore
        .collection('wallets')
        .where('members', arrayContains: uid)
        .snapshots()
        .map((snapshot) {
      final list = snapshot.docs
          .map((doc) => WalletModel.fromJson(doc.data(), docId: doc.id))
          .toList();
      list.sort((a, b) {
        final cmp = b.balance.compareTo(a.balance);
        if (cmp != 0) return cmp;
        return b.createdAt.compareTo(a.createdAt);
      });
      return list;
    });
  }

  Stream<List<WalletModel>> getPersonalWalletsStream(String uid) {
    return _firestore
        .collection('wallets')
        .where('members', arrayContains: uid)
        .where('type', isEqualTo: 'personal')
        .snapshots()
        .map((snapshot) {
      final list = snapshot.docs
          .map((doc) => WalletModel.fromJson(doc.data(), docId: doc.id))
          .toList();
      list.sort((a, b) {
        final cmp = b.balance.compareTo(a.balance);
        if (cmp != 0) return cmp;
        return b.createdAt.compareTo(a.createdAt);
      });
      return list;
    });
  }

  Stream<List<WalletModel>> getColabWalletsStream(String uid) {
    return _firestore
        .collection('wallets')
        .where('members', arrayContains: uid)
        .where('type', isEqualTo: 'colab')
        .snapshots()
        .map((snapshot) {
      final list = snapshot.docs
          .map((doc) => WalletModel.fromJson(doc.data(), docId: doc.id))
          .toList();
      list.sort((a, b) {
        final cmp = b.balance.compareTo(a.balance);
        if (cmp != 0) return cmp;
        return b.createdAt.compareTo(a.createdAt);
      });
      return list;
    });
  }

  Future<String> createWallet(WalletModel wallet) async {
    final customId = _generateProfessionalId('WLT');
    final docRef = _firestore.collection('wallets').doc(customId);
    String? inviteCode;
    if (wallet.type == 'colab') inviteCode = _generateInviteCode();
    final batch = _firestore.batch();
    batch.set(
        docRef, wallet.copyWith(id: customId, inviteCode: inviteCode).toJson());
    if (inviteCode != null) {
      batch.set(_firestore.collection('wallet_invites').doc(inviteCode), {
        'walletId': customId,
        'owner': wallet.owner,
        'inviteCode': inviteCode,
        'createdAt': FieldValue.serverTimestamp(),
      });
    }
    await batch.commit();
    return customId;
  }

  Future<void> deleteWallet(String walletId) async {
    final walletRef = _firestore.collection('wallets').doc(walletId);
    final walletDoc = await walletRef.get();
    final inviteCode = walletDoc.data()?['inviteCode'] as String?;

    final transactions = await _firestore
        .collection('transactions')
        .where('walletId', isEqualTo: walletId)
        .get();

    // Chunk transaction deletes (Firestore batch max is 500 ops)
    final docs = transactions.docs;
    for (int i = 0; i < docs.length; i += 450) {
      final chunk =
          docs.sublist(i, i + 450 > docs.length ? docs.length : i + 450);
      final txBatch = _firestore.batch();
      for (final doc in chunk) {
        txBatch.delete(doc.reference);
      }
      await txBatch.commit();
    }

    // Delete wallet document itself
    await walletRef.delete();

    // Best-effort cleanup of wallet_invites (legacy colab wallets may not have this doc)
    if (inviteCode != null && inviteCode.isNotEmpty) {
      try {
        final inviteRef =
            _firestore.collection('wallet_invites').doc(inviteCode);
        final inviteSnap = await inviteRef.get();
        if (inviteSnap.exists) {
          await inviteRef.delete();
        }
      } catch (e) {
        debugPrint('wallet_invites cleanup skipped: $e');
      }
    }
  }

  Future<void> renameWallet(String walletId, String newName) async {
    await _firestore.collection('wallets').doc(walletId).update({
      'walletName': newName,
    });
  }

  Future<void> updateWallet(
    String walletId, {
    String? walletName,
    String? iconKey,
    bool clearIconKey = false,
  }) async {
    final Map<String, dynamic> data = {};
    if (walletName != null) {
      data['walletName'] = walletName;
    }
    if (clearIconKey) {
      data['iconKey'] = FieldValue.delete();
    } else if (iconKey != null) {
      data['iconKey'] = iconKey;
    }
    if (data.isEmpty) return;
    await _firestore.collection('wallets').doc(walletId).update(data);
  }

  String _generateInviteCode() {
    const chars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
    final rng = Random.secure();
    return List.generate(6, (index) => chars[rng.nextInt(chars.length)]).join();
  }

  Future<bool> joinWalletByCode(String code, String uid) async {
    try {
      final cleanCode = code.toUpperCase().trim();
      if (cleanCode.length != 6) return false;

      final inviteDoc =
          await _firestore.collection('wallet_invites').doc(cleanCode).get();
      if (!inviteDoc.exists) return false;

      final walletId = inviteDoc.data()?['walletId'] as String?;
      if (walletId == null || walletId.isEmpty) return false;

      await _firestore.collection('wallets').doc(walletId).update({
        'members': FieldValue.arrayUnion([uid]),
        'lastJoinCode': cleanCode,
      });
      return true;
    } catch (e) {
      debugPrint('Join error: $e');
      return false;
    }
  }

  Future<void> addTransaction(TransactionModel transaction) async {
    final customTxId = _generateProfessionalId('TX');
    final batch = _firestore.batch();

    final walletRef =
        _firestore.collection('wallets').doc(transaction.walletId);
    final transactionRef =
        _firestore.collection('transactions').doc(customTxId);
    final userRef = _firestore.collection('users').doc(transaction.createdBy);

    batch.set(transactionRef, transaction.copyWith(id: customTxId).toJson());

    if (transaction.isTransfer && transaction.targetWalletId != null) {
      // HANDLE TRANSFER: Out from source, In to target
      final targetWalletRef =
          _firestore.collection('wallets').doc(transaction.targetWalletId);
      batch.update(
          walletRef, {'balance': FieldValue.increment(-transaction.amount)});
      batch.update(targetWalletRef,
          {'balance': FieldValue.increment(transaction.amount)});
    } else {
      // HANDLE INCOME/EXPENSE
      final incrementVal =
          transaction.isIncome ? transaction.amount : -transaction.amount;
      batch.update(walletRef, {'balance': FieldValue.increment(incrementVal)});
    }

    // Update lastTransactionAt for rate limiting in Security Rules
    batch.update(userRef, {'lastTransactionAt': FieldValue.serverTimestamp()});

    await batch.commit();
  }

  /// Automatically get or create the "Financial Apps" wallet for a user
  Future<String> getOrCreateFinancialWallet(String uid) async {
    final query = await _firestore
        .collection('wallets')
        .where('owner', isEqualTo: uid)
        .where('walletName', isEqualTo: 'Financial Apps')
        .limit(1)
        .get();

    if (query.docs.isNotEmpty) {
      return query.docs.first.id;
    }

    // Create new wallet
    final wallet = WalletModel(
      id: '',
      walletName: 'Financial Apps',
      balance: 0.0,
      type: 'personal',
      members: [uid],
      owner: uid,
      createdAt: DateTime.now(),
    );

    return createWallet(wallet);
  }

  /// Add a transaction directly from a recognized notification
  Future<void> addAutoTransaction({
    required String uid,
    required double amount,
    required bool isIncome,
    required String title,
    required String description,
    String? walletId,
    String? category,
  }) async {
    final targetWalletId = (walletId != null && walletId.isNotEmpty)
        ? walletId
        : await getOrCreateFinancialWallet(uid);

    // Get current user name for createdByName if possible
    final userSnap = await _firestore.collection('users').doc(uid).get();
    final userName = userSnap.data()?['displayName'] ?? 'Auto-Sync';

    final transaction = TransactionModel(
      id: '',
      walletId: targetWalletId,
      amount: amount,
      type: isIncome ? 'income' : 'expense',
      category: (category != null && category.isNotEmpty)
          ? category
          : (isIncome ? 'Transfer Masuk' : 'Belanja'),
      note: '$title: $description',
      date: DateTime.now(),
      createdBy: uid,
      createdByName: userName,
    );

    await addTransaction(transaction);
  }

  Stream<List<TransactionModel>> getAllTransactionsStream(
      List<String> walletIds,
      {int? limit}) {
    if (walletIds.isEmpty) return Stream.value([]);
    Query<Map<String, dynamic>> query = _firestore
        .collection('transactions')
        .where('walletId', whereIn: walletIds.take(30).toList())
        .orderBy('date', descending: true);
    if (limit != null) {
      query = query.limit(limit);
    }
    return query.snapshots().map((snapshot) => snapshot.docs
        .map((doc) => TransactionModel.fromJson(doc.data(), docId: doc.id))
        .toList());
  }

  Stream<double> getMonthlyExpenseStream(String uid) {
    final now = DateTime.now();
    final startOfMonth = DateTime(now.year, now.month, 1);
    final endOfMonth = DateTime(now.year, now.month + 1, 0, 23, 59, 59);

    return _firestore
        .collection('transactions')
        .where('createdBy', isEqualTo: uid)
        .where('type', isEqualTo: 'expense')
        .where('date', isGreaterThanOrEqualTo: Timestamp.fromDate(startOfMonth))
        .where('date', isLessThanOrEqualTo: Timestamp.fromDate(endOfMonth))
        .snapshots()
        .map((snapshot) {
      double total = 0;
      for (var doc in snapshot.docs) {
        total += (doc.data()['amount'] ?? 0).toDouble();
      }
      return total;
    });
  }

  Stream<double> getMonthlyIncomeStream(String uid) {
    final now = DateTime.now();
    final startOfMonth = DateTime(now.year, now.month, 1);
    final endOfMonth = DateTime(now.year, now.month + 1, 0, 23, 59, 59);

    return _firestore
        .collection('transactions')
        .where('createdBy', isEqualTo: uid)
        .where('type', isEqualTo: 'income')
        .where('date', isGreaterThanOrEqualTo: Timestamp.fromDate(startOfMonth))
        .where('date', isLessThanOrEqualTo: Timestamp.fromDate(endOfMonth))
        .snapshots()
        .map((snapshot) {
      double total = 0;
      for (var doc in snapshot.docs) {
        total += (doc.data()['amount'] ?? 0).toDouble();
      }
      return total;
    });
  }

  Stream<double> getTodayExpenseStream(String uid) {
    final now = DateTime.now();
    final startOfDay = DateTime(now.year, now.month, now.day);

    return _firestore
        .collection('transactions')
        .where('createdBy', isEqualTo: uid)
        .where('type', isEqualTo: 'expense')
        .where('date', isGreaterThanOrEqualTo: Timestamp.fromDate(startOfDay))
        .snapshots()
        .map((snapshot) {
      double total = 0;
      for (var doc in snapshot.docs) {
        total += (doc.data()['amount'] ?? 0).toDouble();
      }
      return total;
    });
  }

  Stream<List<TransactionModel>> getTransactionsByDebtId(String debtId) {
    return _firestore
        .collection('transactions')
        .where('debtId', isEqualTo: debtId)
        .snapshots()
        .map((snapshot) {
      final txns = snapshot.docs
          .map((doc) => TransactionModel.fromJson(doc.data(), docId: doc.id))
          .toList();
      // Sort manually on client to avoid index requirement
      txns.sort((a, b) => b.date.compareTo(a.date));
      return txns;
    });
  }

  Stream<List<TransactionModel>> getFilteredTransactionsStream({
    required List<String> walletIds,
    required DateTime startDate,
    required DateTime endDate,
  }) {
    if (walletIds.isEmpty) return Stream.value([]);
    final start =
        DateTime(startDate.year, startDate.month, startDate.day, 0, 0, 0);
    final end = DateTime(endDate.year, endDate.month, endDate.day, 23, 59, 59);
    return _firestore
        .collection('transactions')
        .where('walletId', whereIn: walletIds.take(30).toList())
        .where('date', isGreaterThanOrEqualTo: Timestamp.fromDate(start))
        .where('date', isLessThanOrEqualTo: Timestamp.fromDate(end))
        .orderBy('date', descending: true)
        .snapshots()
        .map((snapshot) => snapshot.docs
            .map((doc) => TransactionModel.fromJson(doc.data(), docId: doc.id))
            .toList());
  }

  Future<List<TransactionModel>> getFilteredTransactions({
    required List<String> walletIds,
    required DateTime startDate,
    required DateTime endDate,
    List<String>? categories,
  }) async {
    if (walletIds.isEmpty) return [];
    final start =
        DateTime(startDate.year, startDate.month, startDate.day, 0, 0, 0);
    final end = DateTime(endDate.year, endDate.month, endDate.day, 23, 59, 59);
    Query query = _firestore
        .collection('transactions')
        .where('walletId', whereIn: walletIds.take(30).toList())
        .where('date', isGreaterThanOrEqualTo: Timestamp.fromDate(start))
        .where('date', isLessThanOrEqualTo: Timestamp.fromDate(end));
    if (categories != null &&
        categories.isNotEmpty &&
        !categories.contains('All')) {
      query = query.where('category', whereIn: categories.take(30).toList());
    }
    query = query.orderBy('date', descending: true);
    final snapshot = await query.get();
    return snapshot.docs
        .map((doc) => TransactionModel.fromJson(
            doc.data() as Map<String, dynamic>,
            docId: doc.id))
        .toList();
  }

  Stream<List<TransactionModel>> getTransactionsStream(String walletId,
      {int? limit}) {
    Query<Map<String, dynamic>> query = _firestore
        .collection('transactions')
        .where('walletId', isEqualTo: walletId)
        .orderBy('date', descending: true);
    if (limit != null) {
      query = query.limit(limit);
    }
    return query.snapshots().map((snapshot) => snapshot.docs
        .map((doc) => TransactionModel.fromJson(doc.data(), docId: doc.id))
        .toList());
  }

  Future<void> deleteTransaction(TransactionModel transaction) async {
    final batch = _firestore.batch();

    final walletRef =
        _firestore.collection('wallets').doc(transaction.walletId);
    final transactionRef =
        _firestore.collection('transactions').doc(transaction.id);

    batch.delete(transactionRef);

    if (transaction.isTransfer && transaction.targetWalletId != null) {
      // REVERSE TRANSFER: In back to source, Out back from target
      final targetWalletRef =
          _firestore.collection('wallets').doc(transaction.targetWalletId);
      batch.update(
          walletRef, {'balance': FieldValue.increment(transaction.amount)});
      batch.update(targetWalletRef,
          {'balance': FieldValue.increment(-transaction.amount)});
    } else {
      // REVERSE INCOME/EXPENSE
      final incrementVal =
          transaction.isIncome ? -transaction.amount : transaction.amount;
      batch.update(walletRef, {'balance': FieldValue.increment(incrementVal)});
    }

    await batch.commit();
  }

  Future<void> updateTransaction({
    required TransactionModel original,
    required double newAmount,
    required String newNote,
    required DateTime newDate,
  }) async {
    final batch = _firestore.batch();
    final txRef = _firestore.collection('transactions').doc(original.id);
    final walletRef = _firestore.collection('wallets').doc(original.walletId);

    batch.update(txRef, {
      'amount': newAmount,
      'note': newNote,
      'date': Timestamp.fromDate(newDate),
    });

    final delta = newAmount - original.amount;
    if (delta != 0) {
      if (original.isTransfer && original.targetWalletId != null) {
        final targetWalletRef =
            _firestore.collection('wallets').doc(original.targetWalletId);
        batch.update(walletRef, {'balance': FieldValue.increment(-delta)});
        batch.update(targetWalletRef, {'balance': FieldValue.increment(delta)});
      } else {
        final balanceDelta = original.isIncome ? delta : -delta;
        batch
            .update(walletRef, {'balance': FieldValue.increment(balanceDelta)});
      }
    }

    await batch.commit();
  }

  Future<bool> addMemberByEmail(String walletId, String email) async {
    final userQuery = await _firestore
        .collection('users')
        .where('email', isEqualTo: email)
        .limit(1)
        .get();
    if (userQuery.docs.isEmpty) return false;
    final memberUid = userQuery.docs.first.id;

    // Jangan langsung di-add ke members, kita kirimkan NOTIFIKASI UNDANGAN:
    final currentUser = FirebaseAuth.instance.currentUser;
    final senderName = currentUser?.displayName ?? 'Seseorang';

    final walletDoc =
        await _firestore.collection('wallets').doc(walletId).get();
    final walletName = walletDoc.data() != null
        ? (walletDoc.data()!['walletName'] ?? 'Dompet Kolaborasi')
        : 'Dompet Kolaborasi';

    await _firestore
        .collection('users')
        .doc(memberUid)
        .collection('notifications')
        .add({
      'type': 'invite',
      'title': 'Undangan Kolaborasi',
      'message':
          '$senderName mengundangmu untuk bergabung ke dompet "$walletName"',
      'status': 'pending',
      'walletId': walletId,
      'isRead': false,
      'senderUid': currentUser?.uid,
      'timestamp': FieldValue.serverTimestamp(),
    });

    return true;
  }

  Future<Map<String, dynamic>?> getUserInfo(String uid,
      {bool forceRefresh = false}) async {
    if (!forceRefresh) {
      final cached = _userInfoCache[uid];
      if (cached != null &&
          DateTime.now().difference(cached.fetchedAt) < _userCacheTtl) {
        return cached.data;
      }
    }
    final doc = await _firestore.collection('users').doc(uid).get();
    final data = doc.data();
    _userInfoCache[uid] = (data: data, fetchedAt: DateTime.now());
    return data;
  }

  Future<void> updateUserProfile(String uid, Map<String, dynamic> data) async {
    await _firestore
        .collection('users')
        .doc(uid)
        .set(data, SetOptions(merge: true));
  }

  Future<void> leaveWallet(String walletId, String uid) async {
    await _firestore.collection('wallets').doc(walletId).update({
      'members': FieldValue.arrayRemove([uid])
    });
  }

  Future<void> kickMember(String walletId, String memberUid) async {
    await _firestore.collection('wallets').doc(walletId).update({
      'members': FieldValue.arrayRemove([memberUid])
    });
  }

  // ══════════════════════════════════════════════════
  // CHAT KOLABORASI
  // ══════════════════════════════════════════════════

  Stream<List<ChatMessage>> getMessagesStream(String walletId) {
    return _firestore
        .collection('wallets')
        .doc(walletId)
        .collection('messages')
        .orderBy('timestamp', descending: true)
        .limit(100)
        .snapshots()
        .map((snapshot) => snapshot.docs
            .map((doc) => ChatMessage.fromJson(doc.data(), docId: doc.id))
            .toList());
  }

  Future<void> sendMessage({
    required String walletId,
    required String senderUid,
    required String senderName,
    required String message,
  }) async {
    await _firestore
        .collection('wallets')
        .doc(walletId)
        .collection('messages')
        .add({
      'senderUid': senderUid,
      'senderName': senderName,
      'message': message,
      'timestamp': FieldValue.serverTimestamp(),
      'isEdited': false,
      'isDeleted': false,
    });
  }

  /// Edit a chat message (mark as edited, update text)
  Future<void> editMessage({
    required String walletId,
    required String messageId,
    required String newMessage,
  }) async {
    await _firestore
        .collection('wallets')
        .doc(walletId)
        .collection('messages')
        .doc(messageId)
        .update({
      'message': newMessage,
      'isEdited': true,
    });
  }

  /// Unsend / delete a chat message (mark as deleted)
  Future<void> deleteMessage({
    required String walletId,
    required String messageId,
  }) async {
    await _firestore
        .collection('wallets')
        .doc(walletId)
        .collection('messages')
        .doc(messageId)
        .update({
      'message': 'Pesan ini telah dihapus',
      'isDeleted': true,
    });
  }

  /// Mark chat as read by storing user's last-read timestamp.
  /// Only updates if the new timestamp is newer or not provided.
  Future<void> markChatAsRead(String walletId, String uid,
      {DateTime? until}) async {
    try {
      final docRef = _firestore
          .collection('wallets')
          .doc(walletId)
          .collection('readReceipts')
          .doc(uid);

      if (until != null) {
        final doc = await docRef.get();
        if (doc.exists) {
          final currentRead = (doc.data()?['lastRead'] as Timestamp?)?.toDate();
          if (currentRead != null && currentRead.isAfter(until)) {
            // Already read past this point
            return;
          }
        }
      }

      await docRef.set({
        'lastRead': until != null
            ? Timestamp.fromDate(until)
            : FieldValue.serverTimestamp()
      });
    } catch (e) {
      debugPrint('markChatAsRead failed: $e');
    }
  }

  /// Stream of unread message count for a specific wallet
  /// This listener triggers whenever EITHER a new message arrives OR a user marks messages as read.
  Stream<int> getUnreadCountStream(String walletId, String uid) {
    late StreamController<int> controller;
    StreamSubscription? receiptSub;
    StreamSubscription? messagesSub;

    void updateMessagesListener(Timestamp? lastRead) {
      messagesSub?.cancel();

      // Default to now if never opened. Prevents downloading ALL historical messages as unread.
      final filterTime = lastRead ?? Timestamp.now();

      messagesSub = _firestore
          .collection('wallets')
          .doc(walletId)
          .collection('messages')
          .where('timestamp', isGreaterThan: filterTime)
          .snapshots()
          .listen((msgSnap) {
        try {
          final count = msgSnap.docs.where((doc) {
            final data = doc.data();
            return data['senderUid'] != uid;
          }).length;

          if (!controller.isClosed) {
            controller.add(count);
          }
        } catch (e) {
          debugPrint('Error counting unread: $e');
        }
      });
    }

    controller = StreamController<int>.broadcast(
      onListen: () {
        receiptSub = _firestore
            .collection('wallets')
            .doc(walletId)
            .collection('readReceipts')
            .doc(uid)
            .snapshots()
            .listen((receiptSnap) {
          try {
            Timestamp? lastRead;
            if (receiptSnap.exists) {
              lastRead = receiptSnap.data()?['lastRead'] as Timestamp?;
            }
            updateMessagesListener(lastRead);
          } catch (e) {
            debugPrint('Error updating receipt listener: $e');
          }
        });
      },
      onCancel: () {
        receiptSub?.cancel();
        messagesSub?.cancel();
      },
    );

    return controller.stream;
  }

  // ══════════════════════════════════════════════════
  // ADMIN ANALYTICS: EAGLE EYE
  // ══════════════════════════════════════════════════

  /// Query ALL transactions globally (no wallet filter) for admin analytics
  Future<List<TransactionModel>> getGlobalTransactions({
    required DateTime startDate,
    required DateTime endDate,
  }) async {
    final start = DateTime(startDate.year, startDate.month, startDate.day);
    final end = DateTime(endDate.year, endDate.month, endDate.day, 23, 59, 59);
    final snap = await _firestore
        .collection('transactions')
        .where('date', isGreaterThanOrEqualTo: Timestamp.fromDate(start))
        .where('date', isLessThanOrEqualTo: Timestamp.fromDate(end))
        .orderBy('date', descending: true)
        .limit(2000)
        .get();
    return snap.docs
        .map((doc) => TransactionModel.fromJson(doc.data(), docId: doc.id))
        .toList();
  }

  // ══════════════════════════════════════════════════
  // DATA INTEGRITY: RECONCILIATION
  // ══════════════════════════════════════════════════

  /// Recalculates all wallet balances based on transaction history.
  /// This is the "Source of Truth" repair tool to fix balance discrepancies.
  Future<void> syncAllBalances(String uid) async {
    final batch = _firestore.batch();

    // 1. Get all wallets where user is a member
    final walletsSnap = await _firestore
        .collection('wallets')
        .where('members', arrayContains: uid)
        .get();

    for (var walletDoc in walletsSnap.docs) {
      final walletId = walletDoc.id;

      // 2. Query ALL transactions where this wallet is EITHER the source OR the target
      // Note: We need to check both fields to handle transfers correctly
      final sourceTxSnap = await _firestore
          .collection('transactions')
          .where('walletId', isEqualTo: walletId)
          .get();

      final targetTxSnap = await _firestore
          .collection('transactions')
          .where('targetWalletId', isEqualTo: walletId)
          .get();

      // Combine both results into a set to avoid duplicates
      Map<String, TransactionModel> allRelatedTxs = {};

      for (var doc in sourceTxSnap.docs) {
        allRelatedTxs[doc.id] =
            TransactionModel.fromJson(doc.data(), docId: doc.id);
      }
      for (var doc in targetTxSnap.docs) {
        allRelatedTxs[doc.id] =
            TransactionModel.fromJson(doc.data(), docId: doc.id);
      }

      double calculatedBalance = 0;

      for (var tx in allRelatedTxs.values) {
        if (tx.type == 'income') {
          // Normal income to this wallet
          if (tx.walletId == walletId) calculatedBalance += tx.amount;
        } else if (tx.type == 'expense') {
          // Normal expense from this wallet
          if (tx.walletId == walletId) calculatedBalance -= tx.amount;
        } else if (tx.type == 'transfer') {
          // If this is the source wallet, money goes out
          if (tx.walletId == walletId) calculatedBalance -= tx.amount;
          // If this is the target wallet, money comes in
          if (tx.targetWalletId == walletId) calculatedBalance += tx.amount;
        }
      }

      // 3. Update the wallet with the reconciled balance
      batch.update(walletDoc.reference, {'balance': calculatedBalance});
    }

    // 4. Record sync time for the user
    batch.update(_firestore.collection('users').doc(uid), {
      'lastSyncAt': FieldValue.serverTimestamp(),
    });

    await batch.commit();
  }

  /// Query new user registrations within a period for growth chart
  Future<List<Map<String, dynamic>>> getUserRegistrations({
    required int daysBack,
  }) async {
    final cutoff = DateTime.now().subtract(Duration(days: daysBack));
    final snap = await _firestore
        .collection('users')
        .where('createdAt', isGreaterThanOrEqualTo: Timestamp.fromDate(cutoff))
        .orderBy('createdAt')
        .get();
    return snap.docs.map((doc) {
      final data = doc.data();
      data['uid'] = doc.id;
      return data;
    }).toList();
  }

  // ══════════════════════════════════════════════════
  // ADMIN TOOLS: MAINTENANCE & BROADCAST
  // ══════════════════════════════════════════════════

  Stream<DocumentSnapshot> getMaintenanceConfigStream() {
    return _firestore.collection('app_config').doc('global').snapshots();
  }

  Future<void> updateMaintenanceConfig({
    required bool isEnabled,
    DateTime? startTime,
    DateTime? endTime,
  }) async {
    final data = {
      'isMaintenance': isEnabled,
      'updatedAt': FieldValue.serverTimestamp(),
    };

    if (startTime != null) {
      data['maintenanceStartTime'] = Timestamp.fromDate(startTime);
    }
    if (endTime != null) {
      data['maintenanceEndTime'] = Timestamp.fromDate(endTime);
    }

    await _firestore
        .collection('app_config')
        .doc('global')
        .set(data, SetOptions(merge: true));

    // Log history
    await _firestore
        .collection('app_config')
        .doc('global')
        .collection('history')
        .add({
      'type': 'MAINTENANCE_TOGGLE',
      'value': isEnabled,
      'startTime': startTime != null ? Timestamp.fromDate(startTime) : null,
      'endTime': endTime != null ? Timestamp.fromDate(endTime) : null,
      'updatedBy': FirebaseAuth.instance.currentUser?.uid,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> sendGlobalBroadcast({
    required String title,
    required String message,
    required String type, // info, urgent, news
    DateTime? scheduledTime,
  }) async {
    final customId = _generateProfessionalId('BCST');
    await _firestore.collection('broadcasts').doc(customId).set({
      'id': customId,
      'title': title,
      'message': message,
      'type': type,
      'timestamp': FieldValue.serverTimestamp(),
      'scheduledTime':
          scheduledTime != null ? Timestamp.fromDate(scheduledTime) : null,
      'senderName': FirebaseAuth.instance.currentUser?.displayName ?? 'Admin',
    });

    // Log to Global Activity History
    await _firestore
        .collection('app_config')
        .doc('global')
        .collection('history')
        .add({
      'action': 'BROADCAST',
      'title': title,
      'message': message,
      'broadcastType': type,
      'updatedBy': FirebaseAuth.instance.currentUser?.uid ?? 'system',
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  Stream<List<Map<String, dynamic>>> getBroadcastsStream(
      {bool includePast = false}) {
    Query query = _firestore
        .collection('broadcasts')
        .orderBy('timestamp', descending: true);

    if (!includePast) {
      query = query.limit(5); // Only show few for banner
    } else {
      query = query.limit(50); // Show more for history
    }

    return query.snapshots().map((snap) {
      final now = DateTime.now();
      return snap.docs.map((doc) {
        final data = doc.data() as Map<String, dynamic>;
        data['id'] = doc.id;

        // Status logic: Manual status takes priority, otherwise compute from schedule
        final manualStatus = data['status'];
        if (manualStatus != null) {
          data['status'] = manualStatus;
        } else {
          final scheduled = (data['scheduledTime'] as Timestamp?)?.toDate();
          if (scheduled != null && scheduled.isAfter(now)) {
            data['status'] = 'pending';
          } else {
            data['status'] = 'ongoing';
          }
        }
        return data;
      }).toList();
    });
  }

  Future<void> endBroadcast(String id) async {
    await _firestore.collection('broadcasts').doc(id).update({
      'status': 'END',
      'endedAt': FieldValue.serverTimestamp(),
    });

    // Log to Global Activity History
    await _firestore
        .collection('app_config')
        .doc('global')
        .collection('history')
        .add({
      'action': 'BROADCAST_ENDED',
      'broadcastId': id,
      'updatedBy': FirebaseAuth.instance.currentUser?.uid ?? 'system',
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> deleteBroadcast(String id) async {
    await _firestore.collection('broadcasts').doc(id).delete();
  }

  // ══════════════════════════════════════════════════
  // USER FEEDBACK & SURVEY CONFIG (FASE 4)
  // ══════════════════════════════════════════════════

  /// Submit user feedback
  Future<void> submitFeedback(FeedbackModel feedback) async {
    final customId = _generateProfessionalId('FBK');
    final data = feedback.toJson();
    data['id'] = customId;

    await _firestore.collection('user_feedbacks').doc(customId).set(data);

    // Mark user as having completed the survey
    await _firestore.collection('users').doc(feedback.userId).update({
      'surveyDone': true,
    });
  }

  /// Get real-time survey configuration
  Stream<SurveyConfigModel> getSurveyConfigStream() {
    return _firestore
        .collection('app_config')
        .doc('survey')
        .snapshots()
        .map((snap) {
      if (!snap.exists) {
        return SurveyConfigModel(
          isAvailable: true,
          minTransactions: 5,
          minAccountAgeDays: 3,
        );
      }
      return SurveyConfigModel.fromJson(snap.data()!);
    });
  }

  /// Update survey configuration with Audit Logging
  Future<void> updateSurveyConfig(SurveyConfigModel config) async {
    final oldDoc =
        await _firestore.collection('app_config').doc('survey').get();
    final oldData = oldDoc.data() ?? {};

    await _firestore
        .collection('app_config')
        .doc('survey')
        .set(config.toJson(), SetOptions(merge: true));

    // Audit Log Construction
    String logMessage = "Admin mengubah kofigurasi survei: ";
    if (oldData['isAvailable'] != config.isAvailable) {
      logMessage +=
          "Status jadi ${config.isAvailable ? 'AKTIF' : 'NONAKTIF'}. ";
    }
    if (oldData['minTransactions'] != config.minTransactions) {
      logMessage += "Min Transaksi jadi ${config.minTransactions}. ";
    }
    if (oldData['minAccountAgeDays'] != config.minAccountAgeDays) {
      logMessage += "Min Umur Akun jadi ${config.minAccountAgeDays} hari.";
    }

    // Add to Global History
    await _firestore
        .collection('app_config')
        .doc('global')
        .collection('history')
        .add({
      'action': 'SURVEY_CONFIG_UPDATE',
      'message': logMessage,
      'updatedBy': FirebaseAuth.instance.currentUser?.uid ?? 'system',
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  /// Get recent feedbacks for Admin preview
  Stream<List<FeedbackModel>> getRecentFeedbacks({int limit = 10}) {
    return _firestore
        .collection('user_feedbacks')
        .orderBy('createdAt', descending: true)
        .limit(limit)
        .snapshots()
        .map((snap) => snap.docs
            .map((doc) => FeedbackModel.fromJson(doc.data(), docId: doc.id))
            .toList());
  }
}
