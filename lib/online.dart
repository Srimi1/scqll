import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:http/http.dart' as http;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:url_launcher/url_launcher.dart';
import 'catalog.dart';
import 'community_sign_in.dart';
import 'home_motion.dart';
import 'media.dart';
import 'scene.dart';
import 'studio_layout.dart';
import 'ui.dart';
import 'export.dart';

typedef _Connection = ({String origin, String token});
typedef ServerIdentity = ({String origin, String? account});

class _ServerFailure extends StateError {
  final int status;
  _ServerFailure(this.status, super.message);
}

class Server {
  Server({
    http.Client Function()? clientFactory,
    this.deadline = const Duration(minutes: 2),
  }) : _clientFactory = clientFactory ?? http.Client.new;

  static final instance = Server();
  // The macOS runner supports ad-hoc builds. Use the login Keychain there
  // because the data-protection Keychain requires development signing.
  static const storage = FlutterSecureStorage(
    mOptions: MacOsOptions(usesDataProtectionKeychain: false),
  );
  final http.Client Function() _clientFactory;
  final Duration deadline;
  _Connection _connection = (origin: '', token: '');
  Future<void>? _initializing;
  bool _authenticating = false;
  String? _accountId;
  Json? _pendingSchedule;
  bool _accountDeletionPending = false;

  String get host => _connection.origin;
  String get token => _connection.token;
  String? get accountId => _accountId;
  ServerIdentity get identity => (origin: host, account: accountId);

  Future<void> init() async {
    final initializing = _initializing ??= _restore();
    try {
      await initializing;
    } catch (_) {
      if (identical(_initializing, initializing)) _initializing = null;
      rethrow;
    }
  }

  Future<void> _restore() async {
    final saved = jsonDecode(await storage.read(key: 'flowframe') ?? '{}');
    if (saved is! Map<String, dynamic>) return;
    final origin = _httpsOrigin(saved['host'] is String ? saved['host'] : '');
    if (origin == null) return;
    _connection = (
      origin: origin,
      token: saved['token'] is String ? saved['token'] : '',
    );
    _accountId = saved['accountId'] is String ? saved['accountId'] : null;
    if (saved['pendingSchedule'] is Map<String, dynamic> &&
        (token.isNotEmpty || _accountId != null)) {
      _pendingSchedule = saved['pendingSchedule'];
    }
    _accountDeletionPending =
        token.isNotEmpty && saved['accountDeletionPending'] == true;
  }

  String? _httpsOrigin(String value) {
    final uri = Uri.tryParse(value.trim());
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty) {
      return null;
    }
    return uri.origin;
  }

  Future<void> _save() => storage.write(
    key: 'flowframe',
    value: jsonEncode({
      'host': host,
      'token': token,
      'accountId': _accountId,
      'pendingSchedule': _pendingSchedule,
      'accountDeletionPending': _accountDeletionPending,
    }),
  );

  Future<void> authenticate(
    String action,
    String address,
    String username,
    String password, {
    Future<void>? cancel,
  }) async {
    if (_authenticating) throw StateError('Sign-in already in progress.');
    final origin = _httpsOrigin(address);
    if (origin == null) throw StateError('Enter your HTTPS server address.');
    _authenticating = true;
    try {
      // A keychain failure should not block an explicitly requested new session.
      try {
        await init();
      } catch (_) {
        _initializing = Future<void>.value();
      }
      final result = await _send(
        (origin: origin, token: ''),
        action,
        method: 'POST',
        body: {'username': username, 'password': password},
        cancel: cancel,
      );
      if (result is! Map ||
          result['token'] is! String ||
          (result['token'] as String).isEmpty) {
        throw StateError('Server returned an invalid session.');
      }
      final account = result['account_id'] is String
          ? result['account_id'] as String
          : null;
      if (account == null || account != _accountId || origin != host) {
        _pendingSchedule = null;
      }
      _accountId = account;
      _connection = (origin: origin, token: result['token'] as String);
      _accountDeletionPending = false;
      try {
        await _save();
      } catch (_) {
        throw StateError(
          'Signed in for this session. Secure storage could not save the login.',
        );
      }
    } finally {
      _authenticating = false;
    }
  }

  Future<void> endSession(String action, {Future<void>? cancel}) async {
    await init();
    final connection = _connection;
    if (action == 'account') {
      _accountDeletionPending = true;
      await _save();
    }
    try {
      await _send(
        connection,
        action,
        method: action == 'logout' ? 'POST' : 'DELETE',
        cancel: cancel,
      );
    } on _ServerFailure catch (error) {
      if (action == 'account' &&
          error.status == 401 &&
          _connection == connection) {
        _connection = (origin: host, token: '');
        _pendingSchedule = null;
        _accountId = null;
        _accountDeletionPending = false;
        await _save();
        throw StateError(
          'The deletion receipt could not be confirmed. Sign in to retry if the account still exists.',
        );
      }
      rethrow;
    }
    if (_connection == connection) {
      _connection = (origin: host, token: '');
      _accountId = null;
      _pendingSchedule = null;
      _accountDeletionPending = false;
      try {
        await _save();
      } catch (_) {
        throw StateError(
          'Server confirmed the request. Secure storage could not clear the saved session.',
        );
      }
    }
  }

  Future<dynamic> request(
    String endpoint, {
    String method = 'GET',
    Json? body,
    File? file,
    bool bytes = false,
    bool anonymous = false,
    Future<void>? cancel,
    ServerIdentity? expectedServer,
  }) async {
    await init();
    if (expectedServer != null && expectedServer != identity) {
      throw StateError(
        'The private image server connection changed. Reconnect the original account.',
      );
    }
    final current = _connection;
    if (_accountDeletionPending && !anonymous) {
      throw StateError('Confirm pending account deletion in Community.');
    }
    if (current.origin.isEmpty || (!anonymous && current.token.isEmpty)) {
      throw StateError('Connect your server from Community first.');
    }
    try {
      return await _send(
        anonymous ? (origin: current.origin, token: '') : current,
        endpoint,
        method: body != null ? 'POST' : method,
        body: body,
        file: file,
        bytes: bytes,
        cancel: cancel,
      );
    } on _ServerFailure catch (error) {
      if (!anonymous && error.status == 401 && _connection == current) {
        _connection = (origin: current.origin, token: '');
        await _save();
      }
      rethrow;
    }
  }

  Future<dynamic> _send(
    _Connection connection,
    String endpoint, {
    required String method,
    Json? body,
    File? file,
    bool bytes = false,
    Future<void>? cancel,
  }) async {
    final url = Uri.parse('${connection.origin}/v1/$endpoint');
    final abort = Completer<void>();
    void abortRequest() {
      if (!abort.isCompleted) abort.complete();
    }

    final client = _clientFactory();
    final finished = Completer<void>();
    if (cancel != null) {
      unawaited(
        Future.any([cancel, finished.future]).then((_) {
          if (!finished.isCompleted) abortRequest();
        }),
      );
    }

    Future<dynamic> transfer() async {
      final http.BaseRequest req;
      if (file != null) {
        final part = http.AbortableMultipartRequest(
          'POST',
          url,
          abortTrigger: abort.future,
        );
        part.files.add(
          await http.MultipartFile.fromPath(
            'file',
            file.path,
            contentType: http.MediaType.parse(
              file.path.endsWith('.mp4')
                  ? 'video/mp4'
                  : file.path.endsWith('.png')
                  ? 'image/png'
                  : 'image/jpeg',
            ),
          ),
        );
        req = part;
      } else {
        final json = http.AbortableRequest(
          method,
          url,
          abortTrigger: abort.future,
        );
        if (body != null) {
          json.headers['Content-Type'] = 'application/json';
          json.body = jsonEncode(body);
        }
        req = json;
      }
      if (abort.isCompleted) throw http.RequestAbortedException();
      req.followRedirects = false;
      if (connection.token.isNotEmpty) {
        req.headers['Authorization'] = 'Bearer ${connection.token}';
      }
      final response = await client.send(req);
      final limit = (bytes ? 25 : 8) * 1024 * 1024;
      if ((response.contentLength ?? 0) > limit) {
        throw StateError('Server response exceeds the size limit.');
      }
      final content = BytesBuilder(copy: false);
      await for (final chunk in response.stream) {
        if (chunk.length > limit - content.length) {
          throw StateError('Server response exceeds the size limit.');
        }
        content.add(chunk);
      }
      final payload = content.takeBytes();
      if (response.statusCode < 200 || response.statusCode >= 300) {
        String? detail;
        try {
          final error = jsonDecode(utf8.decode(payload));
          if (error is Map && error['detail'] is String) {
            detail = error['detail'];
          }
        } on FormatException {
          // Proxies can return non-JSON error bodies.
        }
        throw _ServerFailure(
          response.statusCode,
          detail ?? 'Server rejected request (${response.statusCode}).',
        );
      }
      if (bytes) return payload;
      return payload.isEmpty ? null : jsonDecode(utf8.decode(payload));
    }

    try {
      return await transfer().timeout(
        deadline,
        onTimeout: () {
          abortRequest();
          throw StateError('Server request timed out. Try again.');
        },
      );
    } on http.RequestAbortedException {
      throw StateError('Server request cancelled.');
    } finally {
      finished.complete();
      abortRequest();
      client.close();
    }
  }

  Future<dynamic> performSchedule(Json payload, {Future<void>? cancel}) async {
    await init();
    final state = await request('instagram', cancel: cancel);
    if (state['schedule_idempotency'] != true) {
      throw StateError(
        'Update the Escape server before scheduling or retrying an Instagram post.',
      );
    }
    if (payload['connection_generation'] is! String) {
      throw StateError(
        'Instagram connection could not be verified. Open Community and reconnect.',
      );
    }
    _pendingSchedule = payload;
    // Persist the exact asset IDs and key before the call can commit remotely.
    await _save();
    final result = await request('schedules', body: payload, cancel: cancel);
    await clearPendingSchedule();
    return result;
  }

  Future<void> clearPendingSchedule() async {
    final previous = _pendingSchedule;
    _pendingSchedule = null;
    try {
      await _save();
    } catch (_) {
      _pendingSchedule = previous;
      rethrow;
    }
  }

  Future<void> submit(Project doc) async {
    await request('templates', body: shareLayout(doc));
  }

  Future<String> upload(
    File f, {
    Future<void>? cancel,
    ServerIdentity? expectedServer,
  }) async => (await request(
    'assets',
    file: f,
    cancel: cancel,
    expectedServer: expectedServer,
  ))['id'];
}

Future<Piece?> remoteEffect(
  BuildContext context,
  MediaPool pool,
  Piece piece,
) async {
  final server = Server.instance;
  await server.init();
  if (!context.mounted) return null;
  if (server.token.isEmpty) throw StateError('Sign in from Community first.');
  final effect = await sheet<String>(context, 'AI effects', [
    Text(
      'Upload this photo to ${server.host} for processing. Server copies expire after 24 hours.',
    ),
    for (final e in ['film', 'sunset', 'hair'])
      ListTile(
        title: Text(
          e == 'hair'
              ? 'Auburn hair'
              : e == 'film'
              ? 'Instant film'
              : 'Golden hour',
        ),
        onTap: () => Navigator.pop(context, e),
      ),
  ]);
  if (effect == null) return null;
  final source = pool.file('${uniqueName()}.jpg');
  await writeImage(await decode(pool.file(piece.path), 1600), source);
  String id;
  try {
    id = await server.upload(source);
  } finally {
    await source.delete();
  }
  final job = await server.request(
    'effects/jobs',
    body: {'asset': id, 'effect': effect},
  );
  for (int i = 0; i < 180; i++) {
    await Future<void>.delayed(const Duration(seconds: 3));
    if (!context.mounted) return null;
    final state = await server.request('effects/jobs/${job["id"]}');
    if (state['state'] == 'failed') throw StateError('AI worker failed.');
    if (state['state'] == 'done') {
      final key = '${uniqueName()}.png';
      await pool
          .file(key)
          .writeAsBytes(
            await server.request('assets/${state["result"]}', bytes: true),
          );
      final next = piece.set(path: key);
      await pool.ensure(next);
      return next;
    }
  }
  throw StateError('AI job timed out.');
}

Future<void> schedule(
  BuildContext context,
  List<File> files, {
  Future<void>? cancel,
}) async {
  final server = Server.instance;
  await server.init();
  if (!context.mounted) return;
  if (server.token.isEmpty) throw StateError('Sign in from Community first.');
  if (server._pendingSchedule case final pending?) {
    final action = await sheet<String>(context, 'Pending Instagram schedule', [
      const Text(
        'The previous request did not finish locally. Retry the same submission or check Community before discarding it.',
      ),
      ListTile(
        title: const Text('Retry pending schedule'),
        onTap: () => Navigator.pop(context, 'retry'),
      ),
      ListTile(
        title: const Text('Discard pending request'),
        onTap: () => Navigator.pop(context, 'discard'),
      ),
    ]);
    if (!context.mounted || action == null) return;
    if (action == 'retry') {
      final result = await server.performSchedule(pending, cancel: cancel);
      if (context.mounted) message(context, _scheduleMessage(result));
    } else {
      await server.clearPendingSchedule();
    }
    return;
  }
  if (files.any((f) => f.path.endsWith('.png'))) {
    throw StateError('Select JPG for Instagram.');
  }
  final state = await server.request('instagram', cancel: cancel);
  if (state['connected'] != true) {
    throw StateError('Connect professional Instagram account in Community.');
  }
  final generation = state['connection_generation'];
  if (state['schedule_idempotency'] != true || generation is! String) {
    throw StateError(
      'Update the Escape server before scheduling an Instagram post.',
    );
  }
  if (!context.mounted) return;
  final now = DateTime.now();
  final day = await showDatePicker(
    context: context,
    firstDate: now,
    lastDate: now.add(const Duration(days: 30)),
  );
  if (day == null || !context.mounted) return;
  final time = await showTimePicker(
    context: context,
    initialTime: TimeOfDay.now(),
  );
  if (time == null || !context.mounted) return;
  final when = DateTime(day.year, day.month, day.day, time.hour, time.minute);
  if (!when.isAfter(DateTime.now())) throw StateError('Select a future time.');
  final caption = await prompt(context, 'Caption', limit: 2200);
  if (caption == null || !context.mounted) return;
  if (!await confirm(
    context,
    'Schedule Instagram post?',
    'Upload ${files.length} files to ${server.host} for automatic publication at $when local time?',
  )) {
    return;
  }
  final ids = <String>[];
  for (final f in files) {
    ids.add(await server.upload(f, cancel: cancel));
  }
  final random = Random.secure();
  final key = base64UrlEncode(List.generate(24, (_) => random.nextInt(256)));
  final result = await server.performSchedule({
    'assets': ids,
    'when': when.millisecondsSinceEpoch / 1000,
    'caption': caption,
    'idempotency_key': key,
    'connection_generation': generation,
  }, cancel: cancel);
  if (context.mounted) message(context, _scheduleMessage(result));
}

String _scheduleMessage(dynamic result) => switch (result['state']) {
  'queued' => 'Queued. Check status in Community.',
  'cancelled' => 'This submission was cancelled. No new post was queued.',
  'done' => 'This submission already published. No new post was queued.',
  'verify' => 'Publication needs review. Check Instagram and Community.',
  _ => 'Submission status: ${result['state']}. Check Community.',
};

class OnlinePage extends StatefulWidget {
  final ValueChanged<Project> onUse;
  const OnlinePage({super.key, required this.onUse});
  @override
  State<OnlinePage> createState() => _OnlinePage();
}

class _OnlinePage extends State<OnlinePage> {
  final server = Server.instance;
  final _disposed = Completer<void>();
  final url = TextEditingController(),
      name = TextEditingController(),
      password = TextEditingController();
  bool busy = false, connected = false;
  String? authenticating;
  List templates = [], jobs = [];
  Set<String> saved = {};
  bool savedOnly = false;
  String get favoriteKey => 'favorites-${server.host}';
  Future<void> toggle(String id) async {
    setState(() {
      if (!saved.remove(id)) saved.add(id);
    });
    await Server.storage.write(
      key: favoriteKey,
      value: jsonEncode(saved.toList()),
    );
  }

  @override
  void initState() {
    super.initState();
    guard(() async {
      await server.init();
      if (!mounted) return;
      url.text = server.host;
      if (server.host.isNotEmpty && !server._accountDeletionPending) {
        await refresh();
      }
    });
  }

  @override
  void dispose() {
    _disposed.complete();
    url.dispose();
    name.dispose();
    password.dispose();
    super.dispose();
  }

  Future<void> guard(Future<void> Function() fn, {String? authAction}) async {
    if (busy || !mounted) return;
    setState(() {
      busy = true;
      authenticating = authAction;
    });
    try {
      await fn();
    } catch (e) {
      if (mounted) {
        message(
          context,
          e is StateError ? e.message : 'Connection failed. Check your server.',
        );
      }
    } finally {
      if (server.token.isEmpty || server._accountDeletionPending) {
        jobs = [];
        connected = false;
      }
      if (mounted) {
        setState(() {
          busy = false;
          authenticating = null;
        });
      }
    }
  }

  Future<void> refresh() async {
    jobs = [];
    connected = false;
    templates = await server.request(
      'templates',
      anonymous: true,
      cancel: _disposed.future,
    );
    saved =
        (jsonDecode(await Server.storage.read(key: favoriteKey) ?? '[]')
                as List)
            .cast<String>()
            .toSet();
    if (server.token.isNotEmpty) {
      connected = (await server.request(
        'instagram',
        cancel: _disposed.future,
      ))['connected'];
      jobs = await server.request('schedules', cancel: _disposed.future);
    }
  }

  void login(String action) {
    if (busy) return;
    FocusScope.of(context).unfocus();
    guard(() async {
      jobs = [];
      connected = false;
      await server.authenticate(
        action,
        url.text,
        name.text.trim(),
        password.text,
        cancel: _disposed.future,
      );
      if (!mounted) return;
      password.clear();
      setState(() => authenticating = null);
      await refresh();
    }, authAction: action);
  }

  Future<void> signOut(String action) async {
    await server.endSession(action, cancel: _disposed.future);
    jobs = [];
    templates = [];
    connected = false;
  }

  Widget accountStatus(BuildContext context) {
    final duration = studioMotion(context)
        ? const Duration(milliseconds: 260)
        : Duration.zero;
    return AnimatedSize(
      duration: duration,
      alignment: Alignment.topCenter,
      curve: Curves.easeOutCubic,
      child: AnimatedSwitcher(
        duration: duration,
        layoutBuilder: (current, previous) => Stack(
          alignment: Alignment.topCenter,
          children: [
            ?current,
            for (final outgoing in previous)
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: IgnorePointer(child: ExcludeSemantics(child: outgoing)),
              ),
          ],
        ),
        child: server._accountDeletionPending
            ? const SizedBox(width: double.infinity, key: ValueKey('deletion'))
            : server.token.isEmpty
            ? CommunitySignIn(
                key: const ValueKey('sign-in'),
                url: url,
                name: name,
                password: password,
                busy: busy,
                authenticating: authenticating,
                onSubmit: login,
              )
            : CommunityConnection(
                key: const ValueKey('signed-in'),
                host: server.host,
              ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Community'),
      actions: [
        if (server.host.isNotEmpty && !server._accountDeletionPending)
          IconButton(
            onPressed: busy ? null : () => guard(refresh),
            icon: const Icon(Icons.refresh),
          ),
      ],
    ),
    body: AbsorbPointer(
      absorbing: busy,
      child: ListView(
        padding: EdgeInsets.symmetric(
          vertical: 16,
          horizontal: max(
            StudioGrid(MediaQuery.sizeOf(context).width).inset,
            (MediaQuery.sizeOf(context).width - 760) / 2,
          ),
        ),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        children: [
          if (busy && authenticating == null)
            if (studioMotion(context))
              const LinearProgressIndicator(semanticsLabel: 'Connecting')
            else
              Semantics(liveRegion: true, child: const Text('Connecting…')),
          accountStatus(context),
          if (server._accountDeletionPending) ...[
            const Text(
              'Account deletion is awaiting confirmation. Retry to check the same request.',
            ),
            FilledButton(
              onPressed: busy ? null : () => guard(() => signOut('account')),
              child: const Text('Confirm pending deletion'),
            ),
          ] else if (server.token.isNotEmpty) ...[
            ListTile(
              title: Text(
                connected ? 'Disconnect Instagram' : 'Connect Instagram',
              ),
              subtitle: const Text(
                'Professional accounts · refresh after sign-in',
              ),
              onTap: () => guard(() async {
                if (connected) {
                  await server.request('instagram', method: 'DELETE');
                  await refresh();
                } else {
                  final uri = Uri.parse(
                    (await server.request('instagram', method: 'POST'))['url'],
                  );
                  if (uri.scheme == 'https' &&
                      uri.host == 'www.instagram.com') {
                    await launchUrl(uri, mode: LaunchMode.externalApplication);
                  }
                }
              }),
            ),
            for (final job in jobs)
              ListTile(
                title: Text(job['caption']),
                subtitle: Text(
                  '${job["state"]} · ${DateTime.fromMillisecondsSinceEpoch((job["when"] * 1000).round())}',
                ),
                trailing: job['state'] == 'queued'
                    ? IconButton(
                        icon: const Icon(Icons.cancel),
                        onPressed: () => guard(() async {
                          await server.request(
                            'schedules/${job["id"]}',
                            method: 'DELETE',
                          );
                          await refresh();
                        }),
                      )
                    : null,
              ),
            Row(
              children: [
                TextButton(
                  onPressed: () => guard(() => signOut('logout')),
                  child: const Text('Log out'),
                ),
                TextButton(
                  onPressed: () async {
                    if (await confirm(
                      context,
                      'Delete account?',
                      'This removes your uploads, templates and scheduled posts.',
                    )) {
                      await guard(() => signOut('account'));
                    }
                  },
                  child: const Text('Delete account'),
                ),
              ],
            ),
          ],
          if (server.host.isNotEmpty)
            TextButton(
              onPressed: () => guard(() async {
                final info = await server.request('source', anonymous: true);
                final uri = Uri.tryParse(info['url']);
                if (uri == null || uri.scheme != 'https') {
                  throw StateError(
                    'Server operator has not configured a source URL.',
                  );
                }
                await launchUrl(uri, mode: LaunchMode.externalApplication);
              }),
              child: const Text('Server source • AGPL-3.0'),
            ),
          const Divider(),
          if (templates.isNotEmpty)
            SwitchListTile(
              title: const Text("Favorites only"),
              value: savedOnly,
              onChanged: (v) => setState(() => savedOnly = v),
            ),
          for (final item in templates.where(
            (e) => !savedOnly || saved.contains(e['id']),
          ))
            ListTile(
              title: Text(item['design']['name']),
              trailing: FavoriteHeart(
                key: ValueKey(item['id']),
                onPressed: () => toggle(item['id']),
                favorite: saved.contains(item['id']),
              ),
              onTap: () {
                try {
                  widget.onUse(fromCommunity(item['design']));
                } on Object {
                  message(context, 'Unsupported community template.');
                }
              },
            ),
        ],
      ),
    ),
  );
}
