import '../model/message.dart';

/// True jika toggle Need Reply ON, room Need Reply ON, pesan terakhir dari customer,
/// dan belum dibaca.
///
/// Jika [needReplyEnabled] false (toggle Need Reply OFF), selalu return false
/// agar seluruh preview pesan di daftar chat kembali ke warna normal tanpa mengubah unreadCount.
bool shouldHighlightNeedReply(
  ChatModel chat, {
  bool needReplyEnabled = true,
}) {
  if (!needReplyEnabled) return false;
  if (!chat.needReply || chat.unreadCount <= 0) return false;
  final sdr = chat.sdrMsg.trim().toLowerCase();
  if (chat.isLastMessageFromMe || sdr == 'me') return false;
  return true;
}
