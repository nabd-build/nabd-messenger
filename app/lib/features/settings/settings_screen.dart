// Settings: relay, language, theme, personas, security, backup, about.
import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../core/l10n/strings.dart';
import '../../core/models/models.dart';
import '../../core/net/relay_client.dart';
import '../../core/safety/urgency.dart';
import '../../core/state/app_controller.dart';
import '../../core/sync/backup.dart';
import '../memory/memory_lane_screen.dart';
import '../selftest/self_test_screen.dart';

/// The settings screen.
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  final TextEditingController _relay = TextEditingController();
  bool _relayBusy = false;
  String? _relayMessage;
  bool _relayOk = false;

  @override
  void initState() {
    super.initState();
    final services = ref.read(appControllerProvider).services;
    _relay.text = services?.relay.baseUrl ?? '';
  }

  @override
  void dispose() {
    _relay.dispose();
    super.dispose();
  }

  Future<void> _testRelay(L10n l10n) async {
    setState(() {
      _relayBusy = true;
      _relayMessage = null;
    });
    final probe = await ref.read(appControllerProvider.notifier).setRelay(_relay.text);
    if (!mounted) return;
    setState(() {
      _relayBusy = false;
      _relayOk = probe.ok;
      _relayMessage = _describeProbe(probe, l10n);
    });
  }

  /// One line that says what the check found, in words the person can act on.
  String _describeProbe(RelayProbe probe, L10n l10n) {
    final host = probe.host ?? '';
    switch (probe.failure) {
      case RelayProbeFailure.none:
        final version = probe.version == null ? '' : ', v${probe.version}';
        return l10n.relayOkProtocol('${probe.protocol ?? supportedRelayProtocol}', version);
      case RelayProbeFailure.badAddress:
        return l10n.relayFailAddress;
      case RelayProbeFailure.dns:
        return l10n.relayFailDns(host);
      case RelayProbeFailure.timeout:
        return l10n.relayFailTimeout(host);
      case RelayProbeFailure.tls:
        return l10n.relayFailTls(host);
      case RelayProbeFailure.http:
        return l10n.relayFailHttp(probe.httpStatus ?? 0);
      case RelayProbeFailure.protocol:
        return l10n.relayFailProtocol(probe.protocol ?? 0, supportedRelayProtocol);
      case RelayProbeFailure.unhealthy:
        return l10n.relayFailUnhealthy;
      case RelayProbeFailure.network:
        return l10n.relayFailNetwork(probe.detail ?? host);
    }
  }

  /// Picks the quiet-hours window. Off clears it.
  Future<void> _pickQuietHours(L10n l10n) async {
    const options = <({int? start, int? end})>[
      (start: null, end: null),
      (start: 22 * 60, end: 7 * 60),
      (start: 23 * 60, end: 6 * 60),
      (start: 21 * 60, end: 8 * 60),
    ];
    final index = await showModalBottomSheet<int>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            ListTile(title: Text(l10n.quietHours), subtitle: Text(l10n.quietHoursBody)),
            for (var i = 0; i < options.length; i++)
              ListTile(
                title: Text(
                  options[i].start == null
                      ? l10n.off
                      : '${formatMinuteOfDay(options[i].start!)} - ${formatMinuteOfDay(options[i].end!)}',
                ),
                onTap: () => Navigator.of(context).pop(i),
              ),
          ],
        ),
      ),
    );
    if (index == null) return;
    final chosen = options[index];
    await ref.read(appControllerProvider.notifier).setQuietHours(chosen.start, chosen.end);
  }

  /// Sets the PIN that opens the decoy space instead of the real chats.
  Future<void> _setDuressPin(L10n l10n) async {
    final controller = TextEditingController();
    final pin = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.duressPin),
        content: TextField(
          controller: controller,
          keyboardType: TextInputType.number,
          obscureText: true,
          maxLength: 12,
          autofocus: true,
        ),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(l10n.cancel)),
          FilledButton(onPressed: () => Navigator.of(context).pop(controller.text), child: Text(l10n.save)),
        ],
      ),
    );
    if (pin == null || pin.length < 4) return;
    final ok = await ref.read(appControllerProvider.notifier).setDuressPin(pin);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(ok ? l10n.done : 'That PIN cannot be used here')),
    );
  }

  Future<void> _setPin(L10n l10n) async {
    final controller = TextEditingController();
    final pin = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.setPin),
        content: TextField(
          controller: controller,
          keyboardType: TextInputType.number,
          obscureText: true,
          maxLength: 12,
          autofocus: true,
        ),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(l10n.cancel)),
          FilledButton(onPressed: () => Navigator.of(context).pop(controller.text), child: Text(l10n.save)),
        ],
      ),
    );
    if (pin == null || pin.length < 4) return;
    await ref.read(appControllerProvider.notifier).enableLock(pin);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l10n.done)));
  }

  Future<void> _importBackup(L10n l10n) async {
    final services = ref.read(appControllerProvider).services;
    if (services == null) return;
    final picked = await FilePicker.pickFiles();
    if (picked.isEmpty) return;
    final path = picked.first.path;
    if (path == null || !mounted) return;
    final controller = TextEditingController();
    final passphrase = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.backupImport),
        content: TextField(
          controller: controller,
          obscureText: true,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'passphrase'),
        ),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(l10n.cancel)),
          FilledButton(onPressed: () => Navigator.of(context).pop(controller.text), child: Text(l10n.ok)),
        ],
      ),
    );
    if (passphrase == null || passphrase.isEmpty) return;
    try {
      await BackupService(db: services.db, masterSeed: services.masterSeed)
          .import(path: path, passphrase: passphrase);
      await ref.read(appControllerProvider.notifier).refresh();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l10n.done)));
    } on Object catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Future<void> _exportBackup(L10n l10n) async {
    final state = ref.read(appControllerProvider);
    final services = state.services;
    if (services == null) return;
    final controller = TextEditingController();
    final passphrase = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.backupExport),
        content: TextField(
          controller: controller,
          obscureText: true,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'passphrase'),
        ),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(l10n.cancel)),
          FilledButton(onPressed: () => Navigator.of(context).pop(controller.text), child: Text(l10n.save)),
        ],
      ),
    );
    if (passphrase == null || passphrase.length < 8) return;
    final dir = await getApplicationDocumentsDirectory();
    final stamp = DateTime.now().toUtc().toIso8601String().replaceAll(':', '-');
    final path = p.join(dir.path, 'nabd-backup-$stamp.nabd');
    final result = await BackupService(db: services.db, masterSeed: services.masterSeed)
        .export(path: path, passphrase: passphrase);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('${result.path} (${result.byteSize} bytes)')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appControllerProvider);
    final l10n = L10n(state.locale.languageCode);
    final services = state.services;
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.settings)),
      body: ListView(
        children: <Widget>[
          _Section(title: l10n.relayTitle, children: <Widget>[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Text(l10n.relayBody, style: theme.textTheme.bodySmall),
                  const SizedBox(height: 12),
                  TextField(controller: _relay, decoration: InputDecoration(labelText: l10n.relayUrl)),
                  const SizedBox(height: 8),
                  FilledButton(
                    onPressed: _relayBusy ? null : () => _testRelay(l10n),
                    child: _relayBusy
                        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                        : Text(l10n.relaySave),
                  ),
                  if (_relayMessage != null) ...<Widget>[
                    const SizedBox(height: 8),
                    Text(
                      _relayMessage!,
                      style: TextStyle(color: _relayOk ? theme.colorScheme.primary : theme.colorScheme.error),
                    ),
                  ],
                  if (state.relayLimits != null) ...<Widget>[
                    const SizedBox(height: 12),
                    Text(l10n.limitsTitle, style: theme.textTheme.titleSmall),
                    Text(
                      'TTL ${state.relayLimits!.envelopeTtl.inDays} d · '
                      'envelope ${(state.relayLimits!.maxEnvelopeBytes / 1024).round()} KiB · '
                      'blob ${(state.relayLimits!.maxBlobBytes / (1024 * 1024)).toStringAsFixed(0)} MiB · '
                      '${state.relayLimits!.ratePerMinute}/min',
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                  const SizedBox(height: 12),
                ],
              ),
            ),
          ]),
          _Section(title: l10n.settingsLanguage, children: <Widget>[
            for (final locale in L10n.supportedLocales)
              ListTile(
                title: Text(switch (locale.languageCode) {
                  'ar' => 'العربية',
                  'fr' => 'Français',
                  _ => 'English',
                }),
                trailing: state.locale.languageCode == locale.languageCode ? const Icon(Icons.check) : null,
                onTap: () => ref.read(appControllerProvider.notifier).setLocale(Locale(locale.languageCode)),
              ),
          ]),
          _Section(title: l10n.settingsTheme, children: <Widget>[
            for (final entry in <(ThemeMode, String)>[
              (ThemeMode.system, l10n.themeSystem),
              (ThemeMode.light, l10n.themeLight),
              (ThemeMode.dark, l10n.themeDark),
            ])
              ListTile(
                title: Text(entry.$2),
                trailing: state.themeMode == entry.$1 ? const Icon(Icons.check) : null,
                onTap: () => ref.read(appControllerProvider.notifier).setThemeMode(entry.$1),
              ),
          ]),
          _Section(title: l10n.personas, children: <Widget>[
            for (final Persona persona in state.personas)
              ListTile(
                leading: CircleAvatar(child: Text('${persona.index + 1}')),
                title: Text(persona.name.isEmpty ? l10n.addPersona : persona.name),
                trailing: persona.index == services?.persona.index ? const Icon(Icons.check) : null,
                onTap: () => ref.read(appControllerProvider.notifier).switchPersona(persona.index),
              ),
            ListTile(
              leading: const Icon(Icons.add),
              title: Text(l10n.addPersona),
              onTap: () async {
                final controller = TextEditingController();
                final name = await showDialog<String>(
                  context: context,
                  builder: (context) => AlertDialog(
                    title: Text(l10n.addPersona),
                    content: TextField(controller: controller, autofocus: true, decoration: InputDecoration(labelText: l10n.displayName)),
                    actions: <Widget>[
                      TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(l10n.cancel)),
                      FilledButton(onPressed: () => Navigator.of(context).pop(controller.text), child: Text(l10n.save)),
                    ],
                  ),
                );
                if (name != null && name.trim().isNotEmpty) {
                  await ref.read(appControllerProvider.notifier).addPersona(name.trim());
                }
              },
            ),
          ]),
          _Section(title: l10n.quietHours, children: <Widget>[
            ListTile(
              leading: const Icon(Icons.nightlight_outlined),
              title: Text(l10n.quietHours),
              subtitle: Text(
                services == null || services.persona.quietStart == null || services.persona.quietEnd == null
                    ? l10n.off
                    : '${formatMinuteOfDay(services.persona.quietStart!)} - ${formatMinuteOfDay(services.persona.quietEnd!)}',
              ),
              onTap: services == null ? null : () => _pickQuietHours(l10n),
            ),
          ]),
          _Section(title: l10n.security, children: <Widget>[
            ListTile(
              leading: const Icon(Icons.verified_outlined),
              title: Text(l10n.selfTest),
              subtitle: Text(l10n.selfTestNotPerson),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => SelfTestScreen(
                    relayUrl: _relay.text.trim().isEmpty ? defaultRelayUrl : _relay.text.trim(),
                    l10n: l10n,
                  ),
                ),
              ),
            ),
            FutureBuilder<int>(
              future: services == null ? Future<int>.value(0) : services.messenger.parkedCount(),
              builder: (context, snapshot) {
                final count = snapshot.data ?? 0;
                if (count == 0) return const SizedBox.shrink();
                return ListTile(
                  leading: Icon(Icons.mark_email_unread_outlined, color: Theme.of(context).colorScheme.error),
                  title: Text(l10n.parkedTitle),
                  subtitle: Text('${l10n.parkedBody}\n${l10n.parkedCount(count)}'),
                  trailing: TextButton(
                    onPressed: () async {
                      final filed = await services!.messenger.replayParked();
                      if (!context.mounted) return;
                      setState(() {});
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text(filed == 0 ? l10n.parkedNothing : l10n.parkedRetried(filed))),
                      );
                    },
                    child: Text(l10n.parkedRetry),
                  ),
                );
              },
            ),
            ListTile(
              leading: const Icon(Icons.lock_outline),
              title: Text(l10n.appLock),
              subtitle: Text(l10n.appLockBody),
              trailing: Switch(
                value: state.lockEnabled,
                onChanged: (value) async {
                  if (value) {
                    await _setPin(l10n);
                  } else {
                    await ref.read(appControllerProvider.notifier).disableLock();
                  }
                },
              ),
            ),
            ListTile(
              leading: const Icon(Icons.record_voice_over_outlined),
              title: Text(l10n.toneGuard),
              subtitle: Text(l10n.toneGuardBody),
              trailing: Switch(
                value: state.toneGuard,
                onChanged: (value) => ref.read(appControllerProvider.notifier).setToneGuard(value),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.visibility_off_outlined),
              title: Text(l10n.duressPin),
              subtitle: Text(l10n.duressPinBody),
              enabled: state.lockEnabled,
              onTap: state.lockEnabled ? () => _setDuressPin(l10n) : null,
            ),
          ]),
          _Section(title: l10n.backup, children: <Widget>[
            ListTile(
              leading: const Icon(Icons.auto_stories_outlined),
              title: Text(l10n.memoryLane),
              subtitle: Text(l10n.onThisDay),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const MemoryLaneScreen()),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.save_alt),
              title: Text(l10n.backupExport),
              subtitle: Text(l10n.backupBody),
              onTap: () => _exportBackup(l10n),
            ),
            ListTile(
              leading: const Icon(Icons.settings_backup_restore),
              title: Text(l10n.backupImport),
              subtitle: Text(l10n.backupBody),
              onTap: () => _importBackup(l10n),
            ),
          ]),
          _Section(title: l10n.about, children: <Widget>[
            ListTile(
              leading: const Icon(Icons.info_outline),
              title: Text(l10n.openSource),
              subtitle: Text('${l10n.version} 0.1.0 · Apache-2.0'),
            ),
            ListTile(
              leading: const Icon(Icons.delete_forever, color: Colors.red),
              title: const Text('Wipe this device'),
              onTap: () async {
                final confirmed = await showDialog<bool>(
                  context: context,
                  builder: (context) => AlertDialog(
                    title: const Text('Wipe this device?'),
                    content: const Text('The identity and every message on this phone are destroyed. '
                        'Without your twelve words this cannot be undone.'),
                    actions: <Widget>[
                      TextButton(onPressed: () => Navigator.of(context).pop(false), child: Text(l10n.cancel)),
                      FilledButton(onPressed: () => Navigator.of(context).pop(true), child: Text(l10n.delete)),
                    ],
                  ),
                );
                if (confirmed == true) {
                  await ref.read(appControllerProvider.notifier).wipe();
                }
              },
            ),
          ]),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
          child: Text(
            title,
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  color: Theme.of(context).colorScheme.primary,
                  fontWeight: FontWeight.w700,
                ),
          ),
        ),
        ...children,
        const Divider(),
      ],
    );
  }
}
