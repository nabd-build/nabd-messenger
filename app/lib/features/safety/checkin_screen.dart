// Safety check-ins: start one, confirm one, and see what is still running.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/l10n/strings.dart';
import '../../core/models/models.dart';
import '../../core/safety/checkin.dart';
import '../../core/state/app_controller.dart';

/// The check-in screen: a form to start one, and the list of running ones.
class CheckinScreen extends ConsumerStatefulWidget {
  const CheckinScreen({super.key});

  @override
  ConsumerState<CheckinScreen> createState() => _CheckinScreenState();
}

class _CheckinScreenState extends ConsumerState<CheckinScreen> {
  final TextEditingController _note = TextEditingController();
  final Set<String> _selected = <String>{};
  List<Checkin> _running = const <Checkin>[];
  List<Contact> _contacts = const <Contact>[];
  Duration _window = const Duration(hours: 1);
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final services = ref.read(appControllerProvider).services;
    if (services == null) return;
    // A deadline that passed while the app was closed is released on open.
    await services.checkin.releaseDue();
    final running = await services.checkin.active();
    final contacts = await services.db.contacts(personaIndex: services.persona.index);
    if (!mounted) return;
    setState(() {
      _running = running;
      _contacts = contacts;
    });
  }

  Future<void> _start() async {
    final services = ref.read(appControllerProvider).services;
    final l10n = L10n(ref.read(appControllerProvider).locale.languageCode);
    if (services == null || _busy) return;
    if (_selected.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l10n.checkinNeedContact)));
      return;
    }
    setState(() => _busy = true);
    try {
      await services.checkin.create(
        deadline: DateTime.now().add(_window),
        contacts: _selected.toList(),
        note: _note.text,
      );
      _note.clear();
      _selected.clear();
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l10n.checkinStarted)));
      }
    } on Object catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _confirm(String id) async {
    final services = ref.read(appControllerProvider).services;
    if (services == null) return;
    await services.checkin.confirm(id);
    await _load();
  }

  String _nameOf(String identity) {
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
      appBar: AppBar(title: Text(l10n.checkin)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          Text(l10n.checkinBody, style: theme.textTheme.bodyMedium),
          const SizedBox(height: 16),
          if (_running.isNotEmpty) ...<Widget>[
            Text(l10n.checkinRunning, style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            for (final checkin in _running)
              Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  leading: Icon(
                    checkin.overdue ? Icons.error_outline : Icons.shield_outlined,
                    color: checkin.overdue ? theme.colorScheme.error : theme.colorScheme.primary,
                  ),
                  title: Text(
                    checkin.note.isEmpty ? l10n.checkin : checkin.note,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    '${l10n.checkinConfirmBy} ${formatCheckinTime(checkin.deadline)}'
                    '${checkin.overdue ? ' • ${l10n.checkinOverdue}' : ''}\n'
                    '${checkin.contacts.map(_nameOf).join(', ')}',
                  ),
                  isThreeLine: true,
                  trailing: FilledButton(
                    onPressed: () => _confirm(checkin.id),
                    child: Text(l10n.checkinSafe),
                  ),
                ),
              ),
            const SizedBox(height: 16),
          ] else
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Text(l10n.checkinNone, style: theme.textTheme.bodySmall),
            ),
          const Divider(),
          const SizedBox(height: 8),
          Text(l10n.checkinStart, style: theme.textTheme.titleMedium),
          const SizedBox(height: 12),
          TextField(
            controller: _note,
            maxLines: 3,
            decoration: InputDecoration(
              labelText: l10n.checkinNote,
              hintText: l10n.checkinNoteHint,
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 16),
          Text(l10n.checkinConfirmBy, style: theme.textTheme.labelLarge),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: <Widget>[
              for (final preset in const <(Duration, String)>[
                (Duration(minutes: 30), 'min30'),
                (Duration(hours: 1), 'hour1'),
                (Duration(hours: 4), 'hour4'),
                (Duration(hours: 24), 'hour24'),
              ])
                ChoiceChip(
                  label: Text(l10n.t(preset.$2)),
                  selected: _window == preset.$1,
                  onSelected: (_) => setState(() => _window = preset.$1),
                ),
            ],
          ),
          const SizedBox(height: 16),
          Text(l10n.checkinWho, style: theme.textTheme.labelLarge),
          const SizedBox(height: 8),
          if (_contacts.isEmpty)
            Text(l10n.checkinNeedContact, style: theme.textTheme.bodySmall)
          else
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: <Widget>[
                for (final contact in _contacts)
                  FilterChip(
                    label: Text(contact.name.isEmpty ? contact.identity : contact.name),
                    selected: _selected.contains(contact.identity),
                    onSelected: (on) => setState(() {
                      if (on) {
                        _selected.add(contact.identity);
                      } else {
                        _selected.remove(contact.identity);
                      }
                    }),
                  ),
              ],
            ),
          const SizedBox(height: 24),
          FilledButton.icon(
            onPressed: _busy ? null : _start,
            icon: const Icon(Icons.shield_outlined),
            label: Text(l10n.checkinStart),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}
