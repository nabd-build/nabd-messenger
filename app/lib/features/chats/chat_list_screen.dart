// The conversation list: the app's home.
//
// The look follows the chat screen it opens: the same ground, blocks with a 16
// radius instead of a stock ListTile, no hairlines between rows, and the
// capsule language when the last thing in a chat is still locked.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/l10n/strings.dart';
import '../../core/models/models.dart';
import '../../core/state/app_controller.dart';
import '../contacts/add_contact_screen.dart';
import '../groups/new_group_screen.dart';
import '../safety/checkin_screen.dart';
import '../search/search_screen.dart';
import '../settings/settings_screen.dart';
import '../status/status_screen.dart';
import 'chat_screen.dart';

/// Lists the active persona's conversations.
class ChatListScreen extends ConsumerWidget {
  const ChatListScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(appControllerProvider);
    final l10n = L10n(state.locale.languageCode);
    final services = state.services;
    final theme = Theme.of(context);
    void push(Widget screen) => Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => screen),
        );
    return Scaffold(
      backgroundColor: theme.colorScheme.surface,
      appBar: ChatsAppBar(
        l10n: l10n,
        onSearch: () => push(const SearchScreen()),
        onSettings: () => push(const SettingsScreen()),
      ),
      body: ChatsView(
        chats: state.chats,
        l10n: l10n,
        offline: !state.relayReachable,
        requests: state.requests.length,
        onRetry: () => ref.read(appControllerProvider.notifier).setRelay(
              services?.relay.baseUrl ?? '',
            ),
        onStart: () => _start(context, l10n, push),
        onRequests: () => push(const AddContactScreen()),
        onOpen: (Chat chat) => push(ChatScreen(chatId: chat.id)),
      ),
    );
  }

  /// One quiet row instead of six header buttons: the common action first, the
  /// rest one tap behind it.
  Future<void> _start(BuildContext context, L10n l10n, void Function(Widget) push) async {
    final theme = Theme.of(context);
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      backgroundColor: theme.colorScheme.surface,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            ListTile(
              leading: const Icon(Icons.person_add_alt),
              title: Text(l10n.addContact),
              subtitle: Text(l10n.addContactHint),
              onTap: () => Navigator.of(context).pop('contact'),
            ),
            ListTile(
              leading: const Icon(Icons.group_add_outlined),
              title: Text(l10n.newGroup),
              onTap: () => Navigator.of(context).pop('group'),
            ),
            ListTile(
              leading: const Icon(Icons.donut_large),
              title: Text(l10n.status),
              onTap: () => Navigator.of(context).pop('status'),
            ),
            ListTile(
              leading: const Icon(Icons.shield_outlined),
              title: Text(l10n.checkin),
              onTap: () => Navigator.of(context).pop('checkin'),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    switch (choice) {
      case 'contact':
        push(const AddContactScreen());
      case 'group':
        push(const NewGroupScreen());
      case 'status':
        push(const StatusScreen());
      case 'checkin':
        push(const CheckinScreen());
    }
  }
}

/// The header: a title and two quiet actions, nothing else.
class ChatsAppBar extends StatelessWidget implements PreferredSizeWidget {
  const ChatsAppBar({
    super.key,
    required this.l10n,
    required this.onSearch,
    required this.onSettings,
  });

  final L10n l10n;
  final VoidCallback onSearch;
  final VoidCallback onSettings;

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AppBar(
      backgroundColor: theme.colorScheme.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      titleSpacing: 20,
      title: Text(
        l10n.chats,
        style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w600),
      ),
      actions: <Widget>[
        IconButton(
          tooltip: l10n.search,
          icon: const Icon(Icons.search, size: 22),
          onPressed: onSearch,
        ),
        IconButton(
          tooltip: l10n.settings,
          icon: const Icon(Icons.settings_outlined, size: 22),
          onPressed: onSettings,
        ),
        const SizedBox(width: 8),
      ],
    );
  }
}

/// The list itself, with no providers in it, so it can be rendered on its own
/// with sample data and still be the code the app runs.
class ChatsView extends StatelessWidget {
  const ChatsView({
    super.key,
    required this.chats,
    required this.l10n,
    required this.offline,
    required this.requests,
    required this.onRetry,
    required this.onStart,
    required this.onRequests,
    required this.onOpen,
  });

  final List<Chat> chats;
  final L10n l10n;
  final bool offline;
  final int requests;
  final VoidCallback onRetry;
  final VoidCallback onStart;
  final VoidCallback onRequests;
  final ValueChanged<Chat> onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      children: <Widget>[
        if (offline)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
            child: Container(
              padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
              decoration: BoxDecoration(
                color: theme.colorScheme.errorContainer,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Row(
                children: <Widget>[
                  Icon(Icons.cloud_off, size: 18, color: theme.colorScheme.onErrorContainer),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      l10n.offline,
                      style: TextStyle(color: theme.colorScheme.onErrorContainer, fontSize: 13),
                    ),
                  ),
                  TextButton(onPressed: onRetry, child: Text(l10n.retry)),
                ],
              ),
            ),
          ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
            children: <Widget>[
              if (requests > 0) ...<Widget>[
                _RequestBlock(count: requests, l10n: l10n, onTap: onRequests),
                const SizedBox(height: 8),
              ],
              _StartBlock(l10n: l10n, onTap: onStart),
              const SizedBox(height: 8),
              if (chats.isEmpty)
                _Empty(l10n: l10n, onStart: onStart)
              else
                for (final chat in chats) ...<Widget>[
                  ChatRow(chat: chat, l10n: l10n, onTap: () => onOpen(chat)),
                  const SizedBox(height: 8),
                ],
            ],
          ),
        ),
      ],
    );
  }
}

/// One conversation, shaped like a block in the chat screen: same radius, same
/// fill as an incoming bubble, no hairline, and the last message where the raw
/// identity code used to be.
class ChatRow extends StatelessWidget {
  const ChatRow({super.key, required this.chat, required this.l10n, required this.onTap});

  final Chat chat;
  final L10n l10n;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final initial = chat.title.isEmpty ? '?' : chat.title.characters.first.toUpperCase();
    return Material(
      color: theme.colorScheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: theme.colorScheme.primaryContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                alignment: Alignment.center,
                child: Text(
                  initial,
                  style: TextStyle(
                    color: theme.colorScheme.onPrimaryContainer,
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            chat.title.isEmpty ? (chat.peerIdentity ?? '') : chat.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
                          ),
                        ),
                        if (chat.muted) ...<Widget>[
                          const SizedBox(width: 6),
                          Icon(
                            Icons.notifications_off_outlined,
                            size: 14,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 4),
                    _PreviewLine(chat: chat, l10n: l10n),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: <Widget>[
                  if (chat.lastMessageAt != null)
                    Text(
                      _time(chat.lastMessageAt!),
                      style: TextStyle(fontSize: 11, color: theme.colorScheme.onSurfaceVariant),
                    ),
                  if (chat.unread > 0) ...<Widget>[
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.primary.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        '${chat.unread}',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: theme.colorScheme.primary,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _time(DateTime at) {
    final now = DateTime.now();
    if (now.difference(at).inDays == 0) {
      return '${at.hour.toString().padLeft(2, '0')}:${at.minute.toString().padLeft(2, '0')}';
    }
    return '${at.day}/${at.month}';
  }
}

/// The last thing said, in the words the chat screen uses for it.
class _PreviewLine extends StatelessWidget {
  const _PreviewLine({required this.chat, required this.l10n});

  final Chat chat;
  final L10n l10n;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final preview = chat.preview;
    final subtle = theme.colorScheme.onSurfaceVariant;
    if (preview == null) {
      return Text(
        chat.isGroup ? l10n.group : '',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 13, color: subtle),
      );
    }
    if (preview.locked) {
      return Row(
        children: <Widget>[
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: theme.colorScheme.primary, shape: BoxShape.circle),
          ),
          const SizedBox(width: 7),
          Flexible(
            child: Text(
              l10n.capsuleOpensIn(_until(preview.capsuleUnlockAt!)),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 13, color: theme.colorScheme.primary),
            ),
          ),
        ],
      );
    }
    final String text;
    if (preview.deleted) {
      text = l10n.deletedMessage;
    } else {
      switch (preview.kind) {
        case 'image':
          text = l10n.photo;
        case 'voice':
          text = l10n.voiceNote;
        case 'file':
        case 'video':
        case 'sticker':
        case 'poll':
          text = l10n.attachment;
        default:
          text = preview.body;
      }
    }
    final line = preview.outgoing ? '${l10n.you}: $text' : text;
    return Text(
      line,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(fontSize: 13, color: subtle, height: 1.3),
    );
  }

  /// How long the capsule still has to stay shut, in the reader's units.
  String _until(DateTime at) {
    final left = at.difference(DateTime.now());
    if (left.inMinutes < 60) return '${left.inMinutes.clamp(1, 59)} ${l10n.unitMinutes}';
    if (left.inHours < 48) return '${left.inHours} ${l10n.unitHours}';
    return '${left.inDays} ${l10n.unitDays}';
  }
}

class _StartBlock extends StatelessWidget {
  const _StartBlock({required this.l10n, required this.onTap});

  final L10n l10n;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: theme.colorScheme.outlineVariant),
          ),
          child: Row(
            children: <Widget>[
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: theme.colorScheme.primary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(Icons.add, size: 20, color: theme.colorScheme.primary),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      l10n.addContact,
                      style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      l10n.addContactHint,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13, color: theme.colorScheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RequestBlock extends StatelessWidget {
  const _RequestBlock({required this.count, required this.l10n, required this.onTap});

  final int count;
  final L10n l10n;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.secondaryContainer,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          child: Row(
            children: <Widget>[
              Icon(Icons.mark_email_unread_outlined, size: 20, color: theme.colorScheme.onSecondaryContainer),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  l10n.messageRequests,
                  style: TextStyle(color: theme.colorScheme.onSecondaryContainer, fontSize: 14),
                ),
              ),
              Text(
                '$count',
                style: TextStyle(
                  color: theme.colorScheme.onSecondaryContainer,
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.l10n, required this.onStart});

  final L10n l10n;
  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      margin: const EdgeInsets.only(top: 24),
      padding: const EdgeInsets.fromLTRB(24, 28, 24, 28),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: <Widget>[
          Icon(Icons.forum_outlined, size: 40, color: theme.colorScheme.primary),
          const SizedBox(height: 14),
          Text(l10n.noChats, style: theme.textTheme.titleMedium, textAlign: TextAlign.center),
          const SizedBox(height: 6),
          Text(
            l10n.noChatsBody,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, height: 1.4, color: theme.colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: 16),
          TextButton(onPressed: onStart, child: Text(l10n.addContact)),
        ],
      ),
    );
  }
}
