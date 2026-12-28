import 'dart:convert';
import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:http/http.dart' as http;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:url_launcher/url_launcher.dart';
import 'catalog.dart';
import 'media.dart';
import 'scene.dart';
import 'ui.dart';
import 'export.dart';

class Server {
  static final instance = Server();
  static const storage = FlutterSecureStorage();
  String host = '', token = '';
  bool initialized = false;
  Future<void> init() async {
    if (initialized) return;
    final json = jsonDecode(await storage.read(key: 'flowframe') ?? '{}');
    host = json['host'] ?? '';
    token = json['token'] ?? '';
    initialized = true;
  }

  Future<void> save() => storage.write(
    key: 'flowframe',
    value: jsonEncode({'host': host, 'token': token}),
  );
  Future<dynamic> request(
    String endpoint, {
    String method = 'GET',
    Json? body,
    File? file,
    bool bytes = false,
    bool anonymous = false,
  }) async {
    await init();
    if (host.isEmpty || (!anonymous && token.isEmpty)) {
      throw StateError('Connect your server from Community first.');
    }
    final url = Uri.parse('$host/v1/$endpoint');
    final http.BaseRequest r;
    if (file != null) {
      final part = http.MultipartRequest('POST', url);
      part.files.add(
        await http.MultipartFile.fromPath(
          'file',
          file.path,
          contentType: http.MediaType.parse(
            file.path.endsWith('.mp4') ? 'video/mp4' : 'image/jpeg',
          ),
        ),
      );
      r = part;
    } else {
      final req = http.Request(body != null ? 'POST' : method, url);
      if (body != null) {
        req.headers['Content-Type'] = 'application/json';
        req.body = jsonEncode(body);
      }
      r = req;
    }
    r.followRedirects = false;
    if (!anonymous) r.headers['Authorization'] = 'Bearer $token';
    final response = await http.Response.fromStream(
      await r.send().timeout(const Duration(minutes: 2)),
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      if (response.statusCode == 401) {
        token = '';
        await save();
      }
      final detail = response.body.startsWith('{')
          ? jsonDecode(response.body)['detail']
          : null;
      throw StateError(
        detail is String
            ? detail
            : 'Server rejected request (${response.statusCode})',
      );
    }
    if (bytes) return response.bodyBytes;
    return jsonDecode(utf8.decode(response.bodyBytes));
  }

  Future<void> submit(Project doc) async {
    await request('templates', body: shareLayout(doc));
  }

  Future<String> upload(File f) async =>
      (await request('assets', file: f))['id'];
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

Future<void> schedule(BuildContext context, List<File> files) async {
  final server = Server.instance;
  if (files.any((f) => f.path.endsWith('.png'))) {
    throw StateError('Select JPG for Instagram.');
  }
  final state = await server.request('instagram');
  if (state['connected'] != true) {
    throw StateError('Connect professional Instagram account in Community.');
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
    ids.add(await server.upload(f));
  }
  await server.request(
    'schedules',
    body: {
      'assets': ids,
      'when': when.millisecondsSinceEpoch / 1000,
      'caption': caption,
    },
  );
  if (context.mounted) message(context, 'Queued. Check status in Community.');
}

class OnlinePage extends StatefulWidget {
  final ValueChanged<Project> onUse;
  const OnlinePage({super.key, required this.onUse});
  @override
  State<OnlinePage> createState() => _OnlinePage();
}

class _OnlinePage extends State<OnlinePage> {
  final server = Server.instance;
  final url = TextEditingController(),
      name = TextEditingController(),
      password = TextEditingController();
  bool busy = false, connected = false;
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
      url.text = server.host;
      if (server.host.isNotEmpty) await refresh();
    });
  }

  @override
  void dispose() {
    url.dispose();
    name.dispose();
    password.dispose();
    super.dispose();
  }

  Future<void> guard(Future<void> Function() fn) async {
    setState(() => busy = true);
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
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> refresh() async {
    templates = await server.request('templates', anonymous: true);
    saved =
        (jsonDecode(await Server.storage.read(key: favoriteKey) ?? '[]')
                as List)
            .cast<String>()
            .toSet();
    if (server.token.isNotEmpty) {
      connected = (await server.request('instagram'))['connected'];
      jobs = await server.request('schedules');
    }
  }

  void login(String action) => guard(() async {
    final uri = Uri.tryParse(url.text.trim());
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty) {
      throw StateError('Enter your HTTPS server address.');
    }
    server.host = uri.origin;
    final result = await server.request(
      action,
      body: {'username': name.text.trim(), 'password': password.text},
      anonymous: true,
    );
    server.token = result['token'];
    password.clear();
    await server.save();
    await refresh();
  });
  Future<void> signOut(String action) async {
    try {
      await server.request(
        action,
        method: action == 'logout' ? 'POST' : 'DELETE',
      );
    } finally {
      server.token = '';
      jobs = [];
      templates = [];
      connected = false;
      await server.save();
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Community'),
      actions: [
        if (server.host.isNotEmpty)
          IconButton(
            onPressed: busy ? null : () => guard(refresh),
            icon: const Icon(Icons.refresh),
          ),
      ],
    ),
    body: AbsorbPointer(
      absorbing: busy,
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          if (busy) const LinearProgressIndicator(),
          if (server.token.isEmpty) ...[
            const Text(
              'Optional self-hosted tools',
              style: TextStyle(fontSize: 24),
            ),
            const SizedBox(height: 10),
            const Text(
              'Use a server you trust for shared templates, AI effects and Instagram scheduling. Editing stays on your device.',
            ),
            TextField(
              controller: url,
              decoration: const InputDecoration(
                labelText: 'Server URL',
                hintText: 'https://studio.example.org',
              ),
            ),
            TextField(
              controller: name,
              decoration: const InputDecoration(
                labelText: 'Username · lowercase letters, digits, _',
              ),
            ),
            TextField(
              controller: password,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'Password · 12 characters minimum',
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                FilledButton(
                  onPressed: () => login('login'),
                  child: const Text('Sign in'),
                ),
                TextButton(
                  onPressed: () => login('register'),
                  child: const Text('Create account'),
                ),
              ],
            ),
          ] else ...[
            Text(server.host),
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
              trailing: IconButton(
                onPressed: () => toggle(item['id']),
                icon: Icon(
                  saved.contains(item['id'])
                      ? Icons.favorite
                      : Icons.favorite_border,
                ),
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
