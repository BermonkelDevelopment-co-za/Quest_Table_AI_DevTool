import 'package:flutter/services.dart';
import 'package:yaml/yaml.dart';

import '../agents/agent_settings.dart';

import '../chat/chat_item.dart';

/// How one tool plays a role: its permissions and extra instructions.
class ToolTuning {
  const ToolTuning({
    this.permissionMode,
    this.allowedTools = const [],
    this.sandbox,
    this.reasoningEffort,
    this.extraInstructions = '',
  });

  /// Claude: e.g. `acceptEdits`.
  final String? permissionMode;

  /// Claude: permission rules such as `Read` or `Bash(flutter *)`.
  final List<String> allowedTools;

  /// Codex: `read-only` or `workspace-write`.
  final String? sandbox;

  /// Codex: `low`, `medium` or `high`.
  final String? reasoningEffort;

  final String extraInstructions;
}

/// A character who plays a role with one tool.
class Persona {
  const Persona({required this.name, this.avatar});

  final String name;

  /// Asset path, e.g. `assets/avatars/codey.webp`.
  final String? avatar;
}

/// A role from config/roles/, combined with the shared rules in _common.yaml.
class RoleConfig {
  const RoleConfig({
    required this.name,
    required this.order,
    required this.sharedInstructions,
    required this.responsibilities,
    required this.tuning,
    this.personas = const {},
    this.switchAt = const {},
    this.readOnly = false,
    this.checks = const [],
    this.maxRetries = 0,
    this.issuesToBoard = false,
    this.onPass,
    this.onFail,
  });

  /// A role with no instructions or characters, for tests and fallbacks.
  static const basic = RoleConfig(
    name: 'Developer',
    order: AgentTool.values,
    sharedInstructions: '',
    responsibilities: '',
    tuning: {},
  );

  final String name;

  /// Which tool goes first, and which is the backup.
  final List<AgentTool> order;
  final String sharedInstructions;
  final String responsibilities;
  final Map<AgentTool, ToolTuning> tuning;

  /// The character each tool plays in this role, e.g. Codey for Codex.
  final Map<AgentTool, Persona> personas;

  /// Usage % at which the app hands work from a tool to the other one
  /// (`switch_when: <tool>_usage_percent`).
  final Map<AgentTool, double> switchAt;

  /// The `command:` entries of `done_when`: real commands the app runs in
  /// the project after the agent reports STATUS: DONE (e.g. flutter test).
  final List<String> checks;

  /// How many times the agent gets the failing output back to fix it.
  final int maxRetries;

  /// `issues_to_board: true`: the role's ISSUE: lines go onto the board's
  /// Issues panel (the testers).
  final bool issuesToBoard;

  /// `on_pass` / `on_fail`: the role that takes a board card next after
  /// STATUS: DONE / NEEDS_FIX (e.g. Developer → QA Engineer → Developer).
  /// Null for `finish`. Only followed while the board's QA check is on.
  final String? onPass;
  final String? onFail;

  /// `read_only: true`: the role never gets Full access, even when it's
  /// picked in the prompt bar (e.g. the Security Reviewer).
  final bool readOnly;

  /// The access a run of this role really gets.
  AccessLevel accessFor(AccessLevel picked) =>
      readOnly && picked == AccessLevel.fullAccess
      ? AccessLevel.approveForMe
      : picked;

  /// The handover threshold for [tool]; 90% unless the role sets another.
  double handoverAt(AgentTool tool) => switchAt[tool] ?? 90;

  ToolTuning tuningFor(AgentTool tool) => tuning[tool] ?? const ToolTuning();

  /// Who [tool] is in this role: the persona's name and avatar, or just the
  /// tool's name when the role has no character for it.
  Speaker speaker(AgentTool tool) {
    final persona = personas[tool];
    return Speaker(
      tool: tool,
      name: persona?.name ?? tool.label,
      role: name,
      avatar: persona?.avatar,
    );
  }

  /// The instructions a tool gets for this role: shared rules, the role's
  /// responsibilities, and that tool's extra instructions.
  String instructionsFor(AgentTool tool) => [
    sharedInstructions.trim(),
    '## Your role: $name',
    responsibilities.trim(),
    tuningFor(tool).extraInstructions.trim(),
  ].where((part) => part.isNotEmpty).join('\n\n');

  /// Loads `config/roles/<file>` and `_common.yaml` from the app's assets.
  static Future<RoleConfig> load(AssetBundle bundle, String file) async {
    final common = await bundle.loadString('config/roles/_common.yaml');
    final role = await bundle.loadString('config/roles/$file');
    return parse(common: common, role: role);
  }

  static RoleConfig parse({required String common, required String role}) {
    final commonYaml = _map(loadYaml(common));
    final roleYaml = _map(loadYaml(role));
    final tuningYaml = _map(roleYaml['tuning']);
    final personasYaml = _map(roleYaml['personas']);
    final switchYaml = _map(roleYaml['switch_when']);

    final order = [
      for (final name in _list(roleYaml['order']))
        ...AgentTool.values.where((tool) => tool.name == name),
    ];

    return RoleConfig(
      name: _string(roleYaml['name']) ?? 'Developer',
      order: order.isEmpty ? AgentTool.values : order,
      sharedInstructions: _string(commonYaml['shared_instructions']) ?? '',
      responsibilities: _string(roleYaml['responsibilities']) ?? '',
      readOnly: roleYaml['read_only'] == true,
      issuesToBoard: roleYaml['issues_to_board'] == true,
      checks: [
        for (final entry in _list(roleYaml['done_when']))
          if (entry is Map) ?_string(entry['command']),
      ],
      onPass: _next(roleYaml['on_pass']),
      onFail: _next(roleYaml['on_fail']),
      maxRetries: switch (roleYaml['max_retries']) {
        final int n when n > 0 => n,
        _ => 0,
      },
      tuning: {
        for (final tool in AgentTool.values)
          if (tuningYaml[tool.name] != null)
            tool: _tuning(_map(tuningYaml[tool.name])),
      },
      switchAt: {
        for (final tool in AgentTool.values)
          if (switchYaml['${tool.name}_usage_percent'] case final num percent)
            tool: percent.toDouble(),
      },
      personas: {
        for (final tool in AgentTool.values)
          if (_map(personasYaml[tool.name]) case final persona
              when _string(persona['name']) != null)
            tool: Persona(
              name: _string(persona['name'])!,
              avatar: _string(persona['avatar']),
            ),
      },
    );
  }

  static ToolTuning _tuning(Map<String, Object?> yaml) => ToolTuning(
    permissionMode: _string(yaml['permission_mode']),
    allowedTools: [
      for (final rule in _list(yaml['allowed_tools'])) rule.toString(),
    ],
    sandbox: _string(yaml['sandbox']),
    reasoningEffort: _string(yaml['reasoning_effort']),
    extraInstructions: _string(yaml['extra_instructions']) ?? '',
  );

  static Map<String, Object?> _map(Object? value) => value is Map
      ? {for (final MapEntry(:key, :value) in value.entries) '$key': value}
      : const {};

  static List<Object?> _list(Object? value) =>
      value is List ? value.toList() : const [];

  static String? _string(Object? value) => value is String ? value : null;

  static String? _next(Object? value) {
    final name = _string(value);
    return name == 'finish' ? null : name;
  }
}
