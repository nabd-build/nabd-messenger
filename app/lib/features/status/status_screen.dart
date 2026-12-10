// Status: short updates that live for 24 hours and go to your contacts.
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/l10n/strings.dart';
import '../../core/models/models.dart';
import '../../core/state/app_controller.dart';

class StatusScreen extends ConsumerStatefulWidget {
  const StatusScreen({super.key});

  @override
  ConsumerState<StatusScreen> createState() => _StatusScreenState();
}

class _StatusScreenState extends ConsumerState<StatusScreen> {
  final TextEditingController _body = TextEditingController();
  List<Map<String, Object?>> _statuses = const <Map<String, Object?>>[];
  List<Contact> _contacts = const <Contact>[];
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final services = ref.read(appControllerProvider).services;
    if (services == null) return;
    final now = DateTime.now();
    // Nothing expired is shown, and nothing expired is kept.
    await services.db.purgeExpiredStatuses(now);
    final statuses = await services.db.statuses(services.persona.index, now: now);
    final contacts = await services.db.contacts(personaIndex: services.persona.index);
    if (!mounted) return;
    setState(() {
      _statuses = statuses;
      _contacts = contacts;
    });
  }

  Future<void> _post() async {
    final services = ref.read(appControllerProvider).services;
    final body = _body.text.trim();
    if (services == null || body.isEmpty || _busy) return;
    setState(() => _busy = true);
    try {
      await services.messenger.postStatus(body: body);
      _body.clear();
      await _load();
    } on Object catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
    if (mounted) setState(() => _busy = false);
  }

  String _authorName(String identity, L10n l10n) {
    final services = ref.read(appControllerProvider).services;
    if (services != null && identity == services.identity) return l10n.you;
    for (final contact in _contacts) {
      if (contact.identity == identity) return contact.name.isEmpty ? identity : contact.name;
    }
    return identity;
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appControllerProvider);
    final l10n = L10n(state.locale.languageCode);
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.status)),
      body: Column(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: TextField(
                    controller: _body,
                    decoration: InputDecoration(hintText: l10n.messageHint),
                    onSubmitted: (_) => _post(),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton(
                  tooltip: l10n.send,
                  icon: const Icon(Icons.send),
                  onPressed: _post,
                ),
              ],
            ),
          ),
          if (_busy) const LinearProgressIndicator(),
          Expanded(
            child: _statuses.isEmpty
                ? Center(child: Text(l10n.status))
                : ListView.separated(
                    itemCount: _statuses.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (context, index) {
                      final row = _statuses[index];
                      final author = row['author_identity'] as String? ?? '';
                      final createdAt = (row['created_at'] as num?)?.toInt();
                      final when = createdAt == null
                          ? ''
                          : DateTime.fromMillisecondsSinceEpoch(createdAt).toLocal().toString().split('.').first;
                      final media = row['media'] as String?;
                      final kind = row['kind'] as String? ?? 'text';
                      return ListTile(
                        leading: CircleAvatar(child: Text(_authorName(author, l10n).characters.first)),
                        title: Text(_authorName(author, l10n)),
                        subtitle: Text(
                          <String>[
                            (row['body'] as String? ?? ''),
                            if (media != null) '[$kind] ${(jsonDecode(media) as Map<String, dynamic>)['name'] ?? ''}',
                            when,
                          ].where((line) => line.isNotEmpty).join('\n'),
                          style: theme.textTheme.bodyMedium,
                        ),
                        isThreeLine: true,
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
