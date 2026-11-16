import 'package:flutter/material.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';

import '../../theme/app_theme.dart';

/// An agent's reply, rendered as plain Markdown without a bubble.
class MessageMarkdown extends StatelessWidget {
  const MessageMarkdown(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final quest = context.quest;
    final body = theme.textTheme.bodyLarge!.copyWith(
      fontSize: 15,
      height: 1.55,
      color: theme.colorScheme.onSurface,
    );
    final mono = monoStyle(context, size: 13.5);

    return MarkdownBody(
      data: text,
      selectable: true,
      // Agents often put answers on separate lines without a blank line in
      // between; keep those breaks instead of joining the lines.
      softLineBreak: true,
      styleSheet: MarkdownStyleSheet.fromTheme(theme).copyWith(
        p: body,
        listBullet: body,
        h1: body.copyWith(fontSize: 20, fontWeight: FontWeight.w600),
        h2: body.copyWith(fontSize: 18, fontWeight: FontWeight.w600),
        h3: body.copyWith(fontSize: 16, fontWeight: FontWeight.w600),
        strong: const TextStyle(fontWeight: FontWeight.w600),
        a: TextStyle(color: quest.accent, decoration: TextDecoration.underline),
        code: mono.copyWith(backgroundColor: quest.codeBackground),
        codeblockPadding: const EdgeInsets.all(12),
        codeblockDecoration: BoxDecoration(
          color: quest.codeBackground,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: quest.border),
        ),
        blockSpacing: 12,
        tableHead: body.copyWith(fontWeight: FontWeight.w600),
        tableBody: body,
        tableBorder: TableBorder.all(color: quest.border),
        tableCellsPadding: const EdgeInsets.symmetric(
          horizontal: 10,
          vertical: 6,
        ),
        blockquoteDecoration: BoxDecoration(
          border: Border(left: BorderSide(color: quest.border, width: 3)),
        ),
      ),
    );
  }
}
