import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flowframe/chatgpt.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({
      'escape.chatgpt.profile': jsonEncode({
        'email': 'composer@example.invalid',
        'access_token': 'fixture',
        'scope': 'openid resource.invoke chatgpt.tokens.use.direct',
        'expiry': DateTime.now()
            .add(const Duration(hours: 1))
            .millisecondsSinceEpoch,
      }),
    });
  });

  Future<String> compose(ChatGpt chat) => chat.design(
    model: 'fixture-vision',
    instructions: 'Return a layout.',
    brief: 'Use p1.',
    photos: [
      Uint8List.fromList([255, 216, 255, 217]),
    ],
    cancelled: Completer<void>().future,
  );

  test(
    'sends inline photos and accepts output only after completion',
    () async {
      final event = {
        'type': 'response.completed',
        'response': {
          'output': [
            {
              'type': 'message',
              'content': [
                {'type': 'output_text', 'text': '{"version":1}'},
              ],
            },
          ],
        },
      };
      final chat = ChatGpt(
        clientFactory: () => MockClient((request) async {
          expect(request.url, Uri.parse('https://api.openai.com/v1/responses'));
          expect(request.headers['Authorization'], 'Bearer fixture');
          final body = jsonDecode(request.body);
          expect(body['store'], isFalse);
          expect(body['stream'], isTrue);
          expect(body['input'][0]['content'][2]['type'], 'input_image');
          expect(
            body['input'][0]['content'][2]['image_url'],
            'data:image/jpeg;base64,/9j/2Q==',
          );
          return http.Response('data: ${jsonEncode(event)}\n\n', 200);
        }),
      );
      expect(await compose(chat), '{"version":1}');
    },
  );

  test('an interrupted stream cannot replace a draft', () async {
    final chat = ChatGpt(
      clientFactory: () => MockClient((request) async {
        return http.Response(
          'data: {"type":"response.output_text.delta","delta":"unfinished"}\n\n',
          200,
        );
      }),
    );
    await expectLater(compose(chat), throwsStateError);
  });
}
