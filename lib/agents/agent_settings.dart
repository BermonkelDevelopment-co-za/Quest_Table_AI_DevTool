import 'dart:convert';

/// How much the agents may do without anyone approving it. Runs are
/// unattended, so nothing can be approved mid-run: the level decides
/// up front what's allowed.
enum AccessLevel {
  /// Read and search the project; no edits, no commands.
  readOnly(
    'Read only',
    'Agents can read the project but not edit files or run commands',
  ),

  /// What the role file allows (e.g. edits plus `flutter` and `git` commands).
  approveForMe('Approve for me', "Agents get the role's normal permissions"),

  /// No sandbox and no permission checks.
  fullAccess(
    'Full access',
    'Unrestricted access to the internet and any file on your computer',
  );

  const AccessLevel(this.label, this.description);

  final String label;
  final String description;
}

/// A model one tool can use.
class ModelOption {
  const ModelOption({
    required this.id,
    required this.label,
    this.description = '',
    this.efforts = const [],
    this.defaultEffort,
  });

  /// What the CLI gets (`--model` / `-m`); null means the tool's default.
  final String? id;
  final String label;
  final String description;

  /// The effort levels this model supports, lowest first.
  final List<String> efforts;
  final String? defaultEffort;
}

/// The model and effort chosen for one tool; nulls mean the tool's default.
class AgentSettings {
  const AgentSettings({
    this.model,
    this.effort,
    this.ponytail = PonytailLevel.full,
  });

  final ModelOption? model;
  final String? effort;

  /// How hard Ponytail pushes this agent toward less code.
  final PonytailLevel ponytail;

  AgentSettings copyWith({
    ModelOption? model,
    String? effort,
    PonytailLevel? ponytail,
  }) => AgentSettings(
    model: model ?? this.model,
    effort: effort ?? this.effort,
    ponytail: ponytail ?? this.ponytail,
  );

  AgentSettings withoutEffort() =>
      AgentSettings(model: model, ponytail: ponytail);
}

/// Ponytail's levels (github.com/DietrichGebert/ponytail). Full is its own
/// default and Quest Table's default for both developers.
enum PonytailLevel {
  off('Off', 'No Ponytail rules'),
  lite('Lite', 'Gentle push toward simpler code'),
  full('Full', 'Write only what the task needs (default)'),
  ultra('Ultra', 'Strictest: the least code that works');

  const PonytailLevel(this.label, this.description);

  final String label;
  final String description;
}

/// The Claude models Claude Code can run. Claude Code doesn't publish a list
/// file, so these are the current ones; `null` keeps Claude Code's default.
const claudeModels = [
  ModelOption(
    id: null,
    label: 'Default',
    description: "Claude Code's default model",
    efforts: claudeEfforts,
  ),
  ModelOption(
    id: 'claude-opus-5-5',
    label: 'Opus 5.5',
    description: 'Most capable for complex work',
    efforts: claudeEfforts,
    defaultEffort: 'medium',
  ),
  ModelOption(
    id: 'claude-sonnet-5-5',
    label: 'Sonnet 5.5',
    description: 'Fast and capable for everyday coding',
    efforts: claudeEfforts,
    defaultEffort: 'high',
  ),
  ModelOption(
    id: 'claude-fable-5-2',
    label: 'Fable 5.2',
    description: 'Most capable widely released model',
    efforts: claudeEfforts,
    defaultEffort: 'high',
  ),
  ModelOption(
    id: 'claude-haiku-5-5',
    label: 'Haiku 5.5',
    description: 'Fastest, for quick answers',
    efforts: claudeEfforts,
    defaultEffort: 'medium',
  ),
];

/// `claude --effort` choices.
const claudeEfforts = ['low', 'medium', 'high', 'xhigh', 'max'];

/// Reads the models from Codex's own `~/.codex/models_cache.json`: the
/// visible ones, in Codex's order, with their supported effort levels.
/// Always starts with a "Default" entry that leaves Codex's own choice.
List<ModelOption> codexModelsFromCache(String? json) {
  final models = <ModelOption>[];
  try {
    final decoded = json == null ? null : jsonDecode(json);
    final list = decoded is Map ? decoded['models'] : null;
    if (list is List) {
      final visible =
          [
            for (final m in list)
              if (m is Map && m['slug'] is String && m['visibility'] == 'list')
                m,
          ]..sort(
            (a, b) => ((a['priority'] as num?) ?? 0).compareTo(
              (b['priority'] as num?) ?? 0,
            ),
          );
      for (final m in visible) {
        final levels = m['supported_reasoning_levels'];
        models.add(
          ModelOption(
            id: m['slug'] as String,
            label: '${m['display_name'] ?? m['slug']}',
            description: '${m['description'] ?? ''}',
            efforts: [
              if (levels is List)
                for (final level in levels)
                  if (level is Map && level['effort'] is String)
                    level['effort'] as String,
            ],
            defaultEffort: m['default_reasoning_level'] as String?,
          ),
        );
      }
    }
  } on FormatException {
    // Unreadable cache: only the default entry.
  }
  final efforts = {for (final m in models) ...m.efforts}.toList();
  return [
    ModelOption(
      id: null,
      label: 'Default',
      description: "Codex's default model",
      efforts: efforts.isEmpty ? const ['low', 'medium', 'high'] : efforts,
    ),
    ...models,
  ];
}

/// "xhigh" → "Extra high", "medium" → "Medium".
String effortLabel(String effort) => switch (effort) {
  'xhigh' => 'Extra high',
  'max' => 'Max',
  _ => effort.isEmpty ? effort : effort[0].toUpperCase() + effort.substring(1),
};
