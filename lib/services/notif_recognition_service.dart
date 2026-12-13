import 'package:flutter/foundation.dart';

class TransactionData {
  final double amount;
  final bool isIncome;
  final String description;
  final String sourceApp;
  final String category;
  final String? refId;

  TransactionData({
    required this.amount,
    required this.isIncome,
    required this.description,
    required this.sourceApp,
    this.category = 'Belanja',
    this.refId,
  });
}

class NotifRecognitionService {
  // Financial Apps Package Names (Indonesian Banks & E-Wallets)
  static const Map<String, String> _financialApps = {
    'com.bca': 'BCA Mobile',
    'com.bca.mybca.omni.android': 'myBCA',
    'com.bcadigital.blu': 'blu by BCA',
    'id.co.bri.brimo': 'BRImo',
    'com.bankmandiri.livin': "Livin' Mandiri",
    'id.bmri.livin': "Livin' Mandiri",
    'src.com.bni': 'BNI Mobile',
    'id.bni.wondr': 'wondr by BNI',
    'id.co.bankbkemobile.digitalbank': 'SeaBank',
    'com.jago.digitalBanking': 'Bank Jago',
    'com.bsm.activity2': 'BSI Mobile',
    'com.gojek.app': 'GoPay',
    'com.gojek.gopay': 'GoPay',
    'com.shopee.id': 'ShopeePay',
    'com.ovo.id': 'OVO',
    'id.dana': 'DANA',
    'com.telkom.mwallet': 'LinkAja',
    'id.flip': 'Flip',
    'com.btpn.dc': 'Jenius',
    'id.co.cimbniaga.mobile.android': 'OCTO Mobile',
    'net.myinfosys.PermataMobileX': 'PermataME',
  };

  /// Distinct list of supported bank/e-wallet names for Profile wallet mapping UI
  static List<String> get supportedBankNames =>
      _financialApps.values.toSet().toList()..sort();

  // Anti-promo & Anti-OTP blocklist
  static const List<String> _blocklistKeywords = [
    'kode otp',
    'otp ',
    ' otp',
    'kode verifikasi',
    'verification code',
    'jangan bagikan',
    'rahasia',
    'promo ',
    'diskon hingga',
    'cashback hingga',
    'cashback s/d',
    'voucher',
    'klaim sekarang',
    'ajak teman',
    'yuk transaksi',
    'serbu',
    'flash sale',
    'gratis ongkir',
    'dapatkan ',
    'menangkan ',
    'undian',
    'cicilan 0%',
    'pinjaman',
    'limit hingga',
    'tagihan akan jatuh tempo',
  ];

  // Must contain at least one completed-transaction indicator
  static const List<String> _txCompletedKeywords = [
    'berhasil',
    'sukses',
    'success',
    'diterima',
    'dana masuk',
    'uang masuk',
    'transfer',
    'pembayaran',
    'bayar',
    'qris',
    'debit',
    'kredit',
    'top up',
    'topup',
    'terima uang',
    'mutasi',
    'pembelian',
    'tarik tunai',
  ];

  static const List<String> _incomeKeywords = [
    'diterima',
    'dana masuk',
    'uang masuk',
    'terima uang',
    'top up berhasil',
    'topup berhasil',
    'transfer dari',
    'kredit',
    'pemasukan',
    'refund',
    'masuk sebesar',
  ];

  static const List<String> _expenseKeywords = [
    'pembayaran',
    'transfer ke',
    'kirim ke',
    'qris',
    'bayar',
    'debit',
    'pengeluaran',
    'berhasil kirim',
    'pembelian',
    'tarik tunai',
    'keluar sebesar',
  ];

  static bool isFinancialApp(String packageName) {
    return _financialApps.containsKey(packageName);
  }

  static String getAppName(String packageName) {
    return _financialApps[packageName] ?? 'Keuangan';
  }

  static TransactionData? parseTransaction(String packageName, String text) {
    if (text.trim().isEmpty) return null;
    final lowerText = text.toLowerCase();

    // 1. Block promos & OTPs immediately
    for (final blocked in _blocklistKeywords) {
      if (lowerText.contains(blocked)) {
        debugPrint('NotifRecognition: Blocked promo/OTP -> "$blocked"');
        return null;
      }
    }

    // 2. Require at least one completed-transaction keyword
    final hasTxSignal =
        _txCompletedKeywords.any((kw) => lowerText.contains(kw));
    if (!hasTxSignal) return null;

    // 3. Determine Income vs Expense
    bool? isIncome;
    for (final keyword in _incomeKeywords) {
      if (lowerText.contains(keyword)) {
        isIncome = true;
        break;
      }
    }
    if (isIncome == null) {
      for (final keyword in _expenseKeywords) {
        if (lowerText.contains(keyword)) {
          isIncome = false;
          break;
        }
      }
    }
    isIncome ??= false;

    // 4. Strictly extract currency-prefixed amount (Rp / IDR)
    final currencyRegex = RegExp(
      r'(?:rp\.?|idr)\s*([\d]{1,3}(?:[.,]\d{3})*(?:[.,]\d{1,2})?|\d{3,})',
      caseSensitive: false,
    );
    final match = currencyRegex.firstMatch(text);
    if (match == null) return null;

    final String amountStr = match.group(1)!;
    final double? parsedAmount = _parseIndonesianAmount(amountStr);
    if (parsedAmount == null ||
        parsedAmount < 500 ||
        parsedAmount > 500000000) {
      return null;
    }

    // 5. Extract optional Reference ID / RRN for exact deduplication
    final refMatch = RegExp(
      r'(?:ref|rrn|no\.?\s*ref|id\s*transaksi)[:\s#-]*([A-Za-z0-9]{6,24})',
      caseSensitive: false,
    ).firstMatch(text);
    final String? refId = refMatch?.group(1);

    // 6. Infer canonical category from notification text
    final String category = _inferCategory(lowerText, isIncome);

    final cleanedDesc = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    return TransactionData(
      amount: parsedAmount,
      isIncome: isIncome,
      description: cleanedDesc.length > 72
          ? '${cleanedDesc.substring(0, 69)}...'
          : cleanedDesc,
      sourceApp: getAppName(packageName),
      category: category,
      refId: refId,
    );
  }

  static double? _parseIndonesianAmount(String amountStr) {
    try {
      if (amountStr.contains(',') && amountStr.contains('.')) {
        // Determine which separator is decimal based on last position
        if (amountStr.lastIndexOf(',') > amountStr.lastIndexOf('.')) {
          return double.parse(
              amountStr.replaceAll('.', '').replaceAll(',', '.'));
        } else {
          return double.parse(amountStr.replaceAll(',', ''));
        }
      } else if (amountStr.contains(',')) {
        final parts = amountStr.split(',');
        if (parts.length == 2 && parts[1].length <= 2) {
          return double.parse(amountStr.replaceAll(',', '.'));
        }
        return double.parse(amountStr.replaceAll(',', ''));
      } else if (amountStr.contains('.')) {
        final parts = amountStr.split('.');
        if (parts.length == 2 && parts[1].length <= 2) {
          return double.parse(amountStr);
        }
        return double.parse(amountStr.replaceAll('.', ''));
      }
      return double.parse(amountStr);
    } catch (e) {
      debugPrint('Error parsing notif amount: $e');
      return null;
    }
  }

  static String _inferCategory(String lowerText, bool isIncome) {
    if (isIncome) {
      if (lowerText.contains('gaji') || lowerText.contains('payroll')) {
        return 'Gaji';
      }
      return 'Transfer Masuk';
    }
    if (lowerText.contains('gofood') ||
        lowerText.contains('grabfood') ||
        lowerText.contains('shopeefood') ||
        lowerText.contains('kopi') ||
        lowerText.contains('cafe') ||
        lowerText.contains('resto') ||
        lowerText.contains('mcd') ||
        lowerText.contains('kfc') ||
        lowerText.contains('starbucks') ||
        lowerText.contains('warung') ||
        lowerText.contains('bakery')) {
      return 'Makanan';
    }
    if (lowerText.contains('indomaret') ||
        lowerText.contains('alfamart') ||
        lowerText.contains('alfamidi') ||
        lowerText.contains('superindo') ||
        lowerText.contains('tokopedia') ||
        lowerText.contains('shopee') ||
        lowerText.contains('lazada') ||
        lowerText.contains('blibli')) {
      return 'Belanja';
    }
    if (lowerText.contains('gojek') ||
        lowerText.contains('grab') ||
        lowerText.contains('pertamina') ||
        lowerText.contains('shell') ||
        lowerText.contains('kai') ||
        lowerText.contains('parkir') ||
        lowerText.contains('tol')) {
      return 'Transportasi';
    }
    if (lowerText.contains('pln') ||
        lowerText.contains('listrik') ||
        lowerText.contains('pdam') ||
        lowerText.contains('indihome') ||
        lowerText.contains('telkomsel') ||
        lowerText.contains('pulsa') ||
        lowerText.contains('bpjs')) {
      return 'Tagihan';
    }
    if (lowerText.contains('apotek') ||
        lowerText.contains('klinik') ||
        lowerText.contains('rumah sakit') ||
        lowerText.contains('halodoc')) {
      return 'Kesehatan';
    }
    if (lowerText.contains('transfer')) {
      return 'Transfer Keluar';
    }
    return 'Belanja';
  }
}
