import 'package:app_badge_plus/app_badge_plus.dart';
import 'package:flutter/foundation.dart';

import 'chat.dart';
import 'friends.dart';
import 'turns.dart';

/// Det, der venter på en: spil, hvor det er ens tur, og chats med ulæste
/// beskeder. Bruges til de røde markeringer i appen og tallet på app-ikonet.
class Attention {
  const Attention({
    this.myTurn = const {},
    this.unreadByGame = const {},
    this.unreadFriends = const {},
    this.chats = const {},
  });

  /// Spilkoder, hvor det er ens tur.
  final Set<String> myTurn;

  /// Ulæste chatbeskeder pr. spil (spillets chat med vennerne).
  final Map<String, int> unreadByGame;

  /// Venner, man har ulæste beskeder fra.
  final Set<String> unreadFriends;

  /// Chats med ulæste beskeder (nøgler), så en chat kun tælles én gang.
  final Set<String> chats;

  /// Tallet på app-ikonet.
  int get count => myTurn.length + chats.length;

  static Future<Attention> of(
    List<(TurnRef, TurnState?)> turns,
    Profile? profile, [
    List<ChatThread> threads = const [],
  ]) async {
    final me = await ChatApi.myId();
    final blocked = await FriendsApi.blocked();
    final myTurn = <String>{};
    final byGame = <String, int>{};
    final chats = <String>{};
    for (final (ref, s) in turns) {
      if (s == null) continue;
      if (s.myTurn) myTurn.add(ref.code);
      final w = s.chatWith;
      if (w == null || w.isEmpty || me == null) continue;
      final key = chatKey([...w, me]);
      final n = ChatRead.unread(
        s.chat,
        await ChatRead.lastRead(key),
        me,
        blocked,
      );
      if (n > 0) {
        byGame[ref.code] = n;
        chats.add(key);
      }
    }
    final friends = <String>{};
    if (profile != null) {
      for (final f in profile.friends) {
        final last = f.lastChatId;
        if (last == null || f.lastChatFrom == profile.id) continue;
        if (blocked.contains(f.lastChatFrom)) continue;
        final key = chatKey([profile.id, f.id]);
        if (last > await ChatRead.lastRead(key)) {
          friends.add(f.id);
          chats.add(key);
        }
      }
    }
    // Alle samtaler (også grupper uden for de spil, der står på listen).
    for (final t in threads) {
      final l = t.last;
      if (l == null || l.from == me || blocked.contains(l.from)) continue;
      if (l.id > await ChatRead.lastRead(t.key)) chats.add(t.key);
    }
    return Attention(
      myTurn: myTurn,
      unreadByGame: byGame,
      unreadFriends: friends,
      chats: chats,
    );
  }

  /// Sæt tallet på app-ikonet (0 fjerner det). Gør intet, hvor det ikke findes.
  static Future<void> showOnIcon(int count) async {
    if (kIsWeb) return;
    try {
      if (await AppBadgePlus.isSupported()) {
        await AppBadgePlus.updateBadge(count);
      }
    } catch (_) {}
  }
}
