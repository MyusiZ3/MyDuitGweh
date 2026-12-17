import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../l10n/app_strings.dart';
import '../../utils/app_theme.dart';
import '../../utils/wallet_icon_catalog.dart';
import '../wallet/wallet_icon_avatar.dart';

class WalletIconPickerResult {
  /// `null` means user selected Default icon.
  final String? iconKey;
  const WalletIconPickerResult(this.iconKey);
}

/// Opens a modern searchable bottom sheet to pick a wallet icon (or Default).
/// Returns `null` if the user dismissed the sheet without choosing.
Future<WalletIconPickerResult?> showWalletIconPickerSheet(
  BuildContext context, {
  String? currentIconKey,
  String walletType = 'personal',
}) {
  final searchController = TextEditingController();
  WalletIconCategory selectedCategory = WalletIconCategory.all;
  String query = '';

  return showModalBottomSheet<WalletIconPickerResult>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (modalCtx) => StatefulBuilder(
      builder: (sbCtx, setModalState) {
        final isDark = Theme.of(sbCtx).brightness == Brightness.dark;
        final bg = isDark ? const Color(0xFF141416) : Colors.white;
        final surface =
            isDark ? const Color(0xFF1C1C1F) : const Color(0xFFF4F4F5);
        final borderColor =
            isDark ? AppColors.borderDark : AppColors.borderLight;
        final textPrimary =
            isDark ? AppColors.textPrimaryDark : AppColors.textPrimary;
        final textSecondary =
            isDark ? AppColors.textSecondaryDark : AppColors.textSecondary;
        final activeBorder =
            isDark ? AppColors.pastelLime : AppColors.textPrimary;

        final filtered = WalletIconCatalog.filter(
          query: query,
          category: selectedCategory,
        );
        final showDefaultTile =
            query.trim().isEmpty && selectedCategory == WalletIconCategory.all;

        return Container(
          height: MediaQuery.of(sbCtx).size.height * 0.78,
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(sbCtx).viewInsets.bottom,
          ),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
            border: Border(top: BorderSide(color: borderColor)),
          ),
          child: Column(
            children: [
              const SizedBox(height: 10),
              Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: isDark ? Colors.white24 : Colors.black12,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 14),

              // Header
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'wallet_icon_picker_title'.tr,
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.3,
                        color: textPrimary,
                      ),
                    ),
                    GestureDetector(
                      onTap: () => Navigator.pop(sbCtx),
                      child: Container(
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(
                          color: surface,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          CupertinoIcons.xmark,
                          size: 15,
                          color: textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // Search Bar
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Container(
                  height: 42,
                  decoration: BoxDecoration(
                    color: surface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: borderColor, width: 0.8),
                  ),
                  child: TextField(
                    controller: searchController,
                    style: TextStyle(fontSize: 14, color: textPrimary),
                    onChanged: (val) => setModalState(() => query = val),
                    decoration: InputDecoration(
                      hintText: 'wallet_icon_search_hint'.tr,
                      hintStyle:
                          TextStyle(fontSize: 13.5, color: textSecondary),
                      prefixIcon: Icon(
                        CupertinoIcons.search,
                        size: 17,
                        color: textSecondary,
                      ),
                      suffixIcon: query.isNotEmpty
                          ? IconButton(
                              icon: Icon(
                                CupertinoIcons.xmark_circle_fill,
                                size: 17,
                                color: textSecondary,
                              ),
                              onPressed: () {
                                searchController.clear();
                                setModalState(() => query = '');
                              },
                            )
                          : null,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      filled: false,
                      contentPadding: const EdgeInsets.symmetric(vertical: 10),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),

              // Category Filter Chips
              SizedBox(
                height: 34,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  children: [
                    _buildCategoryChip(
                      label: 'wallet_icon_cat_all'.tr,
                      selected: selectedCategory == WalletIconCategory.all,
                      isDark: isDark,
                      onTap: () => setModalState(
                          () => selectedCategory = WalletIconCategory.all),
                    ),
                    _buildCategoryChip(
                      label: 'wallet_icon_cat_ewallet'.tr,
                      selected: selectedCategory == WalletIconCategory.ewallet,
                      isDark: isDark,
                      onTap: () => setModalState(
                          () => selectedCategory = WalletIconCategory.ewallet),
                    ),
                    _buildCategoryChip(
                      label: 'wallet_icon_cat_bank'.tr,
                      selected: selectedCategory == WalletIconCategory.bank,
                      isDark: isDark,
                      onTap: () => setModalState(
                          () => selectedCategory = WalletIconCategory.bank),
                    ),
                    _buildCategoryChip(
                      label: 'wallet_icon_cat_digital'.tr,
                      selected:
                          selectedCategory == WalletIconCategory.digitalBank,
                      isDark: isDark,
                      onTap: () => setModalState(() =>
                          selectedCategory = WalletIconCategory.digitalBank),
                    ),
                    _buildCategoryChip(
                      label: 'wallet_icon_cat_invest'.tr,
                      selected:
                          selectedCategory == WalletIconCategory.investment,
                      isDark: isDark,
                      onTap: () => setModalState(() =>
                          selectedCategory = WalletIconCategory.investment),
                    ),
                    _buildCategoryChip(
                      label: 'wallet_icon_cat_general'.tr,
                      selected: selectedCategory == WalletIconCategory.general,
                      isDark: isDark,
                      onTap: () => setModalState(
                          () => selectedCategory = WalletIconCategory.general),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),

              // Grid of Icons
              Expanded(
                child: (!showDefaultTile && filtered.isEmpty)
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              CupertinoIcons.search,
                              size: 32,
                              color: textSecondary.withOpacity(0.5),
                            ),
                            const SizedBox(height: 10),
                            Text(
                              'wallet_icon_not_found'.tr,
                              style: TextStyle(
                                fontSize: 14,
                                color: textSecondary,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      )
                    : GridView.builder(
                        padding: EdgeInsets.fromLTRB(
                          20,
                          4,
                          20,
                          MediaQuery.of(sbCtx).padding.bottom + 24,
                        ),
                        physics: const BouncingScrollPhysics(),
                        gridDelegate:
                            const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 4,
                          mainAxisSpacing: 12,
                          crossAxisSpacing: 10,
                          childAspectRatio: 0.80,
                        ),
                        itemCount: filtered.length + (showDefaultTile ? 1 : 0),
                        itemBuilder: (ctx, index) {
                          if (showDefaultTile && index == 0) {
                            final isSelected = currentIconKey == null ||
                                currentIconKey.isEmpty;
                            return _buildIconTile(
                              label: 'wallet_icon_default'.tr,
                              isSelected: isSelected,
                              isDark: isDark,
                              surface: surface,
                              borderColor: borderColor,
                              activeBorder: activeBorder,
                              textPrimary: textPrimary,
                              avatar: WalletIconAvatar(
                                iconKey: null,
                                walletType: walletType,
                                size: 46,
                                borderRadius: 14,
                              ),
                              onTap: () {
                                HapticFeedback.selectionClick();
                                Navigator.pop(
                                  sbCtx,
                                  const WalletIconPickerResult(null),
                                );
                              },
                            );
                          }

                          final option =
                              filtered[showDefaultTile ? index - 1 : index];
                          final isSelected = currentIconKey == option.id;
                          return _buildIconTile(
                            label: option.label,
                            isSelected: isSelected,
                            isDark: isDark,
                            surface: surface,
                            borderColor: borderColor,
                            activeBorder: activeBorder,
                            textPrimary: textPrimary,
                            avatar: WalletIconAvatar(
                              iconKey: option.id,
                              walletType: walletType,
                              size: 46,
                              borderRadius: 14,
                            ),
                            onTap: () {
                              HapticFeedback.selectionClick();
                              Navigator.pop(
                                sbCtx,
                                WalletIconPickerResult(option.id),
                              );
                            },
                          );
                        },
                      ),
              ),
            ],
          ),
        );
      },
    ),
  ).whenComplete(() {
    Future.delayed(const Duration(milliseconds: 300), searchController.dispose);
  });
}

Widget _buildCategoryChip({
  required String label,
  required bool selected,
  required bool isDark,
  required VoidCallback onTap,
}) {
  final bg = selected
      ? (isDark ? Colors.white : AppColors.textPrimary)
      : (isDark ? const Color(0xFF1C1C1F) : const Color(0xFFF4F4F5));
  final fg = selected
      ? (isDark ? Colors.black : Colors.white)
      : (isDark ? AppColors.textSecondaryDark : AppColors.textSecondary);

  return Padding(
    padding: const EdgeInsets.only(right: 8),
    child: GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(100),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: fg,
          ),
        ),
      ),
    ),
  );
}

Widget _buildIconTile({
  required String label,
  required bool isSelected,
  required bool isDark,
  required Color surface,
  required Color borderColor,
  required Color activeBorder,
  required Color textPrimary,
  required Widget avatar,
  required VoidCallback onTap,
}) {
  return GestureDetector(
    onTap: onTap,
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
      decoration: BoxDecoration(
        color: isSelected
            ? activeBorder.withOpacity(isDark ? 0.14 : 0.08)
            : surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isSelected ? activeBorder : borderColor,
          width: isSelected ? 1.5 : 0.7,
        ),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              avatar,
              if (isSelected)
                Positioned(
                  right: -3,
                  bottom: -3,
                  child: Container(
                    width: 18,
                    height: 18,
                    decoration: BoxDecoration(
                      color: activeBorder,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: isDark ? const Color(0xFF141416) : Colors.white,
                        width: 1.5,
                      ),
                    ),
                    child: Icon(
                      CupertinoIcons.checkmark,
                      size: 10,
                      color: isDark ? Colors.black : Colors.white,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 11,
              fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
              color: textPrimary,
            ),
          ),
        ],
      ),
    ),
  );
}
