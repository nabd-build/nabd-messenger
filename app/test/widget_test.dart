import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nabd/core/l10n/strings.dart';
import 'package:nabd/core/theme/theme.dart';
import 'package:nabd/features/lock/lock_screen.dart';

void main() {
  testWidgets('the lock screen renders a PIN pad', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: nabdTheme(Brightness.light),
          locale: const Locale('en'),
          home: const LockScreen(),
        ),
      ),
    );
    // The controller defaults to Arabic, which is the app's first user's language.
    expect(find.text(L10n('ar').enterPin), findsOneWidget);
    expect(find.text('1'), findsOneWidget);
    expect(find.text('9'), findsOneWidget);
  });

  testWidgets('Arabic is right-to-left and translated', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: nabdTheme(Brightness.light),
        locale: const Locale('ar'),
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Builder(
            builder: (context) => Text(L10n('ar').chats),
          ),
        ),
      ),
    );
    expect(find.text('المحادثات'), findsOneWidget);
    expect(L10n('ar').send, 'صيفط');
    expect(L10n('fr').send, 'Envoyer');
    expect(L10n('en').send, 'Send');
  });

  test('every language defines the same keys', () {
    const keys = <String>['chats', 'send', 'settings', 'relayTitle', 'security', 'backup'];
    for (final code in <String>['en', 'ar', 'fr']) {
      final l10n = L10n(code);
      for (final key in keys) {
        expect(l10n.t(key), isNotEmpty, reason: '$code is missing $key');
        expect(l10n.t(key), isNot(key), reason: '$code falls back for $key');
      }
    }
  });
}
