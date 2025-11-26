import 'dart:async';
import 'dart:io';

import 'package:dartantic_ai/dartantic_ai.dart';
import 'package:json_schema/json_schema.dart';

/// MAKER AGENT CLI
///
/// Usage: dart maker_agent.dart "Your prompt here"
///
/// This tool implements the "Solving a Million-Step Task" architecture:
/// 1. Decomposes the prompt into atomic micro-steps.
/// 2. Executes each step using a Voting Ensemble (Consensus) pattern.
/// 3. Manages file state persistently.

// --- CONFIGURATION ---
const String kApiKeyEnv =
    'GEMINI_API_KEY'; // Ensure this is set in your environment
const String kModelPlanner = 'gemini-3-pro-preview';
const String kModelWorker = 'gemini-3-pro-preview'; // Using latest Gemini model
const int kVotingCount = 3; // 'k' from the paper (Use 5+ for complex tasks)
const String kDefaultOutputDir = './output_project';

void main(List<String> arguments) async {
  // Parse -o / --output and -f / --file arguments
  String outputDir = kDefaultOutputDir;
  String? promptFile;
  final remainingArgs = <String>[];

  for (var i = 0; i < arguments.length; i++) {
    if (arguments[i] == '-o' || arguments[i] == '--output') {
      if (i + 1 < arguments.length) {
        outputDir = arguments[i + 1];
        i++; // Skip the next argument
      }
    } else if (arguments[i].startsWith('-o=')) {
      outputDir = arguments[i].substring(3);
    } else if (arguments[i].startsWith('--output=')) {
      outputDir = arguments[i].substring(9);
    } else if (arguments[i] == '-f' || arguments[i] == '--file') {
      if (i + 1 < arguments.length) {
        promptFile = arguments[i + 1];
        i++; // Skip the next argument
      }
    } else if (arguments[i].startsWith('-f=')) {
      promptFile = arguments[i].substring(3);
    } else if (arguments[i].startsWith('--file=')) {
      promptFile = arguments[i].substring(7);
    } else {
      remainingArgs.add(arguments[i]);
    }
  }

  if (remainingArgs.isEmpty && promptFile == null) {
    print('❌ Error: Please provide a prompt or use -f <file>.');
    print(
      'Usage: dart maker_agent.dart [-o <output_dir>] [-f <prompt_file>] "prompt"',
    );
    print('');
    print('Options:');
    print(
      '  -o, --output <dir>   Output directory (default: $kDefaultOutputDir)',
    );
    print('  -f, --file <file>    Read prompt from file');
    exit(1);
  }

  String userPrompt;
  if (promptFile != null) {
    final file = File(promptFile);
    if (!await file.exists()) {
      print('❌ Error: Prompt file not found: $promptFile');
      exit(1);
    }
    userPrompt = await file.readAsString();
    print('📄 Reading prompt from: $promptFile');
  } else {
    userPrompt = remainingArgs.first;
  }
  final apiKey = Platform.environment[kApiKeyEnv];

  if (apiKey == null || apiKey.isEmpty) {
    print('❌ Error: $kApiKeyEnv environment variable not set.');
    exit(1);
  }

  // Initialize Agents
  // We use a stronger model for planning and a faster model for the voting loop
  final plannerAgent = Agent('google:$kModelPlanner');
  final workerAgent = Agent('google:$kModelWorker');

  final orchestrator = MakerOrchestrator(
    planner: plannerAgent,
    worker: workerAgent,
    outputDir: outputDir,
  );

  await orchestrator.run(userPrompt);
}

// --- ORCHESTRATOR ---

class MakerOrchestrator {
  final Agent planner;
  final Agent worker;
  final String outputDir;
  final StateManager stateManager;

  MakerOrchestrator({
    required this.planner,
    required this.worker,
    required this.outputDir,
  }) : stateManager = StateManager(outputDir);

  Future<void> run(String goal) async {
    print('\n🚀 MAKER AGENT STARTED');
    print('🎯 Goal: $goal');
    print('📂 Output Directory: $outputDir\n');

    // 1. DECOMPOSITION PHASE
    print('🧠 Phase 1: Decomposition (Planning)...');
    final plan = await _generatePlan(goal);
    print('✅ Plan generated: ${plan.steps.length} micro-steps.\n');

    // 2. EXECUTION LOOP
    print('🛠️ Phase 2: Execution (Voting Loop)...');

    for (var i = 0; i < plan.steps.length; i++) {
      final step = plan.steps[i];
      final progress = "Step ${i + 1}/${plan.steps.length}";

      print('\n[$progress] Processing: "${step.instruction}"');
      print('   Target: ${step.targetFile}');

      // A. Read Current State (Grounding)
      final context = await stateManager.getProjectContext();

      // B. Execute with Voting (MAKER Magic)
      try {
        final winner = await _executeStepWithVoting(step, context);

        // C. Commit Change
        await stateManager.writeFile(step.targetFile, winner.codeContent);
        print('   ✅ Consensus reached. File updated.');
      } catch (e) {
        print('   ❌ Step failed: $e');
        // In a real MAKER system, you would implement retry/backoff here
      }
    }

    print('\n🎉 Mission Accomplished! Project built in $outputDir');
  }

  /// Generates the micro-steps using the Planner Agent
  Future<DevelopmentPlan> _generatePlan(String goal) async {
    final prompt =
        '''
    You are a Senior Architect. Break the following coding goal into atomic, sequential micro-steps.
    
    GOAL: "$goal"
    
    RULES:
    1. Each step must be a specific action on a SINGLE file (create or edit).
    2. Start with scaffolding (pubspec, main.dart).
    3. Separate interface definition from implementation.
    4. Steps must be strictly sequential (dependencies first).
    5. Return a valid JSON object matching the schema.
    ''';

    final response = await planner.sendFor<Map<String, dynamic>>(
      prompt,
      outputSchema: DevelopmentPlan.schema,
    );

    return DevelopmentPlan.fromJson(response.output);
  }

  /// Spawns 'k' agents, has them generate code, and votes on the result.
  Future<CodeUpdate> _executeStepWithVoting(
    ProjectStep step,
    String context,
  ) async {
    // We run k requests in parallel
    final futures = List.generate(
      kVotingCount,
      (index) => _singleWorkerAttempt(step, context, index),
    );

    print('   🗳️  Spawning $kVotingCount micro-agents for consensus...');
    final candidates = await Future.wait(futures);

    // Vote Counting
    final votes = <String, int>{};
    final contentMap = <String, CodeUpdate>{};

    for (var candidate in candidates) {
      // We normalize whitespace/trim to ensure fair voting on code logic
      final key = candidate.codeContent.trim();
      votes[key] = (votes[key] ?? 0) + 1;
      contentMap[key] = candidate;
    }

    // Find Winner
    var maxVotes = 0;
    String? winningKey;

    votes.forEach((key, count) {
      if (count > maxVotes) {
        maxVotes = count;
        winningKey = key;
      }
    });

    if (winningKey == null) {
      throw Exception("No votes cast.");
    }

    final winner = contentMap[winningKey]!;
    // Optional: Check if consensus is strong enough (e.g. > 50%)

    return winner;
  }

  Future<CodeUpdate> _singleWorkerAttempt(
    ProjectStep step,
    String context,
    int id,
  ) async {
    final prompt =
        '''
    CONTEXT:
    $context

    TASK:
    Perform this specific step: "${step.instruction}"
    
    TARGET FILE: ${step.targetFile}

    REQUIREMENTS:
    - Return the FULL content of the target file (not just diffs).
    - If the file exists, update it. If not, create it.
    - Be strictly correct.
    ''';

    final response = await worker.sendFor<Map<String, dynamic>>(
      prompt,
      outputSchema: CodeUpdate.schema,
    );
    return CodeUpdate.fromJson(response.output);
  }
}

// --- STATE MANAGER ---

class StateManager {
  final String rootPath;

  StateManager(this.rootPath);

  Future<String> getProjectContext() async {
    final dir = Directory(rootPath);
    if (!await dir.exists()) return "Project is currently empty.";

    final buffer = StringBuffer("CURRENT PROJECT STATE:\n");

    await for (final entity in dir.list(recursive: true)) {
      if (entity is File) {
        // Skip hidden files or binary files if necessary
        if (entity.path.contains('/.')) continue;

        // Relative path for the context
        final relativePath = entity.path.replaceFirst('$rootPath/', '');
        buffer.writeln('--- FILE: $relativePath ---');
        try {
          buffer.writeln(await entity.readAsString());
        } catch (e) {
          buffer.writeln('[Binary or Unreadable]');
        }
        buffer.writeln('--- END FILE ---\n');
      }
    }
    return buffer.toString();
  }

  Future<void> writeFile(String relativePath, String content) async {
    final file = File('$rootPath/$relativePath');
    if (!await file.exists()) {
      await file.create(recursive: true);
    }
    await file.writeAsString(content);
  }
}

// --- DATA MODELS (Manually Implemented for Single-File usage) ---

class DevelopmentPlan {
  final List<ProjectStep> steps;

  DevelopmentPlan({required this.steps});

  // Manual FromJson
  factory DevelopmentPlan.fromJson(Map<String, dynamic> json) {
    return DevelopmentPlan(
      steps: (json['steps'] as List)
          .map((e) => ProjectStep.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }

  // Schema Definition for dartantic_ai
  static final schema = JsonSchema.create({
    'type': 'object',
    'properties': {
      'steps': {
        'type': 'array',
        'items': ProjectStep.schemaMap,
        'description': 'The ordered list of micro-steps to build the app.',
      },
    },
    'required': ['steps'],
  });
}

class ProjectStep {
  final String instruction;
  final String targetFile;

  ProjectStep({required this.instruction, required this.targetFile});

  factory ProjectStep.fromJson(Map<String, dynamic> json) {
    return ProjectStep(
      instruction: json['instruction'] as String,
      targetFile: json['targetFile'] as String,
    );
  }

  static const schemaMap = {
    'type': 'object',
    'properties': {
      'instruction': {
        'type': 'string',
        'description': 'Precise, atomic instruction for the coder.',
      },
      'targetFile': {
        'type': 'string',
        'description':
            'The relative path of the file to create or edit (e.g., lib/main.dart).',
      },
    },
    'required': ['instruction', 'targetFile'],
  };
}

class CodeUpdate {
  final String codeContent;
  final String reasoning;

  CodeUpdate({required this.codeContent, required this.reasoning});

  factory CodeUpdate.fromJson(Map<String, dynamic> json) {
    return CodeUpdate(
      codeContent: json['codeContent'] as String,
      reasoning: json['reasoning'] as String,
    );
  }

  static final schema = JsonSchema.create({
    'type': 'object',
    'properties': {
      'codeContent': {
        'type': 'string',
        'description': 'The full, executable code for the file.',
      },
      'reasoning': {
        'type': 'string',
        'description': 'Brief explanation of the changes made.',
      },
    },
    'required': ['codeContent', 'reasoning'],
  });
}
