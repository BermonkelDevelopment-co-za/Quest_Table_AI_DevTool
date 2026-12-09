import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quest_table/agents/codex/codex_usage.dart';
import 'package:quest_table/agents/tool_locator.dart';

void main() {
  test(
    'installed Codex returns account allowance without a model turn',
    () async {
      final executable = ToolLocator().codex();
      expect(executable, isNotNull, reason: 'Codex must be installed.');
      final usage = await readCodexUsage(executable!, null);
      expect(
        usage.percent,
        isNotNull,
        reason: 'Sign in with a ChatGPT account.',
      );
      expect(usage.percent, inInclusiveRange(0, 100));
    },
    skip: Platform.environment['QT_CODEX_USAGE'] != '1',
    timeout: const Timeout(Duration(minutes: 1)),
  );
}
