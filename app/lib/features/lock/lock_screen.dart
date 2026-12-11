// The app lock: a PIN pad, nothing else. No hints, no recovery here. After
// too many wrong PINs it says how long the wait is, and the pad stops taking
// digits until it is over.
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/l10n/strings.dart';
import '../../core/state/app_controller.dart';

/// PIN entry screen shown when the app lock is on.
class LockScreen extends ConsumerStatefulWidget {
  const LockScreen({super.key});

  @override
  ConsumerState<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends ConsumerState<LockScreen> {
  String _pin = '';
  bool _error = false;
  Duration _wait = Duration.zero;
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    unawaited(_refreshWait());
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  /// Reads the wait left on the lock and keeps a one-second ticker running
  /// while it lasts, so the countdown on screen is the real one.
  Future<void> _refreshWait() async {
    final left = await ref.read(appControllerProvider.notifier).lockoutRemaining();
    if (!mounted) return;
    setState(() => _wait = left);
    if (left > Duration.zero) {
      _ticker ??= Timer.periodic(const Duration(seconds: 1), (Timer _) {
        unawaited(_refreshWait());
      });
    } else {
      _ticker?.cancel();
      _ticker = null;
    }
  }

  Future<void> _submit() async {
    if (_wait > Duration.zero) return;
    final ok = await ref.read(appControllerProvider.notifier).unlock(_pin);
    if (!mounted) return;
    if (!ok) {
      setState(() {
        _error = true;
        _pin = '';
      });
      await _refreshWait();
    }
  }

  void _tap(String digit) {
    if (_wait > Duration.zero) return;
    setState(() {
      _error = false;
      if (_pin.length < 12) _pin += digit;
    });
    if (_pin.length >= 4) {
      // Four digits is the shortest allowed PIN; longer ones are submitted
      // explicitly so a long PIN is possible.
      if (_pin.length == 4) unawaited(_submit());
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
          child: Column(
            children: <Widget>[
              const Spacer(),
              Icon(Icons.lock_outline, size: 48, color: theme.colorScheme.primary),
              const SizedBox(height: 16),
              Text(l10n.enterPin, style: theme.textTheme.titleLarge),
              const SizedBox(height: 8),
              Text(
                _wait > Duration.zero
                    ? 'too many wrong PINs: try again in ${_wait.inSeconds}s'
                    : _error
                        ? l10n.wrongPin
                        : '•' * _pin.length,
                style: theme.textTheme.titleMedium?.copyWith(
                  color: _error || _wait > Duration.zero
                      ? theme.colorScheme.error
                      : theme.colorScheme.onSurfaceVariant,
                  letterSpacing: 8,
                ),
              ),
              const Spacer(),
              for (final row in const <List<String>>[
                <String>['1', '2', '3'],
                <String>['4', '5', '6'],
                <String>['7', '8', '9'],
                <String>['', '0', '<'],
              ])
                Row(
                  children: <Widget>[
                    for (final key in row)
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.all(6),
                          child: key.isEmpty
                              ? const SizedBox(height: 64)
                              : SizedBox(
                                  height: 64,
                                  child: TextButton(
                                    onPressed: () {
                                      if (key == '<') {
                                        setState(() => _pin = _pin.isEmpty ? _pin : _pin.substring(0, _pin.length - 1));
                                      } else {
                                        _tap(key);
                                      }
                                    },
                                    child: Text(
                                      key == '<' ? '⌫' : key,
                                      style: theme.textTheme.headlineSmall,
                                    ),
                                  ),
                                ),
                        ),
                      ),
                  ],
                ),
              const SizedBox(height: 12),
              TextButton(
                onPressed: _pin.length >= 4 ? _submit : null,
                child: Text(l10n.unlock),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Fire and forget without losing errors silently in analysis.
void unawaited(Future<void> future) {
  future.catchError((Object _) {});
}
