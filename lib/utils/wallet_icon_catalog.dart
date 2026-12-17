import 'package:flutter/cupertino.dart';

enum WalletIconCategory {
  all,
  ewallet,
  bank,
  digitalBank,
  investment,
  general,
}

class WalletIconOption {
  final String id;
  final String label;
  final WalletIconCategory category;
  final List<String> keywords;
  final String? assetPath;
  final IconData? iconData;
  final Color? accentColor;

  const WalletIconOption({
    required this.id,
    required this.label,
    required this.category,
    this.keywords = const [],
    this.assetPath,
    this.iconData,
    this.accentColor,
  });

  bool get isImage => assetPath != null;

  bool matchesQuery(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return true;
    if (label.toLowerCase().contains(q)) return true;
    if (id.toLowerCase().contains(q)) return true;
    for (final k in keywords) {
      if (k.toLowerCase().contains(q)) return true;
    }
    return false;
  }
}

class WalletIconCatalog {
  WalletIconCatalog._();

  static const List<WalletIconOption> items = [
    // --- E-Wallets ---
    WalletIconOption(
      id: 'gopay',
      label: 'GoPay',
      category: WalletIconCategory.ewallet,
      keywords: ['gojek', 'ewallet', 'e-wallet', 'qris', 'dompet'],
      assetPath: 'assets/icons/wallets/gopay.png',
    ),
    WalletIconOption(
      id: 'dana',
      label: 'DANA',
      category: WalletIconCategory.ewallet,
      keywords: ['ewallet', 'e-wallet', 'qris', 'dompet'],
      assetPath: 'assets/icons/wallets/dana.png',
    ),
    WalletIconOption(
      id: 'ovo',
      label: 'OVO',
      category: WalletIconCategory.ewallet,
      keywords: ['grab', 'ewallet', 'e-wallet', 'qris'],
      assetPath: 'assets/icons/wallets/ovo.png',
    ),
    WalletIconOption(
      id: 'shopeepay',
      label: 'ShopeePay',
      category: WalletIconCategory.ewallet,
      keywords: ['shopee', 'spay', 'ewallet', 'e-wallet', 'qris'],
      assetPath: 'assets/icons/wallets/shopeepay.png',
    ),
    WalletIconOption(
      id: 'linkaja',
      label: 'LinkAja',
      category: WalletIconCategory.ewallet,
      keywords: ['telkomsel', 'tcash', 'syariah', 'ewallet'],
      assetPath: 'assets/icons/wallets/linkaja.png',
    ),
    WalletIconOption(
      id: 'isaku',
      label: 'i.saku',
      category: WalletIconCategory.ewallet,
      keywords: ['indomaret', 'isaku', 'ewallet'],
      assetPath: 'assets/icons/wallets/isaku.png',
    ),
    WalletIconOption(
      id: 'sakuku',
      label: 'Sakuku',
      category: WalletIconCategory.ewallet,
      keywords: ['bca', 'ewallet'],
      assetPath: 'assets/icons/wallets/sakuku.png',
    ),
    WalletIconOption(
      id: 'flip',
      label: 'Flip',
      category: WalletIconCategory.ewallet,
      keywords: ['transfer', 'gratis', 'ewallet'],
      assetPath: 'assets/icons/wallets/flip.png',
    ),
    WalletIconOption(
      id: 'paypal',
      label: 'PayPal',
      category: WalletIconCategory.ewallet,
      keywords: ['usd', 'dollar', 'international', 'global'],
      assetPath: 'assets/icons/wallets/paypal.png',
    ),
    WalletIconOption(
      id: 'wise',
      label: 'Wise',
      category: WalletIconCategory.ewallet,
      keywords: ['transferwise', 'valas', 'usd', 'global', 'international'],
      assetPath: 'assets/icons/wallets/wise.png',
    ),

    // --- Banks ---
    WalletIconOption(
      id: 'brimo',
      label: 'BRImo',
      category: WalletIconCategory.bank,
      keywords: ['bri', 'bank bri', 'rimo', 'brimo', 'bank'],
      assetPath: 'assets/icons/wallets/brimo.png',
    ),
    WalletIconOption(
      id: 'bca',
      label: 'myBCA',
      category: WalletIconCategory.bank,
      keywords: ['bca', 'bank bca', 'mybca', 'bank'],
      assetPath: 'assets/icons/wallets/bca.png',
    ),
    WalletIconOption(
      id: 'bca_mobile',
      label: 'BCA Mobile',
      category: WalletIconCategory.bank,
      keywords: ['bca', 'mbca', 'm-bca', 'bank bca', 'bank'],
      assetPath: 'assets/icons/wallets/bca_mobile.png',
    ),
    WalletIconOption(
      id: 'mandiri',
      label: "Livin' Mandiri",
      category: WalletIconCategory.bank,
      keywords: ['mandiri', 'bank mandiri', 'livin', 'bmri', 'bank'],
      assetPath: 'assets/icons/wallets/mandiri.png',
    ),
    WalletIconOption(
      id: 'bni',
      label: 'wondr BNI',
      category: WalletIconCategory.bank,
      keywords: ['bni', 'bank bni', 'wondr', 'bni mobile', 'bank'],
      assetPath: 'assets/icons/wallets/bni.png',
    ),
    WalletIconOption(
      id: 'bsi',
      label: 'BYOND BSI',
      category: WalletIconCategory.bank,
      keywords: ['bsi', 'syariah', 'bank syariah', 'byond', 'bank'],
      assetPath: 'assets/icons/wallets/bsi.png',
    ),
    WalletIconOption(
      id: 'cimb',
      label: 'CIMB Niaga',
      category: WalletIconCategory.bank,
      keywords: ['cimb', 'octo', 'octo mobile', 'niaga', 'bank'],
      assetPath: 'assets/icons/wallets/cimb.png',
    ),
    WalletIconOption(
      id: 'permata',
      label: 'Permata',
      category: WalletIconCategory.bank,
      keywords: ['permata', 'permata me', 'bank permata', 'bank'],
      assetPath: 'assets/icons/wallets/permata.png',
    ),
    WalletIconOption(
      id: 'danamon',
      label: 'Danamon',
      category: WalletIconCategory.bank,
      keywords: ['danamon', 'd-bank', 'dbank', 'bank'],
      assetPath: 'assets/icons/wallets/danamon.png',
    ),
    WalletIconOption(
      id: 'btn',
      label: 'BTN',
      category: WalletIconCategory.bank,
      keywords: ['btn', 'bale', 'bank btn', 'kpr', 'bank'],
      assetPath: 'assets/icons/wallets/btn.png',
    ),
    WalletIconOption(
      id: 'mega',
      label: 'Bank Mega',
      category: WalletIconCategory.bank,
      keywords: ['mega', 'm-smile', 'msmile', 'bank'],
      assetPath: 'assets/icons/wallets/mega.png',
    ),
    WalletIconOption(
      id: 'ocbc',
      label: 'OCBC',
      category: WalletIconCategory.bank,
      keywords: ['ocbc', 'nisp', 'one mobile', 'bank'],
      assetPath: 'assets/icons/wallets/ocbc.png',
    ),
    WalletIconOption(
      id: 'maybank',
      label: 'Maybank',
      category: WalletIconCategory.bank,
      keywords: ['maybank', 'm2u', 'm2u id', 'bank'],
      assetPath: 'assets/icons/wallets/maybank.png',
    ),
    WalletIconOption(
      id: 'panin',
      label: 'Panin',
      category: WalletIconCategory.bank,
      keywords: ['panin', 'mobilepanin', 'bank panin', 'bank'],
      assetPath: 'assets/icons/wallets/panin.png',
    ),

    // --- Digital Banks ---
    WalletIconOption(
      id: 'jago',
      label: 'Bank Jago',
      category: WalletIconCategory.digitalBank,
      keywords: ['jago', 'jago syariah', 'kantong', 'digital bank'],
      assetPath: 'assets/icons/wallets/jago.png',
    ),
    WalletIconOption(
      id: 'seabank',
      label: 'SeaBank',
      category: WalletIconCategory.digitalBank,
      keywords: ['seabank', 'shopee', 'digital bank'],
      assetPath: 'assets/icons/wallets/seabank.png',
    ),
    WalletIconOption(
      id: 'blu',
      label: 'blu BCA',
      category: WalletIconCategory.digitalBank,
      keywords: ['blu', 'bca digital', 'digital bank'],
      assetPath: 'assets/icons/wallets/blu.png',
    ),
    WalletIconOption(
      id: 'jenius',
      label: 'Jenius',
      category: WalletIconCategory.digitalBank,
      keywords: ['jenius', 'btpn', 'smbc', 'digital bank'],
      assetPath: 'assets/icons/wallets/jenius.png',
    ),
    WalletIconOption(
      id: 'neobank',
      label: 'Neobank',
      category: WalletIconCategory.digitalBank,
      keywords: ['neobank', 'neo', 'bnc', 'digital bank'],
      assetPath: 'assets/icons/wallets/neobank.png',
    ),
    WalletIconOption(
      id: 'allobank',
      label: 'Allo Bank',
      category: WalletIconCategory.digitalBank,
      keywords: ['allo', 'allobank', 'ct corp', 'digital bank'],
      assetPath: 'assets/icons/wallets/allobank.png',
    ),
    WalletIconOption(
      id: 'krom',
      label: 'Krom Bank',
      category: WalletIconCategory.digitalBank,
      keywords: ['krom', 'kredivo', 'digital bank'],
      assetPath: 'assets/icons/wallets/krom.png',
    ),
    WalletIconOption(
      id: 'superbank',
      label: 'Superbank',
      category: WalletIconCategory.digitalBank,
      keywords: ['superbank', 'grab', 'emtek', 'digital bank'],
      assetPath: 'assets/icons/wallets/superbank.png',
    ),
    WalletIconOption(
      id: 'linebank',
      label: 'LINE Bank',
      category: WalletIconCategory.digitalBank,
      keywords: ['line', 'hana', 'digital bank'],
      assetPath: 'assets/icons/wallets/linebank.png',
    ),
    WalletIconOption(
      id: 'hibank',
      label: 'hibank',
      category: WalletIconCategory.digitalBank,
      keywords: ['hibank', 'bni', 'digital bank'],
      assetPath: 'assets/icons/wallets/hibank.png',
    ),

    // --- Investment ---
    WalletIconOption(
      id: 'bibit',
      label: 'Bibit',
      category: WalletIconCategory.investment,
      keywords: ['reksadana', 'obligasi', 'sbn', 'invest', 'investasi'],
      assetPath: 'assets/icons/wallets/bibit.png',
    ),
    WalletIconOption(
      id: 'stockbit',
      label: 'Stockbit',
      category: WalletIconCategory.investment,
      keywords: ['saham', 'rdn', 'invest', 'investasi', 'stock'],
      assetPath: 'assets/icons/wallets/stockbit.png',
    ),
    WalletIconOption(
      id: 'ajaib',
      label: 'Ajaib',
      category: WalletIconCategory.investment,
      keywords: ['saham', 'kripto', 'crypto', 'reksadana', 'invest'],
      assetPath: 'assets/icons/wallets/ajaib.png',
    ),
    WalletIconOption(
      id: 'pluang',
      label: 'Pluang',
      category: WalletIconCategory.investment,
      keywords: ['emas', 'crypto', 'saham us', 'invest', 'investasi'],
      assetPath: 'assets/icons/wallets/pluang.png',
    ),

    // --- General Vector Icons ---
    WalletIconOption(
      id: 'gen_cash',
      label: 'Cash / Tunai',
      category: WalletIconCategory.general,
      keywords: ['cash', 'tunai', 'uang', 'fisik', 'dompet', 'money'],
      iconData: CupertinoIcons.money_dollar_circle_fill,
      accentColor: Color(0xFF10B981),
    ),
    WalletIconOption(
      id: 'gen_savings',
      label: 'Tabungan',
      category: WalletIconCategory.general,
      keywords: ['savings', 'tabungan', 'nabung', 'celengan', 'save'],
      iconData: CupertinoIcons.archivebox_fill,
      accentColor: Color(0xFF3B82F6),
    ),
    WalletIconOption(
      id: 'gen_card',
      label: 'Kartu / Card',
      category: WalletIconCategory.general,
      keywords: ['card', 'kartu', 'debit', 'kredit', 'credit', 'atm'],
      iconData: CupertinoIcons.creditcard_fill,
      accentColor: Color(0xFF8B5CF6),
    ),
    WalletIconOption(
      id: 'gen_emergency',
      label: 'Dana Darurat',
      category: WalletIconCategory.general,
      keywords: ['darurat', 'emergency', 'aman', 'shield', 'proteksi'],
      iconData: CupertinoIcons.shield_lefthalf_fill,
      accentColor: Color(0xFFEF4444),
    ),
    WalletIconOption(
      id: 'gen_invest',
      label: 'Investasi',
      category: WalletIconCategory.general,
      keywords: ['invest', 'saham', 'trading', 'profit', 'growth'],
      iconData: CupertinoIcons.chart_bar_alt_fill,
      accentColor: Color(0xFF14B8A6),
    ),
    WalletIconOption(
      id: 'gen_business',
      label: 'Bisnis',
      category: WalletIconCategory.general,
      keywords: ['business', 'usaha', 'toko', 'kantor', 'kerja', 'gaji'],
      iconData: CupertinoIcons.briefcase_fill,
      accentColor: Color(0xFFF59E0B),
    ),
    WalletIconOption(
      id: 'gen_travel',
      label: 'Liburan',
      category: WalletIconCategory.general,
      keywords: ['travel', 'liburan', 'jalan', 'tiket', 'trip', 'pesawat'],
      iconData: CupertinoIcons.airplane,
      accentColor: Color(0xFF0EA5E9),
    ),
    WalletIconOption(
      id: 'gen_family',
      label: 'Keluarga',
      category: WalletIconCategory.general,
      keywords: ['family', 'keluarga', 'rumah', 'pasangan', 'patungan'],
      iconData: CupertinoIcons.house_fill,
      accentColor: Color(0xFFEC4899),
    ),
    WalletIconOption(
      id: 'gen_shopping',
      label: 'Belanja',
      category: WalletIconCategory.general,
      keywords: ['shopping', 'belanja', 'jajan', 'mall', 'cart'],
      iconData: CupertinoIcons.bag_fill,
      accentColor: Color(0xFFF97316),
    ),
    WalletIconOption(
      id: 'gen_education',
      label: 'Pendidikan',
      category: WalletIconCategory.general,
      keywords: ['education', 'kuliah', 'sekolah', 'buku', 'kursus'],
      iconData: CupertinoIcons.book_fill,
      accentColor: Color(0xFF6366F1),
    ),
    WalletIconOption(
      id: 'gen_gold',
      label: 'Emas / Gold',
      category: WalletIconCategory.general,
      keywords: ['gold', 'emas', 'antam', 'logam mulia', 'pegadaian'],
      iconData: CupertinoIcons.sparkles,
      accentColor: Color(0xFFEAB308),
    ),
    WalletIconOption(
      id: 'gen_gift',
      label: 'Hadiah / Gift',
      category: WalletIconCategory.general,
      keywords: ['gift', 'hadiah', 'kado', 'thr', 'bonus', 'donasi'],
      iconData: CupertinoIcons.gift_fill,
      accentColor: Color(0xFFD946EF),
    ),
  ];

  static final Map<String, WalletIconOption> _byId = {
    for (final item in items) item.id: item,
  };

  static WalletIconOption? findById(String? id) {
    if (id == null || id.trim().isEmpty) return null;
    return _byId[id.trim()];
  }

  static List<WalletIconOption> filter({
    String query = '',
    WalletIconCategory category = WalletIconCategory.all,
  }) {
    return items.where((item) {
      if (category != WalletIconCategory.all && item.category != category) {
        return false;
      }
      return item.matchesQuery(query);
    }).toList();
  }
}
