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

  test('withoutStatusLine drops only a final STATUS line', () {
    expect(withoutStatusLine('6 + 6 = 12\n\nSTATUS: DONE'), '6 + 6 = 12');
    expect(withoutStatusLine('Blocked.\r\nSTATUS: BLOCKED\n'), 'Blocked.');
    expect(withoutStatusLine('STATUS: DONE'), '');
    // Not a final status line: kept.
    expect(
      withoutStatusLine('STATUS: DONE\nmore text'),
      'STATUS: DONE\nmore text',
    );
    expect(withoutStatusLine('No status here'), 'No status here');
  });
}
