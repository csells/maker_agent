// maker_cli.dart
//
// A single-file Dart CLI that:
//   1. Takes a natural-language software goal as a CLI argument.
//   2. Uses dartantic_ai to decompose it into micro coding steps.
//   3. Uses a MAKER-style micro agent with voting to generate file contents
//      for each step and write them to disk.
//
// Usage:
//   dart run maker_cli.dart "create a multi-user group chat app in Flutter that uses Firebase for auth and storage"
//
// Requirements in pubspec.yaml:
//   dependencies:
//     dartantic_ai: ^1.3.0
//     dartantic_interface: ^1.2.0
//     json_schema: ^5.1.3  // or similar
//
// Environment:
//   Set your provider API key as usual for dartantic (e.g. OPENAI_API_KEY).
//   Adjust the model string below if you want a specific model name.

import 'dart:io';

import 'package:dartantic_ai/dartantic_ai.dart';
import 'package:dartantic_interface/dartantic_interface.dart';
import 'package:json_schema/json_schema.dart';

/// A single micro coding step in the overall plan.
class CodingStep {
  final String id;
  final String description;
  final String targetFile;

  CodingStep({
    required this.id,
    required this.description,
    required this.targetFile,
  });

  factory CodingStep.fromJson(Map<String, dynamic> json) {
    return CodingStep(
      id: json['id'] as String,
      description: json['description'] as String,
      targetFile: json['targetFile'] as String,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'description': description,
    'targetFile': targetFile,
  };

  @override
  String toString() => '[$id] $targetFile: $description';
}

/// A plan is just an ordered list of coding steps.
class Plan {
  final List<CodingStep> steps;

  Plan({required this.steps});

  factory Plan.fromJson(Map<String, dynamic> json) {
    final raw = json['steps'] as List<dynamic>? ?? const [];
    return Plan(
      steps: raw
          .map((e) => CodingStep.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }

  Map<String, dynamic> toJson() => {
    'steps': steps.map((s) => s.toJson()).toList(),
  };
}

/// A "patch" is the new full contents for a single file.
class FilePatch {
  final String filePath;
  final String fullContents;
  final String description;

  FilePatch({
    required this.filePath,
    required this.fullContents,
    required this.description,
  });

  factory FilePatch.fromJson(Map<String, dynamic> json) {
    return FilePatch(
      filePath: json['filePath'] as String,
      fullContents: json['fullContents'] as String,
      description: (json['description'] as String?) ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
    'filePath': filePath,
    'fullContents': fullContents,
    'description': description,
  };
}

/// Entry point.
Future<void> main(List<String> args) async {
  // Parse -o / --output and -f / --file arguments
  String outputDir = '.';
  String? promptFile;
  final remainingArgs = <String>[];

  for (var i = 0; i < args.length; i++) {
    if (args[i] == '-o' || args[i] == '--output') {
      if (i + 1 < args.length) {
        outputDir = args[i + 1];
        i++; // Skip the next argument
      }
    } else if (args[i].startsWith('-o=')) {
      outputDir = args[i].substring(3);
    } else if (args[i].startsWith('--output=')) {
      outputDir = args[i].substring(9);
    } else if (args[i] == '-f' || args[i] == '--file') {
      if (i + 1 < args.length) {
        promptFile = args[i + 1];
        i++; // Skip the next argument
      }
    } else if (args[i].startsWith('-f=')) {
      promptFile = args[i].substring(3);
    } else if (args[i].startsWith('--file=')) {
      promptFile = args[i].substring(7);
    } else {
      remainingArgs.add(args[i]);
    }
  }

  if (remainingArgs.isEmpty && promptFile == null) {
    stderr.writeln(
      'Usage: dart run maker_cli.dart [-o <output_dir>] [-f <prompt_file>] "<goal>"',
    );
    stderr.writeln('');
    stderr.writeln('Options:');
    stderr.writeln('  -o, --output <dir>   Output directory (default: .)');
    stderr.writeln('  -f, --file <file>    Read prompt from file');
    exitCode = 64;
    return;
  }

  String goal;
  if (promptFile != null) {
    final file = File(promptFile);
    if (!await file.exists()) {
      stderr.writeln('Error: Prompt file not found: $promptFile');
      exitCode = 1;
      return;
    }
    goal = await file.readAsString();
    stdout.writeln('📄 Reading prompt from: $promptFile');
  } else {
    goal = remainingArgs.join(' ');
  }
  stdout.writeln('Goal: $goal');
  stdout.writeln('Output directory: $outputDir');
  stdout.writeln('Planning micro steps...');

  // Create an agent using the latest OpenAI model
  final agent = Agent('openai-responses:gpt-5.1-codex');

  // 1. Decompose into micro steps.
  final plan = await _planSteps(agent, goal);

  if (plan.steps.isEmpty) {
    stderr.writeln('Planning produced no steps. Aborting.');
    exitCode = 1;
    return;
  }

  stdout.writeln('Planned ${plan.steps.length} micro steps:\n');
  for (final step in plan.steps) {
    stdout.writeln('  - $step');
  }

  stdout.writeln('\nExecuting steps with MAKER-style voting...\n');

  // 2. Execute each step via micro-agent + voting.
  await _executePlan(agent, plan, outputDir);

  stdout.writeln(
    '\nAll steps processed. Check your project files in $outputDir',
  );
}

/// Build the JSON schema for a Plan (list of CodingStep).
JsonSchema _planSchema() {
  return JsonSchema.create({
    'type': 'object',
    'properties': {
      'steps': {
        'type': 'array',
        'items': {
          'type': 'object',
          'properties': {
            'id': {'type': 'string'},
            'description': {'type': 'string'},
            'targetFile': {'type': 'string'},
          },
          'required': ['id', 'description', 'targetFile'],
        },
      },
    },
    'required': ['steps'],
  });
}

/// Build the JSON schema for a FilePatch.
JsonSchema _patchSchema() {
  return JsonSchema.create({
    'type': 'object',
    'properties': {
      'filePath': {'type': 'string'},
      'fullContents': {'type': 'string'},
      'description': {'type': 'string'},
    },
    'required': ['filePath', 'fullContents'],
  });
}

/// Uses the agent to decompose a high-level goal into small coding steps.
Future<Plan> _planSteps(Agent agent, String goal) async {
  final history = <ChatMessage>[
    ChatMessage.system('''
You are a senior software architect and project planner.

Decompose the user's software goal into an ordered list of SMALL, NEARLY-INDEPENDENT coding steps.

Each step should:
- Focus on work that could be done in roughly 5–15 minutes.
- Have a clear, concrete description (what to do).
- Specify a single primary Dart or Flutter file path to work in (relative to the project root).

You MUST return JSON that matches the provided schema. Do NOT include code.
'''),
  ];

  final prompt =
      '''
Decompose this goal into micro coding steps:

Goal:
$goal

Schema:
- steps: list of { id: string, description: string, targetFile: string }
''';

  final result = await agent.sendFor<Plan>(
    prompt,
    history: history,
    outputSchema: _planSchema(),
    outputFromJson: (json) => Plan.fromJson(json),
  );

  return result.output;
}

/// Executes all steps in the plan using a MAKER-style voting micro-agent.
Future<void> _executePlan(Agent agent, Plan plan, String outputDir) async {
  var stepIndex = 0;
  for (final step in plan.steps) {
    stepIndex++;
    stdout.writeln('---');
    stdout.writeln('Step $stepIndex/${plan.steps.length}: $step');

    final filePath = '$outputDir/${step.targetFile}';
    final file = File(filePath);
    final existingContents = await file.exists()
        ? await file.readAsString()
        : '';

    final patch = await _voteForBestPatch(
      agent: agent,
      step: step,
      existingContents: existingContents,
      k: 2, // ahead-by-k threshold for MAKER-style voting
      batchSize: 3,
      maxRounds: 3,
    );

    // Ensure directories exist.
    await file.parent.create(recursive: true);
    await file.writeAsString(patch.fullContents);

    stdout.writeln('  -> Wrote ${patch.filePath}');
    if (patch.description.isNotEmpty) {
      stdout.writeln('     Description: ${patch.description}');
    }
  }
}

/// Canonical key used to compare patches during voting.
String _canonicalPatchKey(FilePatch patch) {
  // For now, just use filePath + contents.
  return '${patch.filePath}::${patch.fullContents.hashCode}';
}

/// Simple red-flagging heuristic to discard obviously bad patches.
bool _isRedFlagPatch(FilePatch patch, String previousContents) {
  final contents = patch.fullContents.trim();

  if (contents.isEmpty) {
    return true;
  }

  // If contents are identical to previous file, assume it's not helpful.
  if (contents == previousContents.trim()) {
    return true;
  }

  // Add more heuristics here if desired (e.g. must contain "import" or "class"
  // for Dart files).
  return false;
}

/// MAKER-style voting: sample multiple candidate patches until one is ahead by k.
Future<FilePatch> _voteForBestPatch({
  required Agent agent,
  required CodingStep step,
  required String existingContents,
  int k = 2,
  int batchSize = 3,
  int maxRounds = 3,
}) async {
  final counts = <String, int>{};
  final representative = <String, FilePatch>{};

  for (var round = 0; round < maxRounds; round++) {
    stdout.writeln('  Sampling round ${round + 1}...');

    final futures = List.generate(
      batchSize,
      (_) => _proposePatch(agent, step, existingContents),
    );

    final patches = await Future.wait(futures);

    for (final patch in patches) {
      if (_isRedFlagPatch(patch, existingContents)) {
        continue;
      }

      final key = _canonicalPatchKey(patch);
      final newCount = (counts[key] ?? 0) + 1;
      counts[key] = newCount;
      representative[key] ??= patch;
    }

    if (counts.isEmpty) {
      // All candidates were red-flagged; continue to next round.
      continue;
    }

    // Find top two candidates by vote count.
    final sorted = counts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    final top = sorted.first;
    final secondCount = sorted.length > 1 ? sorted[1].value : 0;
    final margin = top.value - secondCount;

    stdout.writeln(
      '  Current leader has ${top.value} votes (margin $margin, need >= $k).',
    );

    if (margin >= k) {
      stdout.writeln('  -> Winner selected for this step.');
      return representative[top.key]!;
    }
  }

  // Fallback: choose the candidate with the most votes so far,
  // or a single proposal if everything else failed.
  if (counts.isNotEmpty) {
    final bestEntry = counts.entries.reduce(
      (a, b) => a.value >= b.value ? a : b,
    );
    stdout.writeln('  -> Using best-so-far candidate as fallback.');
    return representative[bestEntry.key]!;
  }

  stdout.writeln(
    '  -> Voting failed; falling back to a single micro-agent call.',
  );
  return _proposePatch(agent, step, existingContents);
}

/// Propose a single FilePatch for one micro step and one file.
Future<FilePatch> _proposePatch(
  Agent agent,
  CodingStep step,
  String existingContents,
) async {
  final history = <ChatMessage>[
    ChatMessage.system('''
You are a precise coding micro-agent.

You are given:
- A single micro coding step with a clear description.
- The path of the primary file to work on.
- The current contents of that file (which may be empty if it does not exist).

Your job:
- Produce the COMPLETE new contents for that file as it should look AFTER this step.
- Preserve existing useful code when appropriate.
- Make minimal, focused changes that move the project closer to the overall goal.
- Do NOT touch any other files; only the given filePath.

Return a JSON object matching the schema exactly.
Do NOT include backticks, markdown, or commentary outside the JSON fields.
'''),
  ];

  final prompt =
      '''
Micro step:
ID: ${step.id}
Description: ${step.description}
Target file: ${step.targetFile}

Current contents of ${step.targetFile}:
${existingContents.isEmpty ? '(file does not exist yet)' : existingContents}

Return a JSON object:
- filePath: string (must equal the given targetFile, or a closely-related path)
- fullContents: string (the entire file contents after this step)
- description: short natural-language summary of the change
''';

  final result = await agent.sendFor<FilePatch>(
    prompt,
    history: history,
    outputSchema: _patchSchema(),
    outputFromJson: (json) => FilePatch.fromJson(json),
  );

  return result.output;
}
