import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../chat/checks.dart';
import '../chat/quest_session.dart';
import '../theme/app_theme.dart';
import 'accio.dart';
import 'new_project.dart';

/// One Spellbook tool: in the menu, and as `/<slash>` in the prompt bar.
class Spell {
  const Spell({
    required this.slash,
    required this.label,
    required this.description,
    required this.icon,
    required this.cast,
    this.whileBusy = false,
  });

  /// Can be cast while an agent is working (e.g. the game).
  final bool whileBusy;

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
  Spell(
    slash: 'castAccio',
    label: 'Accio',
    description: 'Summon files: search the open project with Quest Graph',
    icon: Icons.auto_fix_high,
    whileBusy: true,
    cast: showAccio,
  ),
  Spell(
    slash: 'jutsuQuestGraph',
    label: 'Quest Graph',
    description: 'The jutsu map: how the project\'s files connect',
    icon: Icons.account_tree_outlined,
    whileBusy: true,
    cast: _castQuestGraph,
  ),
  Spell(
    slash: 'castStimulation_I',
    label: 'Stimulation I',
    description: 'The wizard runs on the prompt bar while agents work',
    icon: Icons.sports_esports_outlined,
    whileBusy: true,
    cast: (context, session) => session.setGameOn(true),
  ),
  Spell(
    slash: 'castStimulation_II',
    label: 'Stimulation II',
    description: 'Bounce the wizard up through floating pages and clouds',
    icon: Icons.stairs_outlined,
    whileBusy: true,
    cast: (context, session) => session.setClimberOn(true),
  ),
];

/// Opens the Quest Graph map on the prompt bar.
void _castQuestGraph(BuildContext context, QuestSession session) {
  // Without a project the map says to open one.
  session.setGraphOpen(true);
}

/// The spells matching what's typed in the prompt bar, ignoring case:
/// the start of the name ("/castCon") or of any word in it ("/flutter",
/// "/conjure"). Empty unless the text is a single "/word".
List<Spell> spellsFor(String text) {
  final match = RegExp(r'^/([A-Za-z0-9_-]*)$').firstMatch(text.trim());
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
            onPressed: session.isBusy && !spell.whileBusy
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
        const Divider(height: 8),
        MenuItemButton(
          leadingIcon: const Icon(Icons.info_outline, size: 20),
          onPressed: () => showAboutQuestTable(context),
          child: const Text('About Quest Table & licences'),
        ),
      ],
      builder: (context, controller, _) => _BookButton(
        open: controller.isOpen,
        onPressed: enabled
            ? () => controller.isOpen ? controller.close() : controller.open()
            : null,
      ),
    );
  }
}

/// Who made it, the MIT licence, the bring-your-own-account notice, and
/// Flutter's licence page with every package's licence.
void showAboutQuestTable(BuildContext context) => showAboutDialog(
  context: context,
  applicationName: 'Quest Table',
  applicationLegalese:
      '© 2026 Bernard Judels (Bermonkel Development)\nMIT License',
  children: const [
    SizedBox(height: 16),
    Text(aboutNotice, style: TextStyle(fontSize: 13)),
  ],
);

/// Shown in the About dialog; keep in line with README.md "Legal".
const aboutNotice =
    'Quest Table runs the Claude Code and Codex command-line tools you '
    'installed yourself, signed in with your own accounts. You are '
    'responsible for following Anthropic\'s and OpenAI\'s terms for those '
    'accounts. Quest Table is not affiliated with or endorsed by Anthropic '
    'or OpenAI. Claude, Claude Code, OpenAI and Codex are names or '
    'trademarks of their owners.\n\n'
    'The Legal Advisor role is an AI agent, not a lawyer: its reports are '
    'not legal advice.';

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
    final problem = _problem;
    final locked = _running || _succeeded;
    // Parchment is light in both themes, so the pages always use the light
    // theme with dark ink.
    final light = buildQuestTheme(Brightness.light);
    final inkBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(6),
      borderSide: const BorderSide(color: _ink, width: 1),
    );
    return Dialog(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: _bookWidth),
        child: AspectRatio(
          aspectRatio: _bookAspect,
          child: Theme(
            data: light.copyWith(
              // Ink on parchment instead of Material's blue, so the form
              // reads like it belongs on the page rather than floating
              // on top of it.
              inputDecorationTheme: InputDecorationTheme(
                isDense: true,
                filled: true,
                fillColor: const Color(0x14000000),
                labelStyle: const TextStyle(color: _ink),
                floatingLabelStyle: const TextStyle(
                  color: _goldDark,
                  fontWeight: FontWeight.w600,
                ),
                hintStyle: TextStyle(color: _ink.withValues(alpha: 0.45)),
                border: inkBorder,
                enabledBorder: inkBorder,
                disabledBorder: inkBorder.copyWith(
                  borderSide: BorderSide(color: _ink.withValues(alpha: 0.3)),
                ),
                focusedBorder: inkBorder.copyWith(
                  borderSide: const BorderSide(color: _goldDark, width: 1.6),
                ),
              ),
              textSelectionTheme: const TextSelectionThemeData(
                cursorColor: _ink,
                selectionHandleColor: _goldDark,
              ),
              checkboxTheme: CheckboxThemeData(
                side: const BorderSide(color: _ink, width: 1.2),
                fillColor: WidgetStateProperty.resolveWith(
                  (states) => states.contains(WidgetState.selected)
                      ? _goldDark
                      : Colors.transparent,
                ),
                checkColor: const WidgetStatePropertyAll(Color(0xFFF6ECD8)),
              ),
              outlinedButtonTheme: OutlinedButtonThemeData(
                style: OutlinedButton.styleFrom(
                  foregroundColor: _ink,
                  side: const BorderSide(color: _ink),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
              ),
              textButtonTheme: TextButtonThemeData(
                style: TextButton.styleFrom(foregroundColor: _goldDark),
              ),
              filledButtonTheme: FilledButtonThemeData(
                style: FilledButton.styleFrom(
                  backgroundColor: _goldDark,
                  foregroundColor: const Color(0xFFF6ECD8),
                  disabledBackgroundColor: _goldDark.withValues(alpha: 0.35),
                  disabledForegroundColor: const Color(
                    0xFFF6ECD8,
                  ).withValues(alpha: 0.7),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
              ),
            ),
            child: DefaultTextStyle.merge(
              style: const TextStyle(color: _ink),
              child: Stack(
                children: [
                  Positioned.fill(
                    child: Image.asset(
                      'assets/spellbook/book_open.png',
                      fit: BoxFit.fill,
                    ),
                  ),
                  _page(left: true, child: _leftPage(problem, locked)),
                  _page(left: false, child: _rightPage(problem, locked)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// The open book image, and where its two pages are (fractions of it).
  static const _bookWidth = 900.0;
  static const _bookAspect = 1200 / 749;
  static const _ink = Color(0xFF3B2716);
  // The book's gold hardware colour, for the form's borders and buttons.
  static const _goldDark = Color(0xFF8B5A2B);

  Widget _page({required bool left, required Widget child}) => Positioned.fill(
    child: FractionallySizedBox(
      // The flat part of each page: left 12-44% and right 55-87% of the
      // width, 14-72% of the height (inside the curled edges).
      alignment: left
          ? const Alignment(-0.65, -0.33)
          : const Alignment(0.62, -0.33),
      widthFactor: 0.32,
      heightFactor: 0.58,
      child: child,
    ),
  );

  Widget _leftPage(String? problem, bool locked) => SingleChildScrollView(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          _flutter ? 'Conjure Flutter app' : 'Conjure React app',
          style: const TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w700,
            color: _ink,
          ),
        ),
        const SizedBox(height: 12),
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
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: Text(
                _folder ?? 'No folder chosen',
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  color: _folder == null ? _ink.withValues(alpha: 0.6) : _ink,
                ),
              ),
            ),
            const SizedBox(width: 6),
            OutlinedButton.icon(
              onPressed: locked || widget.session.chat.isPreview
                  ? null
                  : _pickFolder,
              icon: const Icon(Icons.folder_open, size: 16),
              label: const Text('Folder…'),
            ),
          ],
        ),
        if (_flutter) ...[
          const SizedBox(height: 10),
          TextField(
            controller: _org,
            enabled: !locked,
            decoration: const InputDecoration(
              labelText: 'Organisation (package id prefix)',
            ),
          ),
        ] else
          CheckboxListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            value: _typescript,
            onChanged: locked
                ? null
                : (on) => setState(() => _typescript = on!),
            title: const Text('TypeScript'),
            controlAffinity: ListTileControlAffinity.leading,
          ),
        CheckboxListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          value: _git,
          onChanged: locked ? null : (on) => setState(() => _git = on!),
          title: const Text('Set up git'),
          controlAffinity: ListTileControlAffinity.leading,
        ),
      ],
    ),
  );

  Widget _rightPage(String? problem, bool locked) {
    final quest = context.quest;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'The spell',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: _ink,
                  ),
                ),
                const SizedBox(height: 6),
                if (_spell case final spell? when problem == null) ...[
                  for (final (command, _) in spell.commands)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text(
                        '• $command',
                        style: monoStyle(
                          context,
                          size: 12,
                        ).copyWith(color: _ink),
                      ),
                    ),
                  Text(
                    'Creates ${spell.projectDir}',
                    style: TextStyle(
                      fontSize: 12,
                      color: _ink.withValues(alpha: 0.75),
                    ),
                  ),
                ] else
                  Text(
                    _name.text.isEmpty && problem != 'Choose a folder'
                        ? 'Name your app on the left page.'
                        : problem ?? '',
                    style: TextStyle(
                      fontSize: 13,
                      color: _name.text.isEmpty ? _ink : quest.removed,
                    ),
                  ),
                if (_running) ...[
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      const SizedBox.square(
                        dimension: 15,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Running `$_current`…',
                          style: const TextStyle(fontSize: 13),
                        ),
                      ),
                    ],
                  ),
                ],
                for (final result in _results ?? const <CheckResult>[]) ...[
                  const SizedBox(height: 6),
                  Text(
                    '${result.passed ? '✓' : '✗'} `${result.command}` '
                    '(${result.duration.inSeconds}s)',
                    style: TextStyle(
                      fontSize: 13,
                      color: result.passed
                          ? const Color(0xFF2E6B2E)
                          : quest.removed,
                    ),
                  ),
                  if (!result.passed)
                    Container(
                      constraints: const BoxConstraints(maxHeight: 120),
                      padding: const EdgeInsets.all(6),
                      color: const Color(0x22000000),
                      child: SingleChildScrollView(
                        child: SelectableText(
                          result.output,
                          style: monoStyle(
                            context,
                            size: 11,
                          ).copyWith(color: _ink),
                        ),
                      ),
                    ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          alignment: WrapAlignment.end,
          spacing: 8,
          runSpacing: 6,
          children: [
            TextButton(
              onPressed: _running ? null : () => Navigator.pop(context),
              child: Text(_succeeded ? 'Close' : 'Cancel'),
            ),
            if (_succeeded)
              FilledButton(onPressed: _open, child: const Text('Open project'))
            else
              FilledButton(
                onPressed: _running || problem != null ? null : _cast,
                child: const Text('Cast spell'),
              ),
          ],
        ),
      ],
    );
  }
}

/// The Spellbook button: a closed book, half open while hovered, open while
/// its menu is open.
class _BookButton extends StatefulWidget {
  const _BookButton({required this.open, required this.onPressed});

  final bool open;
  final VoidCallback? onPressed;

  @override
  State<_BookButton> createState() => _BookButtonState();
}

class _BookButtonState extends State<_BookButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onPressed != null;
    final book = widget.open
        ? 'book_open'
        : _hover && enabled
        ? 'book_half'
        : 'book_closed';
    return Tooltip(
      message: 'Spellbook',
      child: MouseRegion(
        cursor: enabled ? SystemMouseCursors.click : MouseCursor.defer,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          onTap: widget.onPressed,
          child: Opacity(
            opacity: enabled ? 1 : 0.45,
            child: SizedBox(
              width: 40,
              height: 40,
              child: Center(
                child: Image.asset(
                  'assets/spellbook/$book.png',
                  height: widget.open ? 22 : 28,
                  gaplessPlayback: true,
                  semanticLabel: 'Spellbook',
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
