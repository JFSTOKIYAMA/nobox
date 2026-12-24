import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/model/message.dart';
import '../../core/providers/chat_provider.dart';
import '../../core/providers/theme_provider.dart';
import '../../core/services/chat_service.dart';
import 'channel_icon.dart';
import 'top_notification.dart';

// =====================================================================
// FITUR: Dialog Tambah Kontak Baru
// FILE: lib/presentation/widgets/add_contact_dialog.dart
// FUNGSI: Formulir modal untuk menambahkan kontak baru langsung ke
//         sistem Nobox lengkap dengan pilihan Tenant/Saluran (WhatsApp, Telegram, dll)
//         dan Akun pengirim, serta langsung mengaktifkan ruang chat agar
//         dapat segera mengirim pesan ke nomor/kontak tersebut.
// =====================================================================

class AddContactDialog extends StatefulWidget {
  const AddContactDialog({super.key});

  @override
  State<AddContactDialog> createState() => _AddContactDialogState();
}

class _AddContactDialogState extends State<AddContactDialog> {
  final _formKey = GlobalKey<FormState>();

  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _phoneController = TextEditingController();
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _addressController = TextEditingController();
  final TextEditingController _cityController = TextEditingController();

  // Tenant / Channel & Account data
  List<Map<String, dynamic>> _channels = [];
  List<Map<String, dynamic>> _accounts = [];
  Map<String, dynamic>? _selectedChannel;
  Map<String, dynamic>? _selectedAccount;
  bool _isLoadingChannels = true;

  bool _isSaving = false;
  bool _isSavingAndChat = false;

  @override
  void initState() {
    super.initState();
    _loadChannelsAndAccounts();
  }

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _emailController.dispose();
    _addressController.dispose();
    _cityController.dispose();
    super.dispose();
  }

  Future<void> _loadChannelsAndAccounts() async {
    try {
      final chatProvider = Provider.of<ChatProvider>(context, listen: false);
      final results = await Future.wait([
        chatProvider.getChannelsResponse(),
        chatProvider.getAccountsResponse(),
      ]);

      final channelResp = results[0];
      final accountResp = results[1];

      List<Map<String, dynamic>> loadedChannels = [];
      if (!channelResp.isError &&
          channelResp.data != null &&
          channelResp.data!.isNotEmpty) {
        loadedChannels = List<Map<String, dynamic>>.from(channelResp.data!);
      }

      // Pastikan WhatsApp dan Telegram selalu tersedia sebagai opsi standar
      final hasWa = loadedChannels.any((c) {
        final nm = (c['Nm'] ?? c['Name'] ?? c['ChannelName'] ?? '').toString();
        final id = c['Id']?.toString() ?? c['ChId']?.toString() ?? '';
        return _isWhatsAppChannel(id, nm);
      });
      final hasTg = loadedChannels.any((c) {
        final nm = (c['Nm'] ?? c['Name'] ?? c['ChannelName'] ?? '')
            .toString()
            .toLowerCase();
        final id = c['Id']?.toString() ?? c['ChId']?.toString() ?? '';
        return id == '2' || nm.contains('telegram') || nm.contains('tg');
      });

      if (!hasWa) {
        loadedChannels.insert(0, {'Id': '1', 'ChId': '1', 'Nm': 'WhatsApp'});
      }
      if (!hasTg) {
        loadedChannels.add({'Id': '2', 'ChId': '2', 'Nm': 'Telegram'});
      }

      List<Map<String, dynamic>> loadedAccounts = [];
      if (!accountResp.isError && accountResp.data != null) {
        loadedAccounts = List<Map<String, dynamic>>.from(accountResp.data!);
      }

      if (mounted) {
        setState(() {
          _channels = loadedChannels;
          _accounts = loadedAccounts;
          _isLoadingChannels = false;

          // Auto-select WhatsApp secara default (atau channel pertama)
          _selectedChannel = loadedChannels.firstWhere((c) {
            final id = c['Id']?.toString() ?? c['ChId']?.toString() ?? '';
            final nm = (c['Nm'] ?? c['Name'] ?? '').toString();
            return _isWhatsAppChannel(id, nm);
          }, orElse: () => loadedChannels.first);

          _autoSelectAccountForChannel(_selectedChannel);
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _isLoadingChannels = false;
          _channels = [
            {'Id': '1', 'ChId': '1', 'Nm': 'WhatsApp'},
            {'Id': '2', 'ChId': '2', 'Nm': 'Telegram'},
          ];
          _selectedChannel = _channels.first;
        });
      }
    }
  }

  void _autoSelectAccountForChannel(Map<String, dynamic>? channel) {
    if (channel == null) {
      _selectedAccount = null;
      return;
    }
    final chId = channel['Id']?.toString() ?? channel['ChId']?.toString() ?? '';
    final chNm = (channel['Nm'] ?? channel['Name'] ?? '').toString();
    final isWa = _isWhatsAppChannel(chId, chNm);
    final isTg =
        chId == '2' ||
        chNm.toLowerCase().contains('telegram') ||
        chNm.toLowerCase() == 'tg';

    final matchingAccounts = _accounts.where((acc) {
      final accCh =
          acc['Channel']?.toString() ??
          acc['ChId']?.toString() ??
          acc['ChannelId']?.toString();
      final accCode = (acc['Code'] ?? '').toString().toLowerCase();
      final accNm = (acc['Name'] ?? acc['AccountName'] ?? acc['Nm'] ?? '')
          .toString()
          .toLowerCase();

      if (accCh == chId) return true;
      if (isWa &&
          (accCh == '1' ||
              accCh == '1557' ||
              accCh == '1561' ||
              accCode.contains('whatsapp') ||
              accNm.contains('whatsapp'))) {
        return true;
      }
      if (isTg &&
          (accCh == '2' ||
              accCode.contains('telegram') ||
              accNm.contains('telegram'))) {
        return true;
      }
      return false;
    }).toList();

    if (matchingAccounts.isNotEmpty) {
      // Prioritaskan akun yang statusnya aktif/terkoneksi
      _selectedAccount = matchingAccounts.firstWhere((a) {
        final status = a['Status']?.toString();
        final condition = a['Condition']?.toString();
        return (status == '1' || status == 'true') &&
            (condition == '1' || condition == 'true');
      }, orElse: () => matchingAccounts.first);
    } else {
      _selectedAccount = null;
    }
  }

  List<Map<String, dynamic>> _getFilteredAccountsForChannel() {
    if (_selectedChannel == null) return [];
    final chId =
        _selectedChannel!['Id']?.toString() ??
        _selectedChannel!['ChId']?.toString() ??
        '';
    final chNm = (_selectedChannel!['Nm'] ?? _selectedChannel!['Name'] ?? '')
        .toString();
    final isWa = _isWhatsAppChannel(chId, chNm);
    final isTg =
        chId == '2' ||
        chNm.toLowerCase().contains('telegram') ||
        chNm.toLowerCase() == 'tg';

    return _accounts.where((acc) {
      final accCh =
          acc['Channel']?.toString() ??
          acc['ChId']?.toString() ??
          acc['ChannelId']?.toString();
      final accCode = (acc['Code'] ?? '').toString().toLowerCase();
      final accNm = (acc['Name'] ?? acc['AccountName'] ?? acc['Nm'] ?? '')
          .toString()
          .toLowerCase();

      if (accCh == chId) return true;
      if (isWa &&
          (accCh == '1' ||
              accCh == '1557' ||
              accCh == '1561' ||
              accCode.contains('whatsapp') ||
              accNm.contains('whatsapp'))) {
        return true;
      }
      if (isTg &&
          (accCh == '2' ||
              accCode.contains('telegram') ||
              accNm.contains('telegram'))) {
        return true;
      }
      return false;
    }).toList();
  }

  bool _isWhatsAppChannel(String id, String name) {
    final nm = name.toLowerCase();
    if (nm.contains('mobile') || nm.contains('nobox')) return false;
    return id == '1557' ||
        id == '1561' ||
        nm.contains('whatsapp') ||
        nm == 'wa' ||
        id == '1';
  }

  bool get _isWhatsAppSelected {
    if (_selectedChannel == null) return false;
    final id =
        _selectedChannel!['Id']?.toString() ??
        _selectedChannel!['ChId']?.toString() ??
        '';
    final nm = (_selectedChannel!['Nm'] ?? _selectedChannel!['Name'] ?? '')
        .toString();
    return _isWhatsAppChannel(id, nm);
  }

  bool get _isTelegramSelected {
    final chId =
        _selectedChannel?['Id']?.toString() ??
        _selectedChannel?['ChId']?.toString() ??
        '';
    final chNm = (_selectedChannel?['Nm'] ?? _selectedChannel?['Name'] ?? '')
        .toString()
        .toLowerCase();
    return chId == '2' || chNm.contains('telegram') || chNm.contains('tg');
  }

  Future<void> _handleSave({bool openChat = false}) async {
    if (!_formKey.currentState!.validate()) {
      return;
    }

    setState(() {
      _isSaving = !openChat;
      _isSavingAndChat = openChat;
    });

    final name = _nameController.text.trim();
    final phone = _phoneController.text.trim();
    final email = _emailController.text.trim();
    final address = _addressController.text.trim();
    final city = _cityController.text.trim();

    // Sanitasi nomor telepon: jika WhatsApp normalisasi ke format internasional 628...
    // Untuk Telegram atau tenant lain (Instagram, dll), pertahankan format asli (username/ID/nomor)
    String cleanPhone;
    if (_isWhatsAppSelected) {
      final digits = phone.replaceAll(RegExp(r'[^0-9]'), '');
      if (digits.startsWith('08')) {
        cleanPhone = '628${digits.substring(2)}';
      } else if (digits.startsWith('8') &&
          digits.length >= 9 &&
          digits.length <= 13) {
        cleanPhone = '62$digits';
      } else {
        cleanPhone = digits.isNotEmpty
            ? digits
            : phone.replaceAll(RegExp(r'[\s\-]'), '');
      }
    } else {
      cleanPhone = phone.trim();
    }

    final channelIdStr =
        _selectedChannel?['Id']?.toString() ??
        _selectedChannel?['ChId']?.toString() ??
        '1';
    final channelNameStr =
        (_selectedChannel?['Nm'] ?? _selectedChannel?['Name'] ?? 'WhatsApp')
            .toString();

    var accountIdStr =
        _selectedAccount?['Id']?.toString() ??
        _selectedAccount?['AccountId']?.toString() ??
        _selectedAccount?['id']?.toString() ??
        '0';

    // Pastikan AccId yang dipakai adalah akun milik channel tenant aktif.
    // Jika belum ada akun terpilih, ambil akun pertama yang cocok dengan channel.
    Map<String, dynamic>? resolvedAccount = _selectedAccount;
    if (accountIdStr.isEmpty ||
        accountIdStr == '0' ||
        accountIdStr.toLowerCase() == 'null') {
      final channelAccounts = _getFilteredAccountsForChannel();
      if (channelAccounts.isNotEmpty) {
        resolvedAccount = channelAccounts.first;
        final fallbackId =
            resolvedAccount['Id']?.toString() ??
            resolvedAccount['AccountId']?.toString() ??
            resolvedAccount['id']?.toString() ??
            '0';
        if (fallbackId.isNotEmpty &&
            fallbackId != '0' &&
            fallbackId.toLowerCase() != 'null') {
          accountIdStr = fallbackId;
        }
      }
    }

    final accountNameStr =
        (resolvedAccount?['Name'] ??
                resolvedAccount?['AccountName'] ??
                resolvedAccount?['Nm'] ??
                channelNameStr)
            .toString();

    final contactData = <String, dynamic>{
      'Name': name,
      if (phone.isNotEmpty) 'Phone': cleanPhone,
      if (phone.isNotEmpty) 'Hp': cleanPhone,
      if (email.isNotEmpty) 'Email': email,
      if (address.isNotEmpty) 'Address': address,
      if (city.isNotEmpty) 'City': city,
      'ChannelId': channelIdStr,
      'ChId': channelIdStr,
      'Channel': channelIdStr,
      'ChannelName': channelNameStr,
      if (accountIdStr != '0') 'AccountId': accountIdStr,
      if (accountIdStr != '0') 'AccId': accountIdStr,
      if (accountNameStr.isNotEmpty) 'AccountName': accountNameStr,
    };

    try {
      final chatProvider = Provider.of<ChatProvider>(context, listen: false);

      // 1. Simpan Kontak ke Serenity / NoBox API
      final response = await chatProvider.createContact(contactData);

      if (!mounted) return;

      // Resolusi Entity ID kontak baru dari server (null jika server gagal).
      // Helper mendukung response nested (Data/Value/Entity/Row), string angka
      // & string JSON. Hasil fallback lokal (IsLocalOnly) TIDAK boleh dianggap
      // EntityId server karena akan dikirim sebagai CtRealId yang salah.
      final bool isLocalOnlyFallback = response.data?['IsLocalOnly'] == true;
      final int? parsedServerEntityId =
          (!response.isError && response.data != null && !isLocalOnlyFallback)
          ? ChatService.extractEntityId(response.data)
          : null;
      final bool hasServerEntityId =
          parsedServerEntityId != null && parsedServerEntityId > 0;
      final String? serverEntityId = parsedServerEntityId?.toString();
      final entityId = hasServerEntityId
          ? serverEntityId!
          : DateTime.now().millisecondsSinceEpoch.toString();

      // Cek apakah sudah ada percakapan aktif yang belum resolved untuk nomor / kontak ini
      final existingChat = chatProvider.findExistingUnresolvedChat(
        contactId: hasServerEntityId ? serverEntityId : null,
        phone: cleanPhone,
        senderName: name,
        channelId: channelIdStr,
        accountId: accountIdStr,
      );

      final ChatModel targetChat;
      if (existingChat != null) {
        // PERBAIKAN: Jika existingChat ditemukan, pastikan isGroup: false, groupId: '', groupName: ''
        // dan perbarui nama kontak ke nama yang baru disimpan karena ini adalah kontak personal.
        targetChat = existingChat.copyWith(
          sender: name,
          isGroup: false,
          groupId: '',
          groupName: '',
        );
        chatProvider.updateLocalChat(targetChat);

        // Sinkronisasi nama & CtRealId ke server room agar terbaca juga di Nobox AI
        if (existingChat.id.isNotEmpty &&
            int.tryParse(existingChat.id) != null &&
            !RegExp(r'^1[6-9]\d{11}$').hasMatch(existingChat.id)) {
          final chatService = ChatService();
          try {
            final safeDisplayName = ChatService.resolveSafeDisplayLabel(
              name,
              phone: cleanPhone,
            );
            final int? parsedCtRealId = parsedServerEntityId;
            if (safeDisplayName.isNotEmpty ||
                (parsedCtRealId != null && parsedCtRealId > 0)) {
              await chatService
                  .updateContactInfo(existingChat.id, {
                    if (safeDisplayName.isNotEmpty) "CtRealNm": safeDisplayName,
                    if (parsedCtRealId != null && parsedCtRealId > 0)
                      "CtRealId": parsedCtRealId,
                    if (cleanPhone.isNotEmpty) "Phone": cleanPhone,
                    "IsGrp": 0,
                    "GrpId": 0,
                  })
                  .timeout(const Duration(seconds: 10));
              await chatService
                  .ensureRoomPhoneDisplay(
                    existingChat.id,
                    cleanPhone,
                    contactName: name,
                    contactRealId: parsedServerEntityId?.toString(),
                  )
                  .timeout(const Duration(seconds: 8), onTimeout: () {});
            }
          } catch (_) {}
        }
      } else {
        // 2. Buat ruang obrolan (Inbox Room) melalui API CreateNewRoom dengan To=3 (Manual)
        // agar pengiriman pesan via Inbox/Send selalu menerima ExtId yang valid.
        final chatService = ChatService();
        final channelIdInt = int.tryParse(channelIdStr) ?? 1;
        final accountIdInt = int.tryParse(accountIdStr) ?? 0;

        // AccId wajib milik channel tenant aktif. Jangan pernah membuat room
        // manual dengan AccId 0 (bisa gagal terkirim / nyasar ke tenant lain).
        if (accountIdInt <= 0) {
          if (!mounted) return;
          setState(() {
            _isSaving = false;
            _isSavingAndChat = false;
          });
          TopNotification.show(
            context,
            title: 'Error',
            message:
                'Akun/channel untuk tenant aktif tidak ditemukan. Pilih akun yang terhubung lalu coba lagi.',
            isError: true,
          );
          return;
        }

        // 2. Cek apakah nomor telepon sudah memiliki Link (Chatlinkcontacts) di tenant/channel/akun aktif.
        //    Jika Link sudah ada, hubungkan Link tersebut dengan Contact (CtRealId) dan buat/buka room
        //    menggunakan To: 2 agar tidak membuat Link duplikat.
        //    Jika belum ada, buat room + Link via CreateRoom (To: 3 Manual), lalu sinkronkan Link & Contact.
        final int? existingLinkId = cleanPhone.isNotEmpty
            ? await chatService.findExistingLinkByPhone(
                cleanPhone,
                channelId: channelIdInt,
                accountId: accountIdInt,
              )
            : null;

        Map<String, dynamic> roomResult;
        if (existingLinkId != null && existingLinkId > 0) {
          await chatService.syncContactLink(
            linkId: existingLinkId,
            name: name,
            idExt: cleanPhone,
            ctRealId: parsedServerEntityId,
          );
          roomResult = await chatService.createNewRoom(
            accountId: accountIdInt,
            channelId: channelIdInt,
            linkId: existingLinkId,
            toType: 2,
          );
          final linkRoomId = roomResult['roomId']?.toString().trim() ?? '';
          if (roomResult['success'] != true || linkRoomId.isEmpty) {
            roomResult = await chatService.createNewRoom(
              accountId: accountIdInt,
              channelId: channelIdInt,
              contactId: null,
              manualNumber: cleanPhone,
              toType: 3,
            );
          }
        } else {
          roomResult = await chatService.createNewRoom(
            accountId: accountIdInt,
            channelId: channelIdInt,
            contactId: null,
            manualNumber: cleanPhone,
            toType: 3, // 3 = Manual/Direct Phone number targeting
          );
        }

        // Fallback: jika To=3 tidak mengembalikan roomId dan contactId server tersedia, coba To=1
        final firstRoomId = roomResult['roomId']?.toString().trim() ?? '';
        if ((roomResult['success'] != true || firstRoomId.isEmpty) &&
            hasServerEntityId) {
          roomResult = await chatService.createNewRoom(
            accountId: accountIdInt,
            channelId: channelIdInt,
            contactId: parsedServerEntityId,
            toType: 1,
          );
        }

        // Gunakan roomId dari API, atau timestamp sebagai fallback
        final String rawRoomId =
            roomResult['roomId']?.toString().isNotEmpty == true
            ? roomResult['roomId'].toString()
            : (roomResult['success'] == true && roomResult['roomId'] != null
                  ? roomResult['roomId'].toString()
                  : '${DateTime.now().millisecondsSinceEpoch}');
        // Sanitasi: room ID kontak pribadi tidak boleh diawali '-' (format grup Telegram)
        final String newRoomIdStr = rawRoomId.startsWith('-')
            ? '${DateTime.now().millisecondsSinceEpoch}'
            : rawRoomId;

        final resolvedCtId = roomResult['contactId']?.toString() ?? '';

        // Sanitasi linkId: jika API mengembalikan ID grup (negatif, @g.us, @group)
        // maka kosongkan — kontak pribadi tidak boleh memiliki link bergaya grup.
        String resolvedLinkId =
            roomResult['linkId']?.toString() ??
            (existingLinkId?.toString() ?? '');
        if (resolvedLinkId.startsWith('-') ||
            resolvedLinkId.contains('@g.us') ||
            resolvedLinkId.contains('@group')) {
          resolvedLinkId = '';
        }

        final rawRoomAccId = roomResult['accountId']?.toString().trim() ?? '';
        final resolvedAccId =
            (rawRoomAccId.isNotEmpty &&
                rawRoomAccId != '0' &&
                rawRoomAccId.toLowerCase() != 'null')
            ? rawRoomAccId
            : accountIdStr;

        // Sanitasi ctRealId: prioritaskan serverEntityId dari Contact/Create;
        // jika API mengembalikan ID bergaya grup (negatif, @g.us), gunakan cleanPhone.
        String resolvedCtRealId = hasServerEntityId
            ? parsedServerEntityId.toString()
            : (roomResult['ctRealId']?.toString() ?? cleanPhone);
        if (resolvedCtRealId.startsWith('-') ||
            resolvedCtRealId.contains('@g.us') ||
            resolvedCtRealId.contains('@group')) {
          resolvedCtRealId = cleanPhone;
        }

        final isSelectedTg =
            channelIdStr == '2' ||
            channelNameStr.toLowerCase().contains('telegram');

        final newChat = ChatModel(
          id: newRoomIdStr,
          contactId: resolvedCtId,
          sender: name,
          lastMessage: '',
          time: DateTime.now().toIso8601String(),
          unreadCount: 0,
          status: 'Unassigned',
          agentName: '',
          tags: [],
          avatarUrl: null,
          lastMessageType: null,
          channelName: accountNameStr.isNotEmpty
              ? accountNameStr
              : channelNameStr,
          channelType: channelNameStr,
          isPinned: false,
          isArchived: false,
          chId: isSelectedTg
              ? '2'
              : (channelIdStr.isNotEmpty ? channelIdStr : '1'),
          funnel: '',
          isGroup: false,
          isBlocked: false,
          isLastMessageFromMe: true,
          needReply: false,
          accountId: resolvedAccId,
          ctRealId: resolvedCtRealId,
          extId: cleanPhone,
          idExt: cleanPhone,
          link: resolvedLinkId,
          campaign: '',
          deal: '',
          groupName: '',
          groupId: '',
        );

        final hasValidServerRoom =
            roomResult['roomId'] != null &&
            roomResult['roomId'].toString().trim().isNotEmpty &&
            !newRoomIdStr.startsWith('-') &&
            !RegExp(r'^1[6-9]\d{11}$').hasMatch(newRoomIdStr);

        // 3. Cek jika newRoomIdStr sudah ada di daftar chat dan BELUM Resolved.
        //    Jika server sudah mengembalikan roomId baru yang valid untuk tenant ini,
        //    JANGAN menimpanya dengan room dari tenant/akun lain atau room yang sudah Resolved!
        final serverExisting = chatProvider.findUnresolvedChatById(
          newRoomIdStr,
        );
        final fallbackExisting =
            serverExisting ??
            (hasValidServerRoom
                ? null
                : chatProvider.findExistingUnresolvedChat(
                    contactId: hasServerEntityId ? serverEntityId : null,
                    phone: cleanPhone,
                    channelId: channelIdStr,
                    accountId: accountIdStr,
                  ));
        if (fallbackExisting != null) {
          final resolvedId =
              (newRoomIdStr.isNotEmpty &&
                  !RegExp(r'^1[6-9]\d{11}$').hasMatch(newRoomIdStr))
              ? newRoomIdStr
              : fallbackExisting.id;
          targetChat = fallbackExisting.copyWith(
            id: resolvedId,
            sender: name,
            accountId: resolvedAccId.isNotEmpty && resolvedAccId != '0'
                ? resolvedAccId
                : fallbackExisting.accountId,
            chId: channelIdStr.isNotEmpty
                ? channelIdStr
                : fallbackExisting.chId,
            channelName: accountNameStr.isNotEmpty
                ? accountNameStr
                : fallbackExisting.channelName,
            contactId: resolvedCtId.isNotEmpty
                ? resolvedCtId
                : fallbackExisting.contactId,
            link: resolvedLinkId.isNotEmpty
                ? resolvedLinkId
                : fallbackExisting.link,
            ctRealId: resolvedCtRealId.isNotEmpty
                ? resolvedCtRealId
                : fallbackExisting.ctRealId,
            extId: cleanPhone.isNotEmpty ? cleanPhone : fallbackExisting.extId,
            isGroup: false,
            groupId: '',
            groupName: '',
          );
          if (resolvedId != fallbackExisting.id) {
            chatProvider.insertLocalChat(targetChat);
          } else {
            chatProvider.updateLocalChat(targetChat);
          }
        } else {
          // Sisipkan obrolan baru langsung ke daftar chat lokal (top of inbox)
          chatProvider.insertLocalChat(newChat);
          targetChat = newChat;
        }

        // 4. Pastikan CtTmp, LinkTmp, CtRealId, dan Chatlinkcontacts.Name pada room
        //    tersinkronkan ke server sebelum mengirim pesan pertama agar Nobox AI
        //    tidak menampilkan null/undefined saat kirim pesan maupun setelah refresh.
        if (!hasValidServerRoom) {
          debugPrint(
            'AddContactDialog: ⚠️ createNewRoom did not return a valid server roomId (ch=$channelIdInt, acc=$accountIdInt, res=$roomResult)',
          );
        }
        if (hasValidServerRoom && (cleanPhone.isNotEmpty || name.isNotEmpty)) {
          final safeDisplayName = ChatService.resolveSafeDisplayLabel(
            name,
            phone: cleanPhone,
          );
          // Prioritaskan updateContactInfo (Chatrooms/Update dengan CtRealNm & CtRealId +
          // ContactReal/Assign + Chatlinkcontacts/Update) sebelum ensureRoomPhoneDisplay
          // agar nama & CtRealId sudah tersimpan permanen di backend Nobox AI sebelum
          // pesan pertama dikirim atau halaman direfresh.
          final int? parsedCtRealId = parsedServerEntityId;
          if ((parsedCtRealId != null && parsedCtRealId > 0) ||
              safeDisplayName.isNotEmpty) {
            try {
              await chatService
                  .updateContactInfo(newRoomIdStr, {
                    if (safeDisplayName.isNotEmpty) "CtRealNm": safeDisplayName,
                    if (parsedCtRealId != null && parsedCtRealId > 0)
                      "CtRealId": parsedCtRealId,
                    if (cleanPhone.isNotEmpty) "Phone": cleanPhone,
                    "IsGrp": 0,
                    "GrpId": 0,
                  })
                  .timeout(const Duration(seconds: 10));
            } catch (_) {}
          }
          await chatService
              .ensureRoomPhoneDisplay(
                newRoomIdStr,
                cleanPhone,
                contactName: name,
                contactRealId: parsedServerEntityId?.toString(),
              )
              .timeout(const Duration(seconds: 8), onTimeout: () {});
        }
      }

      chatProvider.saveCachedContactName(targetChat.id, name);
      if (hasServerEntityId) {
        chatProvider.saveCachedContactName(entityId, name);
      }
      if (cleanPhone.isNotEmpty) {
        chatProvider.saveCachedContactName(cleanPhone, name);
      }

      if (!mounted) return;

      setState(() {
        _isSaving = false;
        _isSavingAndChat = false;
      });

      // Tampilkan notifikasi sukses
      TopNotification.show(
        context,
        title: 'Success',
        message: openChat
            ? 'Contact "$name" saved! Opening conversation...'
            : 'Contact "$name" has been successfully added!',
        isError: false,
      );

      // Pop dialog dan kembalikan targetChat jika openChat == true, atau true untuk save biasa
      Navigator.of(context).pop(openChat ? targetChat : true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _isSavingAndChat = false;
      });
      TopNotification.show(
        context,
        title: 'Error',
        message: e.toString(),
        isError: true,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final themeProvider = Provider.of<ThemeProvider>(context);
    final isDark = themeProvider.isDarkMode;

    final dialogBg = isDark ? const Color(0xFF2C3940) : Colors.white;
    final cardBg = isDark ? const Color(0xFF1F2C34) : const Color(0xFFF8F9FA);
    final primaryTextColor = isDark ? Colors.white : Colors.black87;
    final secondaryTextColor = isDark ? Colors.white70 : Colors.grey.shade600;
    final borderColor = isDark ? Colors.white24 : Colors.grey.shade300;

    final matchingAccounts = _getFilteredAccountsForChannel();
    final isTg = _isTelegramSelected;

    return Dialog(
      backgroundColor: dialogBg,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.blue.withOpacity(0.12),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(
                      Icons.person_add_alt_1_rounded,
                      color: Colors.blue,
                      size: 26,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Add Contact',
                          style: TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.bold,
                            color: primaryTextColor,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Save contact & start chatting on WhatsApp/Telegram',
                          style: TextStyle(
                            fontSize: 12,
                            color: secondaryTextColor,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: Icon(
                      Icons.close,
                      color: secondaryTextColor,
                      size: 22,
                    ),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                    tooltip: 'Close',
                  ),
                ],
              ),
              const SizedBox(height: 18),
              Divider(height: 1, color: borderColor),
              const SizedBox(height: 18),

              // Form inputs
              Flexible(
                child: SingleChildScrollView(
                  physics: const BouncingScrollPhysics(),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // 1. Tenant / Channel Selector (WhatsApp / Telegram)
                        _buildChannelSelector(
                          isDark: isDark,
                          cardBg: cardBg,
                          borderColor: borderColor,
                          primaryTextColor: primaryTextColor,
                          secondaryTextColor: secondaryTextColor,
                        ),
                        const SizedBox(height: 14),

                        // 2. Sender Account Selector (jika ada lebih dari 1 akun atau akun tersedia)
                        if (matchingAccounts.isNotEmpty) ...[
                          _buildAccountSelector(
                            matchingAccounts: matchingAccounts,
                            isDark: isDark,
                            cardBg: cardBg,
                            borderColor: borderColor,
                            primaryTextColor: primaryTextColor,
                            secondaryTextColor: secondaryTextColor,
                          ),
                          const SizedBox(height: 14),
                        ],

                        // 3. Full Name
                        _buildTextField(
                          controller: _nameController,
                          label: 'Full Name *',
                          hint: 'e.g. John Doe',
                          icon: Icons.person_outline,
                          isDark: isDark,
                          cardBg: cardBg,
                          borderColor: borderColor,
                          primaryTextColor: primaryTextColor,
                          secondaryTextColor: secondaryTextColor,
                          textCapitalization: TextCapitalization.words,
                          validator: (value) {
                            if (value == null || value.trim().isEmpty) {
                              return 'Contact name cannot be empty';
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: 14),

                        // 4. Phone Number / Username
                        _buildTextField(
                          controller: _phoneController,
                          label: isTg
                              ? 'Telegram Number / Username / ID *'
                              : 'Phone Number (WhatsApp) *',
                          hint: isTg
                              ? 'e.g. +6281234567890 or @username'
                              : 'e.g. +6281234567890 or 081234567890',
                          icon: isTg
                              ? Icons.send_rounded
                              : Icons.phone_outlined,
                          isDark: isDark,
                          cardBg: cardBg,
                          borderColor: borderColor,
                          primaryTextColor: primaryTextColor,
                          secondaryTextColor: secondaryTextColor,
                          keyboardType: isTg
                              ? TextInputType.text
                              : TextInputType.phone,
                          validator: (value) {
                            if (value == null || value.trim().isEmpty) {
                              return isTg
                                  ? 'Telegram number or username cannot be empty'
                                  : 'Phone number cannot be empty';
                            }
                            if (!isTg) {
                              final clean = value.replaceAll(
                                RegExp(r'[\s\-+()]'),
                                '',
                              );
                              if (clean.length < 5) {
                                return 'Please enter a valid phone number';
                              }
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: 14),

                        // 5. Email (Optional)
                        _buildTextField(
                          controller: _emailController,
                          label: 'Email (Optional)',
                          hint: 'e.g. contact@example.com',
                          icon: Icons.email_outlined,
                          isDark: isDark,
                          cardBg: cardBg,
                          borderColor: borderColor,
                          primaryTextColor: primaryTextColor,
                          secondaryTextColor: secondaryTextColor,
                          keyboardType: TextInputType.emailAddress,
                          validator: (value) {
                            if (value != null && value.trim().isNotEmpty) {
                              final email = value.trim();
                              if (!email.contains('@') ||
                                  !email.contains('.')) {
                                return 'Please enter a valid email address';
                              }
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: 14),

                        // 6. Address (Optional)
                        _buildTextField(
                          controller: _addressController,
                          label: 'Address (Optional)',
                          hint: 'e.g. Jl. Sudirman No. 123',
                          icon: Icons.location_on_outlined,
                          isDark: isDark,
                          cardBg: cardBg,
                          borderColor: borderColor,
                          primaryTextColor: primaryTextColor,
                          secondaryTextColor: secondaryTextColor,
                          maxLines: 2,
                        ),
                        const SizedBox(height: 14),

                        // 7. City (Optional)
                        _buildTextField(
                          controller: _cityController,
                          label: 'City (Optional)',
                          hint: 'e.g. Jakarta',
                          icon: Icons.location_city_outlined,
                          isDark: isDark,
                          cardBg: cardBg,
                          borderColor: borderColor,
                          primaryTextColor: primaryTextColor,
                          secondaryTextColor: secondaryTextColor,
                        ),
                      ],
                    ),
                  ),
                ),
              ),

              const SizedBox(height: 22),
              Divider(height: 1, color: borderColor),
              const SizedBox(height: 16),

              // Action buttons (Cancel, Save Contact, Save & Start Chat)
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: (_isSaving || _isSavingAndChat)
                        ? null
                        : () => Navigator.of(context).pop(),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      foregroundColor: secondaryTextColor,
                    ),
                    child: const Text('Cancel', style: TextStyle(fontSize: 14)),
                  ),
                  const SizedBox(width: 8),

                  // Tombol Simpan Kontak (Save)
                  OutlinedButton.icon(
                    onPressed: (_isSaving || _isSavingAndChat)
                        ? null
                        : () => _handleSave(openChat: false),
                    icon: _isSaving
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.check, size: 18),
                    label: Text(
                      _isSaving ? 'Saving...' : 'Save',
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      side: BorderSide(color: borderColor),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),

                  // Tombol Simpan & Langsung Chat (Save & Chat)
                  ElevatedButton.icon(
                    onPressed: (_isSaving || _isSavingAndChat)
                        ? null
                        : () => _handleSave(openChat: true),
                    icon: _isSavingAndChat
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              color: Colors.white,
                              strokeWidth: 2,
                            ),
                          )
                        : const Icon(
                            Icons.chat_bubble_outline,
                            size: 18,
                            color: Colors.white,
                          ),
                    label: Text(
                      _isSavingAndChat ? 'Opening...' : 'Save & Chat',
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                      ),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.blue,
                      disabledBackgroundColor: Colors.blue.withOpacity(0.6),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 11,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                      elevation: 1,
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

  /// Widget Dropdown Selector Saluran / Tenant (WhatsApp, Telegram, dll)
  Widget _buildChannelSelector({
    required bool isDark,
    required Color cardBg,
    required Color borderColor,
    required Color primaryTextColor,
    required Color secondaryTextColor,
  }) {
    final chId =
        _selectedChannel?['Id']?.toString() ??
        _selectedChannel?['ChId']?.toString() ??
        '1';
    final chNm =
        (_selectedChannel?['Nm'] ?? _selectedChannel?['Name'] ?? 'WhatsApp')
            .toString();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              'Tenant / Platform *',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: primaryTextColor,
              ),
            ),
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: _isTelegramSelected
                    ? Colors.lightBlue.withOpacity(0.15)
                    : _isWhatsAppSelected
                    ? Colors.green.withOpacity(0.15)
                    : Colors.grey.withOpacity(0.15),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                _isTelegramSelected
                    ? 'Telegram'
                    : (_isWhatsAppSelected ? 'WhatsApp' : chNm),
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  color: _isTelegramSelected
                      ? Colors.lightBlue
                      : (_isWhatsAppSelected
                            ? Colors.green.shade600
                            : secondaryTextColor),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: borderColor),
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<Map<String, dynamic>>(
              value: _selectedChannel,
              isExpanded: true,
              dropdownColor: isDark ? const Color(0xFF2C3940) : Colors.white,
              icon: Icon(Icons.arrow_drop_down, color: secondaryTextColor),
              items: _channels.map((channel) {
                final cId =
                    channel['Id']?.toString() ??
                    channel['ChId']?.toString() ??
                    '1';
                final cNm = (channel['Nm'] ?? channel['Name'] ?? 'Channel')
                    .toString();
                final isTg =
                    cId == '2' || cNm.toLowerCase().contains('telegram');
                final isWa = _isWhatsAppChannel(cId, cNm);

                return DropdownMenuItem<Map<String, dynamic>>(
                  value: channel,
                  child: Row(
                    children: [
                      ChannelIcon(chId: cId, channelName: cNm, size: 20),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          cNm,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w500,
                            color: primaryTextColor,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (isWa || isTg)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: isTg
                                ? Colors.lightBlue.withOpacity(0.12)
                                : Colors.green.withOpacity(0.12),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            isTg ? 'TG' : 'WA',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                              color: isTg
                                  ? Colors.lightBlue
                                  : Colors.green.shade600,
                            ),
                          ),
                        ),
                    ],
                  ),
                );
              }).toList(),
              onChanged: (newChannel) {
                if (newChannel != null) {
                  setState(() {
                    _selectedChannel = newChannel;
                    _autoSelectAccountForChannel(newChannel);
                  });
                }
              },
            ),
          ),
        ),
      ],
    );
  }

  /// Widget Dropdown Selector Akun Pengirim (Sender Account)
  Widget _buildAccountSelector({
    required List<Map<String, dynamic>> matchingAccounts,
    required bool isDark,
    required Color cardBg,
    required Color borderColor,
    required Color primaryTextColor,
    required Color secondaryTextColor,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Sender Account (Akun)',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: primaryTextColor,
          ),
        ),
        const SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: borderColor),
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<Map<String, dynamic>>(
              value: _selectedAccount,
              isExpanded: true,
              dropdownColor: isDark ? const Color(0xFF2C3940) : Colors.white,
              icon: Icon(Icons.arrow_drop_down, color: secondaryTextColor),
              items: matchingAccounts.map((account) {
                final accNm =
                    (account['Name'] ??
                            account['AccountName'] ??
                            account['Nm'] ??
                            'Account')
                        .toString();
                final isConnected =
                    (account['Status']?.toString() == '1' ||
                    account['Status']?.toString() == 'true');

                return DropdownMenuItem<Map<String, dynamic>>(
                  value: account,
                  child: Row(
                    children: [
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: isConnected
                              ? Colors.green
                              : Colors.grey.shade400,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          accNm,
                          style: TextStyle(
                            fontSize: 14,
                            color: primaryTextColor,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (isConnected)
                        const Text(
                          'Online',
                          style: TextStyle(
                            fontSize: 11,
                            color: Colors.green,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                    ],
                  ),
                );
              }).toList(),
              onChanged: (newAccount) {
                if (newAccount != null) {
                  setState(() {
                    _selectedAccount = newAccount;
                  });
                }
              },
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildTextField({
    required TextEditingController controller,
    required String label,
    required String hint,
    required IconData icon,
    required bool isDark,
    required Color cardBg,
    required Color borderColor,
    required Color primaryTextColor,
    required Color secondaryTextColor,
    TextInputType keyboardType = TextInputType.text,
    TextCapitalization textCapitalization = TextCapitalization.none,
    int maxLines = 1,
    String? Function(String?)? validator,
  }) {
    return TextFormField(
      controller: controller,
      keyboardType: keyboardType,
      textCapitalization: textCapitalization,
      maxLines: maxLines,
      style: TextStyle(fontSize: 14, color: primaryTextColor),
      validator: validator,
      decoration: InputDecoration(
        labelText: label,
        labelStyle: TextStyle(fontSize: 13, color: secondaryTextColor),
        hintText: hint,
        hintStyle: TextStyle(
          fontSize: 13,
          color: secondaryTextColor.withOpacity(0.5),
        ),
        prefixIcon: Icon(icon, size: 20, color: secondaryTextColor),
        filled: true,
        fillColor: cardBg,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 12,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: borderColor),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: Colors.blue, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: Colors.red, width: 1.2),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: Colors.red, width: 1.5),
        ),
      ),
    );
  }
}
