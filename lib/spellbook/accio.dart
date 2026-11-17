import 'package:flutter/material.dart';

import '../chat/quest_session.dart';
import '../graph/graph_index.dart';
import '../theme/app_theme.dart';

/// Accio: summon files from the open project. Searches Quest Graph's index
/// as you type (no agent, no tokens); click a file to open it.
Future<void> showAccio(BuildContext context, QuestSession session) =>
    showDialog<void>(
      context: context,
      builder: (context) => _AccioDialog(session: session),
    );

class _AccioDialog extends StatefulWidget {
  const _AccioDialog({required this.session});

  final QuestSession session;

  @override
  State<_AccioDialog> createState() => _AccioDialogState();
}

class _AccioDialogState extends State<_AccioDialog> {
  List<SearchHit>? _hits;
  String? _error;
  int _searchId = 0;

  Future<void> _search(String text) async {
    final graph = widget.session.graph;
    final id = ++_searchId;
    if (graph == null || text.trim().isEmpty) {
      setState(() => _hits = null);
      return;
    }
    try {
      final hits = await graph.search(text, limit: 12);
      // Only the newest search counts, so fast typing can't show stale hits.
      if (mounted && id == _searchId) {
        setState(() {
          _hits = hits;
          _error = null;
        });
      }
    } on Object catch (error) {
      if (mounted && id == _searchId) setState(() => _error = '$error');
    }
  }

  @override
  Widget build(BuildContext context) {
    final quest = context.quest;
    final hits = _hits;
    final ready = widget.session.graph != null;
    return AlertDialog(
      title: const Row(
        children: [
          Icon(Icons.auto_fix_high),
          SizedBox(width: 10),
          Text('Accio'),
        ],
      ),
      content: SizedBox(
        width: 560,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!ready)
              Text(
                'Open a project first: Accio summons files from its '
                'Quest Graph index.',
                style: TextStyle(color: quest.muted),
              )
            else
              TextField(
                autofocus: true,
                onChanged: _search,
                decoration: const InputDecoration(
                  hintText: 'What do you want to summon? e.g. login, board',
                  prefixIcon: Icon(Icons.search),
                ),
              ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(_error!, style: TextStyle(color: quest.removed)),
            ],
            if (hits != null) ...[
              const SizedBox(height: 8),
              if (hits.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    'Nothing answered the summons.',
                    style: TextStyle(color: quest.muted),
                  ),
                )
              else
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 380),
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      for (final hit in hits)
                        ListTile(
                          dense: true,
                          leading: const Icon(Icons.description_outlined),
                          title: Text(hit.path, style: monoStyle(context)),
                          subtitle: Text(
                            hit.snippet.replaceAll('«', '').replaceAll('»', ''),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          onTap: () {
                            widget.session.openOutput(hit.path);
                            Navigator.pop(context);
                          },
                        ),
                    ],
                  ),
                ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
    );
  }
}
