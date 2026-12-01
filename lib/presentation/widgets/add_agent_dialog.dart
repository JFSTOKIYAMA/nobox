import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/providers/chat_provider.dart';
import 'authenticated_avatar.dart';

// =====================================================================
// FITUR: Dialog Tambah Agen
// FILE: lib/presentation/widgets/add_agent_dialog.dart
// BARIS AWAL: 5 (setelah komentar ini)
// FUNGSI: Menampilkan pop-up untuk menugaskan seorang agen/operator manusia ke dalam obrolan tertentu.
// =====================================================================
class AddAgentDialog extends StatefulWidget {
  final String chatId;
  final String contactId;
  final String chId;
  final String? currentAgentName; // Tambahan untuk deteksi instan dari AppBar

  const AddAgentDialog({
    super.key,
    required this.chatId,
    required this.contactId,
    required this.chId,
    this.currentAgentName,
  });

  @override
  State<AddAgentDialog> createState() => _AddAgentDialogState();
}

class _AddAgentDialogState extends State<AddAgentDialog> {
  bool _isLoading = true;
  List<Map<String, dynamic>> _allAgents = [];
  List<Map<String, dynamic>> _filteredAgents = [];
  final TextEditingController _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _fetchAgents();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _fetchAgents() async {
    final chatProvider = Provider.of<ChatProvider>(context, listen: false);
    final agents = await chatProvider.getAgents();

    if (mounted) {
      setState(() {
        _allAgents = agents ?? [];
        _filteredAgents = List.from(_allAgents);
        _isLoading = false;
      });
    }
  }

  void _onSearchChanged(String query) {
    setState(() {
      if (query.trim().isEmpty) {
        _filteredAgents = List.from(_allAgents);
      } else {
        _filteredAgents = _allAgents.where((agent) {
          final name =
              (agent['Name'] ?? agent['FullName'] ?? agent['DisplayName'] ?? '')
                  .toString()
                  .toLowerCase();
          final email = (agent['Email'] ?? '').toString().toLowerCase();
          final searchLower = query.toLowerCase();
          return name.contains(searchLower) || email.contains(searchLower);
        }).toList();
      }
    });
  }

  void _assignAgent(Map<String, dynamic> agent) async {
    final name =
        (agent['Name'] ??
                agent['FullName'] ??
                agent['DisplayName'] ??
                'Unknown Agent')
            .toString()
            .trim();
    final displayName =
        (agent['DisplayName'] ?? agent['FullName'] ?? agent['Name'] ?? '')
            .toString()
            .trim();
    final email = (agent['Email'] ?? agent['Username'] ?? '')
        .toString()
        .trim()
        .toLowerCase();
    final id = agent['Id']?.toString() ?? agent['UserId']?.toString() ?? '';

    final chatProvider = Provider.of<ChatProvider>(context, listen: false);

    // 1. DETEKSI APAKAH AGENT INI SUDAH ADA DI PERCAKAPAN
    final bool isAlreadyAssigned =
        chatProvider.isAgentAlreadyAssigned(
          widget.chatId,
          name,
          agentId: id,
          displayName: displayName,
          email: email,
        ) ||
        (widget.currentAgentName != null &&
            widget.currentAgentName!.isNotEmpty &&
            (widget.currentAgentName!.toLowerCase().trim() ==
                    name.toLowerCase() ||
                widget.currentAgentName!.toLowerCase().trim() ==
                    displayName.toLowerCase()));

    if (isAlreadyAssigned) {
      Navigator.pop(context); // Tutup dialog AddAgentDialog
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Row(
            children: [
              Icon(Icons.info_outline, color: Colors.white, size: 20),
              SizedBox(width: 10),
              Expanded(
                child: Text(
                  'This agent is already added to this conversation',
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                    fontSize: 14,
                  ),
                ),
              ),
            ],
          ),
          backgroundColor: const Color(0xFFE65100), // Oranye peringatan
          behavior: SnackBarBehavior.floating,
          margin: const EdgeInsets.only(bottom: 40, left: 20, right: 20),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          elevation: 6,
          duration: const Duration(seconds: 2),
        ),
      );
      return; // STOP: Jangan panggil API assignAgent!
    }

    // 2. JIKA BELUM ADA, LANJUTKAN PROSES SEPERTI BIASA:
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(child: CircularProgressIndicator()),
    );

    final success = await chatProvider.assignAgent(
      widget.chatId,
      id,
      name,
      chId: widget.chId,
      ctId: widget.contactId,
    );

    if (mounted) {
      // pop loading
      Navigator.pop(context);
      // pop dialog
      Navigator.pop(context);

      String errorMessage = chatProvider.error ?? "Gagal memproses ke server";
      if (errorMessage.contains('500') ||
          errorMessage.contains('503') ||
          errorMessage.contains('validateStatus')) {
        errorMessage = "Terjadi gangguan sementara pada server NoBox";
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            success
                ? 'Agent "$name" assigned successfully'
                : 'Failed to assign agent: $errorMessage',
          ),
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final chatProvider = Provider.of<ChatProvider>(context, listen: false);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Dialog(
      backgroundColor: isDark ? const Color(0xFF1F2C34) : Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            color: const Color(0xFF3B82F6), // Main blue color
            child: Row(
              children: [
                const Icon(
                  Icons.person_add_alt_1,
                  color: Colors.white,
                  size: 22,
                ),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Add Human Agent',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                InkWell(
                  onTap: () => Navigator.pop(context),
                  child: const Icon(Icons.close, color: Colors.white, size: 22),
                ),
              ],
            ),
          ),

          if (_isLoading)
            const Padding(
              padding: EdgeInsets.all(32.0),
              child: Center(child: CircularProgressIndicator()),
            )
          else ...[
            // Search Box
            Padding(
              padding: const EdgeInsets.all(16.0),
              child: TextField(
                controller: _searchController,
                onChanged: _onSearchChanged,
                style: TextStyle(
                  color: isDark ? Colors.white : Colors.black87,
                  fontSize: 15,
                ),
                decoration: InputDecoration(
                  hintText: 'Search agents...',
                  hintStyle: TextStyle(
                    color: isDark ? Colors.grey.shade500 : Colors.grey[400],
                    fontSize: 15,
                  ),
                  prefixIcon: Icon(
                    Icons.search,
                    color: isDark ? Colors.grey.shade400 : Colors.grey[500],
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  filled: true,
                  fillColor: isDark ? const Color(0xFF152026) : Colors.white,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(
                      color: isDark ? Colors.grey.shade700 : Colors.grey[300]!,
                    ),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(
                      color: isDark ? Colors.grey.shade700 : Colors.grey[300]!,
                    ),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: const BorderSide(color: Color(0xFF3B82F6)),
                  ),
                ),
              ),
            ),

            // Agent List
            Flexible(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(context).size.height * 0.4,
                ),
                child: _filteredAgents.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.only(bottom: 24.0),
                        child: Center(
                          child: Text(
                            'No agents found',
                            style: TextStyle(
                              color: isDark
                                  ? Colors.grey.shade400
                                  : Colors.grey[500],
                              fontSize: 16,
                            ),
                          ),
                        ),
                      )
                    : ListView.separated(
                        shrinkWrap: true,
                        padding: const EdgeInsets.only(bottom: 16),
                        itemCount: _filteredAgents.length,
                        separatorBuilder: (_, __) => Divider(
                          height: 1,
                          color: isDark
                              ? Colors.grey.shade800
                              : Colors.grey.shade200,
                        ),
                        itemBuilder: (context, index) {
                          final agent = _filteredAgents[index];
                          final name =
                              (agent['Name'] ??
                                      agent['FullName'] ??
                                      agent['DisplayName'] ??
                                      'Agent')
                                  .toString();
                          final email = (agent['Email'] ?? '').toString();
                          final initial = name.isNotEmpty
                              ? name[0].toUpperCase()
                              : '?';

                          final isAlreadyAssigned = chatProvider
                              .isAgentAlreadyAssigned(widget.chatId, name);

                          return InkWell(
                            onTap: () => _assignAgent(agent),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 8,
                              ),
                              child: Row(
                                children: [
                                  Builder(
                                    builder: (_) {
                                      final agentPhoto = (agent['UserImage'] ??
                                              agent['Photo'] ??
                                              agent['AvatarUrl'] ??
                                              agent['Img'])
                                          ?.toString();
                                      if (agentPhoto != null &&
                                          agentPhoto.isNotEmpty &&
                                          agentPhoto != 'null') {
                                        return AuthenticatedAvatar(
                                          imageUrl: agentPhoto,
                                          size: 44,
                                        );
                                      }
                                      return CircleAvatar(
                                        radius: 22,
                                        backgroundColor: isDark
                                            ? const Color(0xFF26384A)
                                            : const Color(0xFFE5F0FF),
                                        child: Text(
                                          initial,
                                          style: TextStyle(
                                            color: isDark
                                                ? const Color(0xFF60A5FA)
                                                : const Color(0xFF3B82F6),
                                            fontWeight: FontWeight.bold,
                                            fontSize: 18,
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Flexible(
                                              child: Text(
                                                name,
                                                style: TextStyle(
                                                  color: isDark
                                                      ? Colors.white
                                                      : Colors.black87,
                                                  fontWeight: FontWeight.w600,
                                                  fontSize: 16,
                                                ),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                            if (isAlreadyAssigned) ...[
                                              const SizedBox(width: 6),
                                              Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 6,
                                                      vertical: 2,
                                                    ),
                                                decoration: BoxDecoration(
                                                  color: const Color(
                                                    0xFFE65100,
                                                  ),
                                                  borderRadius:
                                                      BorderRadius.circular(8),
                                                ),
                                                child: const Text(
                                                  'Aktif',
                                                  style: TextStyle(
                                                    color: Colors.white,
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.bold,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ],
                                        ),
                                        if (email.isNotEmpty) ...[
                                          const SizedBox(height: 4),
                                          Row(
                                            children: [
                                              Icon(
                                                Icons.mail_outline,
                                                size: 14,
                                                color: isDark
                                                    ? Colors.grey.shade500
                                                    : Colors.grey[500],
                                              ),
                                              const SizedBox(width: 4),
                                              Expanded(
                                                child: Text(
                                                  email,
                                                  style: TextStyle(
                                                    color: isDark
                                                        ? Colors.grey.shade400
                                                        : Colors.grey[600],
                                                    fontSize: 13,
                                                  ),
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  const Icon(
                                    Icons.add_circle_outline,
                                    color: Color(0xFF3B82F6),
                                    size: 26,
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ),

            // Footer
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              color: isDark ? const Color(0xFF152026) : const Color(0xFFF9FAFB),
              child: Row(
                children: [
                  Icon(
                    Icons.info_outline,
                    size: 16,
                    color: isDark ? Colors.grey.shade400 : Colors.grey[500],
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '${_filteredAgents.length} agent${_filteredAgents.length == 1 ? '' : 's'} available',
                    style: TextStyle(
                      color: isDark ? Colors.grey.shade400 : Colors.grey[600],
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
