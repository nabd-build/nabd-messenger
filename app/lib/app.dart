// The root widget: chooses between onboarding, the lock screen and the app, and
// owns the theme and locale so a language change is instant.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'core/l10n/strings.dart';
import 'core/platform/navigation.dart';
import 'core/state/app_controller.dart';
import 'core/theme/theme.dart';
import 'features/call/call_screen.dart';
import 'features/chats/chat_list_screen.dart';
import 'features/lock/lock_screen.dart';
import 'features/onboarding/onboarding_screen.dart';

/// The app widget.
class NabdApp extends ConsumerStatefulWidget {
  const NabdApp({super.key});

  @override
  ConsumerState<NabdApp> createState() => _NabdAppState();
}

class _NabdAppState extends ConsumerState<NabdApp> {
  bool _callRouteOpen = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final controller = ref.read(appControllerProvider.notifier);
      controller.onIncomingCall = _openCallScreen;
      controller.bootstrap();
    });
  }

  /// Puts the call screen in front when a call starts ringing, once.
  void _openCallScreen() {
    final navigator = nabdNavigator.currentState;
    if (navigator == null || _callRouteOpen) return;
    _callRouteOpen = true;
    unawaited(
      navigator
          .push(MaterialPageRoute<void>(builder: (_) => const CallScreen()))
          .whenComplete(() => _callRouteOpen = false),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appControllerProvider);
    final l10n = L10n(state.locale.languageCode);
    return MaterialApp(
      title: l10n.appName,
      navigatorKey: nabdNavigator,
      debugShowCheckedModeBanner: false,
      theme: nabdTheme(Brightness.light),
      darkTheme: nabdTheme(Brightness.dark),
      themeMode: state.themeMode,
      locale: state.locale,
      supportedLocales: L10n.supportedLocales,
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      builder: (context, child) {
        // Text scaling is honoured up to 2x: accessibility without breaking layout.
        final scale = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 2);
        return MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: scale),
          child: child ?? const SizedBox.shrink(),
        );
      },
      home: switch (state.status) {
        AppStatus.starting => const _Splash(),
        AppStatus.onboarding => const OnboardingScreen(),
        AppStatus.locked => const LockScreen(),
        AppStatus.ready => const ChatListScreen(),
        AppStatus.failed => _Failed(message: state.error ?? ''),
      },
    );
  }
}

class _Splash extends StatelessWidget {
  const _Splash();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(Icons.favorite_outline, size: 56, color: Theme.of(context).colorScheme.primary),
            const SizedBox(height: 16),
            Text('Nabd', style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 24),
            const SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          ],
        ),
      ),
    );
  }
}

class _Failed extends ConsumerWidget {
  const _Failed({required this.message});

  final String message;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Icon(Icons.error_outline, size: 48, color: Theme.of(context).colorScheme.error),
            const SizedBox(height: 16),
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: () => ref.read(appControllerProvider.notifier).bootstrap(),
              child: const Text('Retry'),
            ),
          ],
        ),
      ),
    );
  }
}
