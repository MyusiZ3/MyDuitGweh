import '../utils/tone_dictionary.dart';
import 'en.dart';
import 'id.dart';

/// Centralized, maintainable localization helper backed by separate locale files
/// (`lib/l10n/id.dart` and `lib/l10n/en.dart`), synchronized live with `ToneManager`.
///
/// Usage:
/// - `'colab_title'.tr`
/// - `'wallet_count'.trParams({'count': '3'})`
/// - `AppStrings.t('colab_title')`
class AppStrings {
  const AppStrings._();

  static String t(String key, [Map<String, String>? params]) {
    final isEn = ToneManager.isEnglish;
    String? value = isEn ? enStrings[key] : idStrings[key];
    value ??= isEn ? idStrings[key] : enStrings[key];
    value ??= ToneManager.t(key);

    if (params != null && params.isNotEmpty) {
      params.forEach((placeholder, replacement) {
        value = value!.replaceAll('{$placeholder}', replacement);
      });
    }
    return value!;
  }

  /// Translates a canonical Firestore transaction category name for display only.
  static String category(String canonicalCategory) {
    if (!ToneManager.isEnglish) return canonicalCategory;
    return enCategoryLabels[canonicalCategory] ?? canonicalCategory;
  }
}

/// Concise syntax extension for translating string keys anywhere in widgets.
extension L10nStringExtension on String {
  /// Returns the localized string for this key (ID / EN).
  String get tr => AppStrings.t(this);

  /// Returns the localized string for this key with `{param}` substitutions.
  String trParams(Map<String, String> params) => AppStrings.t(this, params);

  /// Returns the localized display label for a canonical transaction category.
  String get trCategory => AppStrings.category(this);
}
