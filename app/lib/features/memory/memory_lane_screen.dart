// Memory Lane: what was said on this day in earlier years.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/l10n/strings.dart';
import '../../core/models/models.dart';
import '../../core/state/app_controller.dart';

class MemoryLaneScreen extends ConsumerStatefulWidget {
  const MemoryLaneScreen({super.key});

  @override
  ConsumerState<MemoryLaneScreen> createState() => _MemoryLaneScreenState();
}

class _MemoryLaneScreenState extends ConsumerState<MemoryLaneScreen> {
  List<Message> _messages = const <Message>[];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final services = ref.read(appControllerProvider).services;
    if (services == null) return;
    final messages = await services.db.onThisDay(DateTime.now(), personaIndex: services.persona.index);
    if (!mounted) return;
    setState(() => _messages = messages);
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appControllerProvider);
    final l10n = L10n(state.locale.languageCode);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.memoryLane)),
      body: _messages.isEmpty
          ? Center(child: Text(l10n.onThisDay))
          : ListView.separated(
              itemCount: _messages.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (context, index) {
                final message = _messages[index];
                final when = message.sentAt;
                return ListTile(
                  title: Text(message.body, maxLines: 2, overflow: TextOverflow.ellipsis),
                  subtitle: Text(when == null ? '' : when.toLocal().toString().split(' ').first),
                );
              },
            ),
    );
  }
}
