import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quest_table/agents/claude_mods.dart';

void main() {
  test('only enabled plugins from the pack count as installed', () {
    expect(
      enabledMods(
        jsonEncode({
          'enabledPlugins': {
            'ponytail@ponytail': true,
            'smart-compact@token-saving-mods': true,
            'cache-clock@token-saving-mods': false,
          },
        }),
      ),
      ['smart-compact'],
    );
    expect(enabledMods(null), isEmpty);
    expect(enabledMods('not json'), isEmpty);
  });

  test('switches turn mods off and keep the other keys', () {
    final dir = Directory.systemTemp.createTempSync('qt_mods');
    addTearDown(() => dir.deleteSync(recursive: true));
    File('${dir.path}/settings.json').writeAsStringSync(
      jsonEncode({
        'enabledPlugins': {
          'handoff@token-saving-mods': true,
          'light-start@token-saving-mods': true,
        },
      }),
    );
    final files = ClaudeModsFiles(dir.path);
    expect(files.read().isOn('handoff'), isTrue);

    files.setOn('handoff', false);
    files.setOn('light-start', true);
    final mods = files.read();
    expect(mods.installed, ['handoff', 'light-start']);
    expect(mods.isOn('handoff'), isFalse);
    expect(mods.isOn('light-start'), isTrue);

    files.setOn('handoff', true);
    final raw = jsonDecode(
      File('${dir.path}/mods/switches.json').readAsStringSync(),
    );
    expect(raw, {'handoff': true, 'light-start': true});
  });
}
