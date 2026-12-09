import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vela/models/vela_models.dart';
import 'package:vela/services/prompt_builder.dart';
import 'package:vela/services/gemini_rest_service.dart';

void main() {
  test('render actual conversation policies for the local model probe', () {
    final output = Platform.environment['VELA_EVAL_PROMPT_PATH']!;
    final prompts = <String, String>{};
    final fixture = Platform.environment['VELA_EVAL_TERMS_PATH'];
    final entries = fixture == null
        ? {'sustain': '维持，持续', 'commute': '通勤', 'allocate': '分配', 'telescope': '望远镜',
            'address': '地址；处理，应对', 'budget': '预算；安排开支'}
        : (jsonDecode(File(fixture).readAsStringSync()) as Map).cast<String, String>();
    final together = Platform.environment['VELA_EVAL_SHARED_PLAN'] == '1';
    final plans = together ? {'plan': entries} : {
      for (final entry in entries.entries) entry.key: {entry.key: entry.value},
    };
    for (final plan in plans.entries) {
      prompts[plan.key] = PromptBuilder.buildSystemInstruction(
        settings: const AppSettings(correctionStyle: CorrectionStyle.postChatSummary),
        memories: [], recentEpisodes: [],
        vocab: [for (final entry in plan.value.entries)
          VocabItem(id: 'fixture_${entry.key}', word: entry.key, phonetic: '', meaningZh: entry.value,
            exampleEn: '', activeToday: true, status: VocabStatus.queued, spokenCount: 0,
            createdAt: DateTime.utc(2026))],
      );
    }
    final turns = Platform.environment['VELA_EVAL_BORROW_TURNS'];
    if (turns != null) {
      final base = prompts['plan']!;
      for (final text in (jsonDecode(turns) as List).cast<String>()) {
        prompts[text] = GeminiRestService.policyForTextTurn(base, text);
      }
    }
    File(output).writeAsStringSync(jsonEncode(prompts));
  });
}
