// The conversation list: the app's home.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/l10n/strings.dart';
import '../../core/models/models.dart';
import '../../core/state/app_controller.dart';
import '../contacts/add_contact_screen.dart';
import '../groups/new_group_screen.dart';
import '../safety/checkin_screen.dart';
import '../search/search_screen.dart';
import '../status/status_screen.dart';
import '../settings/settings_screen.dart';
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
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.chats),
        actions: <Widget>[
          IconButton(
            tooltip: l10n.addContact,
            icon: const Icon(Icons.person_add_alt),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const AddContactScreen()),
            ),
          ),
          IconButton(
            tooltip: l10n.status,
            icon: const Icon(Icons.donut_large),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const StatusScreen()),
            ),
          ),
          IconButton(
            tooltip: l10n.search,
            icon: const Icon(Icons.search),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const SearchScreen()),
            ),
          ),
          IconButton(
            tooltip: l10n.newGroup,
            icon: const Icon(Icons.group_add_outlined),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const NewGroupScreen()),
            ),
          ),
          IconButton(
            tooltip: l10n.checkin,
            icon: const Icon(Icons.shield_outlined),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const CheckinScreen()),
            ),
          ),
          IconButton(
            tooltip: l10n.settings,
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const SettingsScreen()),
            ),
          ),
        ],
      ),
      body: Column(
        children: <Widget>[
          if (!state.relayReachable)
            Container(
              width: double.infinity,
              color: theme.colorScheme.errorContainer,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Row(
                children: <Widget>[
                  Icon(Icons.cloud_off, size: 18, color: theme.colorScheme.onErrorContainer),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      l10n.offline,
                      style: TextStyle(color: theme.colorScheme.onErrorContainer),
                    ),
                  ),
                  TextButton(
                    onPressed: () => ref.read(appControllerProvider.notifier).setRelay(
                          services?.relay.baseUrl ?? '',
                        ),
                    child: Text(l10n.retry),
                  ),
                ],
              ),
            ),
          if (state.requests.isNotEmpty)
            ListTile(
              leading: const Icon(Icons.mark_email_unread_outlined),
              title: Text(l10n.messageRequests),
              trailing: Text('${state.requests.length}'),
            ),
          Expanded(
            child: state.chats.isEmpty
                ? _Empty(l10n: l10n)
                : ListView.separated(
                    itemCount: state.chats.length,
                    separatorBuilder: (_, _) => const Divider(indent: 76),
                    itemBuilder: (context, index) {
                      final chat = state.chats[index];
                      return _ChatTile(chat: chat, l10n: l10n);
                    },
                  ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => const AddContactScreen()),
        ),
        child: const Icon(Icons.chat_bubble_outline),
      ),
    );
  }
}

class _ChatTile extends StatelessWidget {
  const _ChatTile({required this.chat, required this.l10n});

  final Chat chat;
  final L10n l10n;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final initial = chat.title.isEmpty ? '?' : chat.title.characters.first.toUpperCase();
    return ListTile(
      leading: CircleAvatar(
        backgroundColor: theme.colorScheme.primaryContainer,
        child: Text(initial, style: TextStyle(color: theme.colorScheme.onPrimaryContainer)),
      ),
      title: Row(
        children: <Widget>[
          Expanded(child: Text(chat.title.isEmpty ? chat.peerIdentity ?? '' : chat.title, overflow: TextOverflow.ellipsis)),
          if (chat.muted) const Icon(Icons.notifications_off_outlined, size: 16),
        ],
      ),
      subtitle: Text(
        chat.isGroup ? l10n.group : (chat.peerIdentity ?? ''),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: chat.unread > 0
          ? Badge(label: Text('${chat.unread}'))
          : (chat.lastMessageAt == null ? null : Text(_time(chat.lastMessageAt!))),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => ChatScreen(chatId: chat.id)),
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

class _Empty extends StatelessWidget {
  const _Empty({required this.l10n});

  final L10n l10n;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Icon(Icons.forum_outlined, size: 56, color: theme.colorScheme.primary),
            const SizedBox(height: 16),
            Text(l10n.noChats, style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            Text(
              l10n.noChatsBody,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}
