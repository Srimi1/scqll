import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:jose/jose.dart';
import 'package:url_launcher/url_launcher.dart';

import 'scene.dart';

const aiModeEnabled = bool.fromEnvironment(
  'ESCAPE_AI_PILOT',
  defaultValue: kDebugMode,
);
const chatGptUsage = 'https://chatgpt.com/settings/usage';
const _issuer = 'https://auth.openai.com';
const _resource = 'https://api.openai.com/v1';
const _plan = 'chatgpt.tokens.use.direct';
const _dynamicClient = 'dynamic_agent_client';
const _callback = '/auth/callback';
const _native = MethodChannel('escape/chatgpt');

String _base64(List<int> bytes) => base64Url.encode(bytes).replaceAll('=', '');

String _random([int length = 32]) {
  final random = Random.secure();
  return _base64(List.generate(length, (_) => random.nextInt(256)));
}

String _hostId() {
  final random = Random.secure();
  final bytes = List.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 15) | 64;
  bytes[8] = (bytes[8] & 63) | 128;
  final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return 'urn:uuid:${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
      '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}

class ChatGpt {
  ChatGpt({
    FlutterSecureStorage? storage,
    http.Client Function()? clientFactory,
  }) : _storage =
           storage ??
           const FlutterSecureStorage(
             mOptions: MacOsOptions(usesDataProtectionKeychain: false),
           ),
       _client = clientFactory ?? http.Client.new;

  static final instance = ChatGpt();
  static const _profileKey = 'escape.chatgpt.profile';
  static const _hostKey = 'escape.chatgpt.host';
  static const _registrationKey = 'escape.chatgpt.registration';
  final FlutterSecureStorage _storage;
  final http.Client Function() _client;
  Future<Json>? _refreshing;
  Completer<Json>? _authorization;

  Future<Json?> _read() async {
    final raw = await _storage.read(key: _profileKey);
    return raw == null ? null : jsonDecode(raw) as Json;
  }

  Future<({String label, bool enabled})?> connection() async {
    final profile = await _read();
    if (profile == null) return null;
    return (
      label: profile['email'] as String? ?? 'ChatGPT account',
      enabled: _hasPlan(profile) && profile['access_token'] is String,
    );
  }

  bool _hasPlan(Json tokens) =>
      (tokens['scope'] as String? ?? '').split(RegExp(r'\s+')).contains(_plan);

  Future<Json> _json(
    Uri uri, {
    Map<String, String>? form,
    String? bearer,
  }) async {
    final client = _client();
    try {
      final request = http.Request(form == null ? 'GET' : 'POST', uri)
        ..followRedirects = false;
      if (bearer != null) request.headers['Authorization'] = 'Bearer $bearer';
      if (form != null) request.bodyFields = form;
      final streamed = await client
          .send(request)
          .timeout(const Duration(seconds: 20));
      final response = await http.Response.fromStream(
        streamed,
      ).timeout(const Duration(seconds: 20));
      final Object? decoded;
      try {
        decoded = jsonDecode(response.body);
      } on FormatException {
        throw _providerError(response.statusCode, null);
      }
      if (response.statusCode != 200 || decoded is! Json) {
        throw _providerError(
          response.statusCode,
          decoded is Json ? decoded['error'] : null,
        );
      }
      return decoded;
    } finally {
      client.close();
    }
  }

  StateError _providerError(int status, Object? error) {
    final code = error is Json ? error['code'] : error;
    return StateError(switch (code) {
      'invalid_grant' ||
      'invalid_refresh_token' ||
      'refresh_token_invalidated' ||
      'refresh_token_reused' ||
      'refresh_token_expired' ||
      'token_expired' => 'ChatGPT connection expired. Sign in again.',
      'subscription_sharing_usage_limit_exceeded' =>
        'ChatGPT usage limit reached. Check Manage usage.',
      'subscription_sharing_user_not_eligible' =>
        'This ChatGPT account or workspace cannot use its plan in Escape.',
      'subscription_sharing_unsupported_capability' =>
        'This ChatGPT model cannot process the requested layout.',
      _ when status == 401 => 'ChatGPT authorization failed. Sign in again.',
      _ =>
        'ChatGPT request failed. Try again when the connection is available.',
    });
  }

  void cancelSignIn() {
    final attempt = _authorization;
    if (attempt != null && !attempt.isCompleted) {
      attempt.complete({'error': 'cancelled'});
    }
  }

  Future<void> signIn({bool consent = false}) async {
    if (_authorization != null || _refreshing != null) {
      throw StateError('Wait for the current ChatGPT connection.');
    }
    final callback = _authorization = Completer<Json>();
    HttpServer? listener;
    try {
      final saved = await _read();
      final registration = await _storage.read(key: _registrationKey);
      final customer =
          saved?['client_id'] as String? ?? registration ?? _dynamicClient;
      final host = await _storage.read(key: _hostKey) ?? _hostId();
      await _storage.write(key: _hostKey, value: host);
      final state = _random(), nonce = _random(), verifier = _random(64);
      listener = await HttpServer.bind(
        InternetAddress.loopbackIPv4,
        0,
        shared: false,
      );
      final redirect = 'http://127.0.0.1:${listener.port}$_callback';
      listener.listen((request) async {
        final query = request.uri.queryParametersAll;
        if (request.method != 'GET' ||
            request.uri.path != _callback ||
            query['state']?.length != 1 ||
            query['state']!.single != state ||
            callback.isCompleted) {
          request.response.statusCode = HttpStatus.notFound;
          await request.response.close();
          return;
        }
        final valid = [
          'code',
          'client_id',
          'error',
        ].every((key) => (query[key]?.length ?? 0) <= 1);
        request.response.headers.contentType = ContentType.html;
        request.response.headers.set('Cache-Control', 'no-store');
        request.response.headers.set('Referrer-Policy', 'no-referrer');
        request.response.write(
          '<!doctype html><meta name="viewport" content="width=device-width">'
          '<title>Escape</title><h1>Return to Escape</h1>'
          '<p>Switch back to Escape to finish connecting ChatGPT.</p>',
        );
        callback.complete(
          valid ? request.uri.queryParameters : {'error': 'invalid'},
        );
        await request.response.close();
      });
      final authorize = Uri.parse('$_issuer/api/accounts/authorize').replace(
        queryParameters: {
          'client_id': customer,
          if (customer == _dynamicClient) 'agent_name_hint': 'Escape',
          'ext_agent_host_id': host,
          if (saved?['id_token'] case final String id) 'id_token_hint': id,
          if (consent) 'prompt': 'consent',
          'response_type': 'code',
          'redirect_uri': redirect,
          'scope': 'openid profile email offline_access resource.invoke $_plan',
          'resource': _resource,
          'state': state,
          'nonce': nonce,
          'code_challenge_method': 'S256',
          'code_challenge': _base64(
            sha256.convert(ascii.encode(verifier)).bytes,
          ),
        },
      );
      if (Platform.isIOS) await _native.invokeMethod<void>('begin');
      if (!await launchUrl(authorize, mode: LaunchMode.externalApplication)) {
        throw StateError('Could not open the browser for ChatGPT.');
      }
      final params = await callback.future.timeout(const Duration(minutes: 3));
      if (params.containsKey('error')) {
        throw StateError('ChatGPT sign-in canceled or declined.');
      }
      final issued =
          params['client_id'] as String? ??
          (customer == _dynamicClient ? null : customer);
      final code = params['code'] as String?;
      if (issued == null ||
          !RegExp(r'^oaiapp_[A-Za-z0-9_-]+$').hasMatch(issued) ||
          (customer != _dynamicClient && customer != issued) ||
          code == null ||
          code.isEmpty) {
        throw StateError('ChatGPT returned an incomplete authorization.');
      }
      await _storage.write(key: _registrationKey, value: issued);
      final tokens = await _token({
        'grant_type': 'authorization_code',
        'client_id': issued,
        'code': code,
        'code_verifier': verifier,
        'redirect_uri': redirect,
        'resource': _resource,
      });
      final claims = await _identity(tokens['id_token'], issued, nonce);
      if (saved?['sub'] != null && saved!['sub'] != claims['sub']) {
        throw StateError(
          'Choose the original ChatGPT account or disconnect first.',
        );
      }
      await _save({
        ...tokens,
        'client_id': issued,
        'email': claims['email'],
        'sub': claims['sub'],
      });
    } finally {
      await listener?.close(force: true);
      _authorization = null;
      if (Platform.isIOS) await _native.invokeMethod<void>('end');
    }
  }

  Future<Json> _identity(Object? token, String client, String nonce) async {
    if (token is! String) {
      throw const FormatException('Missing ChatGPT identity');
    }
    final keys = await _json(Uri.parse('$_issuer/.well-known/jwks.json'));
    final store = JsonWebKeyStore()..addKeySet(JsonWebKeySet.fromJson(keys));
    final signature = JsonWebSignature.fromCompactSerialization(token);
    final payload = await signature.getPayload(
      store,
      allowedAlgorithms: const ['RS256'],
    );
    final claims = payload.jsonContent as Json;
    final audience = claims['aud'];
    final authorized =
        audience == client ||
        audience is List &&
            audience.contains(client) &&
            (audience.length == 1 || claims['azp'] == client);
    if (claims['iss'] != _issuer ||
        !authorized ||
        claims['nonce'] != nonce ||
        claims['exp'] is! num ||
        (claims['exp'] as num) * 1000 <=
            DateTime.now().millisecondsSinceEpoch ||
        claims['sub'] is! String ||
        (claims['sub'] as String).isEmpty) {
      throw const FormatException('ChatGPT identity could not be verified');
    }
    return claims;
  }

  Future<Json> _token(Map<String, String> fields) =>
      _json(Uri.parse('$_issuer/api/accounts/oauth/token'), form: fields);

  Future<Json> _save(Json profile) async {
    final life = profile['expires_in'];
    if (_hasPlan(profile) &&
        (profile['access_token'] is! String ||
            profile['token_type']?.toString().toLowerCase() != 'bearer' ||
            life is! int ||
            life <= 0)) {
      throw const FormatException('Invalid ChatGPT token response');
    }
    profile['expiry'] =
        DateTime.now().millisecondsSinceEpoch + (life is int ? life * 1000 : 0);
    await _storage.write(key: _profileKey, value: jsonEncode(profile));
    return profile;
  }

  Future<String> _access() async {
    if (_authorization != null) {
      throw StateError('Finish connecting ChatGPT first.');
    }
    final profile = await _read();
    if (profile == null || !_hasPlan(profile)) {
      throw StateError('Enable ChatGPT plan usage to compose with AI.');
    }
    if (DateTime.now().millisecondsSinceEpoch + 30000 <
        (profile['expiry'] as int)) {
      return profile['access_token'] as String;
    }
    final task = _refreshing ??= _renew();
    try {
      final updated = await task;
      if (!_hasPlan(updated)) {
        throw StateError('Enable ChatGPT plan usage again.');
      }
      return updated['access_token'] as String;
    } finally {
      if (identical(_refreshing, task)) _refreshing = null;
    }
  }

  Future<Json> _renew() async {
    final profile = await _read();
    if (profile == null || !_hasPlan(profile)) {
      throw StateError('Enable ChatGPT plan usage to compose with AI.');
    }
    if (DateTime.now().millisecondsSinceEpoch + 30000 <
        (profile['expiry'] as int)) {
      return profile;
    }
    final refresh = profile['refresh_token'];
    if (refresh is! String) {
      throw StateError('ChatGPT connection expired. Sign in again.');
    }
    final renewed = await _token({
      'grant_type': 'refresh_token',
      'refresh_token': refresh,
      'client_id': profile['client_id'] as String,
      'resource': _resource,
    });
    return _save({
      ...profile,
      ...renewed,
      'scope': renewed['scope'] ?? profile['scope'],
      'refresh_token': renewed['refresh_token'] ?? refresh,
      'id_token': profile['id_token'],
    });
  }

  Future<bool> disconnect() async {
    if (_authorization != null) {
      throw StateError('Cancel the current sign-in first.');
    }
    try {
      await _refreshing;
    } on Object {
      // Local sign-out still applies if the session could not be refreshed.
    }
    final profile = await _read();
    var revoked = true;
    final refresh = profile?['refresh_token'];
    if (refresh is String) {
      final client = _client();
      try {
        final request =
            http.Request(
                'POST',
                Uri.parse('$_issuer/api/accounts/oauth/revoke'),
              )
              ..followRedirects = false
              ..bodyFields = {
                'client_id': profile!['client_id'] as String,
                'token': refresh,
                'token_type_hint': 'refresh_token',
              };
        final response = await client
            .send(request)
            .timeout(const Duration(seconds: 10));
        revoked = response.statusCode == 200;
      } on Object {
        revoked = false;
      } finally {
        client.close();
      }
    }
    await _storage.delete(key: _profileKey);
    await _storage.delete(key: _registrationKey);
    return revoked;
  }

  Future<List<({String id, String name})>> models() async {
    final response = await _json(
      Uri.parse('$_resource/models'),
      bearer: await _access(),
    );
    final models = response['models'];
    if (models is! List) throw StateError('ChatGPT returned no model list.');
    return [
      for (final model in models)
        if (model is Json &&
            model['visibility'] == 'list' &&
            model['slug'] is String &&
            model['display_name'] is String &&
            (model['input_modalities'] is! List ||
                (model['input_modalities'] as List).contains('image')))
          (id: model['slug'] as String, name: model['display_name'] as String),
    ];
  }

  Future<String> design({
    required String model,
    required String instructions,
    required String brief,
    required List<Uint8List> photos,
    required Future<void> cancelled,
  }) async {
    final token = await _access();
    final client = _client();
    var stopped = false;
    unawaited(
      cancelled.then((_) {
        stopped = true;
        client.close();
      }),
    );
    try {
      final request = http.Request('POST', Uri.parse('$_resource/responses'))
        ..followRedirects = false
        ..headers.addAll({
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
          'Accept': 'text/event-stream',
        })
        ..body = jsonEncode({
          'model': model,
          'instructions': instructions,
          'input': [
            {
              'role': 'user',
              'content': [
                {'type': 'input_text', 'text': brief},
                for (final (index, photo) in photos.indexed) ...[
                  {'type': 'input_text', 'text': 'Photo p${index + 1}'},
                  {
                    'type': 'input_image',
                    'image_url':
                        'data:image/jpeg;base64,${base64Encode(photo)}',
                  },
                ],
              ],
            },
          ],
          'store': false,
          'stream': true,
        });
      final response = await client
          .send(request)
          .timeout(const Duration(seconds: 45));
      if (response.statusCode != 200) {
        final content = await response.stream.bytesToString().timeout(
          const Duration(seconds: 15),
        );
        Object? error;
        try {
          error = (jsonDecode(content) as Json)['error'];
        } on Object {
          /* Non-JSON admission error. */
        }
        throw _providerError(response.statusCode, error);
      }
      return await _layoutText(
        response.stream,
      ).timeout(const Duration(minutes: 2));
    } on Object {
      if (stopped) throw StateError('Layout generation canceled.');
      rethrow;
    } finally {
      client.close();
    }
  }

  Future<String> _layoutText(Stream<List<int>> stream) async {
    var size = 0;
    final data = <String>[];
    final lines = stream
        .map((chunk) {
          size += chunk.length;
          if (size > 1024 * 1024) {
            throw const FormatException('ChatGPT response is too large');
          }
          return chunk;
        })
        .transform(utf8.decoder)
        .transform(const LineSplitter());
    await for (final line in lines) {
      if (line.startsWith('data:')) {
        data.add(line.substring(5).trimLeft());
      } else if (line.isEmpty && data.isNotEmpty) {
        final raw = data.join('\n');
        data.clear();
        if (raw == '[DONE]') break;
        final event = jsonDecode(raw) as Json;
        final response = event['response'];
        if (event['type'] == 'response.failed' || event['type'] == 'error') {
          throw _providerError(0, response is Json ? response['error'] : event);
        }
        if (event['type'] == 'response.incomplete') break;
        if (event['type'] == 'response.completed' && response is Json) {
          final text = StringBuffer();
          for (final item in (response['output'] as List? ?? [])) {
            if (item is! Json || item['type'] != 'message') continue;
            for (final content in (item['content'] as List? ?? [])) {
              if (content is Json && content['type'] == 'output_text') {
                text.write(content['text']);
              }
            }
          }
          if (text.isNotEmpty && text.length <= 64 * 1024) {
            return text.toString();
          }
          break;
        }
      }
    }
    throw StateError('ChatGPT did not finish a usable layout.');
  }
}
