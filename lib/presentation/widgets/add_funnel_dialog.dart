import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/services/filter_api_service.dart';
import '../../core/services/chat_service.dart';
import '../../core/providers/chat_provider.dart';

// =====================================================================
// FITUR: Dialog Ubah Status Funnel
// FILE: lib/presentation/widgets/add_funnel_dialog.dart
// FUNGSI: Menampilkan pop-up model Select/Dropdown (Single Select)
//         untuk memilih atau membuat status pipeline/funnel pelanggan
//         sesuai referensi desain Nobox.
// =====================================================================
class AddFunnelDialog extends StatefulWidget {
  final String roomId;
  final String? initialFunnel;
  final Function(String funnelName, String funnelId) onSave;

  const AddFunnelDialog({
    super.key,
    required this.roomId,
    this.initialFunnel,
    required this.onSave,
  });

  @override
  State<AddFunnelDialog> createState() => _AddFunnelDialogState();
}

class _AddFunnelDialogState extends State<AddFunnelDialog> {
  final FilterApiService _filterApiService = FilterApiService();
  final ChatService _chatService = ChatService();

  List<Map<String, String>> _funnelOptions = [];
  String? _selectedFunnelId;
  bool _isLoading = true;
  bool _isSaving = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _fetchFunnels();
  }

  List<Map<String, String>> _parseFunnelItems(List<dynamic> rawItems) {
    final List<Map<String, String>> parsed = [];
    for (final item in rawItems) {
      final String name =
          item['Name']?.toString() ??
          item['Nm']?.toString() ??
          item['name']?.toString() ??
          '';
      final String id =
          item['Id']?.toString() ?? item['id']?.toString() ?? '';
      if (name.isNotEmpty && id.isNotEmpty) {
        if (!parsed.any((p) => p['id'] == id)) {
          parsed.add({'name': name, 'id': id});
        }
      }
    }
    return parsed;
  }

  String? _matchInitialSelection(List<Map<String, String>> options) {
    final targetSelection = _selectedFunnelId ?? widget.initialFunnel;
    if (targetSelection != null && targetSelection.isNotEmpty) {
      for (final option in options) {
        if (option['name'] == targetSelection ||
            option['id'] == targetSelection) {
          return option['id'];
        }
      }
    }
    return null;
  }

  Future<void> _fetchFunnels({bool forceRefresh = false}) async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final chatProvider = Provider.of<ChatProvider>(context, listen: false);
      final funnelData =
          await chatProvider.getFunnels(forceRefresh: forceRefresh);
      if (!mounted) return;

      if (funnelData != null && funnelData.isNotEmpty) {
        final parsed = _parseFunnelItems(funnelData);
        final matchedId = _matchInitialSelection(parsed);

        setState(() {
          _funnelOptions = parsed;
          _selectedFunnelId = matchedId;
          _isLoading = false;
        });
      } else {
        final response = await _filterApiService.getFunnels();
        if (!mounted) return;

        if (!response.isError && response.data != null) {
          final parsed = _parseFunnelItems(response.data!);
          final matchedId = _matchInitialSelection(parsed);

          setState(() {
            _funnelOptions = parsed;
            _selectedFunnelId = matchedId;
            _isLoading = false;
          });
        } else {
          setState(() {
            _errorMessage = response.error ?? 'Failed to load funnel stages';
            _isLoading = false;
          });
        }
      }
    } catch (e) {
      debugPrint('AddFunnelDialog: Error fetching funnels: $e');
      if (!mounted) return;
      setState(() {
        _errorMessage = 'An error occurred while loading funnel stages.';
        _isLoading = false;
      });
    }
  }

  void _showCreateFunnelDialog() {
    final nameController = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        return AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          backgroundColor: isDark ? const Color(0xFF1F2C34) : Colors.white,
          title: Text(
            'Buat Funnel Baru',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: isDark ? Colors.white : const Color(0xFF1E88E5),
            ),
          ),
          content: TextField(
            controller: nameController,
            autofocus: true,
            style: TextStyle(color: isDark ? Colors.white : Colors.black87),
            decoration: InputDecoration(
              hintText: 'Nama Funnel Stage',
              hintStyle: TextStyle(
                color: isDark ? Colors.grey.shade500 : Colors.grey.shade400,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Batal'),
            ),
            ElevatedButton(
              onPressed: () {
                final newName = nameController.text.trim();
                if (newName.isEmpty) return;
                Navigator.pop(ctx);
                _addNewFunnelOption(newName);
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF1E88E5),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              child: const Text('Tambah'),
            ),
          ],
        );
      },
    );
  }

  void _addNewFunnelOption(String newName) {
    final existingIndex = _funnelOptions.indexWhere(
      (f) => (f['name'] ?? '').toLowerCase() == newName.toLowerCase(),
    );
    if (existingIndex != -1) {
      setState(() {
        _selectedFunnelId = _funnelOptions[existingIndex]['id'];
      });
    } else {
      final tempId = '__new__:$newName';
      setState(() {
        _funnelOptions.insert(0, {
          'id': tempId,
          'name': newName,
          'isNew': 'true',
        });
        _selectedFunnelId = tempId;
      });
    }
  }

  Future<void> _handleSave() async {
    if (_selectedFunnelId == null || _isSaving) return;

    final selectedOption = _funnelOptions.firstWhere(
      (f) => f['id'] == _selectedFunnelId,
      orElse: () => <String, String>{},
    );

    if (selectedOption.isEmpty) return;

    setState(() => _isSaving = true);

    try {
      String funnelIdToSave = selectedOption['id']!;
      String funnelNameToSave = selectedOption['name']!;

      if (selectedOption['isNew'] == 'true') {
        // 1. Panggil API NoBox Server untuk membuat Master Funnel baru
        final createRes = await _chatService.createFunnel(funnelNameToSave);
        if (!mounted) return;

        if (createRes.isError || createRes.data == null) {
          setState(() => _isSaving = false);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(createRes.error ?? 'Gagal membuat funnel baru'),
              backgroundColor: Colors.red.shade700,
            ),
          );
          return;
        }

        funnelIdToSave = createRes.data!['id']!.toString();
        funnelNameToSave = createRes.data!['name']!.toString();

        final chatProvider = Provider.of<ChatProvider>(context, listen: false);
        chatProvider.registerNewFunnel(
          id: funnelIdToSave,
          name: funnelNameToSave,
        );
        chatProvider.getFunnels(forceRefresh: true);
      }

      // 2. Terapkan funnel ke kontak chatroom
      final response = await _chatService.updateContactFunnel(
        widget.roomId,
        funnelIdToSave,
      );
      if (!mounted) return;

      if (!response.isError && response.data == true) {
        if (!context.mounted) return;
        Navigator.pop(context);
        widget.onSave(funnelNameToSave, funnelIdToSave);

        ScaffoldMessenger.of(context).hideCurrentSnackBar();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Row(
              children: [
                Icon(Icons.check_circle, color: Colors.white, size: 20),
                SizedBox(width: 10),
                Text(
                  'Funnel successfully updated',
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            backgroundColor: Color(0xFF10B981),
            behavior: SnackBarBehavior.floating,
          ),
        );
      } else {
        if (!context.mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(response.error ?? 'Failed to update funnel stage'),
            backgroundColor: Colors.red.shade700,
          ),
        );
        setState(() => _isSaving = false);
      }
    } catch (e) {
      debugPrint('AddFunnelDialog: Error saving funnel: $e');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Network error. Please try again.'),
          backgroundColor: Colors.red.shade700,
        ),
      );
      setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bool hasSelectedInOptions =
        _funnelOptions.any((f) => f['id'] == _selectedFunnelId);
    final String? dropdownValue =
        hasSelectedInOptions ? _selectedFunnelId : null;
    final bool canSave =
        dropdownValue != null && !_isLoading && !_isSaving;

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      backgroundColor: isDark ? const Color(0xFF1F2C34) : Colors.white,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header: Judul "Set Funnel Stage" & Tombol Tutup (X)
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Set Funnel Stage',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF1E88E5),
                    ),
                  ),
                  InkWell(
                    onTap: () => Navigator.pop(context),
                    borderRadius: BorderRadius.circular(16),
                    child: const Padding(
                      padding: EdgeInsets.all(4),
                      child: Icon(Icons.close, color: Color(0xFF1E88E5), size: 22),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),

              // Tombol "+  + Buat Funnel Baru" (rata tengah)
              Center(
                child: InkWell(
                  onTap: (_isLoading || _isSaving) ? null : _showCreateFunnelDialog,
                  borderRadius: BorderRadius.circular(8),
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.add, size: 16, color: Color(0xFF1E88E5)),
                        SizedBox(width: 4),
                        Text(
                          '+ Buat Funnel Baru',
                          style: TextStyle(
                            color: Color(0xFF1E88E5),
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 18),

              // Dropdown / Select Funnel Stage (Single Select)
              Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: isDark ? Colors.grey.shade700 : const Color(0xFFE0E0E0),
                    width: 1.2,
                  ),
                  color: isDark ? const Color(0xFF263238) : Colors.white,
                ),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    value: dropdownValue,
                    isExpanded: true,
                    dropdownColor: isDark ? const Color(0xFF1F2C34) : Colors.white,
                    hint: Text(
                      _isLoading ? 'Loading stages...' : 'Funnel Stage',
                      style: TextStyle(
                        color: isDark ? Colors.grey.shade400 : const Color(0xFF757575),
                        fontSize: 15,
                      ),
                    ),
                    icon: _isLoading
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(
                            Icons.arrow_drop_down,
                            color: Color(0xFF616161),
                            size: 28,
                          ),
                    items: _funnelOptions.map((funnel) {
                      return DropdownMenuItem<String>(
                        value: funnel['id'],
                        child: Text(
                          funnel['name'] ?? '',
                          style: TextStyle(
                            color: isDark ? Colors.white : Colors.black87,
                            fontSize: 15,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      );
                    }).toList(),
                    onChanged: (_isLoading || _isSaving)
                        ? null
                        : (String? newValue) {
                            setState(() {
                              _selectedFunnelId = newValue;
                            });
                          },
                  ),
                ),
              ),

              if (_errorMessage != null) ...[
                const SizedBox(height: 8),
                Text(
                  _errorMessage!,
                  style: const TextStyle(color: Colors.red, fontSize: 12),
                  textAlign: TextAlign.center,
                ),
              ],

              const SizedBox(height: 24),

              // Tombol Aksi: Cancel dan Save
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _isSaving ? null : () => Navigator.pop(context),
                      style: OutlinedButton.styleFrom(
                        backgroundColor: isDark ? Colors.transparent : Colors.white,
                        side: const BorderSide(color: Color(0xFF1E88E5), width: 1.5),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(24),
                        ),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      child: const Text(
                        'Cancel',
                        style: TextStyle(
                          color: Color(0xFF1E88E5),
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: canSave ? _handleSave : null,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: canSave
                            ? const Color(0xFF1E88E5)
                            : (isDark ? Colors.grey.shade800 : const Color(0xFFE0E0E0)),
                        foregroundColor: canSave
                            ? Colors.white
                            : (isDark ? Colors.grey.shade600 : const Color(0xFF9E9E9E)),
                        disabledBackgroundColor: isDark
                            ? Colors.grey.shade800
                            : const Color(0xFFE0E0E0),
                        disabledForegroundColor: isDark
                            ? Colors.grey.shade600
                            : const Color(0xFF9E9E9E),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(24),
                        ),
                        elevation: 0,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      child: _isSaving
                          ? const SizedBox(
                              height: 18,
                              width: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                valueColor:
                                    AlwaysStoppedAnimation<Color>(Colors.white),
                              ),
                            )
                          : const Text(
                              'Save',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
