// One conversation. Everything the user does with messages happens here.
import 'dart:async';

import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/call/call_row.dart';
import '../../core/l10n/strings.dart';
import '../../core/media/voice_note.dart';
import '../../core/platform/location.dart';
import '../../core/safety/capsule_lock.dart';
import '../../core/safety/place.dart';
import '../../core/safety/tone_guard.dart';
import '../../core/models/models.dart';
import '../../core/state/app_controller.dart';
import '../../core/state/services.dart';
import '../../core/sync/messenger.dart';
import '../../core/theme/theme.dart';
import '../call/call_screen.dart';

/// What the person chose when Tone Guard offered to hold the message.
enum _ToneChoice { anyway, wait, soften }

/// A single chat.
class ChatScreen extends ConsumerStatefulWidget {
  const ChatScreen({super.key, required this.chatId});

  final String chatId;

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen> {
  final TextEditingController _input = TextEditingController();
  final ScrollController _scroll = ScrollController();
  List<Message> _messages = const <Message>[];
  Chat? _chat;
  bool _peerTyping = false;
  String? _replyTo;
  Urgency _urgency = Urgency.normal;
  StreamSubscription<MessengerEvent>? _sub;
  Timer? _typingTimer;
  Timer? _unlockTimer;
  Map<String, Map<String, Object?>> _capsules = const <String, Map<String, Object?>>{};
  bool _sentTyping = false;
  final VoiceRecorder _recorder = VoiceRecorder();
  final VoicePlayer _voicePlayer = VoicePlayer();
  bool _recording = false;
  final LocationService _location = LocationService();
  Fix? _fix;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
    // A capsule that unlocks while the chat is open turns readable on its own.
    _unlockTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
    final services = ref.read(appControllerProvider).services;
    _sub = services?.messenger.events.listen((event) {
      if (event is MessageEvent && event.chatId == widget.chatId) {
        unawaited(_load());
      } else if (event is TypingEvent && event.chatId == widget.chatId) {
        if (mounted) setState(() => _peerTyping = event.typing);
      }
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    _typingTimer?.cancel();
    _unlockTimer?.cancel();
    unawaited(_recorder.dispose());
    unawaited(_voicePlayer.dispose());
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// Records a voice note, then sends it as a sealed attachment. Tapping again
  /// while recording stops and sends.
  Future<void> _toggleRecording() async {
    final services = ref.read(appControllerProvider).services;
    final chat = _chat;
    if (services == null || chat == null) return;
    if (_recording) {
      final take = await _recorder.stop();
      if (!mounted) return;
      setState(() => _recording = false);
      if (take == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Nothing was recorded')),
        );
        return;
      }
      try {
        await services.messenger.sendAttachment(
          chat: chat,
          kind: MessageKind.voice,
          bytes: take.bytes,
          mimeType: take.mimeType,
          fileName: take.fileName,
          durationMs: take.durationMs,
        );
      } on Object catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
        }
      }
      await _load();
      return;
    }
    final started = await _recorder.start();
    if (!mounted) return;
    if (!started) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('The microphone is needed for a voice note')),
      );
      return;
    }
    setState(() => _recording = true);
  }

  /// Downloads, decrypts and plays one voice note.
  Future<void> _playVoice(Message message) async {
    final services = ref.read(appControllerProvider).services;
    final media = message.media;
    if (services == null || media == null) return;
    try {
      final bytes = await services.messenger.openAttachment(media);
      final ok = await _voicePlayer.play(bytes);
      if (!ok && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('This device cannot play that note')),
        );
      }
    } on Object catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
      }
    }
  }

  Future<void> _load() async {
    final services = ref.read(appControllerProvider).services;
    if (services == null) return;
    final chat = await services.db.chat(widget.chatId);
    final messages = await services.db.messages(widget.chatId, limit: 200);
    final capsules = await services.db.capsulesForChat(widget.chatId);
    // A place-locked capsule needs a fix; ask only when one is actually in the
    // chat, so an ordinary conversation never triggers a location prompt.
    final needsPlace = capsules.any((row) => row['mode'] == 'place' || row['mode'] == 'both');
    if (needsPlace && _fix == null) {
      _fix = await _location.current();
    }
    if (!mounted) return;
    setState(() {
      _chat = chat;
      _messages = messages.reversed.toList();
      _capsules = <String, Map<String, Object?>>{
        for (final row in capsules) row['message_id'] as String: row,
      };
    });
    if (chat != null) {
      await services.messenger.markRead(chat);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.jumpTo(_scroll.position.maxScrollExtent);
      }
    });
  }

  Future<void> _send() async {
    final text = _input.text.trim();
    if (text.isEmpty) return;
    final state = ref.read(appControllerProvider);
    final services = state.services;
    final chat = _chat;
    if (services == null || chat == null) return;
    final l10n = L10n(state.locale.languageCode);

    // Tone Guard: opt-in, on this phone, before anything is queued.
    DateTime? notBefore;
    if (state.toneGuard && checkTone(text).flagged) {
      final choice = await _toneChoice(l10n, canWait: !chat.isGroup);
      if (choice == null) return;
      if (choice == _ToneChoice.soften) {
        final softened = soften(text);
        _input.text = softened;
        _input.selection = TextSelection.collapsed(offset: softened.length);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l10n.toneSoftened)));
        }
        return;
      }
      if (choice == _ToneChoice.wait) {
        notBefore = DateTime.now().add(const Duration(seconds: 30));
      }
    }

    _input.clear();
    final replyTo = _replyTo;
    setState(() => _replyTo = null);
    try {
      if (chat.isGroup) {
        await services.messenger.sendGroupText(chat: chat, body: text);
      } else {
        final message = await services.messenger.sendText(
          chat: chat,
          body: text,
          replyTo: replyTo,
          urgency: _urgency,
          notBefore: notBefore,
        );
        if (notBefore != null && mounted) _showWaiting(l10n, services, message.id);
      }
    } on Object catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
      }
    }
    await _load();
  }

  /// The 30-second hold: the message is in the outbox but not sent, and this
  /// bar is the only thing keeping it alive. Cancel drops it entirely.
  void _showWaiting(L10n l10n, Services services, String messageId) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(l10n.toneWaiting),
        duration: const Duration(seconds: 30),
        action: SnackBarAction(
          label: l10n.cancel,
          onPressed: () async {
            final dropped = await services.messenger.cancelPendingSend(messageId);
            if (!mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(dropped ? l10n.toneCancelled : l10n.toneSent)),
            );
            await _load();
          },
        ),
      ),
    );
  }

  Future<_ToneChoice?> _toneChoice(L10n l10n, {required bool canWait}) => showDialog<_ToneChoice>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(l10n.toneGuard),
          content: Text(l10n.toneGuardFlagged),
          actions: <Widget>[
            TextButton(onPressed: () => Navigator.of(context).pop(_ToneChoice.soften), child: Text(l10n.toneSoften)),
            if (canWait)
              TextButton(onPressed: () => Navigator.of(context).pop(_ToneChoice.wait), child: Text(l10n.toneWait)),
            FilledButton(onPressed: () => Navigator.of(context).pop(_ToneChoice.anyway), child: Text(l10n.toneSendAnyway)),
          ],
        ),
      );

  /// Picks one file and sends it as an attachment. Nothing leaves the device
  /// unsealed: the messenger encrypts the bytes and uploads the sealed blob.
  Future<void> _pickAndSend() async {
    final services = ref.read(appControllerProvider).services;
    final chat = _chat;
    if (services == null || chat == null) return;
    final picked = await FilePicker.pickFiles();
    if (picked.isEmpty) return;
    final file = picked.first;
    final bytes = await file.xFile.readAsBytes();
    final name = file.name;
    final extension = file.extension?.toLowerCase() ?? '';
    final kind = switch (extension) {
      'jpg' || 'jpeg' || 'png' || 'gif' || 'webp' || 'heic' => MessageKind.image,
      'mp4' || 'mov' || 'mkv' || 'webm' => MessageKind.video,
      'm4a' || 'mp3' || 'ogg' || 'opus' || 'wav' => MessageKind.voice,
      _ => MessageKind.file,
    };
    const mime = <String, String>{
      'jpg': 'image/jpeg',
      'jpeg': 'image/jpeg',
      'png': 'image/png',
      'gif': 'image/gif',
      'webp': 'image/webp',
      'mp4': 'video/mp4',
      'mov': 'video/quicktime',
      'mp3': 'audio/mpeg',
      'm4a': 'audio/mp4',
      'ogg': 'audio/ogg',
      'wav': 'audio/wav',
      'pdf': 'application/pdf',
    };
    try {
      if (chat.isGroup) {
        throw StateError('attachments to groups are not implemented yet');
      }
      await services.messenger.sendAttachment(
        chat: chat,
        kind: kind,
        bytes: bytes,
        mimeType: mime[extension] ?? 'application/octet-stream',
        fileName: name,
      );
    } on Object catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
    await _load();
  }

  void _onChanged(String value) {
    final services = ref.read(appControllerProvider).services;
    final chat = _chat;
    if (services == null || chat == null) return;
    // Typing notices are direct-chat only, so a group does not send them.
    if (chat.peerIdentity == null) return;
    if (!_sentTyping && value.isNotEmpty) {
      _sentTyping = true;
      unawaited(services.messenger.sendTyping(chat, true));
    }
    _typingTimer?.cancel();
    _typingTimer = Timer(const Duration(seconds: 3), () {
      _sentTyping = false;
      unawaited(services.messenger.sendTyping(chat, false));
    });
  }

  /// Starts a call with the other side of this chat and shows the call screen.
  Future<void> _startCall(Chat chat, L10n l10n) async {
    final services = ref.read(appControllerProvider).services;
    if (services == null) return;
    if (services.calls.state.busy) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l10n.callOneAtATime)));
      return;
    }
    unawaited(services.calls.dial(chat));
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const CallScreen()));
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appControllerProvider);
    final l10n = L10n(state.locale.languageCode);
    final services = state.services;
    final chat = _chat;
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(chat == null || chat.title.isEmpty ? l10n.chats : chat.title),
            if (_peerTyping)
              Text(l10n.typing, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.primary)),
          ],
        ),
        actions: <Widget>[
          if (chat != null && chat.peerIdentity != null)
            IconButton(
              tooltip: l10n.call,
              icon: const Icon(Icons.call_outlined),
              onPressed: () => _startCall(chat, l10n),
            ),
          if (chat != null && chat.peerIdentity != null)
            IconButton(
              tooltip: l10n.emergencyContact,
              icon: const Icon(Icons.person_outline),
              onPressed: () => _openContactCard(chat, l10n),
            ),
          IconButton(
            tooltip: l10n.disappearing,
            icon: const Icon(Icons.timer_outlined),
            onPressed: chat == null ? null : () => _pickDisappearing(chat, l10n),
          ),
        ],
      ),
      body: Column(
        children: <Widget>[
          Expanded(
            child: _messages.isEmpty
                ? Center(child: Text(l10n.noChatsBody, textAlign: TextAlign.center))
                : ListView.builder(
                    controller: _scroll,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    itemCount: _messages.length,
                    itemBuilder: (context, index) {
                      final message = _messages[index];
                      if (message.kind == MessageKind.call) {
                        final row = CallRow.parse(message.body);
                        if (row != null) return _CallBubble(row: row, l10n: l10n);
                      }
                      return _Bubble(
                        message: message,
                        capsule: _capsules[message.id],
                        l10n: l10n,
                        onLongPress: () => _showActions(message, chat, l10n),
                        fix: _fix,
                        onPlayVoice: () => _playVoice(message),
                        loadMedia: services == null
                            ? null
                            : () => services.messenger.openAttachment(message.media!),
                        onOpenMedia: services == null
                            ? null
                            : () async {
                                final media = message.media;
                                if (media == null) return;
                                final bytes = await services.messenger.openAttachment(media);
                                if (!context.mounted) return;
                                final messenger = ScaffoldMessenger.of(context);
                                messenger.showSnackBar(
                                  SnackBar(content: Text('${media['name'] ?? ''} (${bytes.length} bytes)')),
                                );
                              },
                      );
                    },
                  ),
          ),
          if (_replyTo != null)
            Container(
              color: theme.colorScheme.surfaceContainerHighest,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                children: <Widget>[
                  const Icon(Icons.reply, size: 16),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _messages.firstWhere((m) => m.id == _replyTo, orElse: () => _messages.last).body,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  IconButton(icon: const Icon(Icons.close, size: 18), onPressed: () => setState(() => _replyTo = null)),
                ],
              ),
            ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: <Widget>[
                  IconButton(
                    tooltip: l10n.attachment,
                    icon: const Icon(Icons.attach_file),
                    onPressed: _pickAndSend,
                  ),
                  IconButton(
                    tooltip: _recording ? 'Stop and send' : 'Voice note',
                    icon: Icon(_recording ? Icons.stop_circle : Icons.mic_none),
                    color: _recording ? theme.colorScheme.error : null,
                    onPressed: chat == null ? null : _toggleRecording,
                  ),
                  IconButton(
                    tooltip: l10n.capsule,
                    icon: const Icon(Icons.lock_clock),
                    onPressed: chat == null ? null : () => _sendCapsule(chat, l10n),
                  ),
                  PopupMenuButton<Urgency>(
                    tooltip: l10n.important,
                    initialValue: _urgency,
                    onSelected: (value) => setState(() => _urgency = value),
                    itemBuilder: (context) => <PopupMenuEntry<Urgency>>[
                      PopupMenuItem<Urgency>(value: Urgency.normal, child: Text(l10n.normal)),
                      PopupMenuItem<Urgency>(value: Urgency.important, child: Text(l10n.important)),
                      PopupMenuItem<Urgency>(value: Urgency.urgent, child: Text(l10n.urgent)),
                    ],
                    child: Icon(
                      _urgency == Urgency.urgent
                          ? Icons.priority_high
                          : _urgency == Urgency.important
                              ? Icons.label_important_outline
                              : Icons.more_horiz,
                      color: _urgency == Urgency.normal ? null : theme.colorScheme.primary,
                    ),
                  ),
                  Expanded(
                    child: TextField(
                      controller: _input,
                      onChanged: _onChanged,
                      minLines: 1,
                      maxLines: 5,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _send(),
                      decoration: InputDecoration(hintText: l10n.messageHint),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    onPressed: _send,
                    icon: const Icon(Icons.send),
                    tooltip: l10n.send,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Sends the text in the box as a capsule that stays hidden until the chosen
  /// time, until the receiver is at the chosen place, or both. A direct chat
  /// only: a group capsule would need every member's copy to unlock together,
  /// which the group path does not carry yet.
  Future<void> _sendCapsule(Chat chat, L10n l10n) async {
    final services = ref.read(appControllerProvider).services;
    if (services == null) return;
    final body = _input.text.trim();
    if (chat.isGroup) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l10n.capsuleGroupUnsupported)));
      return;
    }
    if (body.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l10n.capsuleHint)));
      return;
    }
    final options = <({String mode, Duration? after, String label})>[
      (mode: 'time', after: const Duration(hours: 1), label: '1 h'),
      (mode: 'time', after: const Duration(days: 1), label: '24 h'),
      (mode: 'time', after: const Duration(days: 7), label: '7 d'),
      (mode: 'time', after: const Duration(days: 30), label: '30 d'),
      (mode: 'place', after: null, label: l10n.capsuleHere),
      (mode: 'both', after: const Duration(days: 1), label: l10n.capsuleHereAfterDay),
    ];
    final chosen = await showModalBottomSheet<({String mode, Duration? after})>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            ListTile(title: Text(l10n.capsule), subtitle: Text(l10n.capsuleNote)),
            for (final option in options)
              ListTile(
                leading: Icon(capsuleModeIcon(option.mode)),
                title: Text(option.mode == 'time' ? '${l10n.unlocksIn} ${option.label}' : option.label),
                subtitle: option.mode == 'time' ? null : Text(l10n.capsuleHereNote),
                onTap: () => Navigator.of(context).pop((mode: option.mode, after: option.after)),
              ),
          ],
        ),
      ),
    );
    if (chosen == null) return;
    Place? place;
    if (chosen.mode != 'time') {
      final fix = _fix ?? await _location.current();
      if (!mounted) return;
      if (fix == null) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l10n.capsuleNoLocation)));
        return;
      }
      _fix = fix;
      place = Place(
        lat: fix.lat,
        lon: fix.lon,
        radiusMeters: Place.defaultRadiusMeters,
        label: l10n.here,
      );
    }
    _input.clear();
    try {
      await services.messenger.sendCapsule(
        chat: chat,
        body: body,
        unlockAt: chosen.after == null ? null : DateTime.now().add(chosen.after!),
        mode: chosen.mode,
        place: place,
      );
    } on Object catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
    await _load();
  }

  /// The contact card for a 1:1 chat: emergency contact, block, and the
  /// safety number. Emergency contacts are the only people whose `important`
  /// messages break through quiet hours.
  Future<void> _openContactCard(Chat chat, L10n l10n) async {
    final services = ref.read(appControllerProvider).services;
    final peer = chat.peerIdentity;
    if (services == null || peer == null) return;
    final contact = await services.db.contact(peer, services.persona.index);
    if (contact == null || !mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setSheet) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              ListTile(
                leading: const Icon(Icons.person_outline),
                title: Text(contact.name.isEmpty ? peer : contact.name),
                subtitle: Text(l10n.safetyNumber),
              ),
              SwitchListTile(
                secondary: const Icon(Icons.emergency_outlined),
                title: Text(l10n.emergencyContact),
                subtitle: Text(l10n.emergencyContactBody),
                value: contact.emergency,
                onChanged: (value) async {
                  await services.db.setContactFlag(peer, services.persona.index, 'emergency', value);
                  setSheet(() {});
                  await ref.read(appControllerProvider.notifier).refresh();
                },
              ),
              SwitchListTile(
                secondary: const Icon(Icons.block),
                title: Text(l10n.block),
                value: contact.blocked,
                onChanged: (value) async {
                  await services.db.setContactFlag(peer, services.persona.index, 'blocked', value);
                  setSheet(() {});
                  await ref.read(appControllerProvider.notifier).refresh();
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _pickDisappearing(Chat chat, L10n l10n) async {
    final services = ref.read(appControllerProvider).services;
    if (services == null) return;
    const options = <int>[0, 3600, 86400, 604800];
    final chosen = await showModalBottomSheet<int>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            ListTile(title: Text(l10n.disappearing)),
            for (final seconds in options)
              ListTile(
                title: Text(switch (seconds) {
                  0 => l10n.off,
                  3600 => '1 h',
                  86400 => '24 h',
                  _ => '7 d',
                }),
                trailing: chat.disappearingSeconds == seconds ? const Icon(Icons.check) : null,
                onTap: () => Navigator.of(context).pop(seconds),
              ),
          ],
        ),
      ),
    );
    if (chosen == null) return;
    await services.db.updateChat(chat.id, <String, Object?>{'disappearing_seconds': chosen});
    await _load();
  }

  Future<void> _showActions(Message message, Chat? chat, L10n l10n) async {
    final services = ref.read(appControllerProvider).services;
    if (services == null || chat == null) return;
    // A reaction, an edit and a delete for everybody are direct-chat only: a
    // group carries none of them yet, so the menu does not offer them there
    // instead of offering something that would do nothing.
    final direct = chat.peerIdentity != null;
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            ListTile(
              title: Text(l10n.reply),
              leading: const Icon(Icons.reply),
              onTap: () => Navigator.of(context).pop('reply'),
            ),
            if (direct)
              ListTile(
                title: Text('👍 ❤️ 😂'),
                leading: const Icon(Icons.emoji_emotions_outlined),
                onTap: () => Navigator.of(context).pop('react:👍'),
              ),
            if (direct && message.outgoing && message.kind == MessageKind.text)
              ListTile(
                title: Text(l10n.edit),
                leading: const Icon(Icons.edit_outlined),
                onTap: () => Navigator.of(context).pop('edit'),
              ),
            if (direct && message.outgoing)
              ListTile(
                title: Text(l10n.deleteForEveryone),
                leading: const Icon(Icons.delete_outline),
                onTap: () => Navigator.of(context).pop('delete'),
              ),
            ListTile(
              title: Text(l10n.forward),
              leading: const Icon(Icons.forward),
              onTap: () => Navigator.of(context).pop('forward'),
            ),
            ListTile(
              title: Text(message.starred ? l10n.unstar : l10n.star),
              leading: const Icon(Icons.star_outline),
              onTap: () => Navigator.of(context).pop('star'),
            ),
          ],
        ),
      ),
    );
    if (action == null) return;
    if (action == 'reply') {
      setState(() => _replyTo = message.id);
    } else if (action.startsWith('react:')) {
      await services.messenger.sendReaction(chat: chat, message: message, emoji: action.substring(6));
    } else if (action == 'delete') {
      await services.messenger.deleteMessage(chat: chat, message: message);
    } else if (action == 'forward') {
      final chats = await services.db.chats(personaIndex: chat.personaIndex);
      if (!mounted) return;
      final target = await showDialog<Chat>(
        context: context,
        builder: (context) => SimpleDialog(
          title: Text(l10n.pickChat),
          children: <Widget>[
            for (final candidate in chats)
              SimpleDialogOption(
                onPressed: () => Navigator.of(context).pop(candidate),
                child: ListTile(
                  leading: CircleAvatar(
                    child: Text(candidate.title.isEmpty ? '?' : candidate.title.characters.first),
                  ),
                  title: Text(candidate.title.isEmpty ? l10n.noChats : candidate.title),
                ),
              ),
          ],
        ),
      );
      if (target != null) {
        await services.messenger.forwardMessage(target: target, source: message);
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l10n.forwarded)));
      }
    } else if (action == 'star') {
      await services.db.toggleStar(message.id, !message.starred);
    } else if (action == 'edit') {
      if (!mounted) return;
      final controller = TextEditingController(text: message.body);
      final edited = await showDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(l10n.edit),
          content: TextField(controller: controller, autofocus: true),
          actions: <Widget>[
            TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(l10n.cancel)),
            FilledButton(onPressed: () => Navigator.of(context).pop(controller.text), child: Text(l10n.save)),
          ],
        ),
      );
      if (edited != null && edited.trim().isNotEmpty) {
        await services.messenger.editMessage(chat: chat, message: message, body: edited.trim());
      }
    }
    await _load();
  }
}

/// A received photo, decrypted on demand and kept for as long as the bubble is
/// on screen. Nothing is cached to disk.
class _Thumb extends StatefulWidget {
  const _Thumb({required this.load});

  final Future<Uint8List> Function() load;

  @override
  State<_Thumb> createState() => _ThumbState();
}

class _ThumbState extends State<_Thumb> {
  late final Future<Uint8List> _bytes = widget.load();

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Uint8List>(
      future: _bytes,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const Icon(Icons.broken_image_outlined, size: 32);
        }
        if (!snapshot.hasData) {
          return const SizedBox(
            width: 120,
            height: 90,
            child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
          );
        }
        return ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: Image.memory(snapshot.data!, width: 200, fit: BoxFit.cover),
        );
      },
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({
    required this.message,
    required this.l10n,
    required this.onLongPress,
    this.capsule,
    this.onOpenMedia,
    this.loadMedia,
    this.fix,
    this.onPlayVoice,
  });

  final Message message;
  final Map<String, Object?>? capsule;
  final L10n l10n;
  final VoidCallback onLongPress;
  final Future<void> Function()? onOpenMedia;
  final Future<Uint8List> Function()? loadMedia;

  /// Where the device was when this chat was loaded, for a place capsule.
  final Fix? fix;
  final VoidCallback? onPlayVoice;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final mine = message.outgoing;
    final bubbleColor = mine ? theme.colorScheme.primaryContainer : theme.colorScheme.surfaceContainerHighest;
    final textColor = mine ? theme.colorScheme.onPrimaryContainer : theme.colorScheme.onSurface;
    return Align(
      alignment: mine ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
      child: Container(
        constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.78),
        margin: const EdgeInsets.symmetric(vertical: 3),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(color: bubbleColor, borderRadius: BorderRadius.circular(16)),
        child: InkWell(
          onLongPress: onLongPress,
          onTap: message.media == null || onOpenMedia == null ? null : () => onOpenMedia!(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              if (message.deleted)
                Text(l10n.deletedMessage, style: TextStyle(color: textColor, fontStyle: FontStyle.italic))
              else if (capsule != null && capsuleLocked(capsule!, fix: fix))
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(Icons.lock_outline, size: 18, color: textColor),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        capsuleLockLabel(capsule!, l10n, fix: fix),
                        style: TextStyle(color: textColor, fontStyle: FontStyle.italic),
                      ),
                    ),
                  ],
                )
              else ...<Widget>[
                if (message.kind == MessageKind.image && message.media != null && loadMedia != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: _Thumb(load: loadMedia!),
                  ),
                if (message.kind == MessageKind.voice && message.media != null)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      IconButton(
                        tooltip: 'Play',
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.play_arrow),
                        color: textColor,
                        onPressed: onPlayVoice,
                      ),
                      Text(
                        _durationLabel(message.media!['duration_ms']),
                        style: TextStyle(color: textColor, fontFeatures: const <FontFeature>[FontFeature.tabularFigures()]),
                      ),
                    ],
                  )
                else if (message.kind != MessageKind.text && message.media != null)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Icon(
                        switch (message.kind) {
                          MessageKind.image => Icons.image_outlined,
                          MessageKind.video => Icons.videocam_outlined,
                          _ => Icons.insert_drive_file_outlined,
                        },
                        size: 18,
                        color: textColor,
                      ),
                      const SizedBox(width: 6),
                      Flexible(child: Text(message.media!['name'] as String? ?? '', style: TextStyle(color: textColor))),
                    ],
                  ),
                if (message.body.isNotEmpty)
                  Text(message.body, style: TextStyle(color: textColor, fontSize: 16)),
              ],
              const SizedBox(height: 4),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  if (message.urgency != Urgency.normal)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: 4),
                      child: Icon(Icons.priority_high, size: 12, color: theme.colorScheme.error),
                    ),
                  Text(
                    _clock(message.sentAt),
                    style: theme.textTheme.labelSmall?.copyWith(color: textColor.withValues(alpha: 0.7)),
                  ),
                  if (message.editedAt != null)
                    Text(' · ${l10n.edited}', style: theme.textTheme.labelSmall?.copyWith(color: textColor.withValues(alpha: 0.7))),
                  if (mine) ...<Widget>[
                    const SizedBox(width: 4),
                    Icon(
                      switch (message.status) {
                        MessageStatus.pending => Icons.schedule,
                        MessageStatus.sent => Icons.check,
                        MessageStatus.delivered => Icons.done_all,
                        MessageStatus.read => Icons.done_all,
                        MessageStatus.failed => Icons.error_outline,
                      },
                      size: 14,
                      color: message.status == MessageStatus.read
                          ? theme.colorScheme.primary
                          : textColor.withValues(alpha: 0.7),
                    ),
                  ],
                ],
              ),
              if (message.reactions.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    message.reactions.entries
                        .map((e) => '${e.key} ${e.value.length > 1 ? e.value.length : ''}'.trim())
                        .join('  '),
                    style: theme.textTheme.labelMedium,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  String _clock(DateTime? at) {
    if (at == null) return '';
    final local = at.toLocal();
    return '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
  }
}


/// "1:05" for a voice note, from the duration stored in its media map.
String _durationLabel(Object? value) {
  final ms = value is num ? value.toInt() : 0;
  final total = (ms / 1000).round();
  final minutes = total ~/ 60;
  final seconds = total % 60;
  return '$minutes:${seconds.toString().padLeft(2, '0')}';
}

/// A finished call, shown in the conversation the way a person reads it: who
/// called whom, whether it was answered, and how long it lasted. Missed and
/// failed calls are the only rows drawn in clay.
class _CallBubble extends StatelessWidget {
  const _CallBubble({required this.row, required this.l10n});

  final CallRow row;
  final L10n l10n;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colour = row.missedLike ? nabdClay : theme.colorScheme.onSurfaceVariant;
    final icon = row.failed
        ? Icons.call_end
        : row.outgoing
            ? Icons.call_made
            : Icons.call_received;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          Icon(icon, size: 15, color: colour),
          const SizedBox(width: 6),
          Text(row.label(l10n), style: TextStyle(fontSize: 12.5, color: colour)),
          if (row.seconds > 0) ...<Widget>[
            const SizedBox(width: 6),
            Text(row.durationLabel, style: TextStyle(fontSize: 12.5, color: colour)),
          ],
        ],
      ),
    );
  }
}
