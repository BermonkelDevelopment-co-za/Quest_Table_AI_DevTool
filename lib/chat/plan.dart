import '../agents/agent_event.dart';

enum StepStatus { pending, inProgress, completed }

/// One step of the agent's own to-do list.
class PlanStep {
  PlanStep({
    required this.id,
    required this.text,
    this.status = StepStatus.pending,
  });

  final String id;
  final String text;
  StepStatus status;
}

/// The agent's step list while it works, like Claude Code's own checklist.
///
/// Built from tool calls the chat would otherwise show as steps:
/// - Claude Code: `TaskCreate` (`subject`; its result says "Task #1
///   created…") and `TaskUpdate` (`taskId`, `status`), captured from a real
///   run in test/fixtures/claude_tasks.jsonl. `ToolSearch`, `TaskList` and
///   `TaskGet` are bookkeeping around them.
/// - Codex: its `todo_list` item (`items: [{text, completed}]`), passed on by
///   the Codex parser as a tool use named [codexTodoList]. Shape from the
///   binary, not yet seen in a captured run.
class AgentPlan {
  static const codexTodoList = 'todo_list';

  /// Tool calls that belong to the plan, never shown as chat steps.
  static const tools = {
    'TaskCreate',
    'TaskUpdate',
    'TaskList',
    'TaskGet',
    'ToolSearch',
    codexTodoList,
  };

  final List<PlanStep> steps = [];
  final Map<String, String> _creating = {}; // tool use id -> subject
  final Set<String> _ids = {}; // tool use ids of plan calls

  bool get isEmpty => steps.isEmpty;
  int get completed =>
      steps.where((s) => s.status == StepStatus.completed).length;

  void clear() {
    steps.clear();
    _creating.clear();
    _ids.clear();
  }

  /// Takes a plan tool call; false for any other tool.
  bool use(ToolUse event) {
    if (!tools.contains(event.name)) return false;
    _ids.add(event.id);
    final input = event.input;
    switch (event.name) {
      case 'TaskCreate':
        if (input['subject'] case final String subject) {
          _creating[event.id] = subject;
        }
      case 'TaskUpdate':
        final step = steps.where((s) => s.id == '${input['taskId']}');
        if (step.isEmpty) break;
        switch (input['status']) {
          case 'pending':
            step.first.status = StepStatus.pending;
          case 'in_progress':
            step.first.status = StepStatus.inProgress;
          case 'completed':
            step.first.status = StepStatus.completed;
          case 'deleted':
            steps.remove(step.first);
        }
      case codexTodoList:
        if (input['items'] case final List items) {
          steps
            ..clear()
            ..addAll([
              for (final (i, item) in items.indexed)
                if (item is Map && item['text'] is String)
                  PlanStep(
                    id: '$i',
                    text: item['text'] as String,
                    status: item['completed'] == true
                        ? StepStatus.completed
                        : StepStatus.pending,
                  ),
            ]);
          // Codex only says done or not: the first open step is the current.
          final next = steps.where((s) => s.status != StepStatus.completed);
          if (next.isNotEmpty) next.first.status = StepStatus.inProgress;
        }
    }
    return true;
  }

  /// Takes the result of a plan tool call; false for any other result.
  bool result(ToolResult event) {
    if (!_ids.contains(event.toolUseId)) return false;
    final subject = _creating.remove(event.toolUseId);
    if (subject != null && !event.isError) {
      final id = RegExp(r'#(\w+)').firstMatch(event.content)?.group(1);
      if (id != null) steps.add(PlanStep(id: id, text: subject));
    }
    return true;
  }
}
