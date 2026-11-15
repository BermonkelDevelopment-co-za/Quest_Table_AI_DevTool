import 'package:flutter_test/flutter_test.dart';
import 'package:quest_table/agents/status_line.dart';

void main() {
  test('reads each status from the last line', () {
    expect(parseStatusLine('Built the screen.\nSTATUS: DONE'), RoleStatus.done);
    expect(
      parseStatusLine('Tests fail.\nSTATUS: NEEDS_FIX'),
      RoleStatus.needsFix,
    );
    expect(
      parseStatusLine('Need a decision.\r\nSTATUS: BLOCKED\r\n\n'),
      RoleStatus.blocked,
    );
  });

  test('returns null when the status line is missing or not last', () {
    expect(parseStatusLine(''), isNull);
    expect(parseStatusLine('All done!'), isNull);
    expect(parseStatusLine('STATUS: DONE\nOne more thing...'), isNull);
    expect(parseStatusLine('STATUS: done'), isNull);
    expect(parseStatusLine('STATUS: FINISHED'), isNull);
  });
}
