import 'package:flutter/material.dart';

import '../agents/agent_settings.dart';
import '../agents/claude_mods.dart';
import '../chat/chat_item.dart';
import '../chat/quest_session.dart';
import '../chat/widgets/composer.dart' show PonytailLogo;
import '../chat/widgets/speaker_avatar.dart';
import '../theme/app_theme.dart';

/// Jutsu: the plugins Codey and Clyde use (Ponytail, Quest Graph), on an
/// open scroll above the prompt bar. Fades in from the scroll button.
class JutsuPanel extends StatelessWidget {
  const JutsuPanel({
    required this.session,
    required this.open,
    this.maxHeight = 480,
    super.key,
  });

  final QuestSession session;
  final bool open;

  /// How tall the unrolled scroll may get, so the chat keeps some room.
  final double maxHeight;

  static const _ink = Color(0xFF3B2716);

  /// The upright pieces (assets/jutsu/scroll_*.png): rods 887x215.
  static const _rodTop = 215 / 887;
  static const _rodBottom = 215 / 887;
  static const _width = 720.0;

  /// The page: the old parchment art's average colour, and where its edges
  /// sit across the 887 px wide rods (x 171..736).
  static const _page = Color(0xFFF7C479);
  static const _outline = Color(0xFF1C130C);
  static const _pageLeft = 171 / 887;
  static const _pageRight = 1 - 736 / 887;

  @override
  Widget build(BuildContext context) {
    if (!open) return const SizedBox(width: double.infinity);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth.clamp(0.0, _width);
        // Squashed to a slimmer height: at full width the art's rods would be
        // ~180 px each and crowd out the list.
        final top = (width * _rodTop).clamp(0.0, 64.0);
        final bottom = (width * _rodBottom).clamp(0.0, 62.0);
        final parchment = (maxHeight - top - bottom).clamp(120.0, 420.0);
        // The bottom rod rests on the prompt bar's top edge.
        return Transform.translate(
          offset: Offset(0, bottom * 0.45),
          child: Center(
            child: SizedBox(
              width: width,
              child: Theme(
                // Parchment is light in both themes: dark ink on it.
                data: buildQuestTheme(Brightness.light),
                child: DefaultTextStyle.merge(
                  style: const TextStyle(color: _ink),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _piece('scroll_rod_top', top),
                      // Unrolls upwards: the parchment grows from nothing.
                      TweenAnimationBuilder<double>(
                        tween: Tween(begin: 0, end: parchment),
                        duration: const Duration(milliseconds: 380),
                        curve: Curves.easeOutCubic,
                        builder: (context, height, child) => SizedBox(
                          height: height,
                          child: ClipRect(
                            child: OverflowBox(
                              alignment: Alignment.bottomCenter,
                              minHeight: parchment,
                              maxHeight: parchment,
                              child: child,
                            ),
                          ),
                        ),
                        // A plain page between the rods, its colour and
                        // outline matched to the rod art's parchment edge.
                        child: Container(
                          margin: EdgeInsets.only(
                            left: width * _pageLeft,
                            right: width * _pageRight,
                          ),
                          padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
                          decoration: const BoxDecoration(
                            color: _page,
                            border: Border.symmetric(
                              vertical: BorderSide(color: _outline, width: 3),
                            ),
                          ),
                          child: _content(context),
                        ),
                      ),
                      _piece('scroll_rod_bottom', bottom),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _piece(String name, double height) => Image.asset(
    'assets/jutsu/$name.png',
    height: height,
    width: double.infinity,
    fit: BoxFit.fill,
  );

  Widget _content(BuildContext context) {
    final dev = session.devRole;
    final tools = dev?.order ?? AgentTool.values;
    String name(AgentTool tool) => dev?.speaker(tool).name ?? tool.label;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Text(
              'Jutsu',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: _ink,
              ),
            ),
            const SizedBox(width: 8),
            const Expanded(
              child: Text(
                'the plugins your agents use',
                style: TextStyle(fontSize: 12, color: _ink),
              ),
            ),
            IconButton(
              tooltip: 'Roll up',
              visualDensity: VisualDensity.compact,
              iconSize: 18,
              color: _ink,
              onPressed: () => session.setJutsuOpen(false),
              icon: const Icon(Icons.close),
            ),
          ],
        ),
        Expanded(
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _heading(
                  const PonytailLogo(size: 20),
                  'Ponytail',
                  'Push each agent toward less, simpler code',
                ),
                for (final tool in tools)
                  _agentRow(
                    tool,
                    name(tool),
                    session.ponytail.forTool(tool)
                        ? SegmentedButton<PonytailLevel>(
                            showSelectedIcon: false,
                            style: SegmentedButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              textStyle: const TextStyle(fontSize: 12),
                            ),
                            segments: [
                              for (final level in PonytailLevel.values)
                                ButtonSegment(
                                  value: level,
                                  label: Text(level.label),
                                  tooltip: level.description,
                                ),
                            ],
                            selected: {session.settingsFor(tool).ponytail},
                            onSelectionChanged: (s) =>
                                session.setPonytail(tool, s.single),
                          )
                        : Text(
                            'not installed: '
                            '${tool == AgentTool.claude ? 'claude plugin install' : 'codex plugin add'}'
                            ' ponytail@ponytail',
                            style: monoStyle(
                              context,
                              size: 11,
                            ).copyWith(color: _ink),
                          ),
                  ),
                const SizedBox(height: 10),
                _heading(
                  const Icon(
                    Icons.account_tree_outlined,
                    size: 20,
                    color: _ink,
                  ),
                  'Quest Graph',
                  'A map of the project the agents search first',
                  action: session.graph == null
                      ? null
                      : TextButton.icon(
                          onPressed: () => session.setGraphOpen(true),
                          icon: const Icon(Icons.map_outlined, size: 16),
                          label: const Text('View graph'),
                        ),
                ),
                for (final tool in tools)
                  _agentRow(
                    tool,
                    name(tool),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Switch(
                        value: session.questGraphFor(tool),
                        onChanged: (on) => session.setQuestGraph(tool, on),
                      ),
                    ),
                  ),
                const SizedBox(height: 10),
                _heading(
                  const Icon(Icons.savings_outlined, size: 20, color: _ink),
                  'Token-saving mods',
                  'Claude only; on/off for every Claude chat',
                ),
                if (session.mods.installed.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(left: 28, top: 2),
                    child: Text(
                      'not installed: claude plugin marketplace add '
                      '<folder>\\${ClaudeMods.marketplace}',
                      style: monoStyle(context, size: 11).copyWith(color: _ink),
                    ),
                  )
                else
                  Padding(
                    padding: const EdgeInsets.only(left: 28, top: 2),
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        for (final mod in session.mods.installed)
                          FilterChip(
                            label: Text(mod),
                            visualDensity: VisualDensity.compact,
                            labelStyle: const TextStyle(fontSize: 12),
                            selected: session.mods.isOn(mod),
                            onSelected: (on) => session.setModOn(mod, on),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _heading(Widget icon, String title, String about, {Widget? action}) =>
      Padding(
        padding: const EdgeInsets.only(top: 4, bottom: 2),
        child: Row(
          children: [
            icon,
            const SizedBox(width: 8),
            Text(
              title,
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: _ink,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                about,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, color: _ink),
              ),
            ),
            ?action,
          ],
        ),
      );

  Widget _agentRow(AgentTool tool, String name, Widget control) => Padding(
    padding: const EdgeInsets.only(left: 28, top: 2),
    child: Row(
      children: [
        if (session.devRole case final role?)
          SpeakerAvatar(role.speaker(tool), size: 20),
        const SizedBox(width: 8),
        SizedBox(
          width: 70,
          child: Text(name, style: const TextStyle(color: _ink)),
        ),
        Expanded(child: control),
      ],
    ),
  );
}
