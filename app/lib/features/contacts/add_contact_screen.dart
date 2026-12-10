// Adding someone: show my code, or paste theirs.
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../core/crypto/bytes.dart';
import '../../core/l10n/strings.dart';
import '../../core/models/models.dart';
import '../../core/state/app_controller.dart';

/// Shows this persona's Nabd code and QR, and accepts someone else's.
class AddContactScreen extends ConsumerStatefulWidget {
  const AddContactScreen({super.key});

  @override
  ConsumerState<AddContactScreen> createState() => _AddContactScreenState();
}

class _AddContactScreenState extends ConsumerState<AddContactScreen> {
  final TextEditingController _code = TextEditingController();
  final TextEditingController _name = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _code.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    final state = ref.read(appControllerProvider);
    final services = state.services;
    final l10n = L10n(state.locale.languageCode);
    if (services == null) return;
    var value = _code.text.trim();
    // Accept a full invite link as well as a bare code.
    final uri = Uri.tryParse(value);
    if (uri != null && uri.hasQuery && uri.queryParameters['nabd'] != null) {
      value = uri.queryParameters['nabd']!;
    }
    final identity = b64uDecode(value);
    if (identity.length != 32) {
      setState(() => _error = l10n.invalidCode);
      return;
    }
    final contact = Contact(
      identity: value,
      personaIndex: services.persona.index,
      name: _name.text.trim().isEmpty ? value.substring(0, 8) : _name.text.trim(),
      createdAt: DateTime.now(),
    );
    await services.db.upsertContact(contact);
    await services.messenger.ensureDirectChat(contact);
    await ref.read(appControllerProvider.notifier).refresh();
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appControllerProvider);
    final l10n = L10n(state.locale.languageCode);
    final services = state.services;
    final theme = Theme.of(context);
    final myCode = services?.identity ?? '';
    final invite = myCode.isEmpty ? '' : 'https://nabd.chat/add?nabd=$myCode';
    return Scaffold(
      appBar: AppBar(title: Text(l10n.addContact)),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: <Widget>[
          Text(l10n.myCode, style: theme.textTheme.titleLarge),
          const SizedBox(height: 8),
          Text(l10n.myCodeBody, style: theme.textTheme.bodyMedium),
          const SizedBox(height: 16),
          if (invite.isNotEmpty)
            Center(
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
                child: QrImageView(data: invite, size: 200, backgroundColor: Colors.white),
              ),
            ),
          const SizedBox(height: 16),
          SelectableText(
            myCode,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: myCode.isEmpty
                ? null
                : () async {
                    await Clipboard.setData(ClipboardData(text: invite));
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l10n.copied)));
                  },
            icon: const Icon(Icons.copy),
            label: Text(l10n.copy),
          ),
          const Divider(height: 48),
          Text(l10n.pasteCode, style: theme.textTheme.titleMedium),
          const SizedBox(height: 12),
          TextField(
            controller: _name,
            decoration: InputDecoration(labelText: l10n.displayName),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _code,
            minLines: 1,
            maxLines: 3,
            decoration: InputDecoration(labelText: l10n.pasteCode),
          ),
          if (_error != null) ...<Widget>[
            const SizedBox(height: 12),
            Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
          ],
          const SizedBox(height: 16),
          FilledButton(onPressed: _add, child: Text(l10n.addAction)),
        ],
      ),
    );
  }
}
