#!/usr/bin/env dart
// MAKER Agent - Massively Decomposed Agentic Process for Code Generation
//
// Based on the paper "Solving a Million-Step LLM Task with Zero Errors"
// https://arxiv.org/abs/2511.09030
//
// Usage:
//   dart run bin/maker_from_claude.dart "create a multi-user group chat app in Flutter"
//   dart run bin/maker_from_claude.dart --provider=google --k=3 "your prompt here"

import 'dart:convert';
import 'dart:io';

import 'package:args/args.dart';
import 'package:dartantic_ai/dartantic_ai.dart';
import 'package:json_schema/json_schema.dart';

// ============================================================================
// Configuration
// ============================================================================

class MakerConfig {
  final String provider;
  final String planningModel;
  final String executionModel;
  final int votingK; // First-to-ahead-by-K margin
  final int maxSamplesPerStep;
  final int maxReasoningLength; // Red-flag threshold
  final String outputDir;
  final bool verbose;

  const MakerConfig({
    this.provider = 'anthropic',
    this.planningModel = 'claude-opus-4-5',
    this.executionModel = 'claude-opus-4-5',
    this.votingK = 3,
    this.maxSamplesPerStep = 15,
    this.maxReasoningLength = 300,
    this.outputDir = './maker_output',
    this.verbose = false,
  });

  factory MakerConfig.fromArgs(ArgResults args) {
    return MakerConfig(
      provider: args['provider'] as String? ?? 'anthropic',
      planningModel:
          args['planning-model'] as String? ??
          _defaultPlanningModel(args['provider'] as String?),
      executionModel:
          args['execution-model'] as String? ??
          _defaultExecutionModel(args['provider'] as String?),
      votingK: int.tryParse(args['k'] as String? ?? '3') ?? 3,
      maxSamplesPerStep:
          int.tryParse(args['max-samples'] as String? ?? '15') ?? 15,
      outputDir: args['output'] as String? ?? './maker_output',
      verbose: args['verbose'] as bool? ?? false,
    );
  }

  /// Get the model string for dartantic_ai (e.g., "openai:gpt-4o")
  String get planningModelString => '$provider:$planningModel';
  String get executionModelString => '$provider:$executionModel';

  static String _defaultPlanningModel(String? provider) {
    return switch (provider) {
      'google' => 'gemini-3-pro-preview',
      'anthropic' => 'claude-opus-4-5',
      _ => 'gpt-5.1-codex',
    };
  }

  static String _defaultExecutionModel(String? provider) {
    return switch (provider) {
      'google' => 'gemini-3-pro-preview',
      'anthropic' => 'claude-opus-4-5',
      _ => 'gpt-5.1-codex',
    };
  }
}

// ============================================================================
// Structured Output Types
// ============================================================================

/// Represents the decomposed project structure
class ProjectDecomposition {
  final String projectName;
  final String description;
  final List<String> dependencies;
  final List<FileSpec> files;

  ProjectDecomposition({
    required this.projectName,
    required this.description,
    required this.dependencies,
    required this.files,
  });

  factory ProjectDecomposition.fromJson(Map<String, dynamic> json) {
    return ProjectDecomposition(
      projectName: json['projectName'] as String? ?? 'app',
      description: json['description'] as String? ?? '',
      dependencies:
          (json['dependencies'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          [],
      files:
          (json['files'] as List<dynamic>?)
              ?.map((e) => FileSpec.fromJson(e as Map<String, dynamic>))
              .toList() ??
          [],
    );
  }

  Map<String, dynamic> toJson() => {
    'projectName': projectName,
    'description': description,
    'dependencies': dependencies,
    'files': files.map((f) => f.toJson()).toList(),
  };

  static JsonSchema get schema => JsonSchema.create({
    'type': 'object',
    'properties': {
      'projectName': {'type': 'string'},
      'description': {'type': 'string'},
      'dependencies': {
        'type': 'array',
        'items': {'type': 'string'},
      },
      'files': {
        'type': 'array',
        'items': {
          'type': 'object',
          'properties': {
            'path': {'type': 'string'},
            'purpose': {'type': 'string'},
            'microSteps': {
              'type': 'array',
              'items': {'type': 'string'},
            },
          },
          'required': ['path', 'purpose', 'microSteps'],
        },
      },
    },
    'required': ['projectName', 'description', 'dependencies', 'files'],
  });
}

/// Specification for a single file to be created
class FileSpec {
  final String path;
  final String purpose;
  final List<String> microSteps;

  FileSpec({
    required this.path,
    required this.purpose,
    required this.microSteps,
  });

  factory FileSpec.fromJson(Map<String, dynamic> json) {
    return FileSpec(
      path: json['path'] as String? ?? 'unknown.dart',
      purpose: json['purpose'] as String? ?? '',
      microSteps:
          (json['microSteps'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          [],
    );
  }

  Map<String, dynamic> toJson() => {
    'path': path,
    'purpose': purpose,
    'microSteps': microSteps,
  };
}

/// Result of executing a single micro-step
class MicroStepResult {
  final String action;
  final String codeFragment;
  final String reasoning;

  MicroStepResult({
    required this.action,
    required this.codeFragment,
    required this.reasoning,
  });

  factory MicroStepResult.fromJson(Map<String, dynamic> json) {
    return MicroStepResult(
      action: json['action'] as String? ?? '',
      codeFragment: json['codeFragment'] as String? ?? '',
      reasoning: json['reasoning'] as String? ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
    'action': action,
    'codeFragment': codeFragment,
    'reasoning': reasoning,
  };

  /// Key for voting - we vote on the code fragment
  String get voteKey => codeFragment.trim();

  static JsonSchema get schema => JsonSchema.create({
    'type': 'object',
    'properties': {
      'action': {'type': 'string'},
      'codeFragment': {'type': 'string'},
      'reasoning': {'type': 'string'},
    },
    'required': ['action', 'codeFragment', 'reasoning'],
  });
}

/// Aggregated file content result
class FileResult {
  final String content;

  FileResult({required this.content});

  factory FileResult.fromJson(Map<String, dynamic> json) {
    return FileResult(content: json['content'] as String? ?? '');
  }

  static JsonSchema get schema => JsonSchema.create({
    'type': 'object',
    'properties': {
      'content': {'type': 'string'},
    },
    'required': ['content'],
  });
}

// ============================================================================
// MAKER Components
// ============================================================================

/// Phase 1: Decomposition Agent
/// Breaks down the high-level task into a project structure with micro-steps
class DecompositionAgent {
  final String modelString;
  final bool verbose;

  DecompositionAgent({required this.modelString, this.verbose = false});

  Future<ProjectDecomposition> decompose(String prompt) async {
    final agent = Agent(modelString);

    if (verbose) {
      print('📋 Decomposing task into micro-steps...');
    }

    final systemPrompt = '''
You are a software architect who decomposes coding tasks into ATOMIC micro-steps.

Your job is to take a high-level project request and break it down into:
1. A list of files that need to be created
2. For each file, a list of ATOMIC micro-steps

CRITICAL: Each micro-step must be a SINGLE, UNAMBIGUOUS action that produces ONE code fragment.

Good micro-steps:
- "Add the import statement for 'package:flutter/material.dart'"
- "Create the StatelessWidget class declaration named 'ChatScreen'"
- "Add the 'final String title' field to the AppBar"
- "Implement the build method returning a Scaffold"

Bad micro-steps (too vague or compound):
- "Create the main screen" (too vague)
- "Add imports and create the widget" (compound)
- "Implement the chat functionality" (too broad)

Aim for 5-15 micro-steps per file. Each step should produce 1-5 lines of code.
''';

    final result = await agent.sendFor<Map<String, dynamic>>('''$systemPrompt

Decompose this project into files and atomic micro-steps:

$prompt

Provide complete JSON output.''', outputSchema: ProjectDecomposition.schema);

    return ProjectDecomposition.fromJson(result.output);
  }
}

/// Phase 2: Micro-Step Executor with Voting
/// Executes individual micro-steps with first-to-ahead-by-K voting
class MicroStepExecutor {
  final String modelString;
  final MakerConfig config;

  MicroStepExecutor({required this.modelString, required this.config});

  /// Execute a single micro-step with voting for error correction
  Future<MicroStepResult> executeWithVoting({
    required String step,
    required String filePath,
    required String currentContent,
    required String fileContext,
  }) async {
    final votes = <String, List<MicroStepResult>>{};
    var sampleCount = 0;
    var redFlaggedCount = 0;

    while (sampleCount < config.maxSamplesPerStep) {
      // Temperature 0 for first sample (best guess), then 0.1 for diversity
      final temp = sampleCount == 0 ? 0.0 : 0.1;

      final result = await _executeSingleSample(
        step: step,
        filePath: filePath,
        currentContent: currentContent,
        fileContext: fileContext,
        temperature: temp,
      );

      sampleCount++;

      // Red-flag check: discard malformed or overly verbose responses
      if (result == null) {
        redFlaggedCount++;
        if (config.verbose) {
          print('    🚩 Sample $sampleCount red-flagged (malformed)');
        }
        continue;
      }

      if (result.reasoning.length > config.maxReasoningLength) {
        redFlaggedCount++;
        if (config.verbose) {
          print(
            '    🚩 Sample $sampleCount red-flagged (reasoning too long: ${result.reasoning.length} chars)',
          );
        }
        continue;
      }

      if (result.codeFragment.trim().isEmpty) {
        redFlaggedCount++;
        if (config.verbose) {
          print('    🚩 Sample $sampleCount red-flagged (empty code)');
        }
        continue;
      }

      // Record vote
      final key = result.voteKey;
      votes.putIfAbsent(key, () => []);
      votes[key]!.add(result);

      if (config.verbose) {
        print(
          '    ✓ Sample $sampleCount valid, votes: ${votes[key]!.length} for this variant',
        );
      }

      // Check for winner using first-to-ahead-by-K
      final winner = _checkForWinner(votes);
      if (winner != null) {
        if (config.verbose) {
          print(
            '    🏆 Winner found after $sampleCount samples ($redFlaggedCount red-flagged)',
          );
        }
        return winner;
      }
    }

    // Fallback: return most voted option
    if (votes.isEmpty) {
      throw StateError('No valid samples generated for step: $step');
    }

    final fallback = _getMostVoted(votes);
    if (config.verbose) {
      print(
        '    ⚠️  No clear winner, using most voted after $sampleCount samples',
      );
    }
    return fallback;
  }

  Future<MicroStepResult?> _executeSingleSample({
    required String step,
    required String filePath,
    required String currentContent,
    required String fileContext,
    required double temperature,
  }) async {
    try {
      final agent = Agent(modelString, temperature: temperature);

      final systemPrompt = '''
You are a precise code generation agent. You execute ONE atomic coding step.

RULES:
1. Output ONLY the code fragment for this specific step
2. Keep reasoning under 100 words
3. The code must be syntactically correct Dart/Flutter
4. Follow the exact JSON output format
''';

      final result = await agent.sendFor<Map<String, dynamic>>(
        '''$systemPrompt

FILE: $filePath
PURPOSE: $fileContext

CURRENT FILE CONTENT:
```dart
$currentContent
```

MICRO-STEP TO EXECUTE:
$step

Generate the code fragment for this step.''',
        outputSchema: MicroStepResult.schema,
      );

      return MicroStepResult.fromJson(result.output);
    } catch (e) {
      // Parsing error = red flag
      if (config.verbose) {
        print('    ⚠️  Parse error: $e');
      }
      return null;
    }
  }

  /// First-to-ahead-by-K voting check
  MicroStepResult? _checkForWinner(Map<String, List<MicroStepResult>> votes) {
    if (votes.isEmpty) return null;

    final sorted = votes.entries.toList()
      ..sort((a, b) => b.value.length.compareTo(a.value.length));

    // If only one candidate and it has K votes, it wins
    if (sorted.length == 1 && sorted.first.value.length >= config.votingK) {
      return sorted.first.value.first;
    }

    // If leader is ahead by K, it wins
    if (sorted.length >= 2) {
      final leader = sorted[0].value.length;
      final runnerUp = sorted[1].value.length;
      if (leader - runnerUp >= config.votingK) {
        return sorted[0].value.first;
      }
    }

    return null;
  }

  MicroStepResult _getMostVoted(Map<String, List<MicroStepResult>> votes) {
    final sorted = votes.entries.toList()
      ..sort((a, b) => b.value.length.compareTo(a.value.length));
    return sorted.first.value.first;
  }
}

/// Phase 3: File Assembler
/// Takes micro-step results and assembles them into complete files
class FileAssembler {
  final String modelString;
  final bool verbose;

  FileAssembler({required this.modelString, this.verbose = false});

  /// Assemble code fragments into a complete, coherent file
  Future<String> assemble({
    required String filePath,
    required String purpose,
    required List<MicroStepResult> stepResults,
  }) async {
    final fragments = stepResults
        .map((r) => r.codeFragment)
        .join('\n\n// ---\n\n');

    final agent = Agent(modelString);

    final systemPrompt = '''
You are a code assembler. You take code fragments and combine them into a single, well-formatted file.

Your job:
1. Combine the fragments in logical order
2. Remove duplicate imports
3. Ensure proper formatting and structure
4. Fix any minor syntax issues
5. Do NOT add new functionality - only organize what's given
''';

    if (verbose) {
      print('  🔧 Assembling ${stepResults.length} fragments into $filePath');
    }

    final result = await agent.sendFor<Map<String, dynamic>>(
      '''$systemPrompt

FILE: $filePath
PURPOSE: $purpose

CODE FRAGMENTS TO ASSEMBLE:
$fragments

Combine these into a single, well-formatted Dart file.''',
      outputSchema: FileResult.schema,
    );

    return result.output['content'] as String? ?? fragments;
  }
}

// ============================================================================
// Main MAKER Orchestrator
// ============================================================================

class MakerAgent {
  final MakerConfig config;
  late final DecompositionAgent decomposer;
  late final MicroStepExecutor executor;
  late final FileAssembler assembler;

  MakerAgent(this.config) {
    decomposer = DecompositionAgent(
      modelString: config.planningModelString,
      verbose: config.verbose,
    );
    executor = MicroStepExecutor(
      modelString: config.executionModelString,
      config: config,
    );
    assembler = FileAssembler(
      modelString: config.planningModelString,
      verbose: config.verbose,
    );
  }

  Future<void> execute(String prompt) async {
    final stopwatch = Stopwatch()..start();

    print('');
    print(
      '╔══════════════════════════════════════════════════════════════════╗',
    );
    print(
      '║  MAKER Agent - Massively Decomposed Agentic Process              ║',
    );
    print(
      '║  Based on: "Solving a Million-Step LLM Task with Zero Errors"    ║',
    );
    print(
      '╚══════════════════════════════════════════════════════════════════╝',
    );
    print('');
    print('📝 Prompt: $prompt');
    print('⚙️  Provider: ${config.provider}');
    print('⚙️  Planning Model: ${config.planningModel}');
    print('⚙️  Execution Model: ${config.executionModel}');
    print('⚙️  Voting K: ${config.votingK}');
    print('');

    // Phase 1: Decomposition
    print(
      '━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━',
    );
    print('📋 PHASE 1: Decomposition');
    print(
      '━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━',
    );

    final project = await decomposer.decompose(prompt);

    print('');
    print('✓ Project: ${project.projectName}');
    print('✓ Description: ${project.description}');
    print('✓ Dependencies: ${project.dependencies.length}');
    print('✓ Files: ${project.files.length}');

    final totalSteps = project.files.fold<int>(
      0,
      (sum, f) => sum + f.microSteps.length,
    );
    print('✓ Total micro-steps: $totalSteps');
    print('');

    // Create output directory
    final outputDir = Directory(config.outputDir);
    if (await outputDir.exists()) {
      await outputDir.delete(recursive: true);
    }
    await outputDir.create(recursive: true);

    // Save decomposition for reference
    final decompFile = File('${config.outputDir}/decomposition.json');
    await decompFile.writeAsString(
      const JsonEncoder.withIndent('  ').convert(project.toJson()),
    );
    print('💾 Decomposition saved to: ${decompFile.path}');
    print('');

    // Generate pubspec.yaml
    await _generatePubspec(project);

    // Phase 2 & 3: Execute micro-steps and assemble files
    print(
      '━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━',
    );
    print('📋 PHASE 2 & 3: Execution with Voting + Assembly');
    print(
      '━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━',
    );
    print('');

    var completedSteps = 0;

    for (var fileIndex = 0; fileIndex < project.files.length; fileIndex++) {
      final fileSpec = project.files[fileIndex];
      print(
        '📄 File ${fileIndex + 1}/${project.files.length}: ${fileSpec.path}',
      );
      print('   Purpose: ${fileSpec.purpose}');
      print('   Steps: ${fileSpec.microSteps.length}');
      print('');

      final stepResults = <MicroStepResult>[];
      var currentContent = '';

      for (
        var stepIndex = 0;
        stepIndex < fileSpec.microSteps.length;
        stepIndex++
      ) {
        final step = fileSpec.microSteps[stepIndex];
        final stepNum = stepIndex + 1;
        final globalStepNum = completedSteps + stepNum;

        print('   [$globalStepNum/$totalSteps] $step');

        final result = await executor.executeWithVoting(
          step: step,
          filePath: fileSpec.path,
          currentContent: currentContent,
          fileContext: fileSpec.purpose,
        );

        stepResults.add(result);

        // Update current content for context in next step
        currentContent += '\n${result.codeFragment}';

        if (config.verbose) {
          print('      Action: ${result.action}');
          print('      Code: ${result.codeFragment.split('\n').first}...');
        }
      }

      completedSteps += fileSpec.microSteps.length;

      // Assemble the file
      final assembledContent = await assembler.assemble(
        filePath: fileSpec.path,
        purpose: fileSpec.purpose,
        stepResults: stepResults,
      );

      // Write the file
      final outputPath = '${config.outputDir}/${fileSpec.path}';
      final outputFile = File(outputPath);
      await outputFile.parent.create(recursive: true);
      await outputFile.writeAsString(assembledContent);

      print('   ✅ Saved: $outputPath');
      print('');
    }

    stopwatch.stop();

    // Summary
    print(
      '━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━',
    );
    print('✅ COMPLETE');
    print(
      '━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━',
    );
    print('');
    print('📊 Statistics:');
    print('   • Total micro-steps executed: $totalSteps');
    print('   • Files generated: ${project.files.length}');
    print('   • Time elapsed: ${stopwatch.elapsed.inSeconds}s');
    print('');
    print('📁 Output directory: ${config.outputDir}');
    print('');
    print('Next steps:');
    print('   cd ${config.outputDir}');
    print('   flutter pub get');
    print('   flutter run');
    print('');
  }

  Future<void> _generatePubspec(ProjectDecomposition project) async {
    final pubspec = StringBuffer();
    pubspec.writeln('name: ${project.projectName}');
    pubspec.writeln('description: ${project.description}');
    pubspec.writeln("publish_to: 'none'");
    pubspec.writeln('version: 1.0.0+1');
    pubspec.writeln('');
    pubspec.writeln('environment:');
    pubspec.writeln("  sdk: '>=3.0.0 <4.0.0'");
    pubspec.writeln('');
    pubspec.writeln('dependencies:');
    pubspec.writeln('  flutter:');
    pubspec.writeln('    sdk: flutter');

    for (final dep in project.dependencies) {
      if (dep.contains(':')) {
        pubspec.writeln('  $dep');
      } else {
        pubspec.writeln('  $dep: any');
      }
    }

    pubspec.writeln('');
    pubspec.writeln('dev_dependencies:');
    pubspec.writeln('  flutter_test:');
    pubspec.writeln('    sdk: flutter');
    pubspec.writeln('  flutter_lints: ^3.0.0');
    pubspec.writeln('');
    pubspec.writeln('flutter:');
    pubspec.writeln('  uses-material-design: true');

    final pubspecFile = File('${config.outputDir}/pubspec.yaml');
    await pubspecFile.writeAsString(pubspec.toString());
    print('💾 Generated: ${pubspecFile.path}');
  }
}

// ============================================================================
// CLI Entry Point
// ============================================================================

void main(List<String> args) async {
  final parser = ArgParser()
    ..addOption(
      'provider',
      abbr: 'p',
      help: 'LLM provider (anthropic, openai, google)',
      defaultsTo: 'anthropic',
    )
    ..addOption(
      'planning-model',
      help: 'Model for decomposition/assembly (default varies by provider)',
    )
    ..addOption(
      'execution-model',
      help: 'Model for micro-step execution (default varies by provider)',
    )
    ..addOption(
      'k',
      abbr: 'k',
      help: 'Voting margin (first-to-ahead-by-K)',
      defaultsTo: '3',
    )
    ..addOption(
      'max-samples',
      help: 'Maximum samples per micro-step',
      defaultsTo: '15',
    )
    ..addOption(
      'output',
      abbr: 'o',
      help: 'Output directory',
      defaultsTo: './maker_output',
    )
    ..addFlag(
      'verbose',
      abbr: 'v',
      help: 'Verbose output showing voting details',
      defaultsTo: false,
    )
    ..addOption(
      'file',
      abbr: 'f',
      help: 'Read prompt from file instead of command line',
    )
    ..addFlag(
      'help',
      abbr: 'h',
      help: 'Show usage information',
      negatable: false,
    );

  try {
    final results = parser.parse(args);
    final promptFile = results['file'] as String?;
    final hasPromptArg = results.rest.isNotEmpty;
    final hasPromptFile = promptFile != null;

    if (results['help'] as bool || (!hasPromptArg && !hasPromptFile)) {
      print('''
MAKER Agent - Massively Decomposed Agentic Process for Code Generation

Based on the paper "Solving a Million-Step LLM Task with Zero Errors"
https://arxiv.org/abs/2511.09030

Usage:
  dart run bin/maker_from_claude.dart [options] "your prompt here"
  dart run bin/maker_from_claude.dart [options] -f prompt.txt

Examples:
  dart run bin/maker_from_claude.dart "create a todo app in Flutter"
  dart run bin/maker_from_claude.dart -p google -k 5 "create a chat app"
  dart run bin/maker_from_claude.dart -f detailed_prompt.txt -o ./my_app
  dart run bin/maker_from_claude.dart -v -o ./my_app "create a weather app"

Options:
${parser.usage}

Environment Variables:
  OPENAI_API_KEY      - Required for OpenAI provider
  GOOGLE_API_KEY      - Required for Google provider  
  ANTHROPIC_API_KEY   - Required for Anthropic provider
''');
      exit(0);
    }

    String prompt;
    if (hasPromptFile) {
      final file = File(promptFile);
      if (!await file.exists()) {
        print('Error: Prompt file not found: $promptFile');
        exit(1);
      }
      prompt = await file.readAsString();
      print('📄 Reading prompt from: $promptFile');
    } else {
      prompt = results.rest.join(' ');
    }
    final config = MakerConfig.fromArgs(results);

    final agent = MakerAgent(config);
    await agent.execute(prompt);
  } on FormatException catch (e) {
    print('Error: ${e.message}');
    print('');
    print('Use --help for usage information.');
    exit(1);
  } catch (e, stack) {
    print('Error: $e');
    if (args.contains('-v') || args.contains('--verbose')) {
      print(stack);
    }
    exit(1);
  }
}
