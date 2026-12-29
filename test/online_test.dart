import 'dart:async';
import 'dart:convert';

import 'package:flowframe/online.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  test('sign-in binds credentials to its origin and rejects overlap', () async {
    final firstLogin = Completer<http.Response>();
    final received = Completer<void>();
    final server = Server(
      clientFactory: () => MockClient((request) async {
        expect(request.url.host, 'first.example');
        if (request.url.path.endsWith('/login')) {
          expect(request.headers['Authorization'], isNull);
          received.complete();
          return firstLogin.future;
        }
        expect(request.headers['Authorization'], 'Bearer first');
        return http.Response('{}', 200);
      }),
    );
    final signingIn = server.authenticate(
      'login',
      'https://first.example',
      'alice',
      'password',
    );
    await received.future;
    await expectLater(
      server.authenticate(
        'login',
        'https://second.example',
        'alice',
        'password',
      ),
      throwsStateError,
    );
    firstLogin.complete(http.Response('{"token":"first"}', 200));
    await signingIn;
    await server.request('instagram');
    expect(server.host, 'https://first.example');
  });

  test('failed account removal retains a retryable session', () async {
    var attempts = 0;
    final server = Server(
      clientFactory: () => MockClient((request) async {
        if (request.url.path.endsWith('/login')) {
          return http.Response('{"token":"session"}', 200);
        }
        expect(request.method, 'DELETE');
        expect(request.headers['Authorization'], 'Bearer session');
        attempts++;
        return attempts == 1
            ? http.Response('Unavailable', 503)
            : http.Response('', 204);
      }),
    );
    await server.authenticate(
      'login',
      'https://studio.example',
      'alice',
      'password',
    );
    await expectLater(server.endSession('account'), throwsStateError);
    expect(server.token, 'session');
    final reopened = Server(
      clientFactory: () => MockClient((request) async {
        expect(request.method, 'DELETE');
        expect(request.headers['Authorization'], 'Bearer session');
        return http.Response('', 204);
      }),
    );
    await expectLater(reopened.request('instagram'), throwsStateError);
    await reopened.endSession('account');
    expect(reopened.token, isEmpty);
  });

  test('deadline covers the body after headers arrive', () async {
    final response = StreamController<List<int>>();
    addTearDown(response.close);
    final server = Server(
      deadline: const Duration(milliseconds: 30),
      clientFactory: () => MockClient.streaming((request, bytes) async {
        return http.StreamedResponse(response.stream, 200);
      }),
    );
    FlutterSecureStorage.setMockInitialValues({
      'flowframe': jsonEncode({
        'host': 'https://studio.example',
        'token': 'session',
      }),
    });
    await expectLater(
      server.request('instagram'),
      throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('timed out'),
        ),
      ),
    );
  });

  test(
    'uncertain schedule retry uses the same persisted asset IDs and key',
    () async {
      final submitted = <Object?>[];
      final server = Server(
        clientFactory: () => MockClient((request) async {
          if (request.url.path.endsWith('/login')) {
            return http.Response('{"token":"session"}', 200);
          }
          if (request.url.path.endsWith('/instagram')) {
            return http.Response(
              '{"connected":true,"schedule_idempotency":true}',
              200,
            );
          }
          submitted.add(jsonDecode(request.body));
          return submitted.length == 1
              ? http.Response('Unavailable', 503)
              : http.Response('{"id":"job"}', 200);
        }),
      );
      await server.authenticate(
        'login',
        'https://studio.example',
        'alice',
        'password',
      );
      final payload = {
        'assets': ['a', 'b'],
        'when': 123,
        'caption': 'Test',
        'idempotency_key': 'retry-key',
        'connection_generation': 'first-connection',
      };
      await expectLater(server.performSchedule(payload), throwsStateError);
      final stored = jsonDecode((await Server.storage.read(key: 'flowframe'))!);
      expect(stored['pendingSchedule'], payload);
      await server.performSchedule(
        Map<String, dynamic>.from(stored['pendingSchedule']),
      );
      expect(submitted, [payload, payload]);
      expect(
        jsonDecode(
          (await Server.storage.read(key: 'flowframe'))!,
        )['pendingSchedule'],
        isNull,
      );
    },
  );
}
