import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/model/message.dart';
import '../../../core/model/conversation.dart';
import '../../../core/providers/chat_provider.dart';
import '../../../core/services/signalr_service.dart';
import 'edit_contact_page.dart';
import 'conversation_history_page.dart';
import '../../widgets/tag_selection_dialog.dart';
import '../../widgets/add_funnel_dialog.dart';
import '../../../core/services/filter_api_service.dart';
import '../../../core/services/chat_service.dart';
import '../../../core/model/filter_data_item.dart';
import '../../../core/model/api_response.dart';
import '../../widgets/searchable_dropdown.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../widgets/authenticated_avatar.dart';
import '../media/image_viewer_screen.dart';

// =====================================================================
// FITUR: Halaman Detail Kontak (Info)
// FILE: lib/presentation/screens/chat/contact_info_page.dart
// FUNGSI: Menampilkan dan mengelola informasi rinci dari kontak/chat room,
//         termasuk tag, funnel, note, status, dan data profil pengguna.
// =====================================================================

/// Contact Detail page matching the Nobox app design.
/// Sections: Contact, Conversation, Funnel, Message Tags, Notes,
/// Campaign, Deal, Form Template, Form Result, Human Agent.
class ContactInfoPage extends StatefulWidget {
  final ChatModel chat;
  const ContactInfoPage({super.key, required this.chat});

  @override
  State<ContactInfoPage> createState() => _ContactInfoPageState();
}

class _ContactInfoPageState extends State<ContactInfoPage> {
  late bool _needReply;
  late bool _muteAIAgent;
  late bool _isBlocked;
  late String _currentAccount;
  late String _currentFunnel;
  late List<String> _currentTags;
  late String _currentNotes;
  List<Map<String, dynamic>> _currentNotesList = [];
  late String _currentCampaign;
  late String _currentPipeline;
  late String _currentStage;
  late String _currentDeal;
  String _currentPipelineId = '';
  String _currentStageId = '';
  String _currentDealId = '';
  late String _currentFormTemplate;
  late String _currentFormResult;
  String _agentEmail = '';
  String _currentAgentName = '';
  String _contactCountry = '';
  String _contactState = '';
  String _contactCity = '';
  String _currentContactName = '';
  String? _currentAvatarUrl;
  String _currentIdExt = '';
  String get currentIdExt => _currentIdExt;

  // Cached data from DetailRoom
  List<Map<String, dynamic>> _availableTagsFromServer = [];
  List<Map<String, dynamic>> _availableFunnelsFromServer = [];

  StreamSubscription? _subSpvSubscription;

  // Funnel inline dropdown state
  bool _isFunnelExpanded = false;
  final TextEditingController _funnelSearchController = TextEditingController();
  List<Map<String, String>> _cachedFunnelItems = [];
  bool _isLoadingFunnels = false;

  @override
  void initState() {
    super.initState();
    _needReply = Provider.of<ChatProvider>(
      context,
      listen: false,
    ).needReplyEnabled;
    _muteAIAgent = widget.chat.muteAiAgent;
    _isBlocked = Provider.of<ChatProvider>(
      context,
      listen: false,
    ).resolveIsBlocked(widget.chat.id, widget.chat.isBlocked);
    _currentAccount = 'Not Set';
    _currentFunnel = widget.chat.funnel;
    _currentTags = List.from(widget.chat.tags);
    _currentNotes = widget.chat.notes;
    if (_currentNotes.isNotEmpty) {
      _currentNotesList = [
        {'Cnt': _currentNotes, 'Content': _currentNotes, 'Id': ''},
      ];
    }
    // For now these are just local state, easily migratable to ChatModel if needed
    _currentCampaign = '';
    _currentPipeline = '';
    _currentStage = '';
    _currentDeal = '';
    _currentFormTemplate = '';
    _currentFormResult = '';
    _currentAgentName =
        Provider.of<ChatProvider>(
          context,
          listen: false,
        ).getSavedAgentName(widget.chat.id) ??
        widget.chat.agentName;
    final cp = Provider.of<ChatProvider>(context, listen: false);
    _currentAvatarUrl =
        cp.getSavedAvatarUrl(widget.chat) ?? widget.chat.avatarUrl;
    _currentContactName =
        cp.getSavedContactName(widget.chat) ?? widget.chat.sender;
    _currentIdExt = cp.resolveEffectiveContactIdExt(widget.chat);

    // Prioritaskan notes list dari cache ChatProvider jika ada
    final savedNotesList = cp.getSavedContactNotesList(widget.chat.id);
    if (savedNotesList != null && savedNotesList.isNotEmpty) {
      _currentNotesList = List.from(savedNotesList);
      _currentNotes =
          _currentNotesList.last['Cnt']?.toString() ??
          _currentNotesList.last['Content']?.toString() ??
          _currentNotes;
    }

    // Prioritaskan tags dari cache ChatProvider jika ada
    final savedTags = cp.getSavedContactTags(widget.chat.id);
    if (savedTags != null && savedTags.isNotEmpty) {
      _currentTags = List.from(savedTags);
    }

    // TAMBAHKAN: Langsung load negara, provinsi, dan kota dari cache lokal
    // agar langsung muncul instan tanpa menunggu server.
    final localLocation = Provider.of<ChatProvider>(
      context,
      listen: false,
    ).getSavedContactLocation(widget.chat.id);
    if (localLocation != null) {
      _contactCountry = localLocation['Country'] ?? '';
      _contactState = localLocation['State'] ?? '';
      _contactCity = localLocation['City'] ?? '';
    }

    // Berlangganan event SignalR TerimaSubSpv untuk pembaruan realtime dari web/server
    _subSpvSubscription = SignalRService().onTerimaSubSpv.listen((data) {
      if (!mounted) return;
      final roomData = data['room'] as Map<String, dynamic>? ?? {};
      final roomId = roomData['Id']?.toString() ?? '';
      if (roomId == widget.chat.id ||
          roomId == widget.chat.contactId ||
          roomId == widget.chat.ctRealId) {
        final serverNeedReply = extractNeedReplyFlag(roomData);
        if (serverNeedReply != null && mounted) {
          final chatProvider = Provider.of<ChatProvider>(
            context,
            listen: false,
          );
          setState(() {
            _needReply = chatProvider.needReplyEnabled;
          });
        }
        final dynamic rawMuteBot =
            roomData['IsMuteBot'] ??
            roomData['isMuteBot'] ??
            roomData['is_mute_bot'] ??
            roomData['MuteBot'];
        if (rawMuteBot != null && mounted) {
          setState(() {
            _muteAIAgent = parseFlagValue(rawMuteBot);
          });
        }
        final rawTags =
            roomData['TagsIds'] ?? roomData['tags_ids'] ?? roomData['tagsIds'];
        if (rawTags != null) {
          final idList = rawTags
              .toString()
              .replaceAll('[', '')
              .replaceAll(']', '')
              .split(',')
              .map((e) => e.trim())
              .where((e) => e.isNotEmpty && e != 'null' && e != '0')
              .toSet();
          final resolved = _availableTagsFromServer
              .where(
                (t) =>
                    idList.contains(t['Id']?.toString()) ||
                    idList.contains(t['id']?.toString()),
              )
              .map((t) => t['Name']?.toString() ?? t['Nm']?.toString() ?? '')
              .where((n) => n.isNotEmpty)
              .toList();
          if (mounted) {
            setState(() {
              if (resolved.isNotEmpty) {
                _currentTags = resolved;
              } else if (idList.isNotEmpty &&
                  idList.any((e) => int.tryParse(e) == null)) {
                _currentTags = idList.toList();
              } else if (rawTags.toString().isEmpty ||
                  rawTags.toString() == 'null' ||
                  rawTags.toString() == '0') {
                _currentTags = [];
              }
            });
          }
        }
        final hasDealUpdate =
            roomData.containsKey('DealId') ||
            roomData.containsKey('deal_id') ||
            roomData.containsKey('Deal') ||
            roomData.containsKey('DealNm') ||
            roomData.containsKey('DealName') ||
            roomData.containsKey('StageId') ||
            roomData.containsKey('PipelineId');
        if (hasDealUpdate) {
          unawaited(_loadDetailRoom());
        }
      }
    });

    // Fetch latest data from server
    _loadDetailRoom();
  }

  @override
  void dispose() {
    _subSpvSubscription?.cancel();
    _funnelSearchController.dispose();
    super.dispose();
  }

  // FITUR: Sinkronisasi Data Room & Kontak (API Call)
  // FUNGSI: Menarik data terbaru dari server mengenai obrolan ini, termasuk tag, funnel, notes, status bot, dsb.
  Future<void> _loadDetailRoom() async {
    final chatProvider = Provider.of<ChatProvider>(context, listen: false);
    final data = await chatProvider.getDetailRoom(
      widget.chat.id,
      forceRefresh: true,
    );
    // DEBUG: Cetak semua field yang berkaitan dengan foto ke konsol Flutter
    if (data != null) {
      final roomData = data['Data'] ?? data;
      final room = roomData is Map ? (roomData['Room'] ?? {}) : {};
      final contact = roomData is Map
          ? (roomData['ContactReal'] ?? roomData['Contact'] ?? {})
          : {};
      debugPrint('=== AVATAR DEBUG (RoomId=${widget.chat.id}) ===');
      debugPrint('Room[CtImg]    = ${room['CtImg']}');
      debugPrint('Room[LinkImg]  = ${room['LinkImg']}');
      debugPrint('Room[Photo]    = ${room['Photo']}');
      debugPrint('Ct[Photo]      = ${contact['Photo']}');
      debugPrint('Ct[Img]        = ${contact['Img']}');
      debugPrint('Ct[AvatarUrl]  = ${contact['AvatarUrl']}');
      debugPrint('Ct[ProfilePic] = ${contact['ProfilePic']}');
      debugPrint('Ct[Picture]    = ${contact['Picture']}');
      debugPrint(
        'Room keys      = ${room is Map ? room.keys.toList() : "not a map"}',
      );
      debugPrint(
        'Contact keys   = ${contact is Map ? contact.keys.toList() : "not a map"}',
      );
      debugPrint('=== END AVATAR DEBUG ===');
    }
    debugPrint('ContactInfo: DetailRoom response keys: ${data?.keys.toList()}');
    if (data != null && mounted) {
      // Debug: print semua data untuk lihat field yang tersedia
      final roomData = data['Data'] ?? data;
      debugPrint(
        'ContactInfo: Data keys: ${roomData is Map ? roomData.keys.toList() : "not a map"}',
      );
      if (roomData is Map) {
        if (roomData['Room'] is Map) {
          debugPrint(
            'ContactInfo: Room keys: ${(roomData['Room'] as Map).keys.toList()}',
          );
        }
        if (roomData['ContactReal'] is Map) {
          debugPrint(
            'ContactInfo: ContactReal keys: ${(roomData['ContactReal'] as Map).keys.toList()}',
          );
          debugPrint(
            'ContactInfo: ContactReal data: ${roomData['ContactReal']}',
          );
        } else {
          debugPrint('ContactInfo: No ContactReal key found in Data');
        }
      }
      // PRE-FETCH MASTER TAGS SECARA UNCONDITIONAL
      // Agar _convertNamesToIds selalu memiliki akses ke seluruh daftar tag, bukan hanya tag yang ter-assign di chat ini.
      List<Map<String, dynamic>>? masterTagsFallback;
      try {
        final tagRes = await FilterApiService().getTags();
        if (!tagRes.isError && tagRes.data != null) {
          masterTagsFallback = tagRes.data!;
        }
      } catch (e) {
        debugPrint('ContactInfo: Gagal pre-fetch master tags: $e');
      }

      if (!mounted) return;

      // Pull variables outside so they are accessible across multiple setState blocks
      final room = roomData is Map ? (roomData['Room'] ?? {}) : {};
      final contactReal = roomData is Map
          ? (roomData['ContactReal'] ?? {})
          : {};
      final contactLink = roomData is Map ? (roomData['Contact'] ?? {}) : {};

      // Ekstrak IDEXT murni dari data Link (bukan Contact)
      final linkIdExt = chatProvider.extractIdExtFromLink(contactLink);
      if (linkIdExt.isNotEmpty) {
        chatProvider.saveCachedContactIdExt(widget.chat.id, linkIdExt);
        _currentIdExt = linkIdExt;
      }

      setState(() {
        // Update nama kontak reaktif dengan memprioritaskan ContactReal (tabel Kontak utama)
        String? serverName;
        final candidates = <String?>[
          contactReal is Map ? contactReal['Name']?.toString() : null,
          contactReal is Map ? contactReal['Nm']?.toString() : null,
          room['CtRealNm']?.toString(),
          contactLink is Map ? contactLink['Name']?.toString() : null,
          room['CtTmp']?.toString(),
        ];
        for (final cand in candidates) {
          final trimmed = cand?.trim() ?? '';
          if (trimmed.isNotEmpty && trimmed != 'null') {
            serverName ??= trimmed;
            if (!RegExp(r'^\+?[0-9\s\-()]+$').hasMatch(trimmed)) {
              serverName = trimmed;
              break;
            }
          }
        }
        final resolvedName = chatProvider.resolveEffectiveContactName(
          widget.chat,
          incomingServerName: serverName,
        );
        if (resolvedName.isNotEmpty) {
          _currentContactName = resolvedName;
        } else if (serverName != null && serverName.isNotEmpty) {
          _currentContactName = serverName;
        }

        // Funnel: dari Room → Fn atau FnId
        final fnName = room['Fn']?.toString() ?? room['FnNm']?.toString() ?? '';
        if (fnName.isNotEmpty) _currentFunnel = fnName;

        // Notes: dari Data → Notes (bisa list untuk CRUD)
        final notesData = roomData is Map ? roomData['Notes'] : null;
        if (notesData is List && notesData.isNotEmpty) {
          _currentNotesList = notesData.map<Map<String, dynamic>>((n) {
            if (n is Map<String, dynamic>) return Map<String, dynamic>.from(n);
            if (n is Map) return Map<String, dynamic>.from(n);
            return {'Cnt': n.toString(), 'Content': n.toString(), 'Id': ''};
          }).toList();
          final lastNote = _currentNotesList.last;
          _currentNotes =
              lastNote['Cnt']?.toString() ??
              lastNote['Content']?.toString() ??
              _currentNotes;
        } else if (notesData is String && notesData.isNotEmpty) {
          _currentNotes = notesData;
          _currentNotesList = [
            {'Cnt': notesData, 'Content': notesData, 'Id': ''},
          ];
        } else if (_currentNotesList.isEmpty) {
          try {
            SharedPreferences.getInstance().then((prefs) {
              final savedNotesListJson = prefs.getString(
                chatProvider.tenantScopedKey(
                  'saved_contact_notes_list_${widget.chat.id}',
                ),
              );
              if (savedNotesListJson != null && savedNotesListJson.isNotEmpty) {
                final list = List<dynamic>.from(jsonDecode(savedNotesListJson));
                if (list.isNotEmpty && mounted) {
                  setState(() {
                    _currentNotesList = list
                        .map((item) => Map<String, dynamic>.from(item as Map))
                        .toList();
                    _currentNotes =
                        _currentNotesList.last['Cnt']?.toString() ??
                        _currentNotesList.last['Content']?.toString() ??
                        '';
                  });
                }
              }
            });
          } catch (_) {}
        }

        // Campaign: dari Data → Campaign atau Room
        final campaignData = roomData is Map ? roomData['Campaign'] : null;
        if (campaignData is Map) {
          _currentCampaign =
              campaignData['Name']?.toString() ??
              campaignData['Nm']?.toString() ??
              _currentCampaign;
        } else {
          final roomCampaign = room['Campaign']?.toString() ?? '';
          if (roomCampaign.isNotEmpty) _currentCampaign = roomCampaign;
        }

        // Deal: dari Data -> Deal atau Room
        final contactNode = (roomData is Map)
            ? (roomData['ContactReal'] ?? roomData['Contact'])
            : null;
        final dealData = roomData is Map
            ? (roomData['Deal'] ??
                  (contactNode is Map ? contactNode['Deal'] : null))
            : null;

        final rawDealId =
            (room['DealId'] ??
                    (contactNode is Map ? contactNode['DealId'] : null) ??
                    (dealData is Map ? dealData['Id'] : null))
                ?.toString()
                .trim() ??
            '';
        final hasValidDealId =
            rawDealId.isNotEmpty && rawDealId != '0' && rawDealId != 'null';

        if (dealData is Map && dealData.isNotEmpty) {
          _currentDealId =
              dealData['Id']?.toString().trim() ??
              (hasValidDealId ? rawDealId : '');
          _currentDeal =
              _extractItemName(Map<String, dynamic>.from(dealData));
          _currentPipelineId =
              _extractPipelineId(Map<String, dynamic>.from(dealData));
          _currentStageId =
              _extractStageId(Map<String, dynamic>.from(dealData));
          _currentPipeline =
              dealData['Pipeline']?.toString() ??
              dealData['PipelineName']?.toString() ??
              dealData['PipelineNm']?.toString() ??
              '';
          _currentStage =
              dealData['Stage']?.toString() ??
              dealData['StageName']?.toString() ??
              dealData['StageNm']?.toString() ??
              '';
        } else {
          final roomDeal =
              room['Deal']?.toString() ??
              room['DealNm']?.toString() ??
              room['DealName']?.toString() ??
              (contactNode is Map ? contactNode['Deal']?.toString() : null) ??
              '';
          final roomPipeline =
              room['Pipeline']?.toString() ??
              room['PipelineName']?.toString() ??
              (contactNode is Map
                  ? contactNode['Pipeline']?.toString()
                  : null) ??
              '';
          final roomStage =
              room['Stage']?.toString() ??
              room['StageName']?.toString() ??
              (contactNode is Map ? contactNode['Stage']?.toString() : null) ??
              '';

          if (!hasValidDealId &&
              (roomDeal.isEmpty || roomDeal == 'null') &&
              (roomPipeline.isEmpty || roomPipeline == 'null') &&
              (roomStage.isEmpty || roomStage == 'null')) {
            _currentDealId = '';
            _currentPipelineId = '';
            _currentStageId = '';
            _currentDeal = '';
            _currentPipeline = '';
            _currentStage = '';
          } else {
            _currentDealId = hasValidDealId ? rawDealId : '';
            if (roomDeal.isNotEmpty && roomDeal != 'null') {
              _currentDeal = roomDeal;
            }
            if (roomPipeline.isNotEmpty && roomPipeline != 'null') {
              _currentPipeline = roomPipeline;
            }
            if (roomStage.isNotEmpty && roomStage != 'null') {
              _currentStage = roomStage;
            }
          }
        }

        // Form Template
        _currentFormTemplate =
            room['FormTemplateNm']?.toString() ??
            room['FormTemplateName']?.toString() ??
            data['FormTemplateNm']?.toString() ??
            data['FormTemplateName']?.toString() ??
            _currentFormTemplate;

        _currentFormResult =
            room['FormResultNm']?.toString() ??
            room['FormResultName']?.toString() ??
            data['FormResultNm']?.toString() ??
            data['FormResultName']?.toString() ??
            _currentFormResult;
      });

      // Jika nama template atau result kosong, coba mapping paksa dari ID-nya!
      final contactData = data['Contact'] ?? {};
      final formTemplateIdStr =
          room['FormTemplateId']?.toString() ??
          room['FormId']?.toString() ??
          data['FormTemplateId']?.toString() ??
          data['FormId']?.toString() ??
          contactData['FormTemplateId']?.toString() ??
          contactData['FormId']?.toString() ??
          '';
      final formResultIdStr =
          room['FormResultId']?.toString() ??
          data['FormResultId']?.toString() ??
          contactData['FormResultId']?.toString() ??
          '';

      if (formTemplateIdStr.isNotEmpty && _currentFormTemplate.isEmpty) {
        final templatesData = await chatProvider.getFormTemplates();
        if (templatesData != null) {
          for (final t in templatesData) {
            if (t['Id']?.toString() == formTemplateIdStr) {
              if (mounted)
                setState(() {
                  _currentFormTemplate =
                      t['Name']?.toString() ??
                      t['Nm']?.toString() ??
                      t['Title']?.toString() ??
                      '';
                });
              break;
            }
          }
        }
      }

      if (formResultIdStr.isNotEmpty && _currentFormResult.isEmpty) {
        final resultsData = await chatProvider.getFormResults();
        if (resultsData != null) {
          for (final r in resultsData) {
            if (r['Id']?.toString() == formResultIdStr) {
              if (mounted)
                setState(() {
                  _currentFormResult =
                      r['SenderNm']?.toString() ??
                      r['Phone']?.toString() ??
                      'Hasil Form #';
                });
              break;
            }
          }
        }
      }

      final contactNode2 = (roomData is Map)
          ? (roomData['ContactReal'] ?? roomData['Contact'])
          : null;
      final dealIdStr =
          (room['DealId'] ??
                  (contactNode2 is Map ? contactNode2['DealId'] : null))
              ?.toString()
              .trim() ??
          '';

      if (dealIdStr.isNotEmpty &&
          dealIdStr != '0' &&
          dealIdStr != 'null' &&
          (_currentDeal.isEmpty ||
              _currentPipeline.isEmpty ||
              _currentStage.isEmpty)) {
        try {
          final results = await Future.wait([
            chatProvider.getDealsResponse(),
            chatProvider.getPipelinesResponse(),
            chatProvider.getStagesResponse(),
          ]);
          final dealsResp = results[0];
          final pipesResp = results[1];
          final stagesResp = results[2];

          if (!dealsResp.isError && dealsResp.data != null) {
            for (final d in dealsResp.data!) {
              if (d['Id']?.toString() == dealIdStr) {
                final resolvedDealName = _extractItemName(d);
                final pipeId = _extractPipelineId(d);
                final stgId = _extractStageId(d);
                String resolvedPipeName = _currentPipeline;
                String resolvedStageName = _currentStage;

                if (pipeId.isNotEmpty &&
                    !pipesResp.isError &&
                    pipesResp.data != null) {
                  final p = pipesResp.data!.firstWhere(
                    (e) => e['Id']?.toString() == pipeId,
                    orElse: () => {},
                  );
                  if (p.isNotEmpty) resolvedPipeName = _extractItemName(p);
                }
                if (stgId.isNotEmpty &&
                    !stagesResp.isError &&
                    stagesResp.data != null) {
                  final s = stagesResp.data!.firstWhere(
                    (e) => e['Id']?.toString() == stgId,
                    orElse: () => {},
                  );
                  if (s.isNotEmpty) resolvedStageName = _extractItemName(s);
                }

                if (mounted) {
                  setState(() {
                    _currentDealId = dealIdStr;
                    if (_currentDeal.isEmpty) {
                      _currentDeal = resolvedDealName.isNotEmpty
                          ? resolvedDealName
                          : dealIdStr;
                    }
                    if (pipeId.isNotEmpty) _currentPipelineId = pipeId;
                    if (stgId.isNotEmpty) _currentStageId = stgId;
                    if (_currentPipeline.isEmpty &&
                        resolvedPipeName.isNotEmpty) {
                      _currentPipeline = resolvedPipeName;
                    }
                    if (_currentStage.isEmpty && resolvedStageName.isNotEmpty) {
                      _currentStage = resolvedStageName;
                    }
                  });
                }
                break;
              }
            }
          }
        } catch (e) {
          debugPrint('Failed to fetch deal details: $e');
        }
      }

      if (!mounted) return;
      setState(() {
        // Tags: dari Data → Tags (list of tag objects)
        final serverTags = roomData is Map ? roomData['Tags'] : null;
        debugPrint(
          'ContactInfo: Tags type=${serverTags.runtimeType}, data=$serverTags',
        );

        // SELALU utamakan masterTagsFallback karena berisi SEMUA tag,
        // sehingga fungsi _convertNamesToIds dapat memetakan nama ke ID dengan benar!
        if (masterTagsFallback != null && masterTagsFallback.isNotEmpty) {
          _availableTagsFromServer = masterTagsFallback;
          debugPrint(
            'ContactInfo: Saved ${_availableTagsFromServer.length} tags from masterTagsFallback',
          );
        } else if (serverTags is List && serverTags.isNotEmpty) {
          _availableTagsFromServer = serverTags
              .whereType<Map<String, dynamic>>()
              .toList();
          debugPrint(
            'ContactInfo: Saved ${_availableTagsFromServer.length} tags from serverTags',
          );
        }

        // Set current tags (yang sudah di-assign ke chat ini) dari Room atau ContactReal
        final ctReal = roomData is Map ? (roomData['ContactReal'] ?? {}) : {};
        dynamic rawTagsIdsData =
            room['TagsIds'] ?? room['tags_ids'] ?? room['tagsIds'];
        if (rawTagsIdsData == null ||
            rawTagsIdsData == '' ||
            rawTagsIdsData == 'null' ||
            rawTagsIdsData == '0') {
          if (ctReal is Map) {
            rawTagsIdsData =
                ctReal['TagsIds'] ?? ctReal['tags_ids'] ?? ctReal['tagsIds'];
          }
        }
        String roomTagsIds = '';
        if (rawTagsIdsData is List) {
          roomTagsIds = rawTagsIdsData
              .map(
                (e) =>
                    e.toString().replaceAll('[', '').replaceAll(']', '').trim(),
              )
              .join(',');
        } else if (rawTagsIdsData != null) {
          roomTagsIds = rawTagsIdsData
              .toString()
              .replaceAll('[', '')
              .replaceAll(']', '')
              .trim();
        }

        if (roomTagsIds.isNotEmpty &&
            roomTagsIds != 'null' &&
            roomTagsIds != '0') {
          final assignedIds = roomTagsIds
              .split(',')
              .map((t) => t.trim())
              .where((t) => t.isNotEmpty && t != 'null' && t != '0')
              .toSet();
          _currentTags = _availableTagsFromServer
              .where(
                (t) =>
                    assignedIds.contains(t['Id']?.toString()) ||
                    assignedIds.contains(t['id']?.toString()),
              )
              .map((t) => t['Name']?.toString() ?? t['Nm']?.toString() ?? '')
              .where((t) => t.isNotEmpty)
              .toList();
          if (_currentTags.isNotEmpty) {
            final resolvedCopy = List<String>.from(_currentTags);
            final idCopy = assignedIds.toList();
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted) return;
              Provider.of<ChatProvider>(
                context,
                listen: false,
              ).updateLocalContactTags(widget.chat.id, idCopy, resolvedCopy);
            });
          }
          final knownIds = _availableTagsFromServer
              .map((t) => t['Id']?.toString() ?? t['id']?.toString() ?? '')
              .toSet();
          if (assignedIds.any((id) => !knownIds.contains(id))) {
            chatProvider.getTags(forceRefresh: true).then((freshTags) {
              if (!mounted || freshTags == null) return;
              final refreshedNames = freshTags
                  .where(
                    (t) =>
                        assignedIds.contains(t['Id']?.toString()) ||
                        assignedIds.contains(t['id']?.toString()),
                  )
                  .map(
                    (t) => t['Name']?.toString() ?? t['Nm']?.toString() ?? '',
                  )
                  .where((t) => t.isNotEmpty)
                  .toList();
              if (refreshedNames.isNotEmpty) {
                setState(() {
                  _availableTagsFromServer = freshTags;
                  _currentTags = refreshedNames;
                });
                chatProvider.updateLocalContactTags(
                  widget.chat.id,
                  assignedIds.toList(),
                  refreshedNames,
                );
              }
            });
          }
        } else if (_currentTags.isNotEmpty) {
          // Pertahankan data lokal jika server mengembalikan kosong
          // (jangan timpa dengan array kosong)
        } else {
          // Coba muat dari SharedPreferences sebagai fallback terakhir
          try {
            SharedPreferences.getInstance().then((prefs) {
              final savedTagsJson = prefs.getString(
                chatProvider.tenantScopedKey(
                  'saved_contact_tags_${widget.chat.id}',
                ),
              );
              if (savedTagsJson != null && savedTagsJson.isNotEmpty) {
                final savedTags = List<String>.from(jsonDecode(savedTagsJson));
                if (savedTags.isNotEmpty && mounted) {
                  setState(() {
                    _currentTags = savedTags;
                  });
                }
              }
            });
          } catch (_) {}
        }

        // Update toggles dari Room
        final dynamic detailMuteBot =
            room['IsMuteBot'] ?? room['isMuteBot'] ?? room['is_mute_bot'];
        if (detailMuteBot != null) {
          _muteAIAgent = parseFlagValue(detailMuteBot);
          chatProvider.syncMuteAiState(widget.chat.id, _muteAIAgent);
        }
        final serverNeedReply = extractNeedReplyFlag(room);
        if (serverNeedReply != null) {
          _needReply = chatProvider.needReplyEnabled;
        }

        final blockVal = room['CtIsBlock'] ?? room['IsBlock'];
        final rawBlock = blockVal != null
            ? (blockVal.toString() == 'true' || blockVal.toString() == '1')
            : widget.chat.isBlocked;
        _isBlocked = chatProvider.resolveIsBlocked(widget.chat.id, rawBlock);

        // Extract Agent info from RoomAgents if available
        try {
          final savedAgent = chatProvider.getSavedAgentName(widget.chat.id);
          if (savedAgent != null) {
            // Jika agent sudah dihapus/di-unassign secara optimistik, savedAgent
            // akan berupa string kosong dan email harus ikut dikosongkan.
            _currentAgentName = savedAgent;
            if (savedAgent.isEmpty) _agentEmail = '';
          } else if (roomData['RoomAgents'] != null &&
              roomData['RoomAgents'] is List &&
              (roomData['RoomAgents'] as List).isNotEmpty) {
            final firstAgent = (roomData['RoomAgents'] as List)[0];
            _agentEmail = firstAgent['UserEmail']?.toString() ?? '';
            final serverAgentName = firstAgent['DisplayName']?.toString() ?? '';
            if (serverAgentName.isNotEmpty) {
              _currentAgentName = serverAgentName;
            }
          } else {
            _currentAgentName = '';
            _agentEmail = '';
          }
          // Extract Account name from Account data
          if (roomData['Account'] != null && roomData['Account'] is Map) {
            final accountName = roomData['Account']['Name']?.toString() ?? '';
            if (accountName.isNotEmpty) {
              _currentAccount = accountName;
            }
          }
          // Extract Contact location data (Country, State, City)
          // MULTI-SOURCE: coba ContactReal dulu, lalu Room, agar field
          // tidak kosong hanya karena satu source null.
          String country = '';
          String state = '';
          String city = '';

          final contactNode = roomData is Map
              ? (roomData['ContactReal'] ?? roomData['Contact'])
              : null;
          final roomNode = roomData is Map ? roomData['Room'] : null;

          if (contactNode is Map) {
            country =
                contactNode['Country']?.toString() ??
                contactNode['Cntry']?.toString() ??
                '';
            state =
                contactNode['State']?.toString() ??
                contactNode['Stt']?.toString() ??
                contactNode['Province']?.toString() ??
                '';
            city =
                contactNode['City']?.toString() ??
                contactNode['Cty']?.toString() ??
                '';
          }

          if (roomNode is Map) {
            if (country.isEmpty)
              country =
                  roomNode['Country']?.toString() ??
                  roomNode['Cntry']?.toString() ??
                  '';
            if (state.isEmpty)
              state =
                  roomNode['State']?.toString() ??
                  roomNode['Stt']?.toString() ??
                  '';
            if (city.isEmpty)
              city =
                  roomNode['City']?.toString() ??
                  roomNode['Cty']?.toString() ??
                  '';
          }

          debugPrint(
            'ContactInfo: Parsed => Country="$country", State="$state", City="$city"',
          );
          if (country.isNotEmpty) _contactCountry = country;
          if (state.isNotEmpty) _contactState = state;
          if (city.isNotEmpty) _contactCity = city;

          // Photo extraction (multi-source)
          {
            final photoCandidates = <String?>[
              contactNode is Map ? contactNode['Photo']?.toString() : null,
              contactNode is Map ? contactNode['photo']?.toString() : null,
              contactNode is Map ? contactNode['CtImg']?.toString() : null,
              contactNode is Map ? contactNode['Img']?.toString() : null,
              contactNode is Map ? contactNode['AvatarUrl']?.toString() : null,
              contactNode is Map ? contactNode['avatar_url']?.toString() : null,
              contactNode is Map ? contactNode['Picture']?.toString() : null,
              roomNode is Map ? roomNode['CtImg']?.toString() : null,
              roomNode is Map ? roomNode['Photo']?.toString() : null,
              roomNode is Map ? roomNode['photo']?.toString() : null,
              roomNode is Map ? roomNode['LinkImg']?.toString() : null,
              roomNode is Map ? roomNode['GrpImg']?.toString() : null,
              roomNode is Map ? roomNode['GroupImg']?.toString() : null,
              roomNode is Map ? roomNode['GroupPhoto']?.toString() : null,
              data['Data'] is Map && (data['Data']['ContactReal'] is Map)
                  ? data['Data']['ContactReal']['Photo']?.toString()
                  : null,
              data['Data'] is Map && (data['Data']['ContactReal'] is Map)
                  ? data['Data']['ContactReal']['CtImg']?.toString()
                  : null,
              data['Data'] is Map && (data['Data']['ContactLink'] is Map)
                  ? data['Data']['ContactLink']['Photo']?.toString()
                  : null,
              data['Data'] is Map && (data['Data']['ContactLink'] is Map)
                  ? data['Data']['ContactLink']['CtImg']?.toString()
                  : null,
              data['Data'] is Map && (data['Data']['Link'] is Map)
                  ? data['Data']['Link']['Photo']?.toString()
                  : null,
            ];
            final photo =
                photoCandidates
                    .firstWhere(
                      (v) =>
                          v != null &&
                          v.trim().isNotEmpty &&
                          v.trim().toLowerCase() != 'null',
                      orElse: () => null,
                    )
                    ?.trim() ??
                '';
            if (photo.isNotEmpty) {
              final String resolvedPhoto = AuthenticatedAvatar.formatAvatarUrl(
                photo,
              );
              if (resolvedPhoto.isNotEmpty) {
                if (!chatProvider.isAvatarRecentlyEdited(widget.chat)) {
                  _currentAvatarUrl = resolvedPhoto;
                  chatProvider.saveCachedAvatarUrl(widget.chat, resolvedPhoto);
                } else {
                  _currentAvatarUrl =
                      chatProvider.getSavedAvatarUrl(widget.chat) ??
                      resolvedPhoto;
                }
              }
            }
          }

          // Override: SELALU utamakan cache lokal jika ada nilai tersimpan
          final localLocation = chatProvider.getSavedContactLocation(
            widget.chat.id,
          );
          if (localLocation != null) {
            if (localLocation['Country']?.isNotEmpty == true) {
              _contactCountry = localLocation['Country']!;
            }
            if (localLocation['State']?.isNotEmpty == true) {
              _contactState = localLocation['State']!;
            }
            if (localLocation['City']?.isNotEmpty == true) {
              _contactCity = localLocation['City']!;
            }
          }
        } catch (e) {
          debugPrint('ContactInfo: Error extracting data: $e');
        }
      });

      try {
        final prefs = await SharedPreferences.getInstance();
        // Bersihkan cache lama Deal agar server (Nobox AI / DetailRoom) selalu menjadi acuan utama.
        await prefs.remove(
          chatProvider.tenantScopedKey('deal_pipeline_${widget.chat.id}'),
        );
        await prefs.remove(
          chatProvider.tenantScopedKey('deal_stage_${widget.chat.id}'),
        );
        await prefs.remove(
          chatProvider.tenantScopedKey('deal_deal_${widget.chat.id}'),
        );

        // Notes local override: pastikan note yang sudah dihapus/diedit secara
        // lokal (termasuk string kosong) tidak tertimpa oleh data server stale.
        final cachedNotesKey = chatProvider.tenantScopedKey(
          'saved_contact_notes_${widget.chat.id}',
        );
        if (prefs.containsKey(cachedNotesKey)) {
          final cachedNotes = prefs.getString(cachedNotesKey) ?? '';
          if (mounted) {
            setState(() {
              _currentNotes = cachedNotes;
            });
            debugPrint(
              'ContactInfo: Overrode Notes with local cache: "$_currentNotes"',
            );
          }
        }

        // Funnel local override: pastikan funnel yang baru dipilih tidak
        // tertimpa oleh data server stale.
        final cachedFunnelKey = chatProvider.tenantScopedKey(
          'saved_contact_funnel_${widget.chat.id}',
        );
        if (prefs.containsKey(cachedFunnelKey)) {
          final cachedFunnel = prefs.getString(cachedFunnelKey) ?? '';
          if (mounted && cachedFunnel.isNotEmpty) {
            setState(() {
              _currentFunnel = cachedFunnel;
            });
            debugPrint(
              'ContactInfo: Overrode Funnel with local cache: $_currentFunnel',
            );
          }
        }
      } catch (e) {
        debugPrint('Failed to load local deal cache: $e');
      }
    }
  }

  void _showAccountPicker() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Theme.of(context).brightness == Brightness.dark
          ? const Color(0xFF1F2C34)
          : Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (context) {
        final accounts = [
          'WhatsApp Business',
          'Instagram',
          'Facebook Messenger',
          'Telegram',
        ];
        final isDark = Theme.of(context).brightness == Brightness.dark;

        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  'Select Account',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: isDark ? Colors.white : Colors.black87,
                  ),
                ),
              ),
              ...accounts.map(
                (account) => ListTile(
                  title: Text(
                    account,
                    style: TextStyle(
                      color: isDark ? Colors.white : Colors.black87,
                    ),
                  ),
                  trailing: _currentAccount == account
                      ? const Icon(Icons.check, color: Colors.blue)
                      : null,
                  onTap: () {
                    setState(() => _currentAccount = account);
                    Navigator.pop(context);
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('Account changed to $account')),
                    );
                  },
                ),
              ),
              const SizedBox(height: 16),
            ],
          ),
        );
      },
    );
  }

  void _toggleSetting(
    String name,
    bool currentValue,
    ValueChanged<bool> onSaved,
  ) async {
    // Show a quick loading snacbkar
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Updating $name...'),
        duration: const Duration(milliseconds: 500),
      ),
    );

    final chatProvider = Provider.of<ChatProvider>(context, listen: false);
    final newValue = !currentValue;

    bool isSuccess = false;
    if (name == 'Need Reply') {
      isSuccess = await chatProvider.toggleNeedReply(widget.chat.id, newValue);
    } else if (name == 'Mute AI Agent') {
      isSuccess = await chatProvider.toggleAiAgent(widget.chat.id, newValue);
    }

    if (isSuccess) {
      onSaved(newValue);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('$name is now ${newValue ? 'ON' : 'OFF'}'),
            backgroundColor: Colors.green.shade600,
            duration: const Duration(seconds: 2),
          ),
        );
      }
    } else {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to update $name: ${chatProvider.error}'),
          ),
        );
      }
    }
  }

  void _showAddFunnelDialog() {
    showDialog(
      context: context,
      builder: (context) {
        return AddFunnelDialog(
          roomId: widget.chat.id,
          initialFunnel: _currentFunnel,
          onSave: (String funnelName, String funnelId) {
            if (mounted) {
              setState(() {
                _currentFunnel = funnelName;
                if (!_cachedFunnelItems.any(
                  (f) => f['id'] == funnelId || f['name'] == funnelName,
                )) {
                  _cachedFunnelItems.add({'id': funnelId, 'name': funnelName});
                }
              });
              final provider = Provider.of<ChatProvider>(
                context,
                listen: false,
              );
              provider.registerNewFunnel(id: funnelId, name: funnelName);
              provider.updateContactFunnel(
                widget.chat.id,
                funnelId,
                funnelName: funnelName,
              );
              provider.getFunnels(forceRefresh: true);
            }
          },
        );
      },
    );
  }

  Future<void> _toggleFunnelDropdown() async {
    if (_isFunnelExpanded) {
      setState(() {
        _isFunnelExpanded = false;
        _funnelSearchController.clear();
      });
      return;
    }

    setState(() {
      _isFunnelExpanded = true;
      if (_cachedFunnelItems.isEmpty) {
        _isLoadingFunnels = true;
      }
    });

    final chatProvider = Provider.of<ChatProvider>(context, listen: false);
    final funnelData = await chatProvider.getFunnels(
      forceRefresh: _cachedFunnelItems.isEmpty,
    );
    if (!mounted) return;
    if (funnelData != null) {
      final updatedList = funnelData
          .map((f) {
            final name =
                f['Name']?.toString() ??
                f['Nm']?.toString() ??
                f['name']?.toString() ??
                '';
            final id = f['Id']?.toString() ?? f['id']?.toString() ?? '';
            return {'name': name, 'id': id};
          })
          .where((f) => f['name']!.isNotEmpty)
          .toList();

      for (final existing in _cachedFunnelItems) {
        if (!updatedList.any(
          (u) => u['id'] == existing['id'] || u['name'] == existing['name'],
        )) {
          updatedList.add(existing);
        }
      }

      if (_currentFunnel.isNotEmpty &&
          !updatedList.any((u) => u['name'] == _currentFunnel)) {
        updatedList.insert(0, {'name': _currentFunnel, 'id': ''});
      }

      setState(() {
        _cachedFunnelItems = updatedList;
        _isLoadingFunnels = false;
      });
    } else {
      if (mounted) {
        setState(() {
          _isLoadingFunnels = false;
        });
      }
    }
  }

  Future<void> _selectFunnel(String id, String name) async {
    setState(() {
      _currentFunnel = name;
      _isFunnelExpanded = false;
      _funnelSearchController.clear();
    });

    final provider = Provider.of<ChatProvider>(context, listen: false);
    provider.registerNewFunnel(id: id, name: name);
    await provider.updateContactFunnel(widget.chat.id, id, funnelName: name);
    provider.getFunnels(forceRefresh: true);
  }

  Future<void> _clearFunnel() async {
    setState(() {
      _currentFunnel = '';
      _isFunnelExpanded = false;
      _funnelSearchController.clear();
    });

    final provider = Provider.of<ChatProvider>(context, listen: false);
    await provider.updateContactFunnel(widget.chat.id, "", funnelName: "");
  }

  void _showFunnelOverlay() {
    _toggleFunnelDropdown();
  }

  void _showFunnelList() {
    _toggleFunnelDropdown();
  }

  void _showRemoveFunnelConfirmation() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: isDark ? const Color(0xFF1F2C34) : Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        contentPadding: const EdgeInsets.all(24),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.blue.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(
                    Icons.filter_alt_off,
                    color: Colors.blue,
                    size: 24,
                  ),
                ),
                const SizedBox(width: 16),
                Text(
                  'Remove Funnel',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: isDark ? Colors.white : Colors.black87,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            Text(
              'Are you sure you want to remove the funnel from this contact?',
              style: TextStyle(
                fontSize: 14,
                color: isDark ? Colors.white70 : Colors.black87,
              ),
            ),
            const SizedBox(height: 24),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text(
                    'Cancel',
                    style: TextStyle(
                      color: Colors.grey.shade500,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.blue,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 12,
                    ),
                  ),
                  onPressed: () async {
                    Navigator.pop(context);
                    if (mounted && _isFunnelExpanded) {
                      setState(() => _isFunnelExpanded = false);
                    }

                    // Call API to remove funnel
                    final chatProvider = Provider.of<ChatProvider>(
                      context,
                      listen: false,
                    );
                    final success = await chatProvider.updateContactFunnel(
                      widget.chat.id,
                      "",
                    );
                    if (success && mounted) {
                      setState(() => _currentFunnel = '');
                    }
                  },
                  child: const Text(
                    'Remove',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  List<String> _convertNamesToIds(List<String> tagNames) {
    return tagNames.map((name) {
      final found = _availableTagsFromServer.firstWhere(
        (t) => (t['Name']?.toString() ?? t['Nm']?.toString() ?? '') == name,
        orElse: () => <String, dynamic>{},
      );
      if (found.isNotEmpty) {
        return found['Id']?.toString() ?? name;
      }
      return name;
    }).toList();
  }

  void _showRemoveTagConfirmation(String tag) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: isDark ? const Color(0xFF1F2C34) : Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        contentPadding: const EdgeInsets.all(24),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.blue.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(
                    Icons.label_off,
                    color: Colors.blue,
                    size: 24,
                  ),
                ),
                const SizedBox(width: 16),
                Text(
                  'Remove Tag',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: isDark ? Colors.white : Colors.black87,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            Text(
              'Are you sure you want to remove the tag "$tag"?',
              style: TextStyle(
                fontSize: 14,
                color: isDark ? Colors.white70 : Colors.black87,
              ),
            ),
            const SizedBox(height: 24),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text(
                    'Cancel',
                    style: TextStyle(
                      color: Colors.grey.shade500,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.blue,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 12,
                    ),
                  ),
                  onPressed: () {
                    Navigator.pop(context);

                    final newTagsList = List<String>.from(_currentTags)
                      ..remove(tag);
                    setState(() => _currentTags = newTagsList);

                    final tagIdsList = _convertNamesToIds(newTagsList);
                    final chatProvider = Provider.of<ChatProvider>(
                      context,
                      listen: false,
                    );
                    chatProvider.updateLocalContactTags(
                      widget.chat.id,
                      tagIdsList,
                      newTagsList,
                    );
                    chatProvider.updateContactTags(
                      widget.chat.id,
                      tagIdsList,
                      tagNames: newTagsList,
                    );
                  },
                  child: const Text(
                    'Remove',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  void _showAddTagDialog() {
    final TextEditingController tagController = TextEditingController();
    final isDark = Theme.of(context).brightness == Brightness.dark;

    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          backgroundColor: isDark ? const Color(0xFF1F2C34) : Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          titlePadding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
          contentPadding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
          actionsPadding: const EdgeInsets.fromLTRB(24, 20, 24, 20),
          title: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Add Tag',
                style: TextStyle(
                  color: Colors.blue,
                  fontWeight: FontWeight.w600,
                  fontSize: 18,
                ),
              ),
              InkWell(
                onTap: () => Navigator.pop(context),
                child: const Icon(Icons.close, color: Colors.blue, size: 24),
              ),
            ],
          ),
          content: TextField(
            controller: tagController,
            style: TextStyle(color: isDark ? Colors.white : Colors.black87),
            decoration: InputDecoration(
              hintText: 'Enter tag name...',
              hintStyle: TextStyle(
                color: isDark ? Colors.grey.shade500 : Colors.grey.shade400,
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: Colors.blue.shade400, width: 1.5),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: Colors.blue.shade600, width: 2),
              ),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 14,
              ),
            ),
            autofocus: true,
          ),
          actions: [
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      side: const BorderSide(color: Colors.blue),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(24),
                      ),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                    onPressed: () => Navigator.pop(context),
                    child: const Text(
                      'Cancel',
                      style: TextStyle(
                        color: Colors.blue,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.blue,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(24),
                      ),
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                    onPressed: () {
                      final newTag = tagController.text.trim();
                      if (newTag.isNotEmpty && !_currentTags.contains(newTag)) {
                        final newTagsList = List<String>.from(_currentTags)
                          ..add(newTag);
                        // 1. Update UI lokal seketika (realtime)
                        setState(() {
                          _currentTags = newTagsList;
                          if (!_availableTagsFromServer.any(
                            (t) => (t['Name'] ?? t['Nm']) == newTag,
                          )) {
                            _availableTagsFromServer.add({
                              'Id': newTag,
                              'Name': newTag,
                              'Nm': newTag,
                            });
                          }
                        });
                        Navigator.pop(context);

                        // 2. Update Provider & SharedPreferences seketika
                        final tagIdsList = _convertNamesToIds(newTagsList);
                        final chatProvider = Provider.of<ChatProvider>(
                          context,
                          listen: false,
                        );
                        chatProvider.updateLocalContactTags(
                          widget.chat.id,
                          tagIdsList,
                          newTagsList,
                        );

                        // 3. Sinkronkan ke server secara background
                        chatProvider.updateContactTags(
                          widget.chat.id,
                          tagIdsList,
                          tagNames: newTagsList,
                        );
                      } else {
                        Navigator.pop(context);
                      }
                    },
                    child: const Text(
                      'Add',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }

  void _showMessageTagsDialog() async {
    await showDialog(
      context: context,
      builder: (context) => TagSelectionDialog(
        roomId: widget.chat.id,
        initialSelectedTags: _currentTags,
        availableTags: _availableTagsFromServer,
        onSave: (List<String> updatedTags) {
          if (mounted) {
            setState(() {
              _currentTags = updatedTags;
              for (final ut in updatedTags) {
                if (!_availableTagsFromServer.any(
                  (t) => (t['Name'] ?? t['Nm']) == ut,
                )) {
                  _availableTagsFromServer.add({
                    'Id': ut,
                    'Name': ut,
                    'Nm': ut,
                  });
                }
              }
            });
            final tagIdsList = _convertNamesToIds(updatedTags);
            final cp = Provider.of<ChatProvider>(context, listen: false);
            cp.updateLocalContactTags(widget.chat.id, tagIdsList, updatedTags);
            cp.updateContactTags(
              widget.chat.id,
              tagIdsList,
              tagNames: updatedTags,
            );
          }
        },
      ),
    );
  }

  void _showAddNoteDialog() {
    final TextEditingController noteController = TextEditingController();
    final isDark = Theme.of(context).brightness == Brightness.dark;

    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          backgroundColor: isDark ? const Color(0xFF1F2C34) : Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          titlePadding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
          contentPadding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
          actionsPadding: const EdgeInsets.fromLTRB(24, 20, 24, 20),
          title: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Add Note',
                style: TextStyle(
                  color: Colors.blue,
                  fontWeight: FontWeight.w600,
                  fontSize: 18,
                ),
              ),
              InkWell(
                onTap: () => Navigator.pop(context),
                child: const Icon(Icons.close, color: Colors.blue, size: 24),
              ),
            ],
          ),
          content: TextField(
            controller: noteController,
            style: TextStyle(color: isDark ? Colors.white : Colors.black87),
            maxLines: 5,
            decoration: InputDecoration(
              hintText: 'Enter your note...',
              hintStyle: TextStyle(
                color: isDark ? Colors.grey.shade500 : Colors.grey.shade400,
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: Colors.blue.shade400, width: 1.5),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: Colors.blue.shade600, width: 2),
              ),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 14,
              ),
            ),
            autofocus: true,
          ),
          actions: [
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      side: const BorderSide(color: Colors.blue),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(24),
                      ),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                    onPressed: () => Navigator.pop(context),
                    child: const Text(
                      'Cancel',
                      style: TextStyle(
                        color: Colors.blue,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.blue,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(24),
                      ),
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                    onPressed: () {
                      final newNotes = noteController.text.trim();
                      if (newNotes.isNotEmpty) {
                        final newNoteItem = {
                          'Id': '',
                          'Cnt': newNotes,
                          'Content': newNotes,
                          'InsertDate': DateTime.now().toIso8601String(),
                        };
                        final updatedList = List<Map<String, dynamic>>.from(
                          _currentNotesList,
                        )..add(newNoteItem);
                        setState(() {
                          _currentNotesList = updatedList;
                          _currentNotes = newNotes;
                        });
                        Navigator.pop(context);

                        final cp = Provider.of<ChatProvider>(
                          context,
                          listen: false,
                        );
                        cp.updateLocalContactNotesList(
                          widget.chat.id,
                          updatedList,
                        );

                        // Kirim ke backend di background
                        ChatService()
                            .createChatnote(widget.chat.id, newNotes)
                            .then((res) {
                              if (!res.isError &&
                                  res.data != null &&
                                  res.data!['EntityId'] != null) {
                                newNoteItem['Id'] = res.data!['EntityId']
                                    .toString();
                                cp.updateLocalContactNotesList(
                                  widget.chat.id,
                                  updatedList,
                                );
                              }
                            });
                      } else {
                        Navigator.pop(context);
                      }
                    },
                    child: const Text(
                      'Save',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }

  void _showEditNoteDialog([int? index]) {
    final idx = index ?? (_currentNotesList.isNotEmpty ? 0 : -1);
    if (idx < 0 || idx >= _currentNotesList.length) {
      _showAddNoteDialog();
      return;
    }
    final note = _currentNotesList[idx];
    final currentText =
        note['Cnt']?.toString() ?? note['Content']?.toString() ?? '';
    final noteId = note['Id']?.toString() ?? '';

    final TextEditingController noteController = TextEditingController(
      text: currentText,
    );
    final isDark = Theme.of(context).brightness == Brightness.dark;

    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          backgroundColor: isDark ? const Color(0xFF1F2C34) : Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          titlePadding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
          contentPadding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
          actionsPadding: const EdgeInsets.fromLTRB(24, 20, 24, 20),
          title: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Edit Note',
                style: TextStyle(
                  color: Colors.blue,
                  fontWeight: FontWeight.w600,
                  fontSize: 18,
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  InkWell(
                    onTap: () {
                      Navigator.pop(context);
                      _showDeleteNoteConfirmation(idx);
                    },
                    child: const Icon(
                      Icons.delete_outline,
                      color: Colors.red,
                      size: 24,
                    ),
                  ),
                  const SizedBox(width: 12),
                  InkWell(
                    onTap: () => Navigator.pop(context),
                    child: const Icon(
                      Icons.close,
                      color: Colors.blue,
                      size: 24,
                    ),
                  ),
                ],
              ),
            ],
          ),
          content: TextField(
            controller: noteController,
            style: TextStyle(color: isDark ? Colors.white : Colors.black87),
            maxLines: 5,
            decoration: InputDecoration(
              hintText: 'Enter your note...',
              hintStyle: TextStyle(
                color: isDark ? Colors.grey.shade500 : Colors.grey.shade400,
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: Colors.blue.shade400, width: 1.5),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: Colors.blue.shade600, width: 2),
              ),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 14,
              ),
            ),
            autofocus: true,
          ),
          actions: [
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      side: const BorderSide(color: Colors.blue),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(24),
                      ),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                    onPressed: () => Navigator.pop(context),
                    child: const Text(
                      'Cancel',
                      style: TextStyle(
                        color: Colors.blue,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.blue,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(24),
                      ),
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                    onPressed: () {
                      final updatedNotes = noteController.text.trim();
                      if (updatedNotes.isNotEmpty) {
                        final updatedList = List<Map<String, dynamic>>.from(
                          _currentNotesList,
                        );
                        updatedList[idx] = {
                          ...note,
                          'Cnt': updatedNotes,
                          'Content': updatedNotes,
                        };
                        setState(() {
                          _currentNotesList = updatedList;
                          _currentNotes =
                              updatedList.last['Cnt']?.toString() ??
                              updatedList.last['Content']?.toString() ??
                              '';
                        });
                        Navigator.pop(context);

                        final cp = Provider.of<ChatProvider>(
                          context,
                          listen: false,
                        );
                        cp.updateLocalContactNotesList(
                          widget.chat.id,
                          updatedList,
                        );

                        // Kirim update ke server di background
                        ChatService().updateChatnote(
                          noteId,
                          widget.chat.id,
                          updatedNotes,
                        );
                      } else {
                        Navigator.pop(context);
                      }
                    },
                    child: const Text(
                      'Save',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }

  void _showDeleteNoteConfirmation([int? index]) {
    final idx = index ?? (_currentNotesList.isNotEmpty ? 0 : -1);
    if (idx < 0 || idx >= _currentNotesList.length) return;
    final note = _currentNotesList[idx];
    final noteId = note['Id']?.toString() ?? '';
    final isDark = Theme.of(context).brightness == Brightness.dark;

    showDialog(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: isDark ? const Color(0xFF1F2C34) : Colors.white,
        title: Text(
          'Delete Note',
          style: TextStyle(
            color: isDark ? Colors.white : Colors.black,
            fontWeight: FontWeight.bold,
          ),
        ),
        content: Text(
          'Are you sure you want to delete this note?',
          style: TextStyle(color: isDark ? Colors.white70 : Colors.black87),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx),
            child: Text(
              'Cancel',
              style: TextStyle(
                color: isDark
                    ? const Color(0xFF60A5FA)
                    : const Color(0xFF3B82F6),
              ),
            ),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red,
              foregroundColor: Colors.white,
            ),
            onPressed: () {
              Navigator.pop(dialogCtx);
              final updatedList = List<Map<String, dynamic>>.from(
                _currentNotesList,
              )..removeAt(idx);
              setState(() {
                _currentNotesList = updatedList;
                _currentNotes = updatedList.isNotEmpty
                    ? (updatedList.last['Cnt']?.toString() ??
                          updatedList.last['Content']?.toString() ??
                          '')
                    : '';
              });

              final cp = Provider.of<ChatProvider>(context, listen: false);
              cp.updateLocalContactNotesList(widget.chat.id, updatedList);

              // Background delete di server
              ChatService().deleteChatnote(noteId, widget.chat.id);

              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Note deleted successfully')),
              );
            },
            child: const Text('Delete'),
          ),
        ],
      ),
    );
  }

  void _showCampaignDialog() {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    // API data
    List<CampaignItem> campaigns = [];
    bool isLoadingData = true;
    String? loadError;

    String selectedCampaignName = _currentCampaign;
    int? selectedCampaignId;

    final chatProvider = Provider.of<ChatProvider>(context, listen: false);

    showDialog(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (dialogContext, setDialogState) {
            // Fetch campaigns
            if (isLoadingData && campaigns.isEmpty && loadError == null) {
              Future.microtask(() async {
                try {
                  final resp = await chatProvider.getCampaignsResponse(
                    forceRefresh: true,
                  );
                  setDialogState(() {
                    isLoadingData = false;
                    if (!resp.isError && resp.data != null) {
                      final seenIds = <String>{};
                      campaigns = resp.data!
                          .map((e) => CampaignItem.fromJson(e))
                          .where(
                            (c) =>
                                c.id.isNotEmpty &&
                                c.name.isNotEmpty &&
                                seenIds.add(c.id),
                          )
                          .toList();
                      // find matching ID if we already have a name
                      if (selectedCampaignName.isNotEmpty) {
                        try {
                          final match = campaigns.firstWhere(
                            (c) =>
                                c.name.toLowerCase() ==
                                selectedCampaignName.toLowerCase(),
                          );
                          selectedCampaignId = int.tryParse(match.id);
                        } catch (_) {}
                      }
                    } else if (resp.isError) {
                      loadError = resp.error ?? 'Failed to load campaigns';
                    }
                  });
                } catch (e) {
                  setDialogState(() {
                    isLoadingData = false;
                    loadError = e.toString();
                  });
                }
              });
            }

            return AlertDialog(
              backgroundColor: isDark ? const Color(0xFF1F2C34) : Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              titlePadding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
              contentPadding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
              actionsPadding: const EdgeInsets.fromLTRB(24, 20, 24, 20),
              title: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: Colors.blue.withOpacity(0.1),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(
                          Icons.campaign,
                          color: Colors.blue.shade600,
                          size: 24,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Text(
                        'Select Campaign',
                        style: TextStyle(
                          color: Colors.blue.shade600,
                          fontWeight: FontWeight.w600,
                          fontSize: 18,
                        ),
                      ),
                    ],
                  ),
                  InkWell(
                    onTap: () => Navigator.pop(context),
                    child: Icon(
                      Icons.close,
                      color: Colors.blue.shade600,
                      size: 24,
                    ),
                  ),
                ],
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Campaign',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                      color: isDark ? Colors.white : Colors.black87,
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (isLoadingData)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(vertical: 50),
                      child: const Center(child: CircularProgressIndicator()),
                    )
                  else if (loadError != null)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        'Error: $loadError',
                        style: const TextStyle(color: Colors.red),
                      ),
                    )
                  else if (campaigns.isEmpty)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(vertical: 50),
                      decoration: BoxDecoration(
                        border: Border.all(color: Colors.grey.shade300),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Column(
                        children: [
                          Icon(
                            Icons.inbox,
                            size: 48,
                            color: Colors.grey.shade400,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            'No campaigns available',
                            style: TextStyle(
                              fontSize: 14,
                              color: Colors.grey.shade500,
                            ),
                          ),
                        ],
                      ),
                    )
                  else
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      decoration: BoxDecoration(
                        border: Border.all(color: Colors.grey.shade300),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<int>(
                          isExpanded: true,
                          hint: Text(
                            '--select campaign--',
                            style: TextStyle(color: Colors.grey.shade500),
                          ),
                          icon: Icon(
                            Icons.keyboard_arrow_down,
                            color: Colors.grey.shade600,
                          ),
                          value: selectedCampaignId,
                          dropdownColor: isDark
                              ? const Color(0xFF1F2C34)
                              : Colors.white,
                          items: campaigns.map((c) {
                            return DropdownMenuItem<int>(
                              value: int.tryParse(c.id),
                              child: Text(
                                c.name,
                                style: TextStyle(
                                  color: isDark ? Colors.white : Colors.black87,
                                ),
                              ),
                            );
                          }).toList(),
                          onChanged: (newValue) {
                            setDialogState(() {
                              selectedCampaignId = newValue;
                              try {
                                final c = campaigns.firstWhere(
                                  (c) => c.id == newValue.toString(),
                                );
                                selectedCampaignName = c.name;
                              } catch (_) {}
                            });
                          },
                        ),
                      ),
                    ),
                ],
              ),
              actions: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: Text(
                        'Cancel',
                        style: TextStyle(
                          color: Colors.blue.shade600,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor:
                            (selectedCampaignId != null && !isLoadingData)
                            ? Colors.blue
                            : Colors.grey.shade300,
                        foregroundColor:
                            (selectedCampaignId != null && !isLoadingData)
                            ? Colors.white
                            : Colors.grey.shade500,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 24,
                          vertical: 12,
                        ),
                      ),
                      onPressed: (selectedCampaignId == null || isLoadingData)
                          ? null
                          : () async {
                              final success = await chatProvider.updateCampaign(
                                widget.chat.id,
                                selectedCampaignId,
                                campaignName: selectedCampaignName,
                              );
                              if (success) {
                                if (mounted) {
                                  setState(() {
                                    _currentCampaign = selectedCampaignName;
                                  });
                                }
                              } else {
                                if (mounted)
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text(
                                        'Failed to update campaign',
                                      ),
                                    ),
                                  );
                              }
                              if (mounted) Navigator.pop(context);
                            },
                      child: const Text(
                        'Save',
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 15,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            );
          },
        );
      },
    );
  }

  String _extractItemName(Map<String, dynamic> item) {
    for (final key in const ['Name', 'Nm', 'Title', 'DisplayName']) {
      final val = item[key]?.toString().trim();
      if (val != null && val.isNotEmpty && val != 'null') return val;
    }
    return '';
  }

  String _extractPipelineId(Map<String, dynamic> item) {
    for (final key in const [
      'DealpipelinesId',
      'DealPipelinesId',
      'DealpipelineId',
      'DealPipelineId',
      'PipelineId',
      'PiplineId',
      'PipelinesId',
      'PiplinesId',
      'project_id',
      'ProjectId',
      'IdPipeline',
    ]) {
      final val = item[key]?.toString().trim();
      if (val != null && val.isNotEmpty && val != '0' && val != 'null') {
        return val;
      }
    }
    return '';
  }

  String _extractStageId(Map<String, dynamic> item) {
    for (final key in const [
      'piplinetypes',
      'Piplinetypes',
      'piplinetypes_id',
      'DealpipelinetypesId',
      'DealPipelineTypesId',
      'DealpipelinetypeId',
      'DealPipelineTypeId',
      'PipelinetypeId',
      'PipelineTypeId',
      'PiplinetypeId',
      'PiplineTypeId',
      'StageId',
      'stage_id',
    ]) {
      final val = item[key]?.toString().trim();
      if (val != null && val.isNotEmpty && val != '0' && val != 'null') {
        return val;
      }
    }
    return '';
  }

  List<Map<String, dynamic>> _mergeById(
    List<Map<String, dynamic>> primary,
    List<Map<String, dynamic>> secondary,
  ) {
    final seen = <String>{};
    final result = <Map<String, dynamic>>[];
    for (final list in [primary, secondary]) {
      for (final item in list) {
        final id = item['Id']?.toString().trim() ?? '';
        if (id.isNotEmpty && seen.add(id)) {
          result.add(item);
        }
      }
    }
    return result;
  }

  void _showDealDialog() async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final chatProvider = Provider.of<ChatProvider>(context, listen: false);

    bool isLoading = true;
    bool isLoadingKanban = false;
    bool hasInitialized = false;
    String? loadError;

    List<Map<String, dynamic>> pipelines = [];
    List<Map<String, dynamic>> stages = [];
    List<Map<String, dynamic>> deals = [];
    List<Map<String, dynamic>> kanbanStages = [];
    List<Map<String, dynamic>> kanbanDeals = [];

    String? selectedPipelineId =
        _currentPipelineId.isNotEmpty ? _currentPipelineId : null;
    String? selectedStageId =
        _currentStageId.isNotEmpty ? _currentStageId : null;
    String? selectedDealId = _currentDealId.isNotEmpty ? _currentDealId : null;

    Future<void> loadKanbanForPipeline(
      String pipelineId,
      StateSetter setDialogState,
    ) async {
      setDialogState(() {
        isLoadingKanban = true;
      });
      try {
        final kanbanResp = await chatProvider.getKanbanData(pipelineId, '');
        if (!mounted) return;
        setDialogState(() {
          isLoadingKanban = false;
          if (!kanbanResp.isError && kanbanResp.data != null) {
            final data = kanbanResp.data!;
            final headers = (data['ArrHeader'] as List?) ?? const [];
            final items = (data['ArrItem'] as List?) ?? const [];
            kanbanStages = headers
                .whereType<Map>()
                .map((e) => Map<String, dynamic>.from(e))
                .toList();
            kanbanDeals = items
                .whereType<Map>()
                .map((e) => Map<String, dynamic>.from(e))
                .toList();
          } else {
            kanbanStages = [];
            kanbanDeals = [];
          }
        });
      } catch (_) {
        if (!mounted) return;
        setDialogState(() {
          isLoadingKanban = false;
          kanbanStages = [];
          kanbanDeals = [];
        });
      }
    }

    showDialog(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            if (!hasInitialized) {
              hasInitialized = true;
              Future.microtask(() async {
                try {
                  final results = await Future.wait([
                    chatProvider.getPipelinesResponse(forceRefresh: true),
                    chatProvider.getStagesResponse(forceRefresh: true),
                    chatProvider.getDealsResponse(forceRefresh: true),
                  ]);
                  final pipeResp = results[0];
                  final stageResp = results[1];
                  final dealResp = results[2];

                  if (!mounted) return;
                  setDialogState(() {
                    isLoading = false;
                    if (!pipeResp.isError && pipeResp.data != null) {
                      pipelines = pipeResp.data!;
                    } else {
                      loadError = 'Failed to load pipelines: ${pipeResp.error}';
                    }
                    if (!stageResp.isError && stageResp.data != null) {
                      stages = stageResp.data!;
                    }
                    if (!dealResp.isError && dealResp.data != null) {
                      deals = dealResp.data!;
                    }

                    // Match current pipeline/stage/deal by name if IDs were not available
                    if (selectedPipelineId == null &&
                        _currentPipeline.isNotEmpty) {
                      final matchedPipe = pipelines.firstWhere(
                        (p) =>
                            _extractItemName(p).toLowerCase() ==
                            _currentPipeline.toLowerCase(),
                        orElse: () => {},
                      );
                      final id = matchedPipe['Id']?.toString().trim();
                      if (id != null && id.isNotEmpty) selectedPipelineId = id;
                    }
                    if (selectedStageId == null && _currentStage.isNotEmpty) {
                      final matchedStage = stages.firstWhere(
                        (s) =>
                            _extractItemName(s).toLowerCase() ==
                            _currentStage.toLowerCase(),
                        orElse: () => {},
                      );
                      final id = matchedStage['Id']?.toString().trim();
                      if (id != null && id.isNotEmpty) selectedStageId = id;
                    }
                    if (selectedDealId == null && _currentDeal.isNotEmpty) {
                      final matchedDeal = deals.firstWhere(
                        (d) =>
                            _extractItemName(d).toLowerCase() ==
                            _currentDeal.toLowerCase(),
                        orElse: () => {},
                      );
                      final id = matchedDeal['Id']?.toString().trim();
                      if (id != null && id.isNotEmpty) selectedDealId = id;
                    }
                  });

                  if (selectedPipelineId != null) {
                    await loadKanbanForPipeline(
                      selectedPipelineId!,
                      setDialogState,
                    );
                  }
                } catch (e) {
                  if (!mounted) return;
                  setDialogState(() {
                    isLoading = false;
                    loadError = e.toString();
                  });
                }
              });
            }

            // Compute active stages & deals for current selection
            final List<Map<String, dynamic>> activeStages = () {
              if (selectedPipelineId == null) return stages;
              if (kanbanStages.isNotEmpty) return kanbanStages;
              final hasAnyPipelineFk = stages.any(
                (s) => _extractPipelineId(s).isNotEmpty,
              );
              if (!hasAnyPipelineFk) return stages;
              return stages
                  .where((s) => _extractPipelineId(s) == selectedPipelineId)
                  .toList();
            }();

            final List<Map<String, dynamic>> allKnownStages = _mergeById(
              kanbanStages,
              stages,
            );

            final List<Map<String, dynamic>> activeDeals = () {
              List<Map<String, dynamic>> baseDeals;
              if (selectedPipelineId == null) {
                baseDeals = deals;
              } else if (kanbanDeals.isNotEmpty) {
                baseDeals = kanbanDeals;
              } else {
                final hasAnyPipelineFk = deals.any(
                  (d) => _extractPipelineId(d).isNotEmpty,
                );
                baseDeals = hasAnyPipelineFk
                    ? deals
                        .where(
                          (d) => _extractPipelineId(d) == selectedPipelineId,
                        )
                        .toList()
                    : deals;
              }

              if (selectedStageId != null) {
                return baseDeals
                    .where((d) => _extractStageId(d) == selectedStageId)
                    .toList();
              }
              return baseDeals;
            }();

            final List<Map<String, dynamic>> allKnownDeals = _mergeById(
              kanbanDeals,
              deals,
            );

            return AlertDialog(
              backgroundColor: isDark ? const Color(0xFF0B141A) : Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              titlePadding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
              title: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: Colors.blue.withOpacity(0.1),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(
                          Icons.handshake,
                          color: Colors.blue.shade600,
                          size: 24,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Text(
                        'Select Deal',
                        style: TextStyle(
                          color: Colors.blue.shade600,
                          fontWeight: FontWeight.w600,
                          fontSize: 18,
                        ),
                      ),
                    ],
                  ),
                  InkWell(
                    onTap: () => Navigator.pop(context),
                    child: Icon(
                      Icons.close,
                      color: Colors.blue.shade600,
                      size: 24,
                    ),
                  ),
                ],
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (isLoading)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 24),
                        child: Center(child: CircularProgressIndicator()),
                      )
                    else if (loadError != null)
                      Text(
                        loadError!,
                        style: const TextStyle(color: Colors.red),
                      )
                    else ...[
                      Text(
                        'Pipeline',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                          color: isDark ? Colors.white : Colors.black87,
                        ),
                      ),
                      const SizedBox(height: 8),
                      SearchableDropdown<String>(
                        hint: '--select pipeline--',
                        value: selectedPipelineId,
                        options: pipelines
                            .map((p) => p['Id']?.toString() ?? '')
                            .where((id) => id.isNotEmpty)
                            .toList(),
                        itemAsString: (id) {
                          final p = pipelines.firstWhere(
                            (p) => p['Id']?.toString() == id,
                            orElse: () => {},
                          );
                          return _extractItemName(p);
                        },
                        onChanged: (newValue) {
                          setDialogState(() {
                            selectedPipelineId = newValue;
                            selectedStageId = null;
                            selectedDealId = null;
                            kanbanStages = [];
                            kanbanDeals = [];
                          });
                          if (newValue != null && newValue.isNotEmpty) {
                            loadKanbanForPipeline(newValue, setDialogState);
                          }
                        },
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          Text(
                            'Stage',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.bold,
                              color: isDark ? Colors.white : Colors.black87,
                            ),
                          ),
                          if (isLoadingKanban) ...[
                            const SizedBox(width: 8),
                            const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 8),
                      SearchableDropdown<String>(
                        hint: isLoadingKanban
                            ? 'Loading stages...'
                            : '--select stage--',
                        enabled: !isLoadingKanban,
                        value: selectedStageId,
                        options: activeStages
                            .map((s) => s['Id']?.toString() ?? '')
                            .where((id) => id.isNotEmpty)
                            .toList(),
                        itemAsString: (id) {
                          final s = allKnownStages.firstWhere(
                            (s) => s['Id']?.toString() == id,
                            orElse: () => {},
                          );
                          return _extractItemName(s);
                        },
                        onChanged: (newValue) {
                          setDialogState(() {
                            selectedStageId = newValue;
                            selectedDealId = null;
                            if (newValue != null &&
                                selectedPipelineId == null) {
                              final stageObj = allKnownStages.firstWhere(
                                (s) => s['Id']?.toString() == newValue,
                                orElse: () => {},
                              );
                              final inferredPipeId =
                                  _extractPipelineId(stageObj);
                              if (inferredPipeId.isNotEmpty) {
                                selectedPipelineId = inferredPipeId;
                              }
                            }
                          });
                        },
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          Text(
                            'Deal',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.bold,
                              color: isDark ? Colors.white : Colors.black87,
                            ),
                          ),
                          if (isLoadingKanban) ...[
                            const SizedBox(width: 8),
                            const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 8),
                      SearchableDropdown<String>(
                        hint: isLoadingKanban
                            ? 'Loading deals...'
                            : '--select deal--',
                        enabled: !isLoadingKanban,
                        value: selectedDealId,
                        options: activeDeals
                            .map((d) => d['Id']?.toString() ?? '')
                            .where((id) => id.isNotEmpty)
                            .toList(),
                        itemAsString: (id) {
                          final item = allKnownDeals.firstWhere(
                            (d) => d['Id']?.toString() == id,
                            orElse: () => {},
                          );
                          return _extractItemName(item);
                        },
                        onChanged: (newValue) {
                          setDialogState(() {
                            selectedDealId = newValue;
                            if (newValue != null) {
                              final dealObj = allKnownDeals.firstWhere(
                                (d) => d['Id']?.toString() == newValue,
                                orElse: () => {},
                              );
                              if (selectedPipelineId == null) {
                                final inferredPipeId =
                                    _extractPipelineId(dealObj);
                                if (inferredPipeId.isNotEmpty) {
                                  selectedPipelineId = inferredPipeId;
                                }
                              }
                              if (selectedStageId == null) {
                                final inferredStageId =
                                    _extractStageId(dealObj);
                                if (inferredStageId.isNotEmpty) {
                                  selectedStageId = inferredStageId;
                                }
                              }
                            }
                          });
                        },
                      ),
                    ],
                  ],
                ),
              ),
              actions: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: Text(
                        'Cancel',
                        style: TextStyle(
                          color: Colors.blue.shade600,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: (!isLoading && !isLoadingKanban)
                            ? Colors.blue
                            : Colors.grey.shade300,
                        foregroundColor: (!isLoading && !isLoadingKanban)
                            ? Colors.white
                            : Colors.grey.shade500,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 24,
                          vertical: 12,
                        ),
                      ),
                      onPressed: (isLoading || isLoadingKanban)
                          ? null
                          : () async {
                              setDialogState(() => isLoading = true);
                              String resolvedDealName = '';
                              if (selectedDealId != null) {
                                final d = allKnownDeals.firstWhere(
                                  (e) => e['Id']?.toString() == selectedDealId,
                                  orElse: () => {},
                                );
                                resolvedDealName = _extractItemName(d);
                              }
                              final success = await chatProvider
                                  .updateContactDeal(
                                    widget.chat.id,
                                    selectedPipelineId ?? '',
                                    selectedStageId ?? '',
                                    selectedDealId ?? '',
                                    dealName: resolvedDealName,
                                  );
                              if (success) {
                                if (mounted) {
                                  setState(() {
                                    _currentPipelineId =
                                        selectedPipelineId ?? '';
                                    _currentStageId = selectedStageId ?? '';
                                    _currentDealId = selectedDealId ?? '';

                                    if (selectedPipelineId != null) {
                                      final p = pipelines.firstWhere(
                                        (e) =>
                                            e['Id']?.toString() ==
                                            selectedPipelineId,
                                        orElse: () => {},
                                      );
                                      final name = _extractItemName(p);
                                      _currentPipeline = name.isNotEmpty
                                          ? name
                                          : selectedPipelineId!;
                                    } else {
                                      _currentPipeline = '';
                                    }

                                    if (selectedStageId != null) {
                                      final s = allKnownStages.firstWhere(
                                        (e) =>
                                            e['Id']?.toString() ==
                                            selectedStageId,
                                        orElse: () => {},
                                      );
                                      final name = _extractItemName(s);
                                      _currentStage = name.isNotEmpty
                                          ? name
                                          : selectedStageId!;
                                    } else {
                                      _currentStage = '';
                                    }

                                    if (selectedDealId != null) {
                                      _currentDeal = resolvedDealName.isNotEmpty
                                          ? resolvedDealName
                                          : selectedDealId!;
                                    } else {
                                      _currentDeal = '';
                                    }
                                  });
                                }

                                SharedPreferences.getInstance()
                                    .then((prefs) async {
                                      await prefs.remove(
                                        chatProvider.tenantScopedKey(
                                          'deal_pipeline_${widget.chat.id}',
                                        ),
                                      );
                                      await prefs.remove(
                                        chatProvider.tenantScopedKey(
                                          'deal_stage_${widget.chat.id}',
                                        ),
                                      );
                                      await prefs.remove(
                                        chatProvider.tenantScopedKey(
                                          'deal_deal_${widget.chat.id}',
                                        ),
                                      );
                                    })
                                    .catchError((_) {});

                                unawaited(_loadDetailRoom());
                              } else {
                                if (mounted)
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text('Failed to save deal'),
                                    ),
                                  );
                              }
                              if (mounted) {
                                setDialogState(() => isLoading = false);
                                Navigator.pop(context);
                              }
                            },
                      child: isLoading
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                color: Colors.white,
                                strokeWidth: 2,
                              ),
                            )
                          : const Text(
                              'Save',
                              style: TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 15,
                              ),
                            ),
                    ),
                  ],
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _showFormTemplateDialog() async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final chatProvider = Provider.of<ChatProvider>(context, listen: false);

    // Show loading
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(child: CircularProgressIndicator()),
    );

    // Fetch form templates and form results from server
    final templatesData = await chatProvider.getFormTemplates();
    final resultsData = await chatProvider.getFormResults();

    if (!mounted) return;
    Navigator.pop(context); // dismiss loading

    // Parse templates into {id, name} maps
    final templates = <Map<String, String>>[];
    if (templatesData != null) {
      for (final t in templatesData) {
        final name =
            t['Name']?.toString() ??
            t['Nm']?.toString() ??
            t['Title']?.toString() ??
            '';
        final id = t['Id']?.toString() ?? '';
        if (name.isNotEmpty && id.isNotEmpty) {
          templates.add({'name': name, 'id': id});
        }
      }
    }

    // Parse results into {id, name} maps
    final results = <Map<String, String>>[];
    if (resultsData != null) {
      for (final r in resultsData) {
        // Pada Form Result (dari backend), nama pengirim ada di field "SenderNm" atau bisa juga "Phone"
        String name = r['SenderNm']?.toString() ?? r['Phone']?.toString() ?? '';
        if (name.isEmpty) {
          name = 'Hasil Form #${r['Id']}'; // Fallback
        }

        final id = r['Id']?.toString() ?? '';

        // Kita juga bisa memfilter agar hanya menampilkan Form Result untuk Template yang dipilih
        // Namun karena ini list default, kita ambil semua yang valid dulu.
        if (id.isNotEmpty) {
          results.add({
            'name': name,
            'id': id,
            'formId':
                r['FormId']?.toString() ??
                '', // Simpan FormId untuk keperluan filter jika perlu
          });
        }
      }
    }

    if (templates.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Tidak ada form template tersedia dari server'),
          ),
        );
      }
      return;
    }

    String selectedTemplateId = '';
    String selectedTemplateName = _currentFormTemplate;
    if (_currentFormTemplate.isNotEmpty) {
      try {
        selectedTemplateId =
            templates.firstWhere(
              (t) => t['name'] == _currentFormTemplate,
            )['id'] ??
            '';
      } catch (e) {
        selectedTemplateId = '';
      }
    }

    String selectedResultId = '';
    String selectedResultName = _currentFormResult;
    if (_currentFormResult.isNotEmpty) {
      try {
        selectedResultId =
            results.firstWhere((r) => r['name'] == _currentFormResult)['id'] ??
            '';
      } catch (e) {
        selectedResultId = '';
      }
    }

    showDialog(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            final isSaveEnabled = selectedTemplateId.isNotEmpty;
            return AlertDialog(
              backgroundColor: isDark ? const Color(0xFF1F2C34) : Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              titlePadding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
              contentPadding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
              actionsPadding: const EdgeInsets.fromLTRB(24, 20, 24, 20),
              title: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: Colors.blue.withOpacity(0.1),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(
                          Icons.description,
                          color: Colors.blue.shade600,
                          size: 24,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Text(
                        'Form Template',
                        style: TextStyle(
                          color: Colors.blue.shade600,
                          fontWeight: FontWeight.w600,
                          fontSize: 18,
                        ),
                      ),
                    ],
                  ),
                  InkWell(
                    onTap: () => Navigator.pop(context),
                    child: Icon(
                      Icons.close,
                      color: Colors.blue.shade600,
                      size: 24,
                    ),
                  ),
                ],
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Form Template',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                        color: isDark ? Colors.white : Colors.black87,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      decoration: BoxDecoration(
                        border: Border.all(color: Colors.grey.shade300),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<String>(
                          isExpanded: true,
                          hint: Text(
                            '--select--',
                            style: TextStyle(color: Colors.grey.shade500),
                          ),
                          icon: Icon(
                            Icons.keyboard_arrow_down,
                            color: Colors.grey.shade600,
                          ),
                          value: selectedTemplateId.isEmpty
                              ? null
                              : selectedTemplateId,
                          dropdownColor: isDark
                              ? const Color(0xFF1F2C34)
                              : Colors.white,
                          items: templates.map((t) {
                            return DropdownMenuItem<String>(
                              value: t['id']!,
                              child: Text(
                                t['name']!,
                                style: TextStyle(
                                  color: isDark ? Colors.white : Colors.black87,
                                ),
                              ),
                            );
                          }).toList(),
                          onChanged: (newValue) {
                            setDialogState(() {
                              selectedTemplateId = newValue!;
                              selectedTemplateName =
                                  templates.firstWhere(
                                    (t) => t['id'] == newValue,
                                  )['name'] ??
                                  '';
                              selectedResultId = '';
                              selectedResultName = '';
                            });
                          },
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Form Result',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                        color: isDark ? Colors.white : Colors.black87,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      decoration: BoxDecoration(
                        border: Border.all(color: Colors.grey.shade300),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<String>(
                          isExpanded: true,
                          hint: Text(
                            selectedTemplateId.isEmpty
                                ? '--select template first--'
                                : '--select--',
                            style: TextStyle(color: Colors.grey.shade500),
                          ),
                          icon: Icon(
                            Icons.keyboard_arrow_down,
                            color: Colors.grey.shade600,
                          ),
                          value: selectedResultId.isEmpty
                              ? null
                              : selectedResultId,
                          dropdownColor: isDark
                              ? const Color(0xFF1F2C34)
                              : Colors.white,
                          items: selectedTemplateId.isEmpty
                              ? []
                              : () {
                                  final filteredResults = results
                                      .where(
                                        (r) =>
                                            r['formId'] == selectedTemplateId,
                                      )
                                      .toList();
                                  if (filteredResults.isEmpty) {
                                    return [
                                      DropdownMenuItem<String>(
                                        value: 'empty',
                                        child: Text(
                                          'Belum ada data (Kosong)',
                                          style: TextStyle(color: Colors.grey),
                                        ),
                                      ),
                                    ];
                                  }
                                  return filteredResults.map((r) {
                                    return DropdownMenuItem<String>(
                                      value: r['id']!,
                                      child: Text(
                                        r['name']!,
                                        style: TextStyle(
                                          color: isDark
                                              ? Colors.white
                                              : Colors.black87,
                                        ),
                                      ),
                                    );
                                  }).toList();
                                }(),
                          onChanged: (newValue) {
                            if (newValue == 'empty') return;
                            setDialogState(() {
                              selectedResultId = newValue!;
                              selectedResultName =
                                  results.firstWhere(
                                    (r) => r['id'] == newValue,
                                    orElse: () => {'name': ''},
                                  )['name'] ??
                                  '';
                            });
                          },
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: Text(
                        'Cancel',
                        style: TextStyle(
                          color: Colors.blue.shade600,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: isSaveEnabled
                            ? Colors.blue
                            : Colors.grey.shade300,
                        foregroundColor: isSaveEnabled
                            ? Colors.white
                            : Colors.grey.shade500,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 24,
                          vertical: 12,
                        ),
                      ),
                      onPressed: isSaveEnabled
                          ? () async {
                              final formTemplateId = int.tryParse(
                                selectedTemplateId,
                              );
                              final formResultId = selectedResultId.isNotEmpty
                                  ? int.tryParse(selectedResultId)
                                  : null;
                              final success = await chatProvider
                                  .updateFormTemplate(
                                    widget.chat.id,
                                    formTemplateId,
                                    formResultId: formResultId,
                                  );
                              if (success) {
                                setState(() {
                                  _currentFormTemplate = selectedTemplateName;
                                  _currentFormResult = selectedResultName;
                                });
                              } else {
                                if (mounted)
                                  ScaffoldMessenger.of(
                                    this.context,
                                  ).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        'Failed to save form template',
                                      ),
                                    ),
                                  );
                              }
                              if (mounted) Navigator.pop(context);
                            }
                          : null,
                      child: const Text(
                        'Save',
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 15,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final chat = widget.chat;
    final chatProvider = context.watch<ChatProvider>();
    final savedContactName = chatProvider.getSavedContactName(widget.chat);
    final contactName =
        (savedContactName != null && savedContactName.isNotEmpty)
        ? savedContactName
        : (_currentContactName.isNotEmpty
              ? _currentContactName
              : widget.chat.sender);

    return GestureDetector(
      onTap: () => FocusScope.of(context).unfocus(),
      behavior: HitTestBehavior.translucent,
      child: Scaffold(
        backgroundColor: isDark
            ? const Color(0xFF0B141A)
            : const Color(0xFFF5F5F5),
        appBar: AppBar(
          backgroundColor: isDark ? const Color(0xFF1F2C34) : Colors.white,
          foregroundColor: isDark ? Colors.white : Colors.black87,
          elevation: 0.5,
          title: const Text(
            'Contact Detail',
            style: TextStyle(fontWeight: FontWeight.w600, fontSize: 18),
          ),
        ),
        body: SingleChildScrollView(
          child: Column(
            children: [
              // ── Avatar + Name ──
              Container(
                color: isDark ? const Color(0xFF1F2C34) : Colors.white,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 16,
                ),
                child: Row(
                  children: [
                    Consumer<ChatProvider>(
                      builder: (context, cp, _) {
                        final av =
                            cp.getSavedAvatarUrl(widget.chat) ??
                            _currentAvatarUrl;
                        return GestureDetector(
                          onTap: () {
                            final formatted =
                                AuthenticatedAvatar.formatAvatarUrl(av);
                            if (formatted.isNotEmpty) {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => ImageViewerScreen(
                                    imageUrl: formatted,
                                    title: contactName,
                                    isProfilePhoto: true,
                                    chat: widget.chat,
                                  ),
                                ),
                              );
                            } else {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('Tidak ada foto profil'),
                                  duration: Duration(seconds: 1),
                                ),
                              );
                            }
                          },
                          child: AuthenticatedAvatar(
                            imageUrl: av,
                            size: 48,
                            isGroup: widget.chat.isGroupChat,
                          ),
                        );
                      },
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Text(
                        contactName,
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w600,
                          color: isDark ? Colors.white : Colors.black87,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 8),

              // ── Conversation History ──
              _buildListTile(
                isDark: isDark,
                title: 'Conversation History',
                trailing: Icon(
                  Icons.chevron_right,
                  color: Colors.grey.shade400,
                ),
                onTap: () {
                  // Read ctId from chatProvider's room matching the current room ID
                  final chatProvider = Provider.of<ChatProvider>(
                    context,
                    listen: false,
                  );
                  final allChats = chatProvider.chats;
                  String ctId = chat.contactId; // fallback
                  for (final room in allChats) {
                    if (room.id == chat.id) {
                      ctId = room.contactId;
                      break;
                    }
                  }
                  debugPrint(
                    'ConversationHistory: navigating with ctId=$ctId for roomId=${chat.id}',
                  );
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => ConversationHistoryPage(
                        contactId: ctId,
                        contactName: contactName,
                        contactImage: _currentAvatarUrl ?? chat.avatarUrl,
                      ),
                    ),
                  );
                },
              ),

              const SizedBox(height: 8),

              // ── Contact Section ──
              _buildSectionContainer(
                isDark: isDark,
                children: [
                  _buildSectionHeader(
                    isDark: isDark,
                    title: 'Contact',
                    actions: [
                      IconButton(
                        icon: Icon(
                          Icons.block,
                          size: 20,
                          color: _isBlocked ? Colors.green : Colors.red,
                        ),
                        onPressed: () {
                          _showBlockDialog(context, isDark, contactName);
                        },
                      ),
                      IconButton(
                        icon: const Icon(
                          Icons.edit,
                          size: 20,
                          color: Colors.blue,
                        ),
                        onPressed: () async {
                          final result = await Navigator.push<bool>(
                            context,
                            MaterialPageRoute(
                              builder: (context) => EditContactPage(
                                chat: chat.copyWith(
                                  sender: contactName,
                                  avatarUrl:
                                      _currentAvatarUrl ?? chat.avatarUrl,
                                ),
                              ),
                            ),
                          );
                          if (result == true) {
                            // Refresh nama & lokasi secara reaktif + data terbaru dari server
                            if (mounted) {
                              final provider = Provider.of<ChatProvider>(
                                context,
                                listen: false,
                              );

                              // 1. Update nama kontak
                              final updatedName = provider.getSavedContactName(
                                widget.chat,
                              );
                              if (updatedName != null &&
                                  updatedName.isNotEmpty) {
                                _currentContactName = updatedName;
                              }

                              // 2. UPDATE NEGARA, PROVINSI, KOTA SEKETIKA DARI CACHE LOKAL:
                              final updatedLoc = provider
                                  .getSavedContactLocation(widget.chat.id);
                              if (updatedLoc != null) {
                                _contactCountry =
                                    updatedLoc['Country'] ?? _contactCountry;
                                _contactState =
                                    updatedLoc['State'] ?? _contactState;
                                _contactCity =
                                    updatedLoc['City'] ?? _contactCity;
                              }

                              // 3. UPDATE AVATAR DARI CACHE LOKAL:
                              final cachedAvatar = provider.getSavedAvatarUrl(
                                widget.chat,
                              );
                              if (cachedAvatar != null &&
                                  cachedAvatar.isNotEmpty) {
                                _currentAvatarUrl = cachedAvatar;
                              }

                              setState(() {}); // Trigger render ulang seketika!

                              // Tarik data background tanpa menghapus data lokal
                              _loadDetailRoom();
                            }
                          }
                        },
                      ),
                    ],
                  ),
                  _buildKeyValueRow(
                    isDark: isDark,
                    label: 'Name',
                    value: contactName,
                  ),
                  if (_contactCountry.isNotEmpty)
                    _buildKeyValueRow(
                      isDark: isDark,
                      label: 'Country',
                      value: _contactCountry,
                      valueColor: isDark ? Colors.white : Colors.black,
                    ),
                  if (_contactState.isNotEmpty)
                    _buildKeyValueRow(
                      isDark: isDark,
                      label: 'State',
                      value: _contactState,
                      valueColor: isDark ? Colors.white : Colors.black,
                    ),
                  if (_contactCity.isNotEmpty)
                    _buildKeyValueRow(
                      isDark: isDark,
                      label: 'City',
                      value: _contactCity,
                      valueColor: isDark ? Colors.white : Colors.black,
                    ),
                ],
              ),

              const SizedBox(height: 8),

              // ── Conversation Section ──
              _buildSectionContainer(
                isDark: isDark,
                children: [
                  _buildSectionHeader(isDark: isDark, title: 'Conversation'),
                  InkWell(
                    onTap: _showAccountPicker,
                    child: _buildStackedValueRow(
                      isDark: isDark,
                      label: 'Account',
                      value: _currentAccount,
                      valueColor: Colors.blue,
                    ),
                  ),
                  const SizedBox(height: 8),
                  _buildSwitchRow(
                    isDark: isDark,
                    label: 'Need Reply',
                    value: _needReply,
                    onChanged: (val) => _toggleSetting(
                      'Need Reply',
                      _needReply,
                      (newVal) => setState(() => _needReply = newVal),
                    ),
                  ),
                  _buildSwitchRow(
                    isDark: isDark,
                    label: 'Mute AI Agent',
                    value: _muteAIAgent,
                    onChanged: (val) => _toggleSetting(
                      'Mute AI Agent',
                      _muteAIAgent,
                      (newVal) => setState(() => _muteAIAgent = newVal),
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 8),

              // ── Funnel Section ──
              _buildSectionContainer(
                isDark: isDark,
                children: [
                  _buildSectionHeader(
                    isDark: isDark,
                    title: 'Funnel',
                    actions: [
                      IconButton(
                        icon: const Icon(
                          Icons.add,
                          size: 20,
                          color: Color(0xFF1E88E5),
                        ),
                        onPressed: _showAddFunnelDialog,
                      ),
                    ],
                  ),
                  _buildFunnelSelect(isDark),
                ],
              ),

              const SizedBox(height: 8),

              // ── Message Tags Section ──
              _buildSectionContainer(
                isDark: isDark,
                children: [
                  InkWell(
                    onTap: _showMessageTagsDialog,
                    child: _buildSectionHeader(
                      isDark: isDark,
                      title: 'Message Tags',
                      actions: [
                        IconButton(
                          icon: const Icon(
                            Icons.add,
                            size: 22,
                            color: Colors.lightBlue,
                          ),
                          onPressed: _showMessageTagsDialog,
                        ),
                      ],
                    ),
                  ),
                  Builder(
                    builder: (context) {
                      final effectiveTags =
                          chatProvider.getSavedContactTags(widget.chat.id) ??
                          _currentTags;
                      if (effectiveTags.isNotEmpty) {
                        return Padding(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                          child: Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: effectiveTags.map((tag) {
                              return Chip(
                                label: Text(
                                  tag,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: isDark
                                        ? Colors.white
                                        : Colors.black87,
                                  ),
                                ),
                                backgroundColor: isDark
                                    ? Colors.grey.shade800
                                    : Colors.blue.shade50,
                                side: BorderSide.none,
                                deleteIcon: const Icon(Icons.close, size: 16),
                                onDeleted: () =>
                                    _showRemoveTagConfirmation(tag),
                              );
                            }).toList(),
                          ),
                        );
                      }
                      return InkWell(
                        onTap: _showMessageTagsDialog,
                        child: _buildPlaceholderRow(
                          isDark: isDark,
                          text: 'No tags added yet',
                          showIcon: false,
                        ),
                      );
                    },
                  ),
                ],
              ),

              const SizedBox(height: 8),

              // ── Notes Section ──
              _buildSectionContainer(
                isDark: isDark,
                children: [
                  InkWell(
                    onTap: _showAddNoteDialog,
                    child: _buildSectionHeader(
                      isDark: isDark,
                      title: 'Notes',
                      actions: [
                        IconButton(
                          icon: const Icon(
                            Icons.add,
                            size: 22,
                            color: Colors.lightBlue,
                          ),
                          onPressed: _showAddNoteDialog,
                        ),
                      ],
                    ),
                  ),
                  Builder(
                    builder: (context) {
                      final cp = context.watch<ChatProvider>();
                      final cachedList = cp.getSavedContactNotesList(
                        widget.chat.id,
                      );
                      final displayList =
                          (cachedList != null && cachedList.isNotEmpty)
                          ? cachedList
                          : (_currentNotesList.isNotEmpty
                                ? _currentNotesList
                                : (_currentNotes.isNotEmpty
                                      ? [
                                          {
                                            'Cnt': _currentNotes,
                                            'Content': _currentNotes,
                                            'Id': '',
                                          },
                                        ]
                                      : <Map<String, dynamic>>[]));

                      if (displayList.isNotEmpty) {
                        return Padding(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: List.generate(displayList.length, (
                              index,
                            ) {
                              final noteItem = displayList[index];
                              final noteText =
                                  noteItem['Cnt']?.toString() ??
                                  noteItem['Content']?.toString() ??
                                  '';
                              return Padding(
                                padding: EdgeInsets.only(
                                  top: index == 0 ? 0 : 8,
                                ),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Expanded(
                                      child: InkWell(
                                        onTap: () => _showEditNoteDialog(index),
                                        child: Text(
                                          noteText,
                                          style: TextStyle(
                                            fontSize: 14,
                                            color: isDark
                                                ? Colors.white
                                                : Colors.black87,
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    InkWell(
                                      onTap: () => _showEditNoteDialog(index),
                                      child: const Icon(
                                        Icons.edit_outlined,
                                        size: 20,
                                        color: Colors.blue,
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    InkWell(
                                      onTap: () =>
                                          _showDeleteNoteConfirmation(index),
                                      child: const Icon(
                                        Icons.delete_outline,
                                        size: 20,
                                        color: Colors.red,
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            }),
                          ),
                        );
                      }
                      return InkWell(
                        onTap: _showAddNoteDialog,
                        child: _buildPlaceholderRow(
                          isDark: isDark,
                          text: 'No notes added yet',
                          showIcon: false,
                        ),
                      );
                    },
                  ),
                ],
              ),

              const SizedBox(height: 8),

              // ── Campaign Section ──
              _buildSectionContainer(
                isDark: isDark,
                children: [
                  InkWell(
                    onTap: _showCampaignDialog,
                    child: _buildSectionHeader(
                      isDark: isDark,
                      title: 'Campaign',
                      actions: [
                        IconButton(
                          icon: Icon(
                            Icons.open_in_new,
                            size: 20,
                            color: Colors.blue.shade400,
                          ),
                          onPressed: _showCampaignDialog,
                        ),
                      ],
                    ),
                  ),
                  if (_currentCampaign.isNotEmpty)
                    InkWell(
                      onTap: _showCampaignDialog,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                        child: Text(
                          _currentCampaign,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w500,
                            color: isDark ? Colors.white : Colors.black87,
                          ),
                        ),
                      ),
                    )
                  else
                    InkWell(
                      onTap: _showCampaignDialog,
                      child: _buildPlaceholderValue(
                        isDark: isDark,
                        text: 'Not Set',
                      ),
                    ),
                ],
              ),

              const SizedBox(height: 8),

              // ── Deal Section ──
              _buildSectionContainer(
                isDark: isDark,
                children: [
                  InkWell(
                    onTap: _showDealDialog,
                    child: _buildSectionHeader(
                      isDark: isDark,
                      title: 'Deal',
                      actions: [
                        IconButton(
                          icon: Icon(
                            Icons.open_in_new,
                            size: 20,
                            color: Colors.blue.shade400,
                          ),
                          onPressed: _showDealDialog,
                        ),
                      ],
                    ),
                  ),
                  if (_currentPipeline.isNotEmpty ||
                      _currentStage.isNotEmpty ||
                      _currentDeal.isNotEmpty)
                    InkWell(
                      onTap: _showDealDialog,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (_currentPipeline.isNotEmpty)
                              Text(
                                'Pipeline: $_currentPipeline',
                                style: TextStyle(
                                  fontSize: 13,
                                  color: Colors.grey.shade500,
                                ),
                              ),
                            if (_currentPipeline.isNotEmpty)
                              const SizedBox(height: 2),
                            if (_currentStage.isNotEmpty)
                              Text(
                                'Stage: $_currentStage',
                                style: TextStyle(
                                  fontSize: 13,
                                  color: Colors.grey.shade500,
                                ),
                              ),
                            if (_currentStage.isNotEmpty)
                              const SizedBox(height: 4),
                            if (_currentDeal.isNotEmpty)
                              Text(
                                _currentDeal,
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w500,
                                  color: isDark ? Colors.white : Colors.black87,
                                ),
                              ),
                          ],
                        ),
                      ),
                    )
                  else
                    InkWell(
                      onTap: _showDealDialog,
                      child: _buildPlaceholderValue(
                        isDark: isDark,
                        text: 'Not Set',
                      ),
                    ),
                ],
              ),

              const SizedBox(height: 8),

              // ── Form Template Section ──
              _buildSectionContainer(
                isDark: isDark,
                children: [
                  InkWell(
                    onTap: _showFormTemplateDialog,
                    child: _buildSectionHeader(
                      isDark: isDark,
                      title: 'Form Template',
                      actions: [
                        IconButton(
                          icon: Icon(
                            Icons.open_in_new,
                            size: 20,
                            color: Colors.blue.shade400,
                          ),
                          onPressed: _showFormTemplateDialog,
                        ),
                      ],
                    ),
                  ),
                  if (_currentFormTemplate.isNotEmpty)
                    InkWell(
                      onTap: _showFormTemplateDialog,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                        child: Text(
                          _currentFormTemplate,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w500,
                            color: isDark ? Colors.white : Colors.black87,
                          ),
                        ),
                      ),
                    )
                  else
                    InkWell(
                      onTap: _showFormTemplateDialog,
                      child: _buildPlaceholderValue(
                        isDark: isDark,
                        text: 'Not Set',
                      ),
                    ),
                ],
              ),

              const SizedBox(height: 8),

              // ── Form Result Section ──
              _buildSectionContainer(
                isDark: isDark,
                children: [
                  InkWell(
                    onTap: _showFormTemplateDialog,
                    child: _buildSectionHeader(
                      isDark: isDark,
                      title: 'Form Result',
                    ),
                  ),
                  if (_currentFormResult.isNotEmpty)
                    InkWell(
                      onTap: _showFormTemplateDialog,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                        child: Text(
                          _currentFormResult,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w500,
                            color: isDark ? Colors.white : Colors.black87,
                          ),
                        ),
                      ),
                    )
                  else
                    InkWell(
                      onTap: _showFormTemplateDialog,
                      child: _buildPlaceholderValue(
                        isDark: isDark,
                        text: 'Not Set',
                      ),
                    ),
                ],
              ),

              const SizedBox(height: 8),

              // ── Human Agent Section ──
              _buildSectionContainer(
                isDark: isDark,
                children: [
                  InkWell(
                    onTap: widget.chat.isArchived ? null : _showAgentDialog,
                    child: _buildSectionHeader(
                      isDark: isDark,
                      title: 'Human Agent',
                    ),
                  ),
                  if (_currentAgentName.isNotEmpty)
                    Material(
                      color: Colors.transparent,
                      child: ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 4,
                        ),
                        onTap: widget.chat.isArchived ? null : _showAgentDialog,
                        leading: CircleAvatar(
                          radius: 20,
                          backgroundColor: Colors.grey.shade200,
                          child: Icon(
                            Icons.person,
                            color: Colors.grey.shade500,
                            size: 24,
                          ),
                        ),
                        title: Text(
                          _currentAgentName,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w500,
                            color: isDark ? Colors.white : Colors.black87,
                          ),
                        ),
                        subtitle: _agentEmail.isNotEmpty
                            ? Text(
                                _agentEmail,
                                style: TextStyle(
                                  fontSize: 13,
                                  color: isDark
                                      ? Colors.grey.shade400
                                      : Colors.grey.shade600,
                                ),
                              )
                            : null,
                        trailing: InkWell(
                          onTap: widget.chat.isArchived
                              ? null
                              : () async {
                                  // 1. Tampilkan Dialog Konfirmasi (2 Langkah)
                                  final confirm = await showDialog<bool>(
                                    context: context,
                                    builder: (ctx) {
                                      final isDarkDialog =
                                          Theme.of(ctx).brightness ==
                                          Brightness.dark;
                                      return AlertDialog(
                                        backgroundColor: isDarkDialog
                                            ? const Color(0xFF1F2C34)
                                            : Colors.white,
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            12,
                                          ),
                                        ),
                                        title: Text(
                                          'Hapus Human Agent',
                                          style: TextStyle(
                                            color: isDarkDialog
                                                ? Colors.white
                                                : Colors.black87,
                                            fontWeight: FontWeight.bold,
                                            fontSize: 18,
                                          ),
                                        ),
                                        content: Text(
                                          'Apakah Anda yakin ingin menghapus ${_currentAgentName.isNotEmpty ? _currentAgentName : "agen"} dari percakapan ini?',
                                          style: TextStyle(
                                            color: isDarkDialog
                                                ? Colors.grey.shade300
                                                : Colors.black87,
                                            fontSize: 14,
                                          ),
                                        ),
                                        actions: [
                                          TextButton(
                                            onPressed: () =>
                                                Navigator.pop(ctx, false),
                                            child: Text(
                                              'Batal',
                                              style: TextStyle(
                                                color: isDarkDialog
                                                    ? Colors.grey.shade400
                                                    : Colors.grey.shade600,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                          ),
                                          ElevatedButton(
                                            onPressed: () =>
                                                Navigator.pop(ctx, true),
                                            style: ElevatedButton.styleFrom(
                                              backgroundColor:
                                                  Colors.red.shade600,
                                              foregroundColor: Colors.white,
                                              shape: RoundedRectangleBorder(
                                                borderRadius:
                                                    BorderRadius.circular(8),
                                              ),
                                              elevation: 0,
                                            ),
                                            child: const Text(
                                              'Oke',
                                              style: TextStyle(
                                                fontWeight: FontWeight.bold,
                                              ),
                                            ),
                                          ),
                                        ],
                                      );
                                    },
                                  );

                                  // Jika user klik Batal atau menutup dialog, jangan lanjutkan
                                  if (confirm != true) return;

                                  // 2. Eksekusi Hapus Agent
                                  ScaffoldMessenger.of(
                                    context,
                                  ).hideCurrentSnackBar();
                                  final chatProvider =
                                      Provider.of<ChatProvider>(
                                        context,
                                        listen: false,
                                      );
                                  final success = await chatProvider
                                      .removeAgent(widget.chat.id);

                                  // 3. Tampilkan Notifikasi Melayang (Floating, Berwarna Jelas & Tidak Mentok di Bawah)
                                  if (success && mounted) {
                                    setState(() {
                                      _currentAgentName = '';
                                      _agentEmail = '';
                                    });
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: const Row(
                                          children: [
                                            Icon(
                                              Icons.check_circle,
                                              color: Colors.white,
                                              size: 20,
                                            ),
                                            SizedBox(width: 10),
                                            Expanded(
                                              child: Text(
                                                'Successfully removed agent',
                                                style: TextStyle(
                                                  color: Colors.white,
                                                  fontWeight: FontWeight.w600,
                                                  fontSize: 14,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                        backgroundColor: const Color(
                                          0xFF2E7D32,
                                        ), // Hijau solid
                                        behavior: SnackBarBehavior.floating,
                                        margin: const EdgeInsets.only(
                                          bottom: 40,
                                          left: 20,
                                          right: 20,
                                        ), // Melayang elegan di atas bawah layar
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            12,
                                          ),
                                        ),
                                        elevation: 6,
                                        duration: const Duration(seconds: 2),
                                      ),
                                    );
                                  } else if (mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: const Row(
                                          children: [
                                            Icon(
                                              Icons.error_outline,
                                              color: Colors.white,
                                              size: 20,
                                            ),
                                            SizedBox(width: 10),
                                            Expanded(
                                              child: Text(
                                                'Failed to remove agent',
                                                style: TextStyle(
                                                  color: Colors.white,
                                                  fontWeight: FontWeight.w600,
                                                  fontSize: 14,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                        backgroundColor:
                                            Colors.red.shade600, // Merah solid
                                        behavior: SnackBarBehavior.floating,
                                        margin: const EdgeInsets.only(
                                          bottom: 40,
                                          left: 20,
                                          right: 20,
                                        ),
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            12,
                                          ),
                                        ),
                                        elevation: 6,
                                        duration: const Duration(seconds: 3),
                                      ),
                                    );
                                  }
                                },
                          borderRadius: BorderRadius.circular(20),
                          child: Padding(
                            padding: const EdgeInsets.all(8.0),
                            child: Icon(
                              Icons.close,
                              size: 20,
                              color: Colors.red.shade400,
                            ),
                          ),
                        ),
                      ),
                    )
                  else
                    InkWell(
                      onTap: widget.chat.isArchived ? null : _showAgentDialog,
                      child: _buildPlaceholderValue(
                        isDark: isDark,
                        text: 'Not Set',
                      ),
                    ),
                ],
              ),

              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }

  // ─────────────────────────────────────────────
  //  HELPER WIDGETS
  // ─────────────────────────────────────────────

  Widget _buildListTile({
    required bool isDark,
    required String title,
    Widget? trailing,
    VoidCallback? onTap,
  }) {
    return Material(
      color: isDark ? const Color(0xFF1F2C34) : Colors.white,
      child: ListTile(
        title: Text(
          title,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w500,
            color: isDark ? Colors.white : Colors.black87,
          ),
        ),
        trailing: trailing,
        onTap: onTap,
      ),
    );
  }

  Widget _buildFunnelSelect(bool isDark) {
    final query = _funnelSearchController.text.trim().toLowerCase();
    final filtered = _cachedFunnelItems.where((f) {
      return (f['name'] ?? '').toLowerCase().contains(query);
    }).toList();

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      child: Container(
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF263238) : Colors.white,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
            color: isDark ? Colors.blue.shade700 : const Color(0xFF64B5F6),
            width: 1.2,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Baris Utama Select Box (Header)
            InkWell(
              onTap: _toggleFunnelDropdown,
              borderRadius: BorderRadius.circular(6),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        _currentFunnel.isNotEmpty
                            ? _currentFunnel
                            : 'Select Funnel',
                        style: TextStyle(
                          fontSize: 14,
                          color: _currentFunnel.isNotEmpty
                              ? (isDark
                                    ? Colors.white
                                    : const Color(0xFF37474F))
                              : (isDark
                                    ? Colors.grey.shade500
                                    : Colors.grey.shade400),
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (_currentFunnel.isNotEmpty) ...[
                      InkWell(
                        onTap: _clearFunnel,
                        child: Padding(
                          padding: const EdgeInsets.all(2),
                          child: Icon(
                            Icons.close,
                            size: 15,
                            color: isDark
                                ? Colors.grey.shade400
                                : const Color(0xFF546E7A),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                    ],
                    Icon(
                      _isFunnelExpanded
                          ? Icons.keyboard_arrow_up
                          : Icons.keyboard_arrow_down,
                      size: 18,
                      color: isDark
                          ? Colors.grey.shade400
                          : const Color(0xFF37474F),
                    ),
                  ],
                ),
              ),
            ),

            // Dropdown Content saat dibuka (expanded)
            if (_isFunnelExpanded) ...[
              Container(
                height: 1,
                color: isDark ? Colors.grey.shade700 : const Color(0xFFE0E0E0),
              ),
              Padding(
                padding: const EdgeInsets.all(8),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Kolom pencarian di dalam dropdown
                    Container(
                      height: 36,
                      decoration: BoxDecoration(
                        color: isDark ? const Color(0xFF1F2C34) : Colors.white,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: isDark
                              ? Colors.grey.shade700
                              : const Color(0xFFCFD8DC),
                          width: 1.2,
                        ),
                      ),
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      alignment: Alignment.centerLeft,
                      child: TextField(
                        controller: _funnelSearchController,
                        autofocus: false,
                        style: TextStyle(
                          fontSize: 14,
                          color: isDark ? Colors.white : Colors.black87,
                        ),
                        decoration: const InputDecoration(
                          isDense: true,
                          border: InputBorder.none,
                          contentPadding: EdgeInsets.zero,
                        ),
                        onChanged: (val) {
                          setState(() {});
                        },
                      ),
                    ),
                    const SizedBox(height: 8),

                    // Daftar pilihan Funnel
                    if (_isLoadingFunnels)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 12),
                        child: Center(
                          child: SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        ),
                      )
                    else if (filtered.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Center(
                          child: Text(
                            'No funnel stages found',
                            style: TextStyle(
                              color: isDark
                                  ? Colors.grey.shade500
                                  : Colors.grey.shade400,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      )
                    else
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 200),
                        child: ListView.builder(
                          shrinkWrap: true,
                          padding: EdgeInsets.zero,
                          itemCount: filtered.length,
                          itemBuilder: (context, index) {
                            final item = filtered[index];
                            final name = item['name'] ?? '';
                            final id = item['id'] ?? '';
                            final isSelected = name == _currentFunnel;

                            return InkWell(
                              onTap: () => _selectFunnel(id, name),
                              borderRadius: BorderRadius.circular(4),
                              child: Container(
                                width: double.infinity,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 8,
                                ),
                                margin: const EdgeInsets.symmetric(vertical: 2),
                                decoration: BoxDecoration(
                                  color: isSelected
                                      ? (isDark
                                            ? Colors.white.withOpacity(0.08)
                                            : const Color(0xFFECEFF1))
                                      : Colors.transparent,
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  name,
                                  style: TextStyle(
                                    fontSize: 14,
                                    color: isDark
                                        ? Colors.white
                                        : const Color(0xFF263238),
                                    fontWeight: isSelected
                                        ? FontWeight.w500
                                        : FontWeight.normal,
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildSectionContainer({
    required bool isDark,
    required List<Widget> children,
  }) {
    return Container(
      width: double.infinity,
      color: isDark ? const Color(0xFF1F2C34) : Colors.white,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: children,
      ),
    );
  }

  Widget _buildSectionHeader({
    required bool isDark,
    required String title,
    List<Widget>? actions,
  }) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 4, 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.bold,
                color: isDark ? Colors.white : Colors.black87,
              ),
            ),
          ),
          if (actions != null) ...actions,
        ],
      ),
    );
  }

  Widget _buildKeyValueRow({
    required bool isDark,
    required String label,
    required String value,
    Color? valueColor,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 14,
              color: isDark ? Colors.white : Colors.black,
              fontWeight: FontWeight.w600,
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: 14,
              color: valueColor ?? (isDark ? Colors.white : Colors.blue),
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStackedValueRow({
    required bool isDark,
    required String label,
    required String value,
    Color? valueColor,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w500,
              color: isDark ? Colors.white : Colors.black87,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: TextStyle(
              fontSize: 14,
              color: valueColor ?? Colors.blue,
              fontWeight: FontWeight.w400,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSwitchRow({
    required bool isDark,
    required String label,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w500,
              color: isDark ? Colors.white : Colors.black87,
            ),
          ),
          Switch(
            value: value,
            onChanged: onChanged,
            activeColor: Colors.white,
            activeTrackColor: Colors.lightBlue,
            inactiveThumbColor: isDark ? Colors.white70 : Colors.grey.shade400,
            inactiveTrackColor: isDark
                ? Colors.grey.shade700
                : Colors.grey.shade300,
          ),
        ],
      ),
    );
  }

  Widget _buildPlaceholderRow({
    required bool isDark,
    required String text,
    bool showIcon = true,
  }) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1F2C34) : Colors.white,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: isDark ? Colors.grey.shade700 : Colors.grey.shade300,
          width: 1,
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 14,
                fontStyle: FontStyle.italic,
                color: isDark ? Colors.grey.shade400 : Colors.grey.shade400,
              ),
            ),
          ),
          if (showIcon)
            const Icon(Icons.add, size: 20, color: Colors.lightBlue),
        ],
      ),
    );
  }

  Widget _buildPlaceholderValue({required bool isDark, required String text}) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 13,
          color: isDark ? Colors.grey[500] : Colors.grey.shade500,
          fontStyle: FontStyle.italic,
        ),
      ),
    );
  }

  void _showBlockDialog(BuildContext context, bool isDark, String contactName) {
    final isCurrentlyBlocked = _isBlocked;
    final actionName = isCurrentlyBlocked ? 'Unblock' : 'Block';
    final actionDesc = isCurrentlyBlocked
        ? 'Are you sure you want to unblock this contact? You will receive messages from them.'
        : 'Are you sure you want to block this contact? You will not receive messages from them.';

    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          backgroundColor: isDark ? const Color(0xFF1F2C34) : Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          titlePadding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
          contentPadding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
          actionsPadding: const EdgeInsets.fromLTRB(24, 20, 24, 20),
          title: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: (isCurrentlyBlocked ? Colors.green : Colors.red)
                      .withOpacity(0.1),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  Icons.block,
                  color: isCurrentlyBlocked
                      ? Colors.green.shade600
                      : Colors.red.shade600,
                  size: 24,
                ),
              ),
              const SizedBox(width: 12),
              Text(
                '$actionName Contact',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: isDark ? Colors.white : Colors.black87,
                ),
              ),
            ],
          ),
          content: Text(
            actionDesc,
            style: TextStyle(
              fontSize: 14,
              color: isDark ? Colors.white70 : Colors.black87,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(
                'Cancel',
                style: TextStyle(
                  color: Colors.grey.shade500,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
                backgroundColor: isCurrentlyBlocked
                    ? Colors.green.shade600
                    : Colors.red.shade600,
                foregroundColor: Colors.white,
                elevation: 0,
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 12,
                ),
              ),
              onPressed: () async {
                Navigator.pop(context);

                // Show loading dialog (fast with SignalR)
                showDialog(
                  context: this.context,
                  barrierDismissible: false,
                  builder: (_) =>
                      const Center(child: CircularProgressIndicator()),
                );

                final chatProvider = Provider.of<ChatProvider>(
                  this.context,
                  listen: false,
                );
                final newBlockedState = !isCurrentlyBlocked;
                final success = await chatProvider.toggleBlockContact(
                  widget.chat.id,
                  widget.chat.contactId,
                  newBlockedState,
                );

                if (!mounted) return;
                Navigator.pop(this.context); // hide loading

                if (success) {
                  // FIX Bug #4: Update local state so UI is reactive
                  setState(() {
                    _isBlocked = newBlockedState;
                  });
                  _showCenterSnackBar(
                    context: this.context,
                    message: isCurrentlyBlocked
                        ? 'Contact unblocked successfully'
                        : 'Contact blocked successfully',
                    backgroundColor: Colors.green.withOpacity(0.9),
                  );
                } else {
                  _showCenterSnackBar(
                    context: this.context,
                    message: 'Failed to $actionName contact',
                    backgroundColor: Colors.red.shade600,
                  );
                }
              },
              child: Text(
                actionName,
                style: const TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 15,
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  void _showAgentDialog() async {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    // Show a loading indicator first
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => const Center(child: CircularProgressIndicator()),
    );

    final chatProvider = Provider.of<ChatProvider>(context, listen: false);
    final agents = await chatProvider.getAgents();

    if (!mounted) return;
    Navigator.pop(context); // hide loading

    if (agents == null || agents.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No agents found or failed to load')),
      );
      return;
    }

    showDialog(
      context: context,
      builder: (context) {
        return Dialog(
          backgroundColor: isDark ? const Color(0xFF1F2C34) : Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          alignment: Alignment.center,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 400),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Select Agent',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color: isDark ? Colors.white : Colors.black87,
                        ),
                      ),
                      InkWell(
                        onTap: () => Navigator.pop(context),
                        child: Icon(Icons.close, color: Colors.grey.shade500),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: agents.length,
                    separatorBuilder: (context, index) =>
                        const Divider(height: 1),
                    itemBuilder: (context, index) {
                      final agent = agents[index];
                      final agentName =
                          agent['DisplayName']?.toString() ??
                          agent['Name']?.toString() ??
                          'Unknown Agent';
                      final agentUserId =
                          agent['UserId']?.toString() ??
                          agent['Id']?.toString() ??
                          '';
                      final agentEmail =
                          agent['Email']?.toString() ??
                          agent['Username']?.toString() ??
                          '';

                      // DETEKSI APAKAH AGENT INI SUDAH DITUGASKAN DI PERCAKAPAN INI
                      final bool isAlreadyAssigned =
                          _currentAgentName.isNotEmpty &&
                          (_currentAgentName.toLowerCase().trim() ==
                                  agentName.toLowerCase().trim() ||
                              (_agentEmail.isNotEmpty &&
                                  _agentEmail.toLowerCase().trim() ==
                                      agentEmail.toLowerCase().trim()));

                      return ListTile(
                        leading: CircleAvatar(
                          radius: 16,
                          backgroundColor: isAlreadyAssigned
                              ? Colors.green.shade100
                              : Colors.blue.shade100,
                          child: Icon(
                            isAlreadyAssigned ? Icons.check : Icons.person,
                            size: 18,
                            color: isAlreadyAssigned
                                ? Colors.green.shade700
                                : Colors.blue,
                          ),
                        ),
                        title: Row(
                          children: [
                            Expanded(
                              child: Text(
                                agentName,
                                style: TextStyle(
                                  color: isDark ? Colors.white : Colors.black87,
                                  fontSize: 14,
                                  fontWeight: isAlreadyAssigned
                                      ? FontWeight.bold
                                      : FontWeight.normal,
                                ),
                              ),
                            ),
                            if (isAlreadyAssigned)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: isDark
                                      ? Colors.green.shade900.withOpacity(0.4)
                                      : Colors.green.shade50,
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: Colors.green.shade400,
                                    width: 0.8,
                                  ),
                                ),
                                child: Text(
                                  'Aktif',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: isDark
                                        ? Colors.green.shade300
                                        : Colors.green.shade800,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        subtitle: agentEmail.isNotEmpty
                            ? Text(
                                agentEmail,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: Colors.grey.shade500,
                                ),
                              )
                            : null,
                        onTap: () async {
                          Navigator.pop(context);

                          // JIKA AGENT SUDAH ADA DI PERCAKAPAN: TAMPILKAN PESAN SESUAI PERMINTAAN QA
                          if (isAlreadyAssigned) {
                            ScaffoldMessenger.of(
                              this.context,
                            ).hideCurrentSnackBar();
                            ScaffoldMessenger.of(this.context).showSnackBar(
                              SnackBar(
                                content: const Row(
                                  children: [
                                    Icon(
                                      Icons.info_outline,
                                      color: Colors.white,
                                      size: 20,
                                    ),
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
                                backgroundColor: const Color(0xFFE65100),
                                behavior: SnackBarBehavior.floating,
                                margin: const EdgeInsets.only(
                                  bottom: 40,
                                  left: 20,
                                  right: 20,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                elevation: 6,
                                duration: const Duration(seconds: 2),
                              ),
                            );
                            return; // Jangan lanjutkan panggil API assignAgent
                          }

                          // JIKA AGENT BELUM ADA: Lakukan assign seperti biasa
                          ScaffoldMessenger.of(
                            this.context,
                          ).hideCurrentSnackBar();
                          ScaffoldMessenger.of(this.context).showSnackBar(
                            SnackBar(
                              content: Text('Assigning to $agentName...'),
                            ),
                          );

                          final success = await chatProvider.assignAgent(
                            widget.chat.id,
                            agentUserId,
                            agentName,
                          );
                          if (success) {
                            if (mounted) {
                              setState(() {
                                _currentAgentName = agentName;
                                _agentEmail = agentEmail;
                              });
                            }
                            ScaffoldMessenger.of(
                              this.context,
                            ).hideCurrentSnackBar();
                            ScaffoldMessenger.of(this.context).showSnackBar(
                              SnackBar(
                                content: Row(
                                  children: [
                                    const Icon(
                                      Icons.check_circle,
                                      color: Colors.white,
                                      size: 20,
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        'Successfully assigned to $agentName',
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontWeight: FontWeight.w600,
                                          fontSize: 14,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                backgroundColor: const Color(0xFF2E7D32),
                                behavior: SnackBarBehavior.floating,
                                margin: const EdgeInsets.only(
                                  bottom: 40,
                                  left: 20,
                                  right: 20,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                elevation: 6,
                                duration: const Duration(seconds: 2),
                              ),
                            );
                          } else {
                            ScaffoldMessenger.of(this.context).showSnackBar(
                              SnackBar(
                                content: const Row(
                                  children: [
                                    Icon(
                                      Icons.error_outline,
                                      color: Colors.white,
                                      size: 20,
                                    ),
                                    SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        'Failed to assign agent',
                                        style: TextStyle(
                                          color: Colors.white,
                                          fontWeight: FontWeight.w600,
                                          fontSize: 14,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                backgroundColor: Colors.red.shade600,
                                behavior: SnackBarBehavior.floating,
                                margin: const EdgeInsets.only(
                                  bottom: 40,
                                  left: 20,
                                  right: 20,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                elevation: 6,
                                duration: const Duration(seconds: 3),
                              ),
                            );
                          }
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  // Helper: Show SnackBar di tengah layar (center)
  void _showCenterSnackBar({
    required BuildContext context,
    required String message,
    required Color backgroundColor,
    Duration duration = const Duration(seconds: 2),
  }) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
          textAlign: TextAlign.center,
        ),
        backgroundColor: backgroundColor,
        behavior: SnackBarBehavior.floating,
        margin: EdgeInsets.only(
          top: MediaQuery.of(context).padding.top + 12,
          left: 24,
          right: 24,
          bottom:
              MediaQuery.of(context).size.height -
              MediaQuery.of(context).padding.top -
              80,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        duration: duration,
        elevation: 8,
      ),
    );
  }
}
