// First launch: create an identity (and show its twelve words once) or restore
// one. Three short steps, no account, no phone number.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/crypto/mnemonic.dart';
import '../../core/l10n/strings.dart';
import '../../core/state/app_controller.dart';

/// Onboarding flow.
class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  int _step = 0;
  final TextEditingController _name = TextEditingController();
  final TextEditingController _words = TextEditingController();
  List<String> _phrase = const <String>[];
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _words.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final phrase = await ref.read(appControllerProvider.notifier).createIdentity(
            name: _name.text.trim().isEmpty ? 'Nabd' : _name.text.trim(),
          );
      if (!mounted) return;
      setState(() {
        _phrase = phrase;
        _step = 2;
      });
    } on Object catch (e) {
      setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _restore() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final words = splitMnemonicInput(_words.text);
      await ref.read(appControllerProvider.notifier).restoreIdentity(
            words: words,
            name: _name.text.trim().isEmpty ? 'Nabd' : _name.text.trim(),
          );
    } on Object catch (e) {
      setState(() => _error = e is InvalidMnemonicException ? e.message : '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = L10n(ref.watch(appControllerProvider).locale.languageCode);
    final theme = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: switch (_step) {
            0 => _welcome(l10n, theme),
            1 => _nameStep(l10n, theme),
            2 => _phraseStep(l10n, theme),
            _ => _restoreStep(l10n, theme),
          },
        ),
      ),
    );
  }

  Widget _welcome(L10n l10n, ThemeData theme) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const Spacer(),
          Icon(Icons.favorite_outline, size: 64, color: theme.colorScheme.primary),
          const SizedBox(height: 24),
          Text(l10n.appName, style: theme.textTheme.displaySmall?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          Text(l10n.tagline, style: theme.textTheme.titleMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          const SizedBox(height: 32),
          Text(l10n.onboardingTitle, style: theme.textTheme.titleLarge),
          const SizedBox(height: 12),
          Text(l10n.onboardingBody, style: theme.textTheme.bodyLarge),
          const Spacer(),
          FilledButton(onPressed: () => setState(() => _step = 1), child: Text(l10n.createIdentity)),
          const SizedBox(height: 12),
          OutlinedButton(
            onPressed: () => setState(() => _step = 3),
            child: Text(l10n.restoreIdentity),
          ),
          const SizedBox(height: 8),
        ],
      );

  Widget _nameStep(L10n l10n, ThemeData theme) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          const Spacer(),
          Text(l10n.profileTitle, style: theme.textTheme.headlineSmall),
          const SizedBox(height: 24),
          TextField(
            controller: _name,
            autofocus: true,
            textInputAction: TextInputAction.done,
            decoration: InputDecoration(labelText: l10n.displayName),
          ),
          if (_error != null) ...<Widget>[
            const SizedBox(height: 12),
            Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
          ],
          const Spacer(),
          FilledButton(
            onPressed: _busy ? null : _create,
            child: _busy
                ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                : Text(l10n.continueLabel),
          ),
        ],
      );

  Widget _restoreStep(L10n l10n, ThemeData theme) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          const SizedBox(height: 16),
          Text(l10n.restoreTitle, style: theme.textTheme.headlineSmall),
          const SizedBox(height: 16),
          TextField(
            controller: _words,
            minLines: 3,
            maxLines: 5,
            decoration: const InputDecoration(hintText: 'word word word ...'),
          ),
          if (_error != null) ...<Widget>[
            const SizedBox(height: 12),
            Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
          ],
          const Spacer(),
          FilledButton(
            onPressed: _busy ? null : _restore,
            child: _busy
                ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                : Text(l10n.restoreAction),
          ),
          const SizedBox(height: 12),
          TextButton(onPressed: () => setState(() => _step = 0), child: Text(l10n.cancel)),
        ],
      );

  Widget _phraseStep(L10n l10n, ThemeData theme) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          const SizedBox(height: 16),
          Text(l10n.recoveryTitle, style: theme.textTheme.headlineSmall),
          const SizedBox(height: 12),
          Text(l10n.recoveryBody, style: theme.textTheme.bodyMedium),
          const SizedBox(height: 24),
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Text(
              formatMnemonic(_phrase),
              style: theme.textTheme.titleMedium?.copyWith(height: 1.8),
            ),
          ),
          const Spacer(),
          FilledButton(
            onPressed: () => ref.read(appControllerProvider.notifier).bootstrap(),
            child: Text(l10n.recoveryConfirm),
          ),
        ],
      );
}
