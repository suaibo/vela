import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:vela/models/vela_models.dart';
import 'package:vela/services/working_context.dart';

void main() {
  test(
    'export the production working context for frozen synthetic conversations',
    () {
      final input =
          jsonDecode(
                File(
                  Platform.environment['VELA_LONG_INPUT']!,
                ).readAsStringSync(),
              )
              as List;
      final packets = <String, dynamic>{};
      for (final call in input) {
        final turns = <TranscriptTurn>[
          for (final turn in call['turns'])
            TranscriptTurn(
              id: turn['at'],
              isUser: turn['role'] == 'user',
              timestamp: DateTime.parse(turn['at']),
              text: turn['text'],
            ),
        ];
        packets[call['id']] = [
          for (final question in call['questions'])
            WorkingContext.select(turns, question),
        ];
      }
      File(
        Platform.environment['VELA_LONG_PACKETS']!,
      ).writeAsStringSync(jsonEncode(packets));
    },
  );
}
