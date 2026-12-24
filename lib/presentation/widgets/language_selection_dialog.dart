import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/providers/locale_provider.dart';

/// Dialog pemilihan bahasa aplikasi (Bahasa Indonesia / English).
class LanguageSelectionDialog extends StatelessWidget {
  const LanguageSelectionDialog({super.key});

  static Future<void> show(BuildContext context) {
    return showDialog<void>(
      context: context,
      builder: (_) => const LanguageSelectionDialog(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final localeProvider = context.watch<LocaleProvider>();
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final primaryColor = theme.colorScheme.primary;

    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: Row(
        children: [
          Icon(Icons.language_rounded, color: primaryColor, size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              localeProvider.t('language_title'),
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
      contentPadding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _LanguageOptionTile(
            title: 'Bahasa Indonesia',
            subtitle: 'Indonesia',
            selected: localeProvider.isIndonesian,
            primaryColor: primaryColor,
            isDark: isDark,
            onTap: () async {
              await localeProvider.setLocale(AppLocale.id);
              if (context.mounted) {
                Navigator.pop(context);
              }
            },
          ),
          const SizedBox(height: 8),
          _LanguageOptionTile(
            title: 'English',
            subtitle: 'English',
            selected: localeProvider.isEnglish,
            primaryColor: primaryColor,
            isDark: isDark,
            onTap: () async {
              await localeProvider.setLocale(AppLocale.en);
              if (context.mounted) {
                Navigator.pop(context);
              }
            },
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(localeProvider.t('cancel')),
        ),
      ],
    );
  }
}

class _LanguageOptionTile extends StatelessWidget {
  final String title;
  final String subtitle;
  final bool selected;
  final Color primaryColor;
  final bool isDark;
  final VoidCallback onTap;

  const _LanguageOptionTile({
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.primaryColor,
    required this.isDark,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final borderColor = selected
        ? primaryColor
        : (isDark
              ? Colors.white.withValues(alpha: 0.12)
              : const Color(0xFFE2E8F0));
    final fillColor = selected
        ? primaryColor.withValues(alpha: isDark ? 0.18 : 0.08)
        : (isDark
              ? Colors.white.withValues(alpha: 0.03)
              : const Color(0xFFF8FAFC));

    return Material(
      color: fillColor,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: borderColor, width: selected ? 1.5 : 1),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: selected
                            ? FontWeight.w600
                            : FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: 12,
                        color: isDark ? Colors.white60 : Colors.grey[600],
                      ),
                    ),
                  ],
                ),
              ),
              if (selected)
                Icon(Icons.check_circle_rounded, color: primaryColor, size: 22)
              else
                Icon(
                  Icons.radio_button_unchecked_rounded,
                  color: isDark ? Colors.white38 : Colors.grey[400],
                  size: 22,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
