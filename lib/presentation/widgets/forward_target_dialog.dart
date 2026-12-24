import 'package:flutter/material.dart';
import '../../core/model/message.dart';
import '../../core/providers/chat_provider.dart';
import '../../core/providers/locale_provider.dart';
import 'authenticated_avatar.dart';

/// Normalizes phone digits so searching `08...` also matches `628...` and vice versa.
String _normalizePhoneForSearch(String raw) {
  final digits = raw.replaceAll(RegExp(r'[^0-9]'), '');
  if (digits.startsWith('0') && digits.length >= 2) {
    return '62${digits.substring(1)}';
  }
  return digits;
}

/// Filters and deduplicates forward target conversations locally for instant search.
///
/// - Excludes [currentChatId] (if provided) and deduplicates by `chat.id`.
/// - Matches against saved contact name, sender, group name, phone/WA number
///   (`ctRealId`, `extId`, `idExt`, `effectiveIdExt`), and account/channel info.
List<ChatModel> filterForwardTargetChats({
  required List<ChatModel> chats,
  required String query,
  String? currentChatId,
  String? Function(ChatModel chat)? resolveDisplayName,
}) {
  final Set<String> seenIds = {};
  final List<ChatModel> baseTargets = [];
  for (final c in chats) {
    if (currentChatId != null &&
        currentChatId.isNotEmpty &&
        c.id == currentChatId) {
      continue;
    }
    if (c.id.isNotEmpty && !seenIds.add(c.id)) {
      continue;
    }
    baseTargets.add(c);
  }

  final cleanQuery = query.trim().toLowerCase();
  if (cleanQuery.isEmpty) {
    return baseTargets;
  }

  final normalizedQueryDigits = _normalizePhoneForSearch(cleanQuery);
  final rawQueryDigits = cleanQuery.replaceAll(RegExp(r'[^0-9]'), '');

  return baseTargets.where((target) {
    final savedName = resolveDisplayName?.call(target)?.trim() ?? '';
    final searchableTexts = <String>[
      savedName,
      target.sender,
      target.groupName,
      target.channelName,
      target.channelType,
      target.ctRealId,
      target.extId,
      target.idExt,
      target.effectiveIdExt,
    ];

    for (final text in searchableTexts) {
      if (text.isNotEmpty && text.toLowerCase().contains(cleanQuery)) {
        return true;
      }
    }

    if (rawQueryDigits.isNotEmpty) {
      final phoneCandidates = <String>[
        target.ctRealId,
        target.extId,
        target.idExt,
        target.effectiveIdExt,
      ];
      for (final candidate in phoneCandidates) {
        if (candidate.isEmpty) continue;
        final rawDigits = candidate.replaceAll(RegExp(r'[^0-9]'), '');
        final normDigits = _normalizePhoneForSearch(candidate);
        if (rawDigits.contains(rawQueryDigits) ||
            (normalizedQueryDigits.isNotEmpty &&
                normDigits.contains(normalizedQueryDigits))) {
          return true;
        }
      }
    }

    return false;
  }).toList();
}

/// Reusable dialog for selecting a target conversation when forwarding messages.
class ForwardTargetDialog extends StatefulWidget {
  final List<ChatModel> chats;
  final String currentChatId;
  final ChatProvider chatProvider;
  final ValueChanged<ChatModel> onTargetSelected;

  const ForwardTargetDialog({
    super.key,
    required this.chats,
    required this.currentChatId,
    required this.chatProvider,
    required this.onTargetSelected,
  });

  @override
  State<ForwardTargetDialog> createState() => _ForwardTargetDialogState();
}

class _ForwardTargetDialogState extends State<ForwardTargetDialog> {
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _clearSearch() {
    _searchController.clear();
    setState(() {
      _searchQuery = '';
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final baseTargets = filterForwardTargetChats(
      chats: widget.chats,
      query: '',
      currentChatId: widget.currentChatId,
      resolveDisplayName: widget.chatProvider.getSavedContactName,
    );
    final filteredTargets = filterForwardTargetChats(
      chats: widget.chats,
      query: _searchQuery,
      currentChatId: widget.currentChatId,
      resolveDisplayName: widget.chatProvider.getSavedContactName,
    );

    final searchFillColor = isDark
        ? Colors.white.withValues(alpha: 0.06)
        : const Color(0xFFF3F5F7);
    final searchBorderColor = isDark
        ? Colors.white.withValues(alpha: 0.12)
        : const Color(0xFFE2E8F0);
    final mutedColor = isDark ? Colors.white60 : Colors.grey[600]!;

    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: Text(context.tr('forward_to')),
      contentPadding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      actionsPadding: const EdgeInsets.only(right: 16, bottom: 8, top: 4),
      content: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.58,
        ),
        child: SizedBox(
          width: double.maxFinite,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                key: const ValueKey('forward_search_field'),
                controller: _searchController,
                onChanged: (value) {
                  setState(() {
                    _searchQuery = value;
                  });
                },
                textInputAction: TextInputAction.search,
                style: TextStyle(
                  fontSize: 14,
                  color: theme.textTheme.bodyLarge?.color,
                ),
                decoration: InputDecoration(
                  hintText: context.tr('forward_search_hint'),
                  hintStyle: TextStyle(fontSize: 13.5, color: mutedColor),
                  prefixIcon: Icon(Icons.search, size: 20, color: mutedColor),
                  suffixIcon: _searchQuery.isNotEmpty
                      ? IconButton(
                          key: const ValueKey('forward_search_clear_btn'),
                          icon: Icon(Icons.clear, size: 18, color: mutedColor),
                          tooltip: context.tr('clear_search'),
                          onPressed: _clearSearch,
                        )
                      : null,
                  filled: true,
                  fillColor: searchFillColor,
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: searchBorderColor),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: searchBorderColor),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(
                      color: theme.colorScheme.primary,
                      width: 1.2,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Flexible(
                child: baseTargets.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.symmetric(vertical: 24),
                        child: Center(child: Text(context.tr('no_chats'))),
                      )
                    : filteredTargets.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.symmetric(vertical: 24),
                        child: Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.search_off_rounded,
                                size: 32,
                                color: mutedColor,
                              ),
                              const SizedBox(height: 8),
                              Text(
                                context.tr('forward_empty_search'),
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 13.5,
                                  color: mutedColor,
                                ),
                              ),
                            ],
                          ),
                        ),
                      )
                    : ListView.builder(
                        shrinkWrap: true,
                        itemCount: filteredTargets.length,
                        itemBuilder: (builderCtx, index) {
                          final target = filteredTargets[index];
                          final displayName =
                              widget.chatProvider.getSavedContactName(target) ??
                              target.sender;
                          final subtitleParts = <String>[
                            if (target.effectiveIdExt.isNotEmpty)
                              target.effectiveIdExt,
                            if (target.channelName.isNotEmpty)
                              target.channelName,
                          ];

                          return Material(
                            color: Colors.transparent,
                            child: ListTile(
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 2,
                              ),
                              leading: AuthenticatedAvatar(
                                imageUrl:
                                    widget.chatProvider.getSavedAvatarUrl(
                                      target,
                                    ) ??
                                    target.avatarUrl,
                                size: 40,
                                isGroup: target.isGroupChat,
                              ),
                              title: Text(
                                displayName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w500,
                                  fontSize: 15,
                                ),
                              ),
                              subtitle: subtitleParts.isNotEmpty
                                  ? Text(
                                      subtitleParts.join(' • '),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: mutedColor,
                                      ),
                                    )
                                  : null,
                              onTap: () => widget.onTargetSelected(target),
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(context.tr('cancel')),
        ),
      ],
    );
  }
}
