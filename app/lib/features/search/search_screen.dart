// Search across every conversation of the active persona, using the FTS index.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/l10n/strings.dart';
import '../../core/models/models.dart';
import '../../core/state/app_controller.dart';
import '../chats/chat_screen.dart';

class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key});

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  final TextEditingController _query = TextEditingController();
  List<Message> _results = const <Message>[];
  bool _searched = false;

  Future<void> _run(String value) async {
    final services = ref.read(appControllerProvider).services;
    if (services == null) return;
    final trimmed = value.trim();
    if (trimmed.isEmpty) {
      setState(() {
        _results = const <Message>[];
        _searched = false;
      });
      return;
    }
    final results = await services.db.search(trimmed, personaIndex: services.persona.index);
    if (!mounted) return;
    setState(() {
      _results = results;
      _searched = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appControllerProvider);
    final l10n = L10n(state.locale.languageCode);
    return Scaffold(
      appBar: AppBar(
        title: TextField(
          controller: _query,
          autofocus: true,
          onChanged: _run,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(hintText: l10n.searchHint, border: InputBorder.none),
        ),
      ),
      body: _results.isEmpty
          ? Center(child: Text(_searched ? l10n.noResults : l10n.search))
          : ListView.separated(
              itemCount: _results.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (context, index) {
                final message = _results[index];
                final when = message.sentAt;
                return ListTile(
                  title: Text(message.body, maxLines: 2, overflow: TextOverflow.ellipsis),
                  subtitle: Text(when == null ? '' : when.toLocal().toString().split('.').first),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(builder: (_) => ChatScreen(chatId: message.chatId)),
                  ),
                );
              },
            ),
    );
  }
}
