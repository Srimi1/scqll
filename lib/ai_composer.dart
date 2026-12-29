import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'ai_layout.dart';
import 'chatgpt.dart';
import 'drafts.dart';
import 'export.dart';
import 'media.dart';
import 'picker_recovery.dart';
import 'preview.dart';
import 'scene.dart';

class AiComposer extends StatefulWidget {
  const AiComposer(
    this.drafts, {
    super.key,
    this.recovered,
    this.project,
    this.pool,
  }) : assert((project == null) == (pool == null));

  final Drafts drafts;
  final RecoveredMedia? recovered;
  final Project? project;
  final MediaPool? pool;

  @override
  State<AiComposer> createState() => _AiComposerState();
}

class _AiComposerState extends State<AiComposer> {
  late final Project _base =
      widget.project ??
      widget.recovered?.pick.project ??
      Project.blank(1, '4:5');
  late final _prompt = TextEditingController();
  late final _revision = widget.project != null;
  final _chat = ChatGpt.instance;
  MediaPool? _staging;
  Directory? _scratch;
  List<Piece> _photos = [];
  List<Uint8List> _previews = [];
  List<({String id, String name})> _models = [];
  ({String label, bool enabled})? _account;
  String? _model, _error;
  bool _busy = true, _signingIn = false;
  late bool _keepCover = _base.layers.any((p) => p.locked);
  Completer<void>? _cancel;

  MediaPool get _pool => widget.pool ?? _staging!;

  @override
  void initState() {
    super.initState();
    unawaited(_initialize());
  }

  Future<void> _initialize() async {
    try {
      final scratch = await widget.drafts.root.createTemp('.ai-compose-');
      if (!mounted) {
        await scratch.delete(recursive: true);
        return;
      }
      _scratch = scratch;
      if (_revision) {
        _photos = _base.layers.where((p) => p.kind == 'image').toList();
        _previews = await _makePreviews(_photos, _pool);
      } else if (widget.recovered case final recovered?) {
        await _import(recovered.files);
        await widget.drafts.forgetPick(recovered.pick.project.id);
      }
      await _loadAccount();
    } on Object catch (error) {
      if (mounted) setState(() => _error = _errorText(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    final cancel = _cancel;
    if (cancel != null && !cancel.isCompleted) cancel.complete();
    if (_signingIn) _chat.cancelSignIn();
    _prompt.dispose();
    _staging?.dispose();
    final scratch = _scratch;
    if (scratch != null) unawaited(_remove(scratch));
    super.dispose();
  }

  Future<void> _remove(Directory directory) async {
    try {
      await directory.delete(recursive: true);
    } on FileSystemException {
      // Startup also removes interrupted temporary imports.
    }
  }

  String _errorText(Object error) => switch (error) {
    StateError() => error.message,
    TimeoutException() =>
      'Request timed out. You can retry or use the local layout.',
    FormatException() =>
      'Could not read a photo or layout. Check your selection and retry.',
    _ =>
      'Could not complete this request. Check your connection or available storage.',
  };

  Future<void> _run(Future<void> Function() work) async {
    if (_busy || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await work();
    } on Object catch (error) {
      if (mounted) setState(() => _error = _errorText(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _loadAccount() async {
    final account = await _chat.connection();
    if (mounted) setState(() => _account = account);
    if (account?.enabled == true && mounted) await _loadModels();
  }

  Future<void> _connect() => _run(() async {
    setState(() => _signingIn = true);
    try {
      await _chat.signIn(consent: _account?.enabled == false);
      await _loadAccount();
    } finally {
      if (mounted) setState(() => _signingIn = false);
    }
  });

  Future<void> _pick() => _run(() async {
    final pick = MediaPick(_base, MediaPickMode.compose);
    final selected = await pick.select(widget.drafts);
    if (selected.isEmpty || !mounted) return;
    try {
      await _import(selected);
    } finally {
      if (Platform.isAndroid) await widget.drafts.forgetPick(_base.id);
    }
  });

  Future<List<Uint8List>> _makePreviews(
    List<Piece> photos,
    MediaPool pool,
  ) async {
    final out = <Uint8List>[];
    final preview = File('${_scratch!.path}/preview.jpg');
    for (final photo in photos) {
      final image = await decode(
        pool.file(photo.path),
        576,
        pixelBudget: 430000,
      );
      await writeImage(image, preview);
      out.add(await preview.readAsBytes());
    }
    await preview.delete();
    return out;
  }

  Future<void> _import(List<XFile> files) async {
    if (files.isEmpty || files.length > 20) {
      throw StateError('Choose 1–20 photos.');
    }
    final directory = await _scratch!.createTemp('photos-');
    final next = MediaPool(directory);
    try {
      final imported = await next.addBatch([
        for (final file in files)
          (file, const Piece(kind: 'image', x: 0, y: 0, w: 1080, h: 1350)),
      ]);
      if (imported.any((photo) => photo.kind != 'image')) {
        throw const FormatException('AI Mode needs still photos.');
      }
      final previews = await _makePreviews(imported, next);
      if (!mounted) return;
      final old = _staging;
      setState(() {
        _photos = imported;
        _previews = previews;
        _staging = next;
      });
      old?.dispose();
      if (old != null) await _remove(old.dir);
    } finally {
      if (_staging != next) {
        next.dispose();
        await _remove(directory);
      }
    }
  }

  Future<void> _loadModels() async {
    final models = await _chat.models();
    if (models.isEmpty) {
      throw StateError('No ChatGPT models are available for this account.');
    }
    if (!mounted) return;
    setState(() {
      _models = models;
      _model = models.first.id;
    });
  }

  String _brief() {
    final fixed = [
      for (final (index, p) in _photos.indexed)
        if (_keepCover && p.home(_base.slides) == 0) 'p${index + 1}',
    ];
    final previous = _revision
        ? [
            for (final (index, p) in _photos.indexed)
              'p${index + 1} currently appears on slide ${p.home(_base.slides) + 1}'
                  ' with frame (${p.w.round()}, ${p.h.round()}), look ${p.photoStyle.look},'
                  ' and crop offsets (${p.dx.toStringAsFixed(2)}, ${p.dy.toStringAsFixed(2)}).',
            for (final p
                in _base.layers.where((piece) => piece.kind == 'text').take(20))
              'Slide ${p.home(_base.slides) + 1} text: ${p.text.length > 120 ? p.text.substring(0, 120) : p.text}',
          ].join('\n')
        : '';
    return [
      'Include p1 through p${_photos.length}.',
      if (fixed.isNotEmpty) 'Fixed cover IDs: ${fixed.join(', ')}.',
      if (previous.isNotEmpty) previous,
      if (_prompt.text.trim().isNotEmpty) 'Direction: ${_prompt.text.trim()}',
    ].join('\n');
  }

  Future<void> _compose({bool local = false}) => _run(() async {
    final pool = _pool;
    final operation = _cancel = Completer<void>();
    try {
      final layout = local
          ? AiLayout.local(_photos.length)
          : AiLayout.parse(
              await _chat.design(
                model: _model!,
                instructions: layoutInstructions,
                brief: _brief(),
                photos: _previews,
                cancelled: operation.future,
              ),
            );
      if (!mounted || operation.isCompleted) return;
      final candidate = layout.apply(
        _base,
        _photos,
        keepCover: _keepCover,
        revision: _revision,
        aspects: {
          for (final photo in _photos)
            if (pool.images[photo.path] case final image?)
              photo.path: image.width / image.height,
        },
      );
      _cancel = null;
      final accepted = await Navigator.of(context).push<bool>(
        MaterialPageRoute(
          builder: (_) => Preview(
            candidate.project,
            pool,
            applyLabel: _revision ? 'Apply edit' : 'Open editor',
          ),
        ),
      );
      if (accepted != true || !mounted) return;
      if (!_revision) {
        await widget.drafts.saveComposition(candidate.project, _staging!.dir);
      }
      if (mounted) Navigator.pop(context, candidate);
    } finally {
      _cancel = null;
      if (!operation.isCompleted) operation.complete();
    }
  });

  @override
  Widget build(BuildContext context) {
    final account = _account;
    final ready = !_busy && _previews.isNotEmpty;
    final coverPhotos = _photos.where((p) => p.home(_base.slides) == 0).length;
    return Scaffold(
      appBar: AppBar(title: Text(_revision ? 'Ask AI' : 'AI Mode')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (_busy) const LinearProgressIndicator(),
            if (_error case final error?)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(error),
              ),
            if (account == null)
              FilledButton(
                onPressed: _busy ? null : _connect,
                child: const Text('Continue with ChatGPT'),
              )
            else ...[
              ListTile(
                title: Text(account.label),
                subtitle: Text(
                  account.enabled
                      ? 'Using ChatGPT plan'
                      : 'ChatGPT plan usage needs consent',
                ),
                contentPadding: EdgeInsets.zero,
              ),
              Wrap(
                spacing: 8,
                children: [
                  TextButton(
                    onPressed: _busy ? null : _connect,
                    child: Text(
                      account.enabled ? 'Reconnect' : 'Enable plan usage',
                    ),
                  ),
                  TextButton(
                    onPressed: () => launchUrl(
                      Uri.parse(chatGptUsage),
                      mode: LaunchMode.externalApplication,
                    ),
                    child: const Text('Manage usage'),
                  ),
                  TextButton(
                    onPressed: _busy
                        ? null
                        : () => _run(() async {
                            final revoked = await _chat.disconnect();
                            if (!mounted) return;
                            setState(() {
                              _model = null;
                              _models = [];
                            });
                            await _loadAccount();
                            if (!revoked && mounted) {
                              setState(
                                () => _error =
                                    'Signed out here. Use Manage usage in ChatGPT to revoke remote access.',
                              );
                            }
                          }),
                    child: const Text('Disconnect'),
                  ),
                ],
              ),
              if (account.enabled && _models.isEmpty)
                TextButton(
                  onPressed: _busy ? null : () => _run(_loadModels),
                  child: const Text('Load ChatGPT models'),
                ),
              if (_models.isNotEmpty)
                DropdownButton<String>(
                  isExpanded: true,
                  value: _model,
                  items: [
                    for (final model in _models)
                      DropdownMenuItem(
                        value: model.id,
                        child: Text(
                          model.name,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: _busy ? null : (id) => setState(() => _model = id),
                ),
            ],
            if (_signingIn)
              TextButton(
                onPressed: _chat.cancelSignIn,
                child: const Text('Cancel sign-in'),
              ),
            const SizedBox(height: 12),
            if (!_revision)
              OutlinedButton.icon(
                onPressed: _busy || _scratch == null ? null : _pick,
                icon: const Icon(Icons.photo_library_outlined),
                label: Text(
                  _photos.isEmpty ? 'Choose photos' : 'Change photos',
                ),
              ),
            if (_previews.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                '${_previews.length} photos · These reduced previews go to ChatGPT when you send.',
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final (index, preview) in _previews.indexed)
                    Image.memory(
                      preview,
                      width: 68,
                      height: 78,
                      fit: BoxFit.contain,
                      semanticLabel: 'Selected photo ${index + 1}',
                    ),
                ],
              ),
            ],
            const SizedBox(height: 16),
            TextField(
              enabled: !_busy,
              controller: _prompt,
              maxLength: 500,
              minLines: 2,
              maxLines: 4,
              decoration: InputDecoration(
                labelText: _revision
                    ? 'What should change?'
                    : 'Design direction (optional)',
                hintText: _revision
                    ? 'Make the later slides cleaner'
                    : 'Warm film, minimal text',
              ),
            ),
            if (_revision && coverPhotos > 0 && coverPhotos <= 3)
              CheckboxListTile(
                title: const Text('Keep cover'),
                contentPadding: EdgeInsets.zero,
                value: _keepCover,
                onChanged: _busy || _base.layers.any((p) => p.locked)
                    ? null
                    : (value) => setState(() => _keepCover = value ?? false),
              ),
            const SizedBox(height: 8),
            FilledButton(
              onPressed: ready && _model != null && account?.enabled == true
                  ? _compose
                  : null,
              child: Text(
                _revision ? 'Send revision to ChatGPT' : 'Send to ChatGPT',
              ),
            ),
            if (!_revision && _photos.isNotEmpty)
              TextButton(
                onPressed: ready ? () => _compose(local: true) : null,
                child: const Text('Use local layout'),
              ),
            if (_cancel case final cancel?)
              TextButton(
                onPressed: cancel.isCompleted ? null : cancel.complete,
                child: const Text('Cancel generation'),
              ),
          ],
        ),
      ),
    );
  }
}
