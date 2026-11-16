import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../chat/checks.dart';
import '../chat/quest_session.dart';
import '../theme/app_theme.dart';
import 'new_project.dart';

/// One Spellbook tool: in the menu, and as `/<slash>` in the prompt bar.
class Spell {
  const Spell({
    required this.slash,
    required this.label,
    required this.description,
    required this.icon,
    required this.cast,
  });

  /// Typed after "/" in the prompt bar, e.g. `castConjureFlutter`. Every spell
  /// starts with `cast`, so `/cast` lists them all.
  final String slash;
  final String label;
  final String description;
  final IconData icon;
  final void Function(BuildContext context, QuestSession session) cast;
}

/// Every spell, in menu order. Add new tools here.
final spells = <Spell>[
  Spell(
    slash: 'castConjureFlutter',
    label: 'Conjure Flutter app',
    description: 'flutter create + git init, then open it',
    icon: Icons.add_box_outlined,
    cast: (context, session) =>
        showNewProjectDialog(context, session, ProjectKind.flutter),
  ),
  Spell(
    slash: 'castConjureReact',
    label: 'Conjure React app',
    description: 'Vite React template + npm install + git init, then open it',
    icon: Icons.web_outlined,
    cast: (context, session) =>
        showNewProjectDialog(context, session, ProjectKind.react),
  ),
];

/// The spells matching what's typed in the prompt bar, ignoring case:
/// the start of the name ("/castCon") or of any word in it ("/flutter",
/// "/conjure"). Empty unless the text is a single "/word".
List<Spell> spellsFor(String text) {
  final match = RegExp(r'^/([A-Za-z0-9-]*)$').firstMatch(text.trim());
  if (match == null) return const [];
  final typed = match.group(1)!.toLowerCase();
  return [
    for (final spell in spells)
      if (spell.slash.toLowerCase().startsWith(typed) ||
          _words(spell.slash).any((w) => w.startsWith(typed)))
        spell,
  ];
}

/// "castConjureFlutter" -> cast, conjure, flutter.
Iterable<String> _words(String slash) => RegExp(
  r'[A-Z]?[a-z0-9]+',
).allMatches(slash).map((m) => m.group(0)!.toLowerCase());

/// The Spellbook: tools that run fixed commands in the app itself, so no
/// agent has to think (or spend tokens) on routine setup.
class SpellbookButton extends StatelessWidget {
  const SpellbookButton({
    required this.session,
    this.enabled = true,
    super.key,
  });

  final QuestSession session;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final quest = context.quest;
    return MenuAnchor(
      menuChildren: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 4),
          child: Text(
            'Spellbook',
            style: TextStyle(fontSize: 12.5, color: quest.muted),
          ),
        ),
        for (final spell in spells)
          MenuItemButton(
            leadingIcon: Icon(spell.icon, size: 20),
            onPressed: session.isBusy
                ? null
                : () => spell.cast(context, session),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(spell.label),
                  Text(
                    '/${spell.slash} · ${spell.description}',
                    style: TextStyle(fontSize: 12, color: quest.muted),
                  ),
                ],
              ),
            ),
          ),
      ],
      builder: (context, controller, _) => IconButton(
        tooltip: 'Spellbook',
        isSelected: controller.isOpen,
        onPressed: enabled
            ? () => controller.isOpen ? controller.close() : controller.open()
            : null,
        icon: const Icon(Icons.auto_stories_outlined, size: 20),
        selectedIcon: Icon(Icons.auto_stories, size: 20, color: quest.accent),
      ),
    );
  }
}

Future<void> showNewProjectDialog(
  BuildContext context,
  QuestSession session,
  ProjectKind kind,
) => showDialog<void>(
  context: context,
  barrierDismissible: false,
  builder: (context) => _NewProjectDialog(session: session, kind: kind),
);

class _NewProjectDialog extends StatefulWidget {
  const _NewProjectDialog({required this.session, required this.kind});

  final QuestSession session;
  final ProjectKind kind;

  @override
  State<_NewProjectDialog> createState() => _NewProjectDialogState();
}

class _NewProjectDialogState extends State<_NewProjectDialog> {
  final _name = TextEditingController();
  final _org = TextEditingController(text: NewProject.defaultOrg);
  String? _folder;
  bool _git = true;
  bool _typescript = true;

  bool get _flutter => widget.kind == ProjectKind.flutter;

  bool _running = false;
  String? _current;
  List<CheckResult>? _results;

  @override
  void initState() {
    super.initState();
    // Start next to the open project, or in C:\flutterapps when it exists.
    final open = widget.session.projectDir;
    if (open != null) {
      _folder = Directory(open).parent.path;
    } else if (!widget.session.chat.isPreview &&
        Directory(r'C:\flutterapps').existsSync()) {
      _folder = r'C:\flutterapps';
    }
    _name.addListener(() => setState(() {}));
    _org.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _name.dispose();
    _org.dispose();
    super.dispose();
  }

  NewProject? get _spell => _folder == null
      ? null
      : NewProject(
          kind: widget.kind,
          parentDir: _folder!,
          name: _name.text.trim(),
          org: _org.text.trim(),
          typescript: _typescript,
          gitInit: _git,
        );

  String? get _problem {
    final spell = _spell;
    if (spell == null) return 'Choose a folder';
    return spell.nameProblem() ??
        (_flutter ? orgProblem(spell.org) : null) ??
        (!widget.session.chat.isPreview &&
                Directory(spell.projectDir).existsSync()
            ? '${spell.projectDir} already exists'
            : null);
  }

  bool get _succeeded =>
      _results != null &&
      _results!.length == _spell!.commands.length &&
      _results!.every((r) => r.passed);

  Future<void> _pickFolder() async {
    final dir = await getDirectoryPath(
      confirmButtonText: 'Use this folder',
      initialDirectory: _folder,
    );
    if (dir != null) setState(() => _folder = dir);
  }

  Future<void> _cast() async {
    final spell = _spell;
    if (spell == null || _problem != null) return;
    setState(() {
      _running = true;
      _results = null;
    });
    final results = await spell.cast(
      widget.session.commandRunner,
      onStart: (command) => setState(() => _current = command),
    );
    if (!mounted) return;
    setState(() {
      _running = false;
      _current = null;
      _results = results;
    });
  }

  void _open() {
    widget.session.openProject(_spell!.projectDir);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final quest = context.quest;
    final problem = _problem;
    final locked = _running || _succeeded;
    return AlertDialog(
      title: Row(
        children: [
          const Icon(Icons.auto_stories_outlined),
          const SizedBox(width: 10),
          Text(_flutter ? 'Conjure Flutter app' : 'Conjure React app'),
        ],
      ),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _name,
              autofocus: true,
              enabled: !locked,
              decoration: InputDecoration(
                labelText: 'App name',
                hintText: _flutter ? 'my_app' : 'my-app',
              ),
              onSubmitted: (_) => _cast(),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Text(
                    _folder ?? 'No folder chosen',
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: _folder == null ? quest.muted : null,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  onPressed: locked || widget.session.chat.isPreview
                      ? null
                      : _pickFolder,
                  icon: const Icon(Icons.folder_open, size: 18),
                  label: const Text('Folder…'),
                ),
              ],
            ),
            if (_flutter) ...[
              const SizedBox(height: 12),
              TextField(
                controller: _org,
                enabled: !locked,
                decoration: const InputDecoration(
                  labelText: 'Organisation (package id prefix)',
                ),
              ),
            ] else
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: _typescript,
                onChanged: locked
                    ? null
                    : (on) => setState(() => _typescript = on!),
                title: const Text('TypeScript'),
                controlAffinity: ListTileControlAffinity.leading,
              ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: _git,
              onChanged: locked ? null : (on) => setState(() => _git = on!),
              title: const Text('Set up git'),
              controlAffinity: ListTileControlAffinity.leading,
            ),
            if (_spell case final spell? when problem == null && !locked)
              Text(
                'Runs: ${[for (final (c, _) in spell.commands) c].join('  →  ')}\n'
                'Creates ${spell.projectDir}',
                style: TextStyle(fontSize: 12.5, color: quest.muted),
              )
            else if (problem != null && !locked && _name.text.isNotEmpty)
              Text(problem, style: TextStyle(color: quest.removed)),
            if (_running) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  const SizedBox.square(
                    dimension: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 10),
                  Expanded(child: Text('Running `$_current`…')),
                ],
              ),
            ],
            for (final result in _results ?? const <CheckResult>[]) ...[
              const SizedBox(height: 8),
              Text(
                '${result.passed ? '✓' : '✗'} `${result.command}` '
                '(${result.duration.inSeconds}s)',
                style: TextStyle(
                  color: result.passed ? quest.added : quest.removed,
                ),
              ),
              if (!result.passed)
                Container(
                  constraints: const BoxConstraints(maxHeight: 160),
                  padding: const EdgeInsets.all(8),
                  color: quest.codeBackground,
                  child: SingleChildScrollView(
                    child: SelectableText(
                      result.output,
                      style: monoStyle(context, size: 12),
                    ),
                  ),
                ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _running ? null : () => Navigator.pop(context),
          child: Text(_succeeded ? 'Close' : 'Cancel'),
        ),
        if (_succeeded)
          FilledButton(onPressed: _open, child: const Text('Open project'))
        else
          FilledButton(
            onPressed: _running || problem != null ? null : _cast,
            child: const Text('Create app'),
          ),
      ],
    );
  }
}
