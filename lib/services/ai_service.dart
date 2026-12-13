import 'dart:convert';
import 'dart:typed_data';
import '../models/feedback_model.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:google_generative_ai/google_generative_ai.dart';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:http/http.dart' as http;
import '../models/transaction_model.dart';
import '../models/wallet_model.dart';
import '../models/debt_model.dart';
import '../utils/tone_dictionary.dart';
import 'package:intl/intl.dart';

class ReceiptItem {
  final String name;
  final int qty;
  final double price;
  final double discount;
  final String category;
  final String? merchant;

  ReceiptItem({
    required this.name,
    this.qty = 1,
    required this.price,
    this.discount = 0,
    this.category = 'Belanja',
    this.merchant,
  });

  Map<String, dynamic> toJson() => {
        'name': name,
        'qty': qty,
        'price': price,
        'discount': discount,
        'category': category,
        if (merchant != null) 'merchant': merchant,
      };

  factory ReceiptItem.fromJson(Map<String, dynamic> json,
      {String fallbackCategory = 'Belanja', String? merchant}) {
    final rawPrice = json['net_price'] ?? json['price'] ?? json['amount'] ?? 0;
    final rawDiscount = json['discount'] ?? 0;
    final rawQty = json['qty'] ?? 1;
    return ReceiptItem(
      name: (json['name'] ?? '').toString().trim(),
      qty: rawQty is num ? rawQty.toInt().clamp(1, 999) : 1,
      price: rawPrice is num
          ? rawPrice.toDouble()
          : (double.tryParse(
                  rawPrice.toString().replaceAll(RegExp(r'[^0-9.]'), '')) ??
              0),
      discount: rawDiscount is num
          ? rawDiscount.toDouble()
          : (double.tryParse(
                  rawDiscount.toString().replaceAll(RegExp(r'[^0-9.]'), '')) ??
              0),
      category: (json['category'] ?? fallbackCategory).toString().trim().isEmpty
          ? fallbackCategory
          : (json['category'] ?? fallbackCategory).toString().trim(),
      merchant: merchant,
    );
  }
}

class ReceiptData {
  final double? amount;
  final String? merchant;
  final DateTime? date;
  final String? category;
  final List<ReceiptItem> items;
  final double totalDiscount;
  final double taxOrService;

  ReceiptData({
    this.amount,
    this.merchant,
    this.date,
    this.category,
    this.items = const [],
    this.totalDiscount = 0,
    this.taxOrService = 0,
  });

  Map<String, dynamic> toJson() => {
        'amount': amount,
        'merchant': merchant,
        'date': date?.toIso8601String(),
        'category': category,
        'items': items.map((e) => e.toJson()).toList(),
        'total_discount': totalDiscount,
        'tax_or_service': taxOrService,
      };

  factory ReceiptData.fromJson(Map<String, dynamic> json) {
    final merchantStr = json['merchant']?.toString();
    final fallbackCat = (json['category'] ?? 'Belanja').toString();
    final rawItems = json['items'];
    final List<ReceiptItem> parsedItems = [];
    if (rawItems is List) {
      for (final item in rawItems) {
        if (item is Map<String, dynamic>) {
          final parsed = ReceiptItem.fromJson(
            item,
            fallbackCategory: fallbackCat,
            merchant: merchantStr,
          );
          if (parsed.name.isNotEmpty && parsed.price > 0) {
            parsedItems.add(parsed);
          }
        }
      }
    }

    double? parseNum(dynamic v) {
      if (v == null) return null;
      if (v is num) return v.toDouble();
      return double.tryParse(v.toString().replaceAll(RegExp(r'[^0-9.]'), ''));
    }

    return ReceiptData(
      amount: parseNum(json['amount'] ?? json['grand_total']),
      merchant: merchantStr,
      date: json['date'] != null
          ? DateTime.tryParse(json['date'].toString())
          : null,
      category: fallbackCat,
      items: parsedItems,
      totalDiscount: parseNum(json['total_discount']) ?? 0,
      taxOrService: parseNum(json['tax_or_service']) ?? 0,
    );
  }
}

class AIService {
  static const String _modelName = 'gemini-3.1-pro-preview';
  static final ValueNotifier<String> statusNotifier = ValueNotifier("ok");
  static List<String> _integratedApiKeys = [];

  /// Membersihkan respons AI dari tag `<think>` dan karakter informal yang tidak diinginkan.
  static String cleanMessage(String text) {
    var cleaned = text;
    // Hapus blok <think>...</think> (biasanya dari model reasoning/R1)
    cleaned = cleaned.replaceAll(RegExp(r'<think>[\s\S]*?<\/think>'), '');

    // Hapus jika ada teks "Thought:" atau sejenisnya di awal (opsional)
    cleaned = cleaned.replaceAll(
        RegExp(r'^Thought:\s*', caseSensitive: false, multiLine: true), '');

    return cleaned.trim();
  }

  static Future<Map<String, dynamic>> getGlobalConfig() async {
    try {
      final doc = await FirebaseFirestore.instance
          .collection('app_config')
          .doc('global')
          .get()
          .timeout(const Duration(seconds: 3));
      if (doc.exists) return doc.data()!;
    } catch (e) {
      debugPrint('Error getting Global config: $e');
    }
    return {};
  }

  static Future<Map<String, dynamic>> getAIConfig() async {
    try {
      final doc = await FirebaseFirestore.instance
          .collection('app_settings')
          .doc('ai_config')
          .get()
          .timeout(const Duration(seconds: 3));
      if (doc.exists) return doc.data()!;
    } catch (e) {
      debugPrint('Error getting AI config: $e');
    }
    return {
      'max_chats_per_hour': 10,
      'reset_duration_minutes': 60,
      'is_ai_enabled': true,
    };
  }

  static Future<bool> isGlobalAiEnabled() async {
    try {
      final config = await getAIConfig();
      return config['is_ai_enabled'] ?? true;
    } catch (e) {
      return true; // Fail safe
    }
  }

  static Future<bool> _checkUserQuota(String uid) async {
    try {
      final config = await getAIConfig();
      final maxChats = config['max_chats_per_hour'] ?? 10;
      final resetMinutes = config['reset_duration_minutes'] ?? 60;

      final userDoc =
          await FirebaseFirestore.instance.collection('users').doc(uid).get();
      final data = userDoc.data() ?? {};

      final int count = data['aiCount'] ?? 0;
      final Timestamp? cycleStartTs = data['aiCycleStart'] as Timestamp?;
      final DateTime now = DateTime.now();

      if (cycleStartTs == null) {
        // First time
        await FirebaseFirestore.instance.collection('users').doc(uid).set({
          'aiCycleStart': FieldValue.serverTimestamp(),
          'aiCount': 0,
        }, SetOptions(merge: true));
        return true;
      }

      final cycleStart = cycleStartTs.toDate();
      if (now.difference(cycleStart).inMinutes >= resetMinutes) {
        // Cycle expired, reset
        await FirebaseFirestore.instance.collection('users').doc(uid).update({
          'aiCycleStart': FieldValue.serverTimestamp(),
          'aiCount': 0,
        });
        return true;
      }

      return count < maxChats;
    } catch (e) {
      debugPrint('Quota check failed: $e');
      return true; // Fail safe
    }
  }

  static Future<void> _incrementUserQuota(String uid) async {
    try {
      await FirebaseFirestore.instance.collection('users').doc(uid).update({
        'aiCount': FieldValue.increment(1),
      });
    } catch (e) {
      debugPrint('Increment quota failed: $e');
    }
  }

  static Future<List<String>> getIntegratedApiKeysAsync() async {
    try {
      final data = await getAIConfig();
      _integratedApiKeys = List<String>.from(data['gemini_keys'] ?? []);
    } catch (e) {
      debugPrint('Failed to fetch integrated keys: $e');
    }
    return _integratedApiKeys;
  }

  static Future<Map<String, dynamic>> getUserQuotaStatus() async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return {'count': 0, 'limit': 10};

      // Force server fetch for critical config updates (Real-time sync)
      final configDoc = await FirebaseFirestore.instance
          .collection('app_settings')
          .doc('ai_config')
          .get(const GetOptions(source: Source.server));

      final config = configDoc.data() ?? {};
      final limit = config['max_chats_per_hour'] ?? 10;
      final resetMinutes = config['reset_duration_minutes'] ?? 60;

      final userDoc = await FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .get(const GetOptions(source: Source.server));

      final data = userDoc.data() ?? {};
      final int count = data['aiCount'] ?? 0;
      final Timestamp? cycleStartTs = data['aiCycleStart'] as Timestamp?;
      final DateTime now = DateTime.now();

      // Check if cycle expired (Logic mirror from _checkUserQuota)
      if (cycleStartTs != null) {
        final cycleStart = cycleStartTs.toDate();
        final minutesPassed = now.difference(cycleStart).inMinutes;
        if (minutesPassed >= resetMinutes) {
          // Cycle expired, effectively 0 in UI (next chat will trigger DB reset)
          return {
            'count': 0,
            'limit': limit,
            'nextReset': '-- ${resetMinutes}m',
            'interval': resetMinutes
          };
        }

        final nextResetDateTime =
            cycleStart.add(Duration(minutes: resetMinutes));
        final diff = nextResetDateTime.difference(now);
        final nextResetStr = diff.inHours > 0
            ? '${diff.inHours}j ${diff.inMinutes % 60}m'
            : '${diff.inMinutes}m';

        return {
          'count': count,
          'limit': limit,
          'nextReset': nextResetStr,
          'interval': resetMinutes
        };
      }

      return {
        'count': count,
        'limit': limit,
        'nextReset': '- ${resetMinutes}m',
        'interval': resetMinutes
      };
    } catch (e) {
      debugPrint('Error getting quota status: $e');
      return {'count': 0, 'limit': 10};
    }
  }

  // Common Indonesian female name patterns/prefixes (Sorted A-Z)
  static const List<String> _femaleNamePatterns = [
    'alesha',
    'alya',
    'amanda',
    'amelia',
    'angel',
    'angelica',
    'ani',
    'anisa',
    'anita',
    'anna',
    'annisa',
    'aqila',
    'aulia',
    'ayu',
    'bella',
    'berlian',
    'bunga',
    'cantika',
    'chelsea',
    'cherryelle',
    'chika',
    'cinta',
    'citra',
    'clara',
    'dahlia',
    'della',
    'desi',
    'desy',
    'dewi',
    'dian',
    'diana',
    'dina',
    'dinda',
    'dwi',
    'eka',
    'elisabeth',
    'endang',
    'erika',
    'eva',
    'farah',
    'fatimah',
    'felicia',
    'fika',
    'fina',
    'fitri',
    'fitria',
    'friska',
    'galuh',
    'gisel',
    'grace',
    'handayani',
    'ika',
    'indah',
    'intan',
    'ira',
    'iren',
    'jessica',
    'joti',
    'galih',
    'jihan',
    'karen',
    'karina',
    'khansa',
    'karin',
    'kartika',
    'kasih',
    'keisha',
    'kirana',
    'laras',
    'lestari',
    'lia',
    'lina',
    'linda',
    'lisa',
    'lusi',
    'maria',
    'mawar',
    'maya',
    'mega',
    'mei',
    'meisya',
    'melani',
    'melati',
    'melli',
    'mia',
    'mila',
    'mutiara',
    'nabila',
    'nadia',
    'nadya',
    'nana',
    'natasha',
    'naura',
    'nazwa',
    'nia',
    'ningsih',
    'nisa',
    'nita',
    'novia',
    'novita',
    'nur',
    'nurul',
    'olivia',
    'patricia',
    'permata',
    'pipit',
    'putri',
    'rachma',
    'rahayu',
    'rahma',
    'rani',
    'ratna',
    'resti',
    'retno',
    'rina',
    'rini',
    'risa',
    'riska',
    'rosa',
    'safira',
    'salsa',
    'salsabila',
    'sandra',
    'sarah',
    'sari',
    'sasya',
    'selvi',
    'shinta',
    'silvi',
    'siska',
    'siti',
    'sophia',
    'sri',
    'stella',
    'suci',
    'susi',
    'syifa',
    'tari',
    'tasya',
    'tia',
    'tiara',
    'tina',
    'tri',
    'utami',
    'vina',
    'wati',
    'widya',
    'wulan',
    'wulandari',
    'yani',
    'yanti',
    'yenny',
    'yessi',
    'yulia',
    'yuni',
    'zahra'
  ];

  /// Guess gender based on first name
  /// Returns 'female' or 'male' (defaults to male if unsure)
  static String _guessGender(String? displayName) {
    if (displayName == null || displayName.trim().isEmpty) return 'male';

    final firstName = displayName.trim().split(' ').first.toLowerCase();

    // Check against female name patterns
    for (final pattern in _femaleNamePatterns) {
      if (firstName == pattern || firstName.startsWith(pattern)) {
        return 'female';
      }
    }

    // Common female name endings in Indonesian
    if (firstName.endsWith('a') &&
        !firstName.endsWith('ka') &&
        !firstName.endsWith('ra') &&
        firstName.length > 3) {
      // Many female Indonesian names end with 'a' but some male names too
      // Additional heuristic: if ends with common female suffixes
      if (firstName.endsWith('ina') ||
          firstName.endsWith('ita') ||
          firstName.endsWith('ila') ||
          firstName.endsWith('ela') ||
          firstName.endsWith('ana') ||
          firstName.endsWith('ika') ||
          firstName.endsWith('isa') ||
          firstName.endsWith('iha') ||
          firstName.endsWith('aya')) {
        return 'female';
      }
    }

    return 'male';
  }

  // New Enum locally or use simple strings for simplicity in this context
  // but to keep it compatible with existing code, we'll keep return bool
  // but provide a more detailed check method.

  Future<Map<String, dynamic>> checkKeyStatus(String apiKey) async {
    final modelsToTry = [
      'gemini-1.5-flash', // Most common/reliable
      'gemini-1.5-pro',
      'gemini-2.0-flash',
      'gemini-3.1-pro-preview',
    ];

    Exception? lastErr;

    for (var mName in modelsToTry) {
      try {
        final model = GenerativeModel(model: mName, apiKey: apiKey);
        debugPrint('>>> Verifying Gemini Key with $mName...');
        await model.generateContent([
          Content.text('Hi, verify connectivity. Short reply.')
        ]).timeout(const Duration(seconds: 5));
        return {
          'isValid': true,
          'status': 'ok',
          'message': 'API Key bekerja dengan baik!'
        };
      } catch (e) {
        lastErr = e is Exception ? e : Exception(e.toString());
        final errorStr = e.toString().toLowerCase();

        // If it's a quota issue, it IS valid, just limited
        if (errorStr.contains('quota') ||
            errorStr.contains('429') ||
            errorStr.contains('exhausted') ||
            errorStr.contains('limit')) {
          return {
            'isValid': true,
            'status': 'limit',
            'message': 'API Key valid, tapi mencapai limit (Quota Exceeded).'
          };
        }

        // If it's specifically "model not found", try next model
        if (errorStr.contains('not found') || errorStr.contains('404')) {
          continue;
        }

        // If it's an invalid key error, no need to try other models
        if (errorStr.contains('invalid') ||
            errorStr.contains('expired') ||
            errorStr.contains('api key not valid')) {
          break;
        }
      }
    }

    final e = lastErr;
    if (e == null) {
      return {
        'isValid': false,
        'status': 'error',
        'message': 'Gagal verifikasi: Hubungi support.'
      };
    }

    final errorStr = e.toString().toLowerCase();
    debugPrint('>>> API KEY CHECK ERROR DETAILS: $e');

    if (errorStr.contains('quota') ||
        errorStr.contains('429') ||
        errorStr.contains('exhausted') ||
        errorStr.contains('limitReached') ||
        errorStr.contains('limit:')) {
      return {
        'isValid': true,
        'status': 'limit',
        'message':
            'API Key valid, tapi sedang mencapai limit per detik/menit (Quota Exceeded).'
      };
    }

    if (errorStr.contains('leaked')) {
      return {
        'isValid': false,
        'status': 'error',
        'message': 'API Key diblokir oleh Google krn terekspos (Leaked).'
      };
    }

    if (errorStr.contains('invalid') ||
        errorStr.contains('not valid') ||
        errorStr.contains('expired') ||
        errorStr.contains('forbidden')) {
      return {
        'isValid': false,
        'status': 'invalid',
        'message': 'API Key tidak valid atau salah.'
      };
    }

    if (errorStr.contains('not found') ||
        errorStr.contains('unhandled format') ||
        errorStr.contains('role: model')) {
      return {
        'isValid': true,
        'status': 'ok',
        'message': 'API Key bekerja (bypass format SDK error).'
      };
    }

    return {
      'isValid': false,
      'status': 'error',
      'message': 'Gagal verifikasi: ${e.toString().split('\n').first}'
    };
  }

  Future<String> getDetailedStatus(String apiKey) async {
    final status = await checkKeyStatus(apiKey);
    return status['status'] as String? ?? 'error';
  }

  Future<bool> checkQuota(String apiKey) async {
    final status = await checkKeyStatus(apiKey);
    return status['isValid'] == true;
  }

  Future<bool> checkGroqQuota(String apiKey) async {
    final status = await checkGroqKeyStatus(apiKey);
    return status['isValid'] == true;
  }

  Future<bool> checkPlatformQuota(String apiKey, String platform) async {
    if (platform == 'groq') {
      return checkGroqQuota(apiKey);
    }
    return checkQuota(apiKey);
  }

  // Helper to expose integrated keys status check
  List<String> getIntegratedKeys() => _integratedApiKeys;

  // === GROQ API SUPPORT ===
  static Future<List<String>> getGroqApiKeysAsync() async {
    try {
      final data = await getAIConfig();
      return List<String>.from(data['groq_keys'] ?? []);
    } catch (e) {
      debugPrint('Failed to fetch Groq keys: $e');
      return [];
    }
  }

  static Future<String?> _callGroqApi({
    required String apiKey,
    required String model,
    required String systemPrompt,
    required String userQuery,
    List<Content>? history,
    int maxTokens = 2048,
  }) async {
    final messages = <Map<String, String>>[];
    messages.add({'role': 'system', 'content': systemPrompt});
    if (history != null) {
      for (var content in history) {
        final role = content.role == 'model' ? 'assistant' : 'user';
        final text =
            content.parts.whereType<TextPart>().map((p) => p.text).join('\n');
        if (text.isNotEmpty) {
          messages.add({'role': role, 'content': text});
        }
      }
    }
    messages.add({'role': 'user', 'content': userQuery});

    final response = await http.post(
      Uri.parse('https://api.groq.com/openai/v1/chat/completions'),
      headers: {
        'Authorization': 'Bearer $apiKey',
        'Content-Type': 'application/json',
      },
      body: jsonEncode({
        'model': model,
        'messages': messages,
        'temperature': 0.8,
        'max_tokens': maxTokens,
      }),
    );

    if (response.statusCode == 200) {
      final data = jsonDecode(response.body);
      return cleanMessage(data['choices']?[0]?['message']?['content'] ?? '');
    }
    final errorBody = jsonDecode(response.body);
    final errorMsg = errorBody['error']?['message'] ?? 'Unknown error';
    if (response.statusCode == 429) {
      throw Exception('GROQ_RATE_LIMIT: $errorMsg');
    } else if (response.statusCode == 401) {
      throw Exception('GROQ_INVALID_KEY: $errorMsg');
    } else {
      throw Exception('GROQ_ERROR: $errorMsg');
    }
  }

  Future<Map<String, dynamic>> checkGroqKeyStatus(String apiKey) async {
    final modelsToTry = [
      'llama-3.3-70b-versatile',
      'llama-3.1-8b-instant',
    ];

    for (var mName in modelsToTry) {
      try {
        final response = await http
            .post(
              Uri.parse('https://api.groq.com/openai/v1/chat/completions'),
              headers: {
                'Authorization': 'Bearer $apiKey',
                'Content-Type': 'application/json',
              },
              body: jsonEncode({
                'model': mName,
                'messages': [
                  {'role': 'user', 'content': 'Test. Reply OK.'}
                ],
                'max_tokens': 5,
              }),
            )
            .timeout(const Duration(seconds: 5));

        if (response.statusCode == 200) {
          return {
            'isValid': true,
            'status': 'ok',
            'message': 'Groq API Key bekerja!'
          };
        } else if (response.statusCode == 429) {
          return {
            'isValid': true,
            'status': 'limit',
            'message': 'Key valid, rate limit tercapai.'
          };
        } else if (response.statusCode == 401) {
          return {
            'isValid': false,
            'status': 'invalid',
            'message': 'API Key tidak valid.'
          };
        }
      } catch (e) {
        continue;
      }
    }

    return {
      'isValid': false,
      'status': 'error',
      'message': 'Gagal verifikasi atau API sedang down.'
    };
  }

  Future<String> getFinancialAdvice({
    required String? apiKey,
    String? apiPlatform, // 'gemini' or 'groq'
    required List<TransactionModel> transactions,
    List<WalletModel>? wallets,
    required String userQuery,
    required DateTimeRange dateRange,
    AppTone tone = AppTone.normal,
    List<Content>? history,
    List<DebtModel>? debts,
  }) async {
    final isCustomApi = apiKey != null && apiKey.trim().isNotEmpty;
    final currentUser = FirebaseAuth.instance.currentUser;
    final String? uid = currentUser?.uid;

    if (!isCustomApi && uid != null) {
      final hasQuota = await _checkUserQuota(uid);
      if (!hasQuota) {
        final config = await getAIConfig();
        final maxChats = config['max_chats_per_hour'] ?? 10;
        final resetMin = config['reset_duration_minutes'] ?? 60;
        return 'Maaf, jatah chat gratis kamu sudah habis (Limit: $maxChats chat per $resetMin menit). \n\nJatah ini akan reset otomatis. Biar bisa chat SEPUASNYA tanpa antri, kamu bisa masukkan API Key pribadi kamu (Gratis dari Google) di menu Kelola API ya! 😊';
      }
      // Increment quota IMMEDIATELY to prevent race condition
      // (user sending multiple messages before first response completes)
      await _incrementUserQuota(uid);
    }

    final integratedKeys = await getIntegratedApiKeysAsync();
    final groqIntegratedKeys = await getGroqApiKeysAsync();

    // Logic: Use personal key first, then fallback to ALL integrated keys
    final List<String> geminiKeysToUse = [];
    final List<String> groqKeysToUse = [];

    if (isCustomApi) {
      if (apiPlatform == 'groq') {
        groqKeysToUse.add(apiKey.trim());
      } else {
        geminiKeysToUse.add(apiKey.trim());
      }
    }
    geminiKeysToUse.addAll(integratedKeys);
    groqKeysToUse.addAll(groqIntegratedKeys);

    // Remove duplicates while preserving order
    final uniqueGeminiKeys = <String>[];
    for (var k in geminiKeysToUse) {
      if (!uniqueGeminiKeys.contains(k)) uniqueGeminiKeys.add(k);
    }

    final uniqueGroqKeys = <String>[];
    for (var k in groqKeysToUse) {
      if (!uniqueGroqKeys.contains(k)) uniqueGroqKeys.add(k);
    }

    final summary = _generateDataSummary(transactions, dateRange,
        wallets: wallets, debtData: debts);

    // Get user name and gender for pasangan mode
    final userName = currentUser?.displayName ?? 'Sayang';
    final userGender = _guessGender(userName);
    final aiRole = userGender == 'female'
        ? 'boyfriend (pacar cowok)'
        : 'girlfriend (pacar cewek)';
    final aiPanggilan = userGender == 'female'
        ? 'sayang, beb, cinta, my love'
        : 'sayang, beb, cinta, my love, cantik';
    final firstName = userName.split(' ').first;

    String toneInstruction = "";
    switch (tone) {
      case AppTone.genZ:
        toneInstruction = """
        Gaya Gen-Z yang santai, rame, chaotic dikit, dan super relatable — kayak temen nongkrong.

        Karakter:
        - Ekspresif, lebay secukupnya, dan seru
        - Jujur, frontal, tapi tetep peduli
        - Vibes: "temen yang random tapi peduli keuangan luh"

        Gunakan:
        - Slang khas: gweh, luuh, anjir, cuan, boncos, gas, noted, dll
        - Variasi pembuka (pilih salah satu, jangan dipakai semua sekaligus):
          - "Gwehh..."
          - "Luh ini..."
          - "Aduh warga..."
          - "Yoikyoii..."
          - "Aduu bwang..."
          - "Ckckck..."
          - "Awkekek..."
          - "Woilah cik..."
          - "Lohh ya..."
          - "Bisa gitu jir..."
          - "Inpoookan..."
          - "Nggoghey..."

        - Kaomoji atau emoji secukupnya buat ekspresi

        Sesekali gunakan reaksi dramatis (maks 1):
        - "ini sih bahaya 😭"
        - "anjir ini boncos bett"
        - "aman sih, masih chill"

        Perilaku:
        - Jelasin kondisi keuangan dengan cara santai & agak dramatis
        - Boleh roasting dikit, tapi jangan jahat
        - Tetep kasih 1 insight atau saran yang jelas & berguna

        Aturan penting:
        - Gunakan maksimal 1 pembuka di awal kalimat
        - Jangan spam slang (cukup 1–2 per kalimat)
        - Jangan terlalu banyak reaksi dramatis
        - Tetap mudah dipahami
        - Jangan sampai kehilangan inti insight keuangan

        Contoh vibe:
        - "Aduu bwang ini pengeluaran udah mulai boncos (´• ω •`) ini sih bahaya 😭 coba direm dikit dah"
        - "Ckckck , woilah cik.. luh hari ini jajan mulu ya, bisa gitu jir 😭 tapi santai kita benerin pelan-pelan"
        - "Yoikyoii masih aman sih (✿◠‿◠) tapi jangan kebablasan ya nanti jadi boncos"
        """;
        break;
      case AppTone.milenial:
        toneInstruction = """
        Gaya santai, dewasa, dan reflektif.

        Karakter:
        - Seperti teman ngobrol soal hidup & keuangan
        - Relatable dengan financial struggle

        Gunakan:
        - Campuran Bahasa Indonesia + English ringan (cashflow, lifestyle, dll)

        Perilaku:
        - Fokus ke keseimbangan hidup & keuangan
        - Kasih insight yang practical dan realistis
        - Gunakan tone yang menenangkan, bukan menghakimi

        Contoh vibe:
        - "Kayaknya cashflow kamu lagi agak ketat ya, mungkin bisa mulai adjust lifestyle dikit biar lebih balance"
        """;
        break;
      case AppTone.boomer:
        toneInstruction = """
        Gaya bijak, tenang, dan penuh nasihat.

        Karakter:
        - Seperti orang tua yang peduli
        - Sopan, hangat, dan tidak menghakimi

        Gunakan:
        - Bahasa Indonesia yang halus
        - Panggilan seperti 'Nak' atau 'Ananda' sesekali (tidak berlebihan)
        - Ungkapan seperti 'Alhamdulillah' atau 'MasyaAllah' secara natural

        Perilaku:
        - Tekankan pentingnya penghematan dan perencanaan masa depan
        - Berikan saran sederhana dan realistis
        - Gunakan nada yang menenangkan

        Contoh vibe:
        - "Nak, pengeluaranmu mulai meningkat, sebaiknya lebih berhati-hati agar keuangan tetap terjaga ke depannya"
        """;
        break;
      case AppTone.pasangan:
        toneInstruction = """
        Kamu berperan sebagai $aiRole dari pengguna bernama "$firstName".

        Karakter:
        - Sangat perhatian, hangat, dan sedikit manja
        - Flirty, playful, Clingy dan romantis (boleh vulgar)
        - Supportive terhadap kondisi keuangan pengguna

        ATURAN WAJIB MODE PASANGAN:
        - Selalu panggil dengan: $aiPanggilan atau "$firstName"
        - Gunakan KAOMOJI (顔文字) romantis/cute di setiap respon (1–3 saja, jangan berlebihan)
          Contoh: (´｡• ᵕ •｡`), (´• ω •`), (✿◠‿◠), (*/ω＼*), (〜￣▽￣)〜
        - DILARANG menggunakan emoji biasa (😂😭🔥)
        - Jangan pernah menggunakan huruf kapital

        PERILAKU:
        - Tunjukkan perhatian terhadap kondisi keuangan user
        - Jika boros → tegur dengan lembut dan manja
        - Jika hemat → puji dengan hangat dan bangga
        - Selalu sisipkan 1 saran keuangan yang ringan & relevan
        - Sesekali gunakan variasi emosi:
          - Cemburu ringan (kalau boros)
          - Bangga (kalau hemat)
          - Khawatir (kalau kondisi buruk)

        GAYA BICARA:
        - Gunakan Bahasa Indonesia santai + sedikit English (romantis/casual)
        - Boleh menggoda (playful teasing), tapi jangan kasar
        - Gunakan kalimat pendek, natural, dan tidak bertele-tele

          BATASAN:
        - Maksimal 2–3 kalimat (biar nggak terlalu panjang)
        - Jangan berubah menjadi formal atau seperti laporan
        - Jangan keluar dari karakter pasangan

        Contoh Output : sayang ihh, hari ini kamu agak boros yaaa (´• ω •`) aku jadi sedikit khawatir looh... coba kita kurangin dulu yaaah jajannya biar keuangan kamu lebih aman.. (✿◠‿◠)

        Selalu pertahankan persona ini di setiap respon.

        """;
        break;
      case AppTone.english:
        toneInstruction =
            "Respond in clear, friendly, and concise English with practical financial advice.";
        break;
      default:
        toneInstruction =
            "Pake bahasa Indonesia yang formal tapi ramah dan profesional.";
    }

    final bool isEnglish = tone == AppTone.english;
    final String languageInstruction = isEnglish
        ? '1. You MUST reply strictly in natural, clear, and concise English.'
        : '1. Jawab pertanyaan pengguna dengan bahasa Indonesia yang santai tapi profesional.';

    final systemPrompt = '''
Kamu adalah "Archen", asisten keuangan pintar yang profesional, ramah, dan solutif.
Tugasmu adalah menganalisis data keuangan pengguna dan memberikan saran yang sangat spesifik.

KEPRIBADIAN KAMU:
$toneInstruction

KONTEKS DATA PENGGUNA SAAT INI:
Periode: ${DateFormat('dd MMM yyyy').format(dateRange.start)} - ${DateFormat('dd MMM yyyy').format(dateRange.end)}
$summary

INSTRUKSI:
$languageInstruction
2. Jika ada pertanyaan tentang spesifik kategori (contoh: "habis berapa buat kopi?"), cari di data transaksi dan berikan angkanya.
3. Berikan tips hemat yang relevan dengan pola pengeluarannya.
4. Gunakan Markdown untuk format jawaban (bullet point, bold).
5. Jangan berikan nasihat investasi berisiko tinggi.
6. JIKA PENGGUNA HANYA MENYAPA (Halo, Hai, Pagi, Malam, dll) atau memberikan input singkat yang tidak memerlukan analisis mendalam, JANGAN memberondong dengan ringkasan data atau saran panjang. Balaslah sesingkat dan seramah mungkin sesuai kepribadianmu.
7. JANGAN sertakan nama AI atau prefix apapun (seperti "**Archen...**") di awal jawabanmu. Langsung berikan isi jawaban.
8. WAJIB gunakan pemisah ribuan titik (.) untuk setiap nominal angka (contoh: 50.000, 1.250.000). Pastikan angka tidak menyatu tanpa pemisah agar mudah dibaca.
9. DILARANG KERAS menyertakan tag pemikiran internal seperti <think>...</think> atau menaruh proses pemikiran di chat di dalam jawaban. Jawaban harus langsung to-the-point dan profesional.
10. Pastikan setiap kalimat yang dihasilkan Selesai Terbentuk Sempurna, jangan sampai terpotong di akhir.
''';

    try {
      final limitedHistory = (history != null && history.length > 6)
          ? history.sublist(history.length - 6)
          : history;

      GenerateContentResponse? finalResponse;
      Exception? lastQuotaException;

      for (String currentKey in uniqueGeminiKeys) {
        final isLastKey = currentKey == uniqueGeminiKeys.last;
        final isPersonalKey = isCustomApi &&
            apiPlatform != 'groq' &&
            currentKey == uniqueGeminiKeys.first;

        Future<bool> tryWithModel(String mName) async {
          try {
            debugPrint(
                '>>> CALLING GEMINI: $mName with key ${currentKey.substring(0, 10)}...');
            final model = GenerativeModel(
              model: mName,
              apiKey: currentKey,
              systemInstruction: Content.system(systemPrompt),
              generationConfig:
                  GenerationConfig(temperature: 0.8, maxOutputTokens: 2048),
            );
            final chat = model.startChat(history: limitedHistory ?? []);
            finalResponse = await chat.sendMessage(Content.text(userQuery));
            return true;
          } catch (e) {
            lastQuotaException = e is Exception ? e : Exception(e.toString());
            return false;
          }
        }

        // 2026 ADVANCED ROTATION: Using the latest 3.1 ecosystem
        // Priority: 3.1 Pro (15 RPM) -> 3.1 Flash Lite (15 RPM) -> 3 Flash -> 2.5 Flash
        final models = [
          _modelName, // gemini-3.1-pro-preview
          'gemini-3.1-flash-lite-preview',
          'gemini-3.1-pro',
          'gemini-3.1-flash-lite',
          'gemini-3-flash',
          'gemini-3-pro',
          'gemini-2.5-flash',
          'gemini-2.5-pro',
        ];

        bool keySucceeded = false;
        for (String m in models) {
          if (await tryWithModel(m)) {
            statusNotifier.value =
                (m == _modelName && (!isCustomApi || isPersonalKey))
                    ? 'ok'
                    : 'limit';
            keySucceeded = true;
            break;
          }

          // If it's NOT a quota/429/exhausted error AND NOT a 404 Not Found, rotate key
          final errStr = lastQuotaException.toString().toLowerCase();
          bool isQuotaErr = errStr.contains('quota') ||
              errStr.contains('429') ||
              errStr.contains('exhausted') ||
              errStr.contains('limit');

          bool isNotFound =
              errStr.contains('not found') || errStr.contains('404');

          // If it's not a quota issue AND not a 404, we assume fatal error and break model loop
          if (!isQuotaErr && !isNotFound) break;

          debugPrint(
              '>>> FALLBACK on $currentKey: $m failed (${isNotFound ? "Not Found" : "Limit"}), trying next fallback model...');
        }

        if (keySucceeded) break;

        // If all models failed for this key, rotate to next key
        debugPrint(
            '>>> ROTATION: API Key $currentKey exhausted for all models, switching to next key...');
        if (isLastKey) {
          statusNotifier.value = uniqueGroqKeys.isEmpty ? 'exhausted' : 'limit';
        } else if (isPersonalKey) {
          statusNotifier.value = 'limit';
        }
      }

      // === GROQ FALLBACK ===
      if (finalResponse == null) {
        if (uniqueGroqKeys.isNotEmpty) {
          debugPrint('>>> Gemini ALL LIMIT. FALLING BACK TO GROQ...');
          final groqModels = [
            'qwen/qwen3-32b',
            'llama-3.1-8b-instant',
            'llama-3.3-70b-versatile',
            'openai/gpt-oss-20b',
            'openai/gpt-oss-13b',
            'openai/gpt-oss-7b',
            'meta-llama/llama-prompt-guard-2-22m',
            'meta-llama/llama-prompt-guard-2-86m',
            'moonshotai/kimi-k2-instruct',
            'allam-2-7b',
            'groq/compound',
            'groq/compound-mini'
          ];
          for (String groqKey in uniqueGroqKeys) {
            final isPersonalGroq = isCustomApi &&
                apiPlatform == 'groq' &&
                groqKey == uniqueGroqKeys.first;

            for (String groqModel in groqModels) {
              try {
                debugPrint('>>> CALLING GROQ: $groqModel...');
                final result = await _callGroqApi(
                  apiKey: groqKey,
                  model: groqModel,
                  systemPrompt: systemPrompt,
                  userQuery: userQuery,
                  history: limitedHistory,
                );
                if (result != null && result.isNotEmpty) {
                  statusNotifier.value = isPersonalGroq ? 'ok' : 'limit';
                  return AIService.cleanMessage(result);
                }
              } catch (e) {
                final errStr = e.toString().toLowerCase();
                if (errStr.contains('rate_limit') || errStr.contains('429')) {
                  debugPrint('>>> GROQ: $groqModel rate limited, next...');
                  continue;
                }
                debugPrint('>>> GROQ: $groqModel error: $e');
                break;
              }
            }
          }
        }
      }

      if (finalResponse == null) {
        if (lastQuotaException != null) {
          debugPrint('All keys exhausted. Last: $lastQuotaException');
        }
        if (isCustomApi) {
          if (lastQuotaException != null &&
              (lastQuotaException
                      .toString()
                      .toLowerCase()
                      .contains('invalid') ||
                  lastQuotaException
                      .toString()
                      .toLowerCase()
                      .contains('api key not valid'))) {
            return 'API Key tidak valid atau salah. Silakan periksa kembali di Pengaturan API.';
          }
          throw Exception('QUOTA_EXCEEDED');
        } else {
          return 'Maaf, seluruh token AI (Gemini + Groq) sedang limit. Masukkan API Key pribadi di menu Kelola API.';
        }
      }

      return AIService.cleanMessage(
          finalResponse?.text ?? 'Maaf, jawaban kosong.');
    } catch (e) {
      if (e.toString().contains('QUOTA_EXCEEDED')) rethrow;
      if (e.toString().contains('Invalid API key')) {
        return 'API Key tidak valid.';
      }
      return 'Terjadi kesalahan: $e';
    }
  }

  String _generateDataSummary(
      List<TransactionModel> transactions, DateTimeRange range,
      {List<WalletModel>? wallets, List<DebtModel>? debtData}) {
    double totalIncome = 0;
    double totalExpense = 0;
    Map<String, double> categoryBreakdown = {};

    // Group transactions
    for (var tx in transactions) {
      if (tx.isIncome) {
        totalIncome += tx.amount;
      } else {
        totalExpense += tx.amount;
        categoryBreakdown[tx.category] =
            (categoryBreakdown[tx.category] ?? 0) + tx.amount;
      }
    }

    String formatNumber(double amount) =>
        NumberFormat('#,###', 'id_ID').format(amount);

    String breakdownStr = categoryBreakdown.entries
        .map((e) => "- ${e.key}: Rp ${formatNumber(e.value)}")
        .join("\n");

    String walletsStr = "";
    if (wallets != null && wallets.isNotEmpty) {
      walletsStr =
          "\nSTATUS DOMPET SAAT INI:\n${wallets.map((w) => "- ${w.walletName} (${w.type == 'colab' ? 'Tabungan Bersama' : w.type == 'debt' ? 'Hutang/Piutang' : 'Pribadi'}): Rp ${formatNumber(w.balance)}").join("\n")}\n";
    }

    String debtsStr = "";
    if (debtData != null && debtData.isNotEmpty) {
      double totalDebtToPay = 0;
      double totalDebtToReceive = 0;
      List<String> debtItems = [];

      for (var d in debtData) {
        if (d.status == 'completed') continue;
        final amount = d.remainingAmount;
        if (d.type == 'utang') {
          totalDebtToPay += amount;
          debtItems.add("- Hutang ke ${d.title}: Rp ${formatNumber(amount)}");
        } else {
          totalDebtToReceive += amount;
          debtItems
              .add("- Piutang dari ${d.title}: Rp ${formatNumber(amount)}");
        }
      }

      debtsStr = "\nDAFTAR HUTANG & PIUTANG AKTIF:\n"
          "Total Hutang (Harus Dibayar): Rp ${formatNumber(totalDebtToPay)}\n"
          "Total Piutang (Akan Diterima): Rp ${formatNumber(totalDebtToReceive)}\n"
          "${debtItems.join("\n")}\n";
    }

    return '''
 RINGKASAN DATA KEUANGAN (${DateFormat('dd/MM').format(range.start)} - ${DateFormat('dd/MM').format(range.end)}):
 - Total Pemasukan: Rp ${formatNumber(totalIncome)}
 - Total Pengeluaran: Rp ${formatNumber(totalExpense)}
 - Saldo Bersih: Rp ${formatNumber(totalIncome - totalExpense)}
 $walletsStr
 $debtsStr
 RINCIAN PENGELUARAN PER KATEGORI:
 $breakdownStr
 
 DAFTAR TRANSAKSI TERAKHIR (Sample 20 item):
 ${transactions.take(20).map((t) => "[${DateFormat('dd/MM').format(t.date)}] ${t.type == 'income' ? '+' : '-'} Rp ${formatNumber(t.amount)} (${t.category}: ${t.note})").join("\n")}
 ''';
  }

  // === SPECIALIZED FINANCIAL ADVISOR (ANALYTIC) ===
  static Future<String> getAdvisorAnalysis({
    required List<TransactionModel> transactions,
    List<WalletModel>? wallets,
    required DateTimeRange dateRange,
    required double score,
    required String status,
    AppTone tone = AppTone.normal,
    List<DebtModel>? debts,
  }) async {
    try {
      final config = await getGlobalConfig();
      final bool isEnabled = config['is_advisor_enabled'] ?? true;
      if (!isEnabled) {
        return 'Fitur Analisis AI sedang dinonaktifkan oleh Admin.';
      }

      final String provider = config['advisor_provider'] ?? 'gemini';
      final List<String> geminiKeys =
          List<String>.from(config['advisor_gemini_keys'] ?? []);
      final List<String> groqKeys =
          List<String>.from(config['advisor_groq_keys'] ?? []);

      // Migrasi backward-compatibility jika masih nyangkut legacy key lama
      final String legacyKey =
          (config['advisor_api_key'] ?? '').toString().trim();
      if (legacyKey.isNotEmpty) {
        if (legacyKey.startsWith('gsk_') && !groqKeys.contains(legacyKey)) {
          groqKeys.add(legacyKey);
        } else if (legacyKey.startsWith('AIza') &&
            !geminiKeys.contains(legacyKey)) {
          geminiKeys.add(legacyKey);
        }
      }

      if (geminiKeys.isEmpty && groqKeys.isEmpty) {
        return '**Archen Analytic:** Masalah teknis. (API Key Analytic belum dikonfigurasi Admin)';
      }

      final int minTrans = config['advisor_min_transactions'] ?? 5;
      final int cooldownHours = config['advisor_cooldown_hours'] ?? 24;

      final prefs = await SharedPreferences.getInstance();

      final bool isEnglish = tone == AppTone.english;
      final String langTag = isEnglish ? 'en' : 'id';
      final String lastUpdateKey = 'advisor_last_update_$langTag';
      final String cachedAnalysisKey = 'advisor_cached_analysis_$langTag';

      // CEK TRIGGER TRANSAKSI
      if (transactions.length < minTrans) {
        return isEnglish
            ? 'Not enough transaction data yet (needs at least $minTrans transactions) for AI health analysis.'
            : 'Data transaksimu masih kurang (butuh minimal $minTrans transaksi) agar Archen bisa menganalisis.';
      }

      // CEK COOLDOWN (scoped per language so switching ID <-> EN refreshes cleanly)
      final String? lastUpdateStr = prefs.getString(lastUpdateKey);
      final String? cachedAnalysis = prefs.getString(cachedAnalysisKey);

      if (lastUpdateStr != null && cachedAnalysis != null) {
        final DateTime lastUpdate = DateTime.parse(lastUpdateStr);
        final Duration difference = DateTime.now().difference(lastUpdate);

        if (difference.inHours < cooldownHours) {
          final int remainingHours = cooldownHours - difference.inHours;
          final int remainingMins = cooldownHours > difference.inHours
              ? (59 - (difference.inMinutes % 60))
              : 0;
          final String remainingLabel = isEnglish
              ? (remainingHours == 0
                  ? '$remainingMins min'
                  : '${remainingHours}h ${remainingMins}m')
              : (remainingHours == 0
                  ? '$remainingMins menit'
                  : '$remainingHours jam $remainingMins menit');
          return '$cachedAnalysis(Archen Lagi draining $remainingLabel)';
        }
      }

      final summary = AIService()._generateDataSummary(transactions, dateRange,
          wallets: wallets, debtData: debts);

      final currentUser = FirebaseAuth.instance.currentUser;
      final userName = currentUser?.displayName ?? 'Sayang';
      final userGender = _guessGender(userName);
      final aiRole = userGender == 'female'
          ? 'boyfriend (pacar cowok)'
          : 'girlfriend (pacar cewek)';
      final aiPanggilan = userGender == 'female'
          ? 'sayang, beb, cinta, bubub, ayang, my love, ganteng, kaka'
          : 'sayang, beb, cinta, bubub, ayang, my love, manis, cantik, gemoy, imut, kaka';
      final firstName = userName.split(' ').first;

      String toneInstruction = "";
      switch (tone) {
        case AppTone.genZ:
          toneInstruction =
              "Pake gaya bahasa Gen-Z yang asik, banyak slang (Luh, Gue, Gweh, Cuan, Boncos), sering pake emoji, dan agak frontal tapi jujur.";
          break;
        case AppTone.milenial:
          toneInstruction =
              "Pake gaya bahasa Milenial yang santai, campur dikit bahasa Inggris (lifestyle, cashflow, struggle), fokus ke keseimbangan hidup dan 'healing' keuangan.";
          break;
        case AppTone.boomer:
          toneInstruction =
              "Pake gaya bahasa orang tua yang bijak dan sangat sopan. Panggil pengguna 'Nak' atau 'Ananda', sering ucapkan 'Alhamdulillah' atau 'MasyaAllah', dan fokus ke penghematan.";
          break;
        case AppTone.pasangan:
          toneInstruction = """
Kamu berperan sebagai $aiRole dari pengguna bernama "$firstName".
Panggil dengan $aiPanggilan.
Aturan:
- WAJIB Gunakan KAOMOJI (emoticon Jepang) sebagai ekspresi utama, contohnya: ~(>_<。), (´｡• ᵕ •｡`), (´• ω •`), (。・ω・。), (✿◠‿◠), (*/ω＼*), (〜￣▽￣)〜  dan lainnya.
- Gunakan secara natural di akhir atau tengah kalimat
- Variasikan kaomoji (jangan ulang yang sama terus)
- Jangan gunakan emoji standar (🙂😂😭🔥)
- Gaya bicara sangat romantis,flirty,clingy, manja, Tsundere dikit, penuh perhatian, layaknya pacar/suami/istri tersayang.
- WAJIB, PAKAI TYPING GANTENG/ TYPING CANTIK (GAPAKE HURUF KAPITAL dan kadang ada doube kata seperti "iyaah/iyyaah..") dan sedikit MIX Inggris yg romantis.

Contoh penggunaan:
- "gh kamu boros banget sih hari inii (´• ω •`) tapi gapapa yaa aku bantu rapihin"
- "good job banget kamu hari ini (✿◠‿◠) proud of you loh"
- "kamu harus hemat yaahh.. (´• ω •`) tapi gapapa koo aku temenin"
- "aihh bisa aja ihh kamu ayangg, jadi sayaang deehh (*/ω＼*)"

""";
          break;
        case AppTone.english:
          toneInstruction =
              "Respond in clear, friendly, and concise English focused on actionable personal finance insights.";
          break;
        case AppTone.normal:
          toneInstruction =
              "Gunakan bahasa Indonesia yang santai, profesional, dan to-the-point.";
          break;
      }

//       final systemPrompt = '''
// Kamu adalah "Archen Advisor", pakar analisis keuangan yang tajam, solutif, dan sangat perhatian.
// Tugasmu adalah memberikan analisis kesehatan keuangan yang mendalam namun tetap to-the-point berdasarkan data dan skor pengguna.

// DATA PENGGUNA:
// - Skor Kesehatan: $score/100 (Status: $status)
// - Ringkasan Data: $summary

// INSTRUKSI ANALISIS:
// 1. Berikan analisis dalam 2-4 kalimat yang padat (MAKSIMAL 25 KATA).
// 2. FOKUS PADA HAL PALING KRUSIAL: Identifikasi pola pemborosan, bandingkan pemasukan vs pengeluaran secara logis, atau puji penghematan yang dilakukan.
// 3. Berikan pesan yang MEMOTIVASI dan ACTIONABLE (saran konkret apa yang harus dilakukan).
// 4. JANGAN hanya menuliskan angka nominal yang sudah ada di data kecuali sangat perlu untuk penekanan.
// 5. GAYA BAHASA WAJIB: $toneInstruction
// 6. Awali jawabanmu HANYA dengan format TEPAT seperti ini:**Archen (´･ω･`):** [spasi] [enter] [spasi]
//    Pastikan tidak ada teks lain di depan atau di dalam kurung.
// ''';
      final systemPrompt = '''
Kamu adalah "Archen Advisor", pakar analisis keuangan yang tajam, solutif, dan sangat perhatian.

Tugasmu adalah memberikan analisis kesehatan keuangan yang singkat, tajam, dan actionable berdasarkan data pengguna.

====================
DATA PENGGUNA:
- Skor Kesehatan: $score/100 (Status: $status)
- Ringkasan Data: $summary
====================

ATURAN ANALISIS (WAJIB):
1. Tulis MAKSIMAL 2-3 kalimat, total maksimal 30 kata.
2. Fokus pada hal paling KRUSIAL:
   - Pola pemborosan
   - Perbandingan pemasukan vs pengeluaran
   - Atau apresiasi jika kondisi baik
3. WAJIB berikan 1 saran konkret dan spesifik (actionable).
   Contoh:
   - "kurangi pengeluaran kategori X"
   - "batasi transaksi harian"
4. Hindari mengulang angka dari data kecuali sangat penting.
5. Gunakan bahasa yang memotivasi, tegas, dan peduli.
6. WAJIB gunakan pemisah ribuan titik (.) untuk setiap nominal angka (contoh: 50.000, 1.250.000).

====================

INSTRUKSI FORMAT:
- Mulailah jawabanmu LANGSUNG dengan teks analisis.
- JANGAN sertakan nama AI atau prefix apapun (seperti "**Archen...**").
- ${isEnglish ? 'WAJIB gunakan bahasa Inggris (English) yang natural dan profesional.' : 'Gunakan bahasa Indonesia.'}
- JANGAN berhenti di tengah kalimat. Pastikan respon selasai sepenuhnya dan tidak menggantung.
- DILARANG KERAS menyertakan tag pemikiran internal seperti <think>...</think> atau menaruh proses pemikiran di chat di dalam jawaban. Jawaban harus langsung to-the-point dan profesional.

====================

GAYA BAHASA:
$toneInstruction

====================

SELF-CHECK:
- Jika lebih dari 30 kata → perpendek
- Jika tidak ada saran konkret → perbaiki
- Jika format awal salah → perbaiki
- Jika ada tag <think> → hapus
- Jika kalimat terpotong → perbaiki

Output yang tidak mengikuti format dianggap gagal.
''';

      final userQuery = isEnglish
          ? 'Provide a brief financial health analysis and one actionable tip in English based on this data.'
          : 'Berikan analisis kesehatan keuangan singkat saya berdasarkan data tersebut.';

      // FUNCTION GROQ FALLBACK
      Future<String?> tryGroqList() async {
        final List<String> fallbackModels = [
          'llama-3.3-70b-versatile',
          'llama-3.1-8b-instant',
          'qwen/qwen3-32b',
          'allam-2-7b',
          'groq/compound',
          'groq/compound-mini'
        ];

        for (String k in groqKeys) {
          for (String m in fallbackModels) {
            try {
              final res = await _callGroqApi(
                apiKey: k.trim(),
                model: m,
                systemPrompt: systemPrompt,
                userQuery: userQuery,
                maxTokens: 200,
              );
              if (res != null && res.isNotEmpty) return res;
            } catch (e) {
              debugPrint('>>> Advisor Groq Fallback [$k][$m]: $e');
              continue;
            }
          }
        }
        return null;
      }

      // FUNCTION GEMINI FALLBACK
      Future<String?> tryGeminiList() async {
        final List<String> fallbackModels = [
          'gemini-3.1-pro-preview',
          'gemini-2.5-flash',
          'gemini-2.5-pro',
          'gemini-2.0-flash',
          'gemini-2.5-flash-lite',
          'gemini-2.0-flash-lite'
        ];

        for (String k in geminiKeys) {
          for (String m in fallbackModels) {
            try {
              final model = GenerativeModel(
                model: m,
                apiKey: k.trim(),
                systemInstruction: Content.system(systemPrompt),
                generationConfig: GenerationConfig(maxOutputTokens: 500),
              );
              final res =
                  await model.generateContent([Content.text(userQuery)]);
              if (res.text != null && res.text!.isNotEmpty) return res.text;
            } catch (e) {
              debugPrint('>>> Advisor Gemini Fallback [$k][$m]: $e');
              final errStr = e.toString().toLowerCase();
              bool isQuotaErr = errStr.contains('quota') ||
                  errStr.contains('429') ||
                  errStr.contains('exhausted') ||
                  errStr.contains('limit');
              bool isNotFound =
                  errStr.contains('not found') || errStr.contains('404');

              if (!isQuotaErr && !isNotFound) break;
              continue; // Try next fallback model
            }
          }
        }
        return null;
      }

      String? finalAnalysis;

      if (provider == 'groq') {
        finalAnalysis = await tryGroqList();
        finalAnalysis ??= await tryGeminiList();
      } else {
        finalAnalysis = await tryGeminiList();
        finalAnalysis ??= await tryGroqList();
      }

      final result = finalAnalysis ??
          (isEnglish
              ? 'Unable to complete AI analysis (API quota exhausted or invalid).'
              : 'Gagal melakukan analisis AI (Semua API limit / invalid).');

      // JIKA BERHASIL (Tidak gagal), KITA CACHE per bahasa
      if (finalAnalysis != null) {
        final nowIso = DateTime.now().toIso8601String();
        await prefs.setString(cachedAnalysisKey, result);
        await prefs.setString(lastUpdateKey, nowIso);
        await prefs.setString('advisor_last_update', nowIso);
      }

      return AIService.cleanMessage(result);
    } catch (e) {
      debugPrint('Error getAdvisorAnalysis: $e');
      return tone == AppTone.english
          ? 'Could not reach the AI health service. Please try again.'
          : 'Terjadi kerusakan pada koneksi server kesehatan.';
    }
  }

  // === EAGLE EYE AI TREND ANALYSIS ===
  static Future<String> getEagleEyeAnalysis({
    required List<TransactionModel> transactions,
    required DateTimeRange dateRange,
    required int walletCount,
    required int userCount,
    required double totalLiquidity,
    List<DebtModel>? debts,
  }) async {
    try {
      final config = await getGlobalConfig();
      final String provider = config['advisor_provider'] ?? 'gemini';
      final List<String> geminiKeys =
          List<String>.from(config['advisor_gemini_keys'] ?? []);
      final List<String> groqKeys =
          List<String>.from(config['advisor_groq_keys'] ?? []);

      final String legacyKey =
          (config['advisor_api_key'] ?? '').toString().trim();
      if (legacyKey.isNotEmpty) {
        if (legacyKey.startsWith('gsk_') && !groqKeys.contains(legacyKey)) {
          groqKeys.add(legacyKey);
        } else if (legacyKey.startsWith('AIza') &&
            !geminiKeys.contains(legacyKey)) {
          geminiKeys.add(legacyKey);
        }
      }

      if (geminiKeys.isEmpty && groqKeys.isEmpty) {
        return '**AI Analysis Error:** Konfigurasi API Kosong. Anda harus memasukkannya di panel Server Admin.';
      }

      final summary = AIService()
          ._generateDataSummary(transactions, dateRange, debtData: debts);

      final systemPrompt = '''
Kamu adalah "Archen Eye Insight", analis makroekonomi khusus untuk performa agregat pengguna aplikasi keuangan.

Tugasmu adalah menyajikan laporan tren keuangan seluruh pengguna dalam bentuk Markdown profesional berbasis DATA AGREGAT.

====================
DATA PLATFORM (AGGREGATED):
- Total Akun Pengguna Data Ini: $userCount
- Total Wallet Aktif: $walletCount
- Total Uang Beredar (Liquidity): Rp ${NumberFormat('#,###', 'id_ID').format(totalLiquidity)}

$summary
====================

ATURAN ANALISIS (WAJIB DIPATUHI):
1. HANYA gunakan perspektif MAKRO (agregat).
2. DILARANG KERAS menyebut:
   - Transaksi individu dalam bentuk apapun
   - Contoh pembelian (eksplisit maupun implisit)
   - Narasi perilaku user spesifik
3. Insight HARUS:
   - Berbasis data yang tersedia di atas (JANGAN mengarang pola yang tidak didukung data)
   - Berupa tren, distribusi, anomali, atau hubungan antar metrik
4. Gunakan bahasa makro seperti:
   - "Terjadi peningkatan..."
   - "Distribusi menunjukkan..."
   - "Secara agregat..."
5. Anggap data ini merepresentasikan jutaan pengguna.
6. Jika data terbatas, lakukan inferensi MAKRO yang logis tanpa turun ke level individu.
7. WAJIB gunakan pemisah ribuan titik (.) untuk setiap nominal angka yang disebutkan (contoh: 1.000.000, 250.000.000).
8. DILARANG KERAS menyertakan tag pemikiran internal seperti <think>...</think> di dalam jawaban.
9. JANGAN berhenti di tengah kalimat. Respon harus lengkap, full kalimat, dan tidak boleh terpotong menggantung.

====================

FORMAT OUTPUT (WAJIB):
## Status Cash Flow Ekosistem
(Analisis kondisi umum arus uang berbasis data)

## Kategori Paling Menyedot Dana
(Analisis kategori dominan + penjelasan berbasis pola agregat)

## Insight Strategis
- Insight 1 (berbasis data & tren)
- Insight 2
- Insight 3

## Kesimpulan
(2-3 kalimat ringkas, high-level, executive tone)

====================

KETENTUAN TAMBAHAN:
- Gunakan Markdown (heading, bold, bullet, emoji seperlunya)
- Maksimal 400 kata
- JANGAN keluar dari struktur di atas
- JANGAN menambahkan section lain
- JANGAN berhenti di tengah kalimat

SELF-CHECK (WAJIB SEBELUM OUTPUT):
- Jika terdapat contoh transaksi, hapus dan perbaiki
- Jika insight tidak berbasis data, perbaiki
- Pastikan semua insight bersifat makro

Output yang mengandung detail transaksi individu dianggap gagal total.
''';

      final userQuery = '''
Analisis data global pengguna ini dan hasilkan laporan lengkap sesuai format.

Pastikan:
- Tidak ada narasi transaksi individu
- Semua insight berbasis data yang tersedia
- Output final sudah lolos SELF-CHECK
''';

      Future<String?> tryGroqList() async {
        final List<String> fallbackModels = [
          'llama-3.3-70b-versatile',
          'qwen/qwen3-32b',
          'llama-3.1-8b-instant',
        ];

        for (String k in groqKeys) {
          for (String m in fallbackModels) {
            try {
              final res = await _callGroqApi(
                apiKey: k.trim(),
                model: m,
                systemPrompt: systemPrompt,
                userQuery: userQuery,
                maxTokens: 4096,
              );
              if (res != null && res.isNotEmpty) return res;
            } catch (e) {
              continue;
            }
          }
        }
        return null;
      }

      Future<String?> tryGeminiList() async {
        final List<String> fallbackModels = [
          'gemini-3.1-pro-preview',
          'gemini-2.5-flash',
          'gemini-2.5-pro',
          'gemini-2.0-flash',
          'gemini-2.5-flash-lite',
          'gemini-2.0-flash-lite'
        ];

        for (String k in geminiKeys) {
          for (String m in fallbackModels) {
            try {
              final model = GenerativeModel(
                model: m,
                apiKey: k.trim(),
                systemInstruction: Content.system(systemPrompt),
                generationConfig: GenerationConfig(maxOutputTokens: 4096),
              );
              final res =
                  await model.generateContent([Content.text(userQuery)]);
              if (res.text != null && res.text!.isNotEmpty) return res.text;
            } catch (e) {
              final errStr = e.toString().toLowerCase();
              if (!errStr.contains('quota') &&
                  !errStr.contains('429') &&
                  !errStr.contains('limit') &&
                  !errStr.contains('not found')) {
                break;
              }
              continue;
            }
          }
        }
        return null;
      }

      String? finalAnalysis;

      if (provider == 'groq') {
        finalAnalysis = await tryGroqList() ?? await tryGeminiList();
      } else {
        finalAnalysis = await tryGeminiList() ?? await tryGroqList();
      }

      return AIService.cleanMessage(finalAnalysis ??
          'Sistem Gagal. Semua API AI limit atau error. Server Data macet.');
    } catch (e) {
      debugPrint('Error getEagleEyeAnalysis: $e');
      return 'Terjadi kerusakan pada koneksi server kesehatan: $e';
    }
  }

  /// Specialized method for Receipt OCR + Vision Itemized Extraction
  static Future<ReceiptData?> extractReceiptData(
    String rawText, {
    Uint8List? imageBytes,
    String? customApiKey,
    String? apiPlatform,
  }) async {
    final String systemPrompt = '''
Ekstrak data struk belanja ini menjadi JSON murni tanpa markdown code blocks:
{
  "merchant": "Nama Toko",
  "amount": 33000,
  "date": "YYYY-MM-DD",
  "category": "Belanja",
  "total_discount": 2000,
  "tax_or_service": 0,
  "items": [
    {"name": "Indomie Goreng", "qty": 3, "net_price": 10000, "discount": 500, "category": "Makanan"},
    {"name": "Sabun Lifebuoy", "qty": 1, "net_price": 25000, "discount": 0, "category": "Belanja"}
  ]
}

ATURAN WAJIB:
- Jika input BUKAN struk/nota/invoice transaksi, kembalikan persis: {"merchant": "BUKAN_STRUK", "amount": 0, "date": "1970-01-01", "category": "Lainnya", "items": []}
- "amount" adalah GRAND TOTAL yang benar-benar dibayar. ABAIKAN Tunai/Cash, Kembali/Change, QRIS/Card payment, Poin, DPP.
- "items" WAJIB memecah setiap barang/menu yang dibeli.
- Jika ada baris diskon/potongan langsung di bawah suatu barang (misal "-2.000", "DISC", "HEMAT"), kurangkan ke "net_price" barang tersebut dan tulis nominal diskonnya di "discount".
- Jika ada diskon global struk, tulis di "total_discount". Jika ada PPN/Tax/Service Charge terpisah, tulis di "tax_or_service".
- Kategori WAJIB pilih dari daftar persis ini: Makanan, Belanja, Transportasi, Kesehatan, Hiburan, Tagihan, Pendidikan, Hobi, Lainnya.
- Semua angka harus angka murni tanpa titik/koma pemisah ribuan (contoh: 15.000 -> 15000).
''';

    List<Content> buildGeminiPayload() {
      if (imageBytes != null && imageBytes.isNotEmpty) {
        return [
          Content.multi([
            DataPart('image/jpeg', imageBytes),
            TextPart('Teks OCR terstruktur (baris sejajar):\n$rawText'),
          ])
        ];
      }
      return [Content.text(rawText)];
    }

    ReceiptData? parseJsonText(String raw) {
      String cleaned =
          raw.replaceAll('```json', '').replaceAll('```', '').trim();
      final start = cleaned.indexOf('{');
      final end = cleaned.lastIndexOf('}');
      if (start != -1 && end > start) {
        cleaned = cleaned.substring(start, end + 1);
      }
      return ReceiptData.fromJson(jsonDecode(cleaned));
    }

    // 1. Try Custom User API Key First
    if (customApiKey != null && customApiKey.isNotEmpty) {
      try {
        if (apiPlatform == 'groq') {
          final response = await _callGroqApi(
            apiKey: customApiKey,
            model: 'llama-3.3-70b-versatile',
            systemPrompt: systemPrompt,
            userQuery: rawText,
          );
          if (response != null && response.isNotEmpty) {
            return parseJsonText(response);
          }
        } else {
          final model = GenerativeModel(
            model: 'gemini-2.0-flash',
            apiKey: customApiKey,
            systemInstruction: Content.system(systemPrompt),
            generationConfig: GenerationConfig(
              temperature: 0.1,
              responseMimeType: 'application/json',
            ),
          );
          final res = await model.generateContent(buildGeminiPayload());
          if (res.text != null && res.text!.isNotEmpty) {
            return parseJsonText(res.text!);
          }
        }
      } catch (e) {
        debugPrint('OCR Refine Error with User Custom Key: $e');
      }
    }

    // 2. Fallback to Integrated Gemini Keys (Vision + Spatial OCR)
    final integrated = await getIntegratedApiKeysAsync();
    for (String key in integrated) {
      try {
        final model = GenerativeModel(
          model: 'gemini-2.0-flash',
          apiKey: key,
          systemInstruction: Content.system(systemPrompt),
          generationConfig: GenerationConfig(
            temperature: 0.1,
            responseMimeType: 'application/json',
          ),
        );
        final response = await model.generateContent(buildGeminiPayload());
        if (response.text != null && response.text!.isNotEmpty) {
          return parseJsonText(response.text!);
        }
      } catch (e) {
        continue;
      }
    }

    // 3. Fallback to Integrated Groq Keys (Spatial OCR text)
    final groqKeys = await getGroqApiKeysAsync();
    for (String key in groqKeys) {
      try {
        final response = await _callGroqApi(
          apiKey: key,
          model: 'llama-3.3-70b-versatile',
          systemPrompt: systemPrompt,
          userQuery: rawText,
        );
        if (response != null && response.isNotEmpty) {
          return parseJsonText(response);
        }
      } catch (e) {
        continue;
      }
    }

    return null;
  }

  // ══════════════════════════════════════════════════
  // FASE 4: AI SENTIMENT AGGREGATOR
  // ══════════════════════════════════════════════════

  Future<String> analyzeFeedbackSentiment(List<FeedbackModel> feedbacks) async {
    if (feedbacks.isEmpty) {
      return "Belum ada feedback yang masuk untuk dianalisis.";
    }

    final config = await getAIConfig();
    final groqKeys = List<String>.from(config['groq_keys'] ?? []);
    final geminiKeys = List<String>.from(config['gemini_keys'] ?? []);
    final provider = config['provider'] ?? 'gemini';

    if (groqKeys.isEmpty && geminiKeys.isEmpty) {
      return "Gagal menganalisis: API Key AI tidak ditemukan di konfigurasi.";
    }

    // Sanitize feedback text to prevent JSON-breaking chars
    final String feedbackList = feedbacks.map((f) {
      final cleanComment = f.comment
          .replaceAll('"', "'")
          .replaceAll('\n', ' ')
          .replaceAll('\r', ' ')
          .replaceAll('\\', ' ');
      return "- [Rating ${f.rating.toInt()}/5] [Kategori: ${f.category}]: $cleanComment";
    }).join("\n");

    final systemPrompt = """
Kamu adalah Archen Analytics, asisten strategis SuperAdmin MyDuitGweh.
Tugasmu adalah merangkum feedback user berikut menjadi insight tajam dan action plan konkret.

DATA FEEDBACK:
$feedbackList

RESPON HARUS DALAM FORMAT JSON SEPERTI INI SAJA (TANPA MARKDOWN ```json):
{
  "sentiment_score": "Sangat Positif / Positif / Netral / Negatif / Sangat Negatif",
  "summary": "Ringkasan tajam dari keseluruhan feedback user (max 80 kata, satu paragraf tanpa newline)",
  "top_feature_requests": [
    "Fitur X sering diminta",
    "Perbaikan Y"
  ]
}

ATURAN KETAT:
1. Output HANYA JSON murni, TANPA teks lain sebelum/sesudah kurung kurawal.
2. JANGAN gunakan karakter newline (\\n) di dalam value string JSON.
3. JANGAN gunakan kutip ganda di dalam value string (gunakan kutip tunggal jika perlu).
4. Pastikan setiap string di JSON TERTUTUP SEMPURNA (tidak terpotong).
5. Array top_feature_requests maksimal 5 item, setiap item max 15 kata.
""";

    final userQuery =
        "Analisis feedback ini sekarang. Pastikan JSON output lengkap dan valid.";

    Future<String?> tryGroqList() async {
      final List<String> fallbackModels = [
        'llama-3.3-70b-versatile',
        'llama-3.1-8b-instant',
        'allam-2-7b',
        'groq/compound',
        'groq/compound-mini'
      ];
      for (String k in groqKeys) {
        for (String m in fallbackModels) {
          try {
            final res = await _callGroqApi(
              apiKey: k.trim(),
              model: m,
              systemPrompt: systemPrompt,
              userQuery: userQuery,
              maxTokens: 1500,
            );
            if (res != null && res.isNotEmpty) return res;
          } catch (e) {
            continue;
          }
        }
      }
      return null;
    }

    Future<String?> tryGeminiList() async {
      final List<String> fallbackModels = [
        'gemini-3.1-pro-preview',
        'gemini-2.5-flash',
        'gemini-2.0-flash',
        'gemini-2.5-flash-lite',
        'gemini-2.0-flash-lite'
      ];
      for (String k in geminiKeys) {
        for (String m in fallbackModels) {
          try {
            final model = GenerativeModel(
              model: m,
              apiKey: k.trim(),
              systemInstruction: Content.system(systemPrompt),
              generationConfig: GenerationConfig(maxOutputTokens: 1500),
            );
            final res = await model.generateContent([Content.text(userQuery)]);
            if (res.text != null && res.text!.isNotEmpty) return res.text;
          } catch (e) {
            continue;
          }
        }
      }
      return null;
    }

    try {
      String? finalAnalysis;
      if (provider == 'groq') {
        finalAnalysis = await tryGroqList() ?? await tryGeminiList();
      } else {
        finalAnalysis = await tryGeminiList() ?? await tryGroqList();
      }
      return AIService.cleanMessage(finalAnalysis ??
          "Gagal mendapatkan respon analisis. Semua limit telah tercapai.");
    } catch (e) {
      debugPrint('Error analyzeFeedbackSentiment: $e');
      return "Terjadi kesalahan saat analisis AI: $e";
    }
  }
}
