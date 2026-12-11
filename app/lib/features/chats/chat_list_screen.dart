// The conversation list: the app's home.
//
// The look is the design he chose: a warm cream ground, the Nabd wordmark with
// its heartbeat, a row of persona chips, a quiet connection pill, flat rows
// with tinted avatars, and the special states of this app shown as what they
// are (a locked capsule, a voice note, a missed call). Nothing here draws a
// control that does nothing: the chips are personas, the pill is the relay's
// real state, and there is no calls tab because a call starts from the
// conversation it belongs to.
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/call/call_row.dart';
import '../../core/l10n/strings.dart';
import '../../core/models/models.dart';
import '../../core/state/app_controller.dart';
import '../../core/theme/theme.dart';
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
    final controller = ref.read(appControllerProvider.notifier);
    void push(Widget screen) => Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => screen),
        );
    return Scaffold(
      backgroundColor: theme.colorScheme.surface,
      floatingActionButton: FloatingActionButton(
        tooltip: l10n.newChat,
        backgroundColor: theme.colorScheme.primary,
        foregroundColor: theme.colorScheme.onPrimary,
        elevation: 0,
        highlightElevation: 0,
        shape: const CircleBorder(),
        onPressed: () => _start(context, l10n, push),
        child: const Icon(Icons.edit_outlined, size: 22),
      ),
      bottomNavigationBar: NabdTabBar(
        l10n: l10n,
        onStatus: () => push(const StatusScreen()),
        onSettings: () => push(const SettingsScreen()),
      ),
      body: SafeArea(
        bottom: false,
        child: ChatsView(
          chats: state.chats,
          personas: state.personas,
          activePersona: services?.persona.index ?? 0,
          l10n: l10n,
          online: state.relayReachable,
          requests: state.requests.length,
          onRetry: () => controller.setRelay(services?.relay.baseUrl ?? ''),
          onPersona: (index) {
            if (index != services?.persona.index) controller.switchPersona(index);
          },
          onAddPersona: () => _addPersona(context, l10n, controller),
          onSearch: () => push(const SearchScreen()),
          onMore: (action) => switch (action) {
            'group' => push(const NewGroupScreen()),
            'checkin' => push(const CheckinScreen()),
            _ => push(const SettingsScreen()),
          },
          onStart: () => _start(context, l10n, push),
          onRequests: () => push(const AddContactScreen()),
          onOpen: (Chat chat) => push(ChatScreen(chatId: chat.id)),
        ),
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

  Future<void> _addPersona(BuildContext context, L10n l10n, AppController controller) async {
    final name = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.addPersona),
        content: TextField(
          controller: name,
          autofocus: true,
          decoration: InputDecoration(labelText: l10n.displayName),
        ),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: Text(l10n.cancel)),
          FilledButton(onPressed: () => Navigator.of(context).pop(true), child: Text(l10n.save)),
        ],
      ),
    );
    final value = name.text.trim();
    if (ok == true && value.isNotEmpty) {
      await controller.addPersona(value);
    }
  }
}

/// The list itself, with no providers in it, so it can be rendered on its own
/// with sample data and still be the code the app runs.
class ChatsView extends StatelessWidget {
  const ChatsView({
    super.key,
    required this.chats,
    required this.personas,
    required this.activePersona,
    required this.l10n,
    required this.online,
    required this.requests,
    required this.onRetry,
    required this.onPersona,
    required this.onAddPersona,
    required this.onSearch,
    required this.onMore,
    required this.onStart,
    required this.onRequests,
    required this.onOpen,
  });

  final List<Chat> chats;
  final List<Persona> personas;
  final int activePersona;
  final L10n l10n;
  final bool online;
  final int requests;
  final VoidCallback onRetry;
  final ValueChanged<int> onPersona;
  final VoidCallback onAddPersona;
  final VoidCallback onSearch;
  final ValueChanged<String> onMore;
  final VoidCallback onStart;
  final VoidCallback onRequests;
  final ValueChanged<Chat> onOpen;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: <Widget>[
        ChatsHeader(l10n: l10n, onSearch: onSearch, onMore: onMore),
        PersonaChips(
          personas: personas,
          activeIndex: activePersona,
          onSelected: onPersona,
          onAdd: onAddPersona,
        ),
        const SizedBox(height: 12),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: ConnectionPill(
              online: online,
              l10n: l10n,
              onTap: online ? null : onRetry,
            ),
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 96),
            children: <Widget>[
              if (requests > 0) ...<Widget>[
                _RequestRow(count: requests, l10n: l10n, onTap: onRequests),
                const SizedBox(height: 4),
              ],
              if (chats.isEmpty)
                _Empty(l10n: l10n, onStart: onStart)
              else
                for (final chat in chats) ChatRow(chat: chat, l10n: l10n, onTap: () => onOpen(chat)),
            ],
          ),
        ),
      ],
    );
  }
}

/// The brand lockup with its heartbeat, then search and one quiet overflow.
class ChatsHeader extends StatelessWidget {
  const ChatsHeader({super.key, required this.l10n, required this.onSearch, required this.onMore});

  final L10n l10n;
  final VoidCallback onSearch;
  final ValueChanged<String> onMore;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
      child: Row(
        children: <Widget>[
          const SizedBox(width: 8),
          const HeartbeatMark(),
          const SizedBox(width: 8),
          Text(
            'نبض',
            style: TextStyle(
              fontSize: 30,
              height: 1,
              fontWeight: FontWeight.w600,
              color: theme.colorScheme.onSurface,
            ),
          ),
          const Spacer(),
          _RoundAction(icon: Icons.search, tooltip: l10n.search, onPressed: onSearch),
          const SizedBox(width: 8),
          PopupMenuButton<String>(
            tooltip: l10n.settings,
            onSelected: onMore,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            itemBuilder: (context) => <PopupMenuEntry<String>>[
              PopupMenuItem<String>(value: 'group', child: Text(l10n.newGroup)),
              PopupMenuItem<String>(value: 'checkin', child: Text(l10n.checkin)),
              PopupMenuItem<String>(value: 'settings', child: Text(l10n.settings)),
            ],
            child: const _RoundAction(icon: Icons.more_vert, onPressed: null),
          ),
        ],
      ),
    );
  }
}

class _RoundAction extends StatelessWidget {
  const _RoundAction({required this.icon, this.tooltip, this.onPressed});

  final IconData icon;
  final String? tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final button = Container(
      width: 42,
      height: 42,
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLowest,
        shape: BoxShape.circle,
        border: Border.all(color: theme.colorScheme.outlineVariant.withValues(alpha: 0.5)),
      ),
      child: Icon(icon, size: 20, color: theme.colorScheme.onSurface),
    );
    if (onPressed == null) return button;
    return IconButton(
      tooltip: tooltip,
      padding: EdgeInsets.zero,
      onPressed: onPressed,
      icon: button,
    );
  }
}

/// The wordmark's heartbeat, drawn rather than shipped as an image.
class HeartbeatMark extends StatelessWidget {
  const HeartbeatMark({super.key, this.size = 22, this.color = nabdClay});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: size * 1.9,
        height: size,
        child: CustomPaint(painter: _HeartbeatPainter(color)),
      );
}

class _HeartbeatPainter extends CustomPainter {
  _HeartbeatPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.height * 0.13
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final w = size.width;
    final h = size.height;
    final path = Path()
      ..moveTo(0, h * 0.55)
      ..lineTo(w * 0.22, h * 0.55)
      ..lineTo(w * 0.33, h * 0.18)
      ..lineTo(w * 0.47, h * 0.88)
      ..lineTo(w * 0.60, h * 0.42)
      ..lineTo(w * 0.70, h * 0.55)
      ..lineTo(w, h * 0.55);
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(_HeartbeatPainter old) => old.color != color;
}

/// Personas, not chat folders: the app really has several identities and no
/// labels, so the chips switch identity.
class PersonaChips extends StatelessWidget {
  const PersonaChips({
    super.key,
    required this.personas,
    required this.activeIndex,
    required this.onSelected,
    required this.onAdd,
  });

  final List<Persona> personas;
  final int activeIndex;
  final ValueChanged<int> onSelected;
  final VoidCallback onAdd;

  static const List<Color> _dots = <Color>[
    Color(0xFFB8432F),
    Color(0xFF3B5BDB),
    Color(0xFF0E7C6B),
    Color(0xFF8A5CF6),
  ];

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 44,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        children: <Widget>[
          for (var i = 0; i < personas.length; i++)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 8),
              child: _PersonaChip(
                name: personas[i].name,
                dot: _dots[personas[i].index % _dots.length],
                selected: personas[i].index == activeIndex,
                onTap: () => onSelected(personas[i].index),
              ),
            ),
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 8),
            child: _AddChip(onTap: onAdd),
          ),
        ],
      ),
    );
  }
}

class _PersonaChip extends StatelessWidget {
  const _PersonaChip({
    required this.name,
    required this.dot,
    required this.selected,
    required this.onTap,
  });

  final String name;
  final Color dot;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: selected ? theme.colorScheme.primary : theme.colorScheme.surfaceContainerLowest,
      borderRadius: BorderRadius.circular(22),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(22),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            border: Border.all(
              color: selected ? theme.colorScheme.primary : theme.colorScheme.outlineVariant.withValues(alpha: 0.6),
            ),
          ),
          child: Row(
            children: <Widget>[
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(color: selected ? theme.colorScheme.onPrimary : dot, shape: BoxShape.circle),
              ),
              const SizedBox(width: 8),
              Text(
                name,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: selected ? theme.colorScheme.onPrimary : theme.colorScheme.onSurface,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AddChip extends StatelessWidget {
  const _AddChip({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      onTap: onTap,
      customBorder: const CircleBorder(),
      child: SizedBox(
        width: 44,
        height: 44,
        child: CustomPaint(
          painter: _DashedCirclePainter(theme.colorScheme.outlineVariant),
          child: Icon(Icons.add, size: 20, color: theme.colorScheme.onSurfaceVariant),
        ),
      ),
    );
  }
}

class _DashedCirclePainter extends CustomPainter {
  _DashedCirclePainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    final radius = size.width / 2 - 1;
    final center = Offset(size.width / 2, size.height / 2);
    const segments = 24;
    for (var i = 0; i < segments; i++) {
      if (i.isOdd) continue;
      final start = (math.pi * 2 / segments) * i;
      canvas.drawArc(Rect.fromCircle(center: center, radius: radius), start, math.pi * 2 / segments, false, paint);
    }
  }

  @override
  bool shouldRepaint(_DashedCirclePainter old) => old.color != color;
}

/// The relay's real state, and nothing it does not know: no device count.
class ConnectionPill extends StatelessWidget {
  const ConnectionPill({super.key, required this.online, required this.l10n, this.onTap});

  final bool online;
  final L10n l10n;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bg = online ? nabdMint : theme.colorScheme.errorContainer;
    final ink = online ? nabdMintInk : theme.colorScheme.onErrorContainer;
    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Container(width: 7, height: 7, decoration: BoxDecoration(color: ink, shape: BoxShape.circle)),
              const SizedBox(width: 8),
              Text(
                online ? l10n.connectedViaRelay : l10n.notConnected,
                style: TextStyle(fontSize: 12.5, color: ink, fontWeight: FontWeight.w600),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One conversation: flat on the cream, tinted avatar, the last thing said, and
/// on the other side the day and a filled count when it is unread.
class ChatRow extends StatelessWidget {
  const ChatRow({super.key, required this.chat, required this.l10n, required this.onTap});

  final Chat chat;
  final L10n l10n;
  final VoidCallback onTap;

  static const List<Color> _tints = <Color>[
    Color(0xFFDCEFEB),
    Color(0xFFE4E3F7),
    Color(0xFFFBE6D4),
    Color(0xFFF2E7CF),
  ];

  static const List<Color> _inks = <Color>[
    Color(0xFF0B5A52),
    Color(0xFF3B3B8F),
    Color(0xFF8A4B22),
    Color(0xFF6B5A2E),
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final seed = (chat.peerIdentity ?? chat.id).hashCode.abs();
    final tint = _tints[seed % _tints.length];
    final ink = _inks[seed % _inks.length];
    final initial = chat.title.isEmpty ? '?' : chat.title.characters.first;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: <Widget>[
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(color: tint, shape: BoxShape.circle),
              alignment: Alignment.center,
              child: Text(
                initial,
                style: TextStyle(color: ink, fontSize: 19, fontWeight: FontWeight.w600),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Flexible(
                        child: Text(
                          chat.title.isEmpty ? (chat.peerIdentity ?? '') : chat.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
                        ),
                      ),
                      if (chat.muted) ...<Widget>[
                        const SizedBox(width: 6),
                        Icon(Icons.notifications_off_outlined, size: 14, color: theme.colorScheme.onSurfaceVariant),
                      ],
                    ],
                  ),
                  const SizedBox(height: 4),
                  PreviewLine(chat: chat, l10n: l10n),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: <Widget>[
                if (chat.lastMessageAt != null)
                  Text(
                    _when(chat.lastMessageAt!),
                    style: TextStyle(fontSize: 11.5, color: theme.colorScheme.onSurfaceVariant),
                  ),
                if (chat.unread > 0) ...<Widget>[
                  const SizedBox(height: 6),
                  Container(
                    constraints: const BoxConstraints(minWidth: 22),
                    height: 22,
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    decoration: BoxDecoration(color: theme.colorScheme.primary, shape: BoxShape.circle),
                    alignment: Alignment.center,
                    child: Text(
                      '${chat.unread}',
                      style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: theme.colorScheme.onPrimary),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// Today shows the time, yesterday says so, this week the weekday, older the
  /// date.
  String _when(DateTime at) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(at.year, at.month, at.day);
    final diff = today.difference(day).inDays;
    if (diff <= 0) {
      return '${at.hour.toString().padLeft(2, '0')}:${at.minute.toString().padLeft(2, '0')}';
    }
    if (diff == 1) return l10n.yesterday;
    if (diff < 7) return l10n.weekdayName(at.weekday);
    return '${at.day}/${at.month}';
  }
}

/// The last thing said, in the words the chat screen uses for it.
class PreviewLine extends StatelessWidget {
  const PreviewLine({super.key, required this.chat, required this.l10n});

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
        style: TextStyle(fontSize: 13.5, color: subtle),
      );
    }
    if (preview.locked) {
      return Row(
        children: <Widget>[
          Icon(Icons.lock_outline, size: 14, color: theme.colorScheme.primary),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              l10n.capsuleLockedUntil(_unlockLabel(preview.capsuleUnlockAt!)),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 13.5, color: theme.colorScheme.primary),
            ),
          ),
        ],
      );
    }
    if (preview.deleted) {
      return Text(
        l10n.deletedMessage,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 13.5, color: subtle, fontStyle: FontStyle.italic),
      );
    }
    if (preview.kind == 'call') {
      final call = CallRow.parse(preview.body);
      if (call != null) {
        final colour = call.missedLike ? nabdClay : subtle;
        return Row(
          children: <Widget>[
            Icon(
              call.missedLike
                  ? Icons.call_missed
                  : call.outgoing
                      ? Icons.call_made
                      : Icons.call_received,
              size: 14,
              color: colour,
            ),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                call.label(l10n),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13.5, color: colour),
              ),
            ),
          ],
        );
      }
    }
    final IconData? icon = switch (preview.kind) {
      'voice' => Icons.mic_none,
      'image' => Icons.image_outlined,
      'video' => Icons.videocam_outlined,
      'file' => Icons.attach_file,
      _ => null,
    };
    final String text = switch (preview.kind) {
      'voice' => preview.durationMs == null
          ? l10n.voiceNote
          : '${l10n.voiceNote} · ${_duration(preview.durationMs!)}',
      'image' => l10n.photo,
      'video' => l10n.attachment,
      'file' => l10n.attachment,
      _ => preview.body,
    };
    return Row(
      children: <Widget>[
        if (icon != null) ...<Widget>[
          Icon(icon, size: 14, color: subtle),
          const SizedBox(width: 5),
        ],
        Flexible(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 13.5, color: subtle, height: 1.25),
          ),
        ),
        if (preview.outgoing) ...<Widget>[
          const SizedBox(width: 5),
          Icon(
            preview.status == MessageStatus.read ? Icons.done_all : Icons.done,
            size: 15,
            color: preview.status == MessageStatus.read ? theme.colorScheme.primary : subtle,
          ),
        ],
      ],
    );
  }

  /// Tomorrow morning reads better than a timestamp.
  String _unlockLabel(DateTime at) {
    final now = DateTime.now();
    final day = DateTime(at.year, at.month, at.day);
    final today = DateTime(now.year, now.month, now.day);
    final diff = day.difference(today).inDays;
    final time = '${at.hour.toString().padLeft(2, '0')}:${at.minute.toString().padLeft(2, '0')}';
    if (diff <= 0) return time;
    if (diff == 1) return l10n.tomorrowAt(time);
    return '${at.day}/${at.month} $time';
  }

  String _duration(int ms) {
    final total = (ms / 1000).round();
    final minutes = total ~/ 60;
    final seconds = (total % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }
}

class _RequestRow extends StatelessWidget {
  const _RequestRow({required this.count, required this.l10n, required this.onTap});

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
      margin: const EdgeInsets.fromLTRB(12, 24, 12, 0),
      padding: const EdgeInsets.fromLTRB(24, 28, 24, 28),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: <Widget>[
          const HeartbeatMark(size: 26),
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

/// Chats, status and settings. No calls tab: calls are not built, and a tab
/// that opens nothing would be a lie.
class NabdTabBar extends StatelessWidget {
  const NabdTabBar({super.key, required this.l10n, required this.onStatus, required this.onSettings});

  final L10n l10n;
  final VoidCallback onStatus;
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLowest,
        border: Border(top: BorderSide(color: theme.colorScheme.outlineVariant.withValues(alpha: 0.4))),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 64,
          child: Row(
            children: <Widget>[
              _TabItem(icon: Icons.chat_bubble, label: l10n.chats, selected: true, onTap: () {}),
              _TabItem(icon: Icons.donut_large, label: l10n.status, selected: false, onTap: onStatus),
              _TabItem(icon: Icons.settings_outlined, label: l10n.settings, selected: false, onTap: onSettings),
            ],
          ),
        ),
      ),
    );
  }
}

class _TabItem extends StatelessWidget {
  const _TabItem({required this.icon, required this.label, required this.selected, required this.onTap});

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = selected ? theme.colorScheme.primary : theme.colorScheme.onSurfaceVariant;
    return Expanded(
      child: InkWell(
        onTap: onTap,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Icon(icon, size: 22, color: color),
            const SizedBox(height: 4),
            Text(label, style: TextStyle(fontSize: 11.5, color: color, fontWeight: selected ? FontWeight.w600 : FontWeight.w400)),
          ],
        ),
      ),
    );
  }
}
