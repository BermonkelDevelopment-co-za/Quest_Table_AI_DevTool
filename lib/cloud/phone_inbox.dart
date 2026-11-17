import 'package:flutter/material.dart';

import '../board/board.dart';
import '../chat/quest_session.dart';
import '../theme/app_theme.dart';
import 'cloud.dart';

/// The cards added on the phone (Merlin Merge Portal). Signs in with an
/// emailed code first if needed.
Future<void> showPhoneInbox(BuildContext context, QuestSession session) =>
    showDialog<void>(
      context: context,
      builder: (context) => _PhoneInboxDialog(session: session),
    );

class _PhoneInboxDialog extends StatefulWidget {
  const _PhoneInboxDialog({required this.session});

  final QuestSession session;

  @override
  State<_PhoneInboxDialog> createState() => _PhoneInboxDialogState();
}

class _PhoneInboxDialogState extends State<_PhoneInboxDialog> {
  final _email = TextEditingController();
  final _code = TextEditingController();
  bool _codeSent = false;
  bool _busy = false;
  String? _error;
  List<CloudCard>? _cards;

  Cloud get _cloud => widget.session.cloud!;

  @override
  void initState() {
    super.initState();
    if (_cloud.signedIn) _load();
  }

  @override
  void dispose() {
    _email.dispose();
    _code.dispose();
    super.dispose();
  }

  /// Runs [work] with a spinner and a readable error.
  Future<void> _run(Future<void> Function() work) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await work();
    } on Object catch (error) {
      _error = '$error'.replaceFirst(RegExp(r'^\w*Exception\(?'), '');
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _load() => _run(() async => _cards = await _cloud.inbox());

  Future<void> _sendCode() => _run(() async {
    await _cloud.sendCode(_email.text);
    _codeSent = true;
  });

  Future<void> _verify() => _run(() async {
    await _cloud.verifyCode(_email.text, _code.text);
    _cards = await _cloud.inbox();
  });

  Future<void> _take(CloudCard card, BoardColumn column) => _run(() async {
    await widget.session.takeFromInbox(card, column: column);
    _cards = await _cloud.inbox();
  });

  Future<void> _delete(CloudCard card) => _run(() async {
    await _cloud.delete(card);
    _cards = await _cloud.inbox();
  });

  @override
  Widget build(BuildContext context) {
    final quest = context.quest;
    final signedIn = _cloud.signedIn;
    return AlertDialog(
      title: const Row(
        children: [
          Icon(Icons.phone_iphone),
          SizedBox(width: 10),
          Text('Phone inbox'),
        ],
      ),
      content: SizedBox(
        width: 480,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!signedIn) ..._signIn(quest) else ..._inbox(quest),
            if (_busy) ...[
              const SizedBox(height: 12),
              const LinearProgressIndicator(),
            ],
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(_error!, style: TextStyle(color: quest.removed)),
            ],
          ],
        ),
      ),
      actions: [
        if (signedIn)
          TextButton(
            onPressed: _busy ? null : () => _run(_cloud.signOut),
            child: const Text('Sign out'),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
    );
  }

  List<Widget> _signIn(QuestColors quest) => [
    Text(
      'Sign in with the same email as the Merlin Merge Portal on your phone. '
      "We'll email you a sign-in code.",
      style: TextStyle(color: quest.muted),
    ),
    const SizedBox(height: 12),
    TextField(
      controller: _email,
      enabled: !_codeSent && !_busy,
      keyboardType: TextInputType.emailAddress,
      decoration: const InputDecoration(labelText: 'Email'),
      onSubmitted: (_) => _sendCode(),
    ),
    if (_codeSent) ...[
      const SizedBox(height: 10),
      TextField(
        controller: _code,
        autofocus: true,
        enabled: !_busy,
        keyboardType: TextInputType.number,
        // Supabase's code length is a project setting (6 to 8 digits).
        maxLength: 8,
        decoration: const InputDecoration(labelText: 'Code from the email'),
        onSubmitted: (_) => _verify(),
      ),
    ],
    const SizedBox(height: 8),
    Align(
      alignment: Alignment.centerRight,
      child: FilledButton(
        onPressed: _busy ? null : (_codeSent ? _verify : _sendCode),
        child: Text(_codeSent ? 'Sign in' : 'Email me a code'),
      ),
    ),
  ];

  List<Widget> _inbox(QuestColors quest) {
    final cards = _cards;
    final project = widget.session.projectName;
    return [
      Text(
        'Signed in as ${_cloud.email ?? ''}.'
        '${project == null ? ' Open a project to take cards onto its board.' : ' Cards go onto the $project board.'}',
        style: TextStyle(fontSize: 12.5, color: quest.muted),
      ),
      const SizedBox(height: 10),
      if (cards != null && cards.isEmpty)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 16),
          child: Text('Nothing new from your phone.'),
        ),
      if (cards != null && cards.isNotEmpty)
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 360),
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final card in cards)
                Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 10, 6, 6),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          card.title,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        // A stakeholder's idea says who added it.
                        if (card.from != null && card.from != _cloud.email)
                          Text(
                            'from ${card.from}',
                            style: TextStyle(fontSize: 12, color: quest.violet),
                          ),
                        if (card.text.isNotEmpty)
                          Text(
                            card.text,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5,
                              color: quest.muted,
                            ),
                          ),
                        if (card.photos.isNotEmpty)
                          Text(
                            '${card.photos.length} '
                            '${card.photos.length == 1 ? 'photo' : 'photos'}',
                            style: TextStyle(fontSize: 12, color: quest.muted),
                          ),
                        Row(
                          children: [
                            TextButton(
                              onPressed: _busy || project == null
                                  ? null
                                  : () => _take(card, BoardColumn.ideas),
                              child: const Text('To Ideas'),
                            ),
                            TextButton(
                              onPressed: _busy || project == null
                                  ? null
                                  : () => _take(card, BoardColumn.todo),
                              child: const Text('To To do'),
                            ),
                            const Spacer(),
                            IconButton(
                              tooltip: 'Delete from the phone inbox',
                              onPressed: _busy ? null : () => _delete(card),
                              icon: const Icon(Icons.delete_outline, size: 18),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: _busy ? null : _load,
          icon: const Icon(Icons.refresh, size: 18),
          label: const Text('Refresh'),
        ),
      ),
    ];
  }
}
