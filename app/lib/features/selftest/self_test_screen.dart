// The screen the self test runs on.
//
// Deliberately not part of the chat list and never mistaken for one: it says
// what it is at the top, and the identities it uses are created for the run and
// thrown away with it.
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/l10n/strings.dart';
import 'self_test.dart';

class SelfTestScreen extends StatefulWidget {
  const SelfTestScreen({super.key, required this.relayUrl, this.l10n});

  final String relayUrl;
  final L10n? l10n;

  @override
  State<SelfTestScreen> createState() => _SelfTestScreenState();
}

class _SelfTestScreenState extends State<SelfTestScreen> {
  SelfTestReport? _report;
  bool _running = false;

  Future<void> _run() async {
    setState(() => _running = true);
    String? directory;
    try {
      directory = (await getApplicationSupportDirectory()).path;
    } on Object {
      directory = null;
    }
    final runner = SelfTestRunner(relayUrl: widget.relayUrl, storageDirectory: directory);
    final report = await runner.run();
    if (!mounted) return;
    setState(() {
      _report = report;
      _running = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = widget.l10n ?? L10n(Localizations.localeOf(context).languageCode);
    final report = _report;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.selfTest)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          Card(
            color: Theme.of(context).colorScheme.secondaryContainer,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Text(l10n.selfTestNotPerson, style: Theme.of(context).textTheme.bodyMedium),
            ),
          ),
          const SizedBox(height: 12),
          Text(l10n.selfTestBody),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: _running ? null : _run,
            icon: const Icon(Icons.play_arrow),
            label: Text(_running ? l10n.selfTestRunning : l10n.selfTestRun),
          ),
          if (report != null) ...<Widget>[
            const SizedBox(height: 16),
            for (final stage in report.stages) _StageRow(stage: stage),
            const SizedBox(height: 12),
            Text(
              report.networkSkipped && !report.hasFailure
                  ? l10n.selfTestOffline
                  : l10n.selfTestSeconds(report.elapsed.inSeconds),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ],
      ),
    );
  }
}

class _StageRow extends StatelessWidget {
  const _StageRow({required this.stage});

  final SelfTestStage stage;

  @override
  Widget build(BuildContext context) {
    final (IconData icon, Color color) = switch (stage.status) {
      SelfTestStatus.pass => (Icons.check_circle, Colors.green),
      SelfTestStatus.fail => (Icons.error, Theme.of(context).colorScheme.error),
      SelfTestStatus.skipped => (Icons.remove_circle_outline, Theme.of(context).hintColor),
    };
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      leading: Icon(icon, color: color),
      title: Text(stage.label),
      subtitle: Text(stage.detail),
    );
  }
}
