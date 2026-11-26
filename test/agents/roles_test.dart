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
    expect(qa.issuesToBoard, isTrue);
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

  test('Risk Ranger: Claude only, writes its register under docs/risk/', () {
    final risk = _load('risk.yaml');
    expect(risk.name, 'Risk Ranger');
    expect(risk.order, [AgentTool.claude]);
    expect(risk.speaker(AgentTool.claude).name, 'Twinkle Toes');
    final claude = risk.tuningFor(AgentTool.claude);
    expect(claude.allowedTools, contains('Edit(docs/risk/**)'));
    expect(claude.allowedTools, isNot(contains('Edit')));
    expect(claude.allowedTools, isNot(contains('Write')));
  });

  test("Codex's PATH leaves out the Store app shortcuts", () {
    const path =
        r'C:\Windows\system32;C:\Users\me\AppData\Local\Microsoft\WindowsApps;'
        r'C:\Program Files\Git\cmd;C:\Users\me\AppData\Local\Microsoft\WindowsApps\';
    expect(
      AgentCommand.withoutStoreApps(path),
      r'C:\Windows\system32;C:\Program Files\Git\cmd',
    );
    // The app package folder Codex itself lives in is kept.
    expect(
      AgentCommand.withoutStoreApps(
        r'C:\Program Files\WindowsApps\OpenAI.Codex',
      ),
      r'C:\Program Files\WindowsApps\OpenAI.Codex',
    );
    final env = AgentCommand.codexEnvironment(
      const AgentSettings(),
      path: r'C:\a;C:\Users\me\AppData\Local\Microsoft\WindowsApps',
    );
    expect(env['PATH'], r'C:\a');
  });

  test('every role is told the app handles handoffs and commits', () {
    for (final file in ['developer.yaml', 'qa.yaml', 'security.yaml']) {
      final role = _load(file);
      for (final tool in role.order) {
        final text = role.instructionsFor(tool);
        expect(text, contains("don't run the handoff skill"), reason: file);
        expect(text, isNot(contains('update HANDOFF.md')), reason: file);
        expect(text, isNot(contains(r'run $handoff')), reason: file);
      }
    }
  });
}
