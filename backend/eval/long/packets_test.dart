import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vela/models/vela_models.dart';
import 'package:vela/services/working_context.dart';
import 'package:vela/services/memory_backend.dart';

void main() {
  test(
    'export the production working context for frozen synthetic conversations',
    () async {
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
        if (Platform.environment['VELA_LONG_REQUESTS'] == '1') {
          final requests = <dynamic>[];
          final memory = MemoryBackend(
            baseUrl: 'http://localhost',
            token: 'test',
            client: MockClient((req) async {
              requests.add(jsonDecode(utf8.decode(req.bodyBytes)));
              return http.Response('{}', 200);
            }),
          );
          for (final question in call['questions']) {
            await memory.recall(question, history: turns);
          }
          memory.close();
          packets[call['id']] = requests;
        } else {
          packets[call['id']] = [
            for (final question in call['questions'])
              WorkingContext.select(turns, question),
          ];
        }
      }
      File(
        Platform.environment['VELA_LONG_PACKETS']!,
      ).writeAsStringSync(jsonEncode(packets));
    },
  );
}
