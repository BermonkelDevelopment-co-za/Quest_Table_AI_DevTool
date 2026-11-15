import 'package:flutter/services.dart';
import 'package:yaml/yaml.dart';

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

/// A role from config/roles/, combined with the shared rules in _common.yaml.
class RoleConfig {
  const RoleConfig({
    required this.name,
    required this.order,
    required this.sharedInstructions,
    required this.responsibilities,
    required this.tuning,
  });

  final String name;

  /// Which tool goes first, and which is the backup.
  final List<AgentTool> order;
  final String sharedInstructions;
  final String responsibilities;
  final Map<AgentTool, ToolTuning> tuning;

  ToolTuning tuningFor(AgentTool tool) => tuning[tool] ?? const ToolTuning();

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

    final order = [
      for (final name in _list(roleYaml['order']))
        ...AgentTool.values.where((tool) => tool.name == name),
    ];

    return RoleConfig(
      name: _string(roleYaml['name']) ?? 'Developer',
      order: order.isEmpty ? AgentTool.values : order,
      sharedInstructions: _string(commonYaml['shared_instructions']) ?? '',
      responsibilities: _string(roleYaml['responsibilities']) ?? '',
      tuning: {
        for (final tool in AgentTool.values)
          if (tuningYaml[tool.name] != null)
            tool: _tuning(_map(tuningYaml[tool.name])),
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
}
