import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quest_table/agents/agent_run.dart';
import 'package:quest_table/agents/agent_settings.dart';
import 'package:quest_table/chat/chat_item.dart';
import 'package:quest_table/roles/role_config.dart';

RoleConfig _load(String file) => RoleConfig.parse(
  common: File('config/roles/_common.yaml').readAsStringSync(),
  role: File('config/roles/$file').readAsStringSync(),
);

void main() {
  test('QA Engineer: Codex first, Claude backup, may only edit tests', () {
    final qa = _load('qa.yaml');
    expect(qa.name, 'QA Engineer');
    expect(qa.order, [AgentTool.codex, AgentTool.claude]);
    expect(qa.speaker(AgentTool.codex).name, 'Bugsy');
    expect(qa.speaker(AgentTool.claude).name, 'Clueso');
    final claude = qa.tuningFor(AgentTool.claude);
    expect(claude.allowedTools, contains('Edit(test/**)'));
    expect(claude.allowedTools, isNot(contains('Edit')));
    expect(claude.allowedTools, isNot(contains('Write')));
  });

  test('Security Reviewer is read-only on both tools', () {
    final security = _load('security.yaml');
    expect(security.name, 'Security Reviewer');
    expect(security.order, [AgentTool.codex, AgentTool.claude]);
    expect(security.tuningFor(AgentTool.codex).sandbox, 'read-only');
    final tools = security.tuningFor(AgentTool.claude).allowedTools;
    expect(
      tools.where((t) => t.startsWith('Edit') || t.startsWith('Write')),
      isEmpty,
    );

    // With "Approve for me" the run gets exactly that.
    final codex = AgentCommand.codex(
      executable: 'codex.exe',
      prompt: 'Review the last commit',
      role: security,
      access: AccessLevel.approveForMe,
    );
    expect(codex.arguments, contains('sandbox_mode="read-only"'));
  });

  test('Full access is ignored for the read-only Security Reviewer', () {
    final security = _load('security.yaml');
    expect(security.readOnly, isTrue);
    final codex = AgentCommand.codex(
      executable: 'codex.exe',
      prompt: 'Review',
      role: security,
      access: AccessLevel.fullAccess,
    ).arguments;
    expect(
      codex,
      isNot(contains('--dangerously-bypass-approvals-and-sandbox')),
    );
    expect(codex, contains('sandbox_mode="read-only"'));
    final claude = AgentCommand.claude(
      executable: 'claude.exe',
      prompt: 'Review',
      role: security,
      access: AccessLevel.fullAccess,
    ).arguments;
    expect(claude, isNot(contains('bypassPermissions')));

    // Other roles still get Full access when it's picked.
    final qa = _load('qa.yaml');
    expect(qa.readOnly, isFalse);
    expect(
      AgentCommand.codex(
        executable: 'codex.exe',
        prompt: 'x',
        role: qa,
        access: AccessLevel.fullAccess,
      ).arguments,
      contains('--dangerously-bypass-approvals-and-sandbox'),
    );
  });
}
