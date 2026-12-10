// Creating a group: name it, pick contacts, and hand out the sender key so the
// first message is readable by everyone.
import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/crypto/bytes.dart';
import '../../core/l10n/strings.dart';
import '../../core/models/models.dart';
import '../../core/state/app_controller.dart';
import '../chats/chat_screen.dart';

class NewGroupScreen extends ConsumerStatefulWidget {
  const NewGroupScreen({super.key});

  @override
  ConsumerState<NewGroupScreen> createState() => _NewGroupScreenState();
}

class _NewGroupScreenState extends ConsumerState<NewGroupScreen> {
  final TextEditingController _title = TextEditingController();
  final Set<String> _selected = <String>{};
  List<Contact> _contacts = const <Contact>[];
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final services = ref.read(appControllerProvider).services;
    if (services == null) return;
    final contacts = await services.db.contacts(personaIndex: services.persona.index);
    if (!mounted) return;
    setState(() => _contacts = contacts);
  }

  Future<void> _create() async {
    final services = ref.read(appControllerProvider).services;
    if (services == null || _busy) return;
    final title = _title.text.trim();
    if (title.isEmpty || _selected.isEmpty) return;
    setState(() => _busy = true);
    try {
      final groupId = newNabdId();
      final members = <String>[services.identity, ..._selected];
      await services.db.upsertGroup(<String, Object?>{
        'id': groupId,
        'persona_index': services.persona.index,
        'title': title,
        'members': jsonEncode(members),
        'admins': jsonEncode(<String>[services.identity]),
        'created_at': DateTime.now().millisecondsSinceEpoch,
      });
      final chat = Chat(
        id: newNabdId(),
        personaIndex: services.persona.index,
        kind: 'group',
        groupId: groupId,
        title: title,
        createdAt: DateTime.now(),
      );
      await services.db.upsertChat(chat);
      // Everyone gets the sender key before the first message, or the first
      // message arrives unreadable.
      await services.messenger.distributeSenderKey(chat: chat, members: members);
      await ref.read(appControllerProvider.notifier).refresh();
      if (!mounted) return;
      await Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(builder: (_) => ChatScreen(chatId: chat.id)),
      );
    } on Object catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appControllerProvider);
    final l10n = L10n(state.locale.languageCode);
    final canCreate = _title.text.trim().isNotEmpty && _selected.isNotEmpty && !_busy;
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.newGroup),
        actions: <Widget>[
          TextButton(
            onPressed: canCreate ? _create : null,
            child: Text(l10n.done),
          ),
        ],
      ),
      body: Column(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.all(16),
            child: TextField(
              controller: _title,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(labelText: l10n.group, hintText: l10n.newGroup),
            ),
          ),
          Expanded(
            child: _contacts.isEmpty
                ? Center(child: Text(l10n.noChatsBody))
                : ListView(
                    children: <Widget>[
                      for (final contact in _contacts)
                        CheckboxListTile(
                          value: _selected.contains(contact.identity),
                          title: Text(contact.name.isEmpty ? contact.identity : contact.name),
                          onChanged: (checked) => setState(() {
                            if (checked == true) {
                              _selected.add(contact.identity);
                            } else {
                              _selected.remove(contact.identity);
                            }
                          }),
                        ),
                    ],
                  ),
          ),
          if (_busy) const LinearProgressIndicator(),
        ],
      ),
    );
  }
}
