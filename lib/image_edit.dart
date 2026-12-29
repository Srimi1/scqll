import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as im;
import 'package:material_ui/material_ui.dart';

import 'export.dart';
import 'media.dart';
import 'online.dart';
import 'refine.dart';
import 'scene.dart';
import 'ui.dart';

Future<Piece?> generativeImageEdit(
  BuildContext context,
  MediaPool pool,
  Piece piece, {
  String? direction,
}) async {
  final server = Server.instance;
  await server.init();
  if (!context.mounted) return null;
  if (server.token.isEmpty) {
    throw StateError('Connect your private image server in Community.');
  }
  final receipt = pool.file('image-edit-pending.json');
  if (await receipt.exists()) {
    if (!context.mounted) return null;
    final pending = jsonDecode(await receipt.readAsString()) as Json;
    if (!context.mounted) return null;
    final action = await sheet<String>(context, 'Pending image edit', [
      const ListTile(
        title: Text('Resume the approved edit to recover its result.'),
      ),
      if (pending['photo'] == piece.path &&
          pending['origin'] == server.host &&
          pending['account'] == server.accountId)
        ListTile(
          title: const Text('Resume edit'),
          onTap: () => Navigator.pop(context, 'resume'),
        ),
      ListTile(
        title: const Text('Forget this pending edit'),
        subtitle: const Text(
          'If generation already started, the API may still charge for it.',
        ),
        onTap: () => Navigator.pop(context, 'forget'),
      ),
    ]);
    if (action == 'forget') {
      await receipt.delete();
      return null;
    }
    if (action != 'resume' || !context.mounted) return null;
    return _runEdit(context, pool, piece, receipt, pending);
  }

  final identity = server.identity;
  await server.request('image-edits', expectedServer: identity);
  if (!context.mounted) return null;
  final mode = direction != null
      ? 'background'
      : await sheet<String>(context, 'Generate photo edit', [
          ListTile(
            title: const Text('Replace background'),
            subtitle: const Text('Protect the subject with a cutout.'),
            onTap: () => Navigator.pop(context, 'background'),
          ),
          ListTile(
            title: const Text('Brush a region'),
            onTap: () => Navigator.pop(context, 'brush'),
          ),
        ]);
  if (mode == null || !context.mounted) return null;
  final brief = await prompt(
    context,
    'Describe what to generate',
    value: direction ?? '',
    limit: 500,
  );
  if (brief == null || brief.trim().isEmpty || !context.mounted) return null;
  final stage = await pool.dir.createTemp('.import-image-edit-');
  Piece? cut;
  ui.Image? original;
  ui.Image? matte;
  try {
    await pool.ensure(piece);
    if (mode == 'background') cut = await pool.cutout(piece);
    if (!context.mounted) return null;
    final route = MaterialPageRoute<List<Dab>>(
      builder: (_) => Refine(
        pool,
        piece,
        cut ?? piece,
        generative: true,
        restoreInitially: mode == 'background',
      ),
    );
    final strokes = await Navigator.push(context, route);
    await route.completed;
    if (strokes == null || !context.mounted) return null;
    final selected = await decode(
      pool.file(piece.path),
      1600,
      pixelBudget: 1100000,
    );
    original = selected;
    final area = await paintEditMatte(
      selected,
      pool.images[(cut ?? piece).path]!,
      strokes,
      brushOnly: mode == 'brush',
    );
    matte = area;
    final data = await area.toByteData(
      format: ui.ImageByteFormat.rawStraightRgba,
    );
    if (data == null) throw StateError('Could not read the marked area.');
    final maskBytes = await compute(_maskPng, (
      data.buffer.asUint8List(),
      area.width,
      area.height,
    ));
    if (maskBytes == null) {
      throw StateError('Mark at least one area to replace.');
    }
    final mask = await File('${stage.path}/mask.png').writeAsBytes(maskBytes);
    final input = File('${stage.path}/photo.png');
    original = null; // writeImage owns and releases the decoded image.
    await writeImage(selected, input);
    if (!context.mounted) return null;
    final approved = await sheet<bool>(context, 'Generate this image edit?', [
      const ListTile(
        title: Text(
          'This request uses the separately billed OpenAI Images API.',
        ),
        subtitle: Text(
          'Escape sends this photo and its selected region through your private server.',
        ),
      ),
      Row(
        children: [
          Expanded(
            child: Image.file(
              input,
              height: 130,
              semanticLabel: 'Photo to send',
            ),
          ),
          Expanded(
            child: Image.file(
              mask,
              height: 130,
              semanticLabel: 'White shows the editable region',
            ),
          ),
        ],
      ),
      Text(brief),
      FilledButton(
        onPressed: () => Navigator.pop(context, true),
        child: const Text('Approve and generate'),
      ),
    ]);
    if (approved != true || !context.mounted) return null;
    final body = {
      'asset': await server.upload(input, expectedServer: identity),
      'mask': await server.upload(mask, expectedServer: identity),
      'prompt': brief.trim(),
      'idempotency_key': _approvalKey(),
    };
    final pending = {
      'origin': identity.origin,
      'account': identity.account,
      'photo': piece.path,
      'body': body,
    };
    final temporary = await File(
      '${stage.path}/receipt.json',
    ).writeAsString(jsonEncode(pending), flush: true);
    await temporary.rename(receipt.path);
    if (!context.mounted) return null;
    return await _runEdit(context, pool, piece, receipt, pending);
  } finally {
    original?.dispose();
    matte?.dispose();
    if (cut != null) await pool.discard(cut);
    try {
      await stage.delete(recursive: true);
    } on FileSystemException {
      // Interrupted temporary media is cleaned at startup.
    }
  }
}

String _approvalKey() {
  final random = Random.secure();
  final bytes = List.generate(24, (_) => random.nextInt(256));
  return base64Url.encode(bytes);
}

Uint8List? _maskPng((Uint8List, int, int) input) {
  final (pixels, width, height) = input;
  final mask = im.Image(width: width, height: height, numChannels: 1);
  var marked = false;
  for (final pixel in mask) {
    final value = 255 - pixels[(pixel.y * width + pixel.x) * 4 + 3];
    pixel.r = value;
    if (value > 0) marked = true;
  }
  return marked ? im.encodePng(mask) : null;
}

Future<Piece?> _runEdit(
  BuildContext context,
  MediaPool pool,
  Piece source,
  File receipt,
  Json pending,
) async {
  final result = await Navigator.of(context).push<Piece>(
    MaterialPageRoute(
      builder: (_) => _ImageEditResult(pool, source, receipt, pending),
    ),
  );
  return result;
}

class _ImageEditResult extends StatefulWidget {
  const _ImageEditResult(this.pool, this.source, this.receipt, this.pending);

  final MediaPool pool;
  final Piece source;
  final File receipt;
  final Json pending;

  @override
  State<_ImageEditResult> createState() => _ImageEditResultState();
}

class _ImageEditResultState extends State<_ImageEditResult> {
  final _stopped = Completer<void>();
  Uint8List? _result;
  String? _error;
  bool _working = true;
  bool _applying = false;

  @override
  void initState() {
    super.initState();
    unawaited(_fetch());
  }

  @override
  void dispose() {
    _stopped.complete();
    super.dispose();
  }

  Future<void> _fetch() async {
    final server = Server.instance;
    try {
      final pending = widget.pending;
      final identity = (
        origin: pending['origin'] as String,
        account: pending['account'] as String?,
      );
      final Json job = await server.request(
        'image-edits',
        body: pending['body'] as Json,
        cancel: _stopped.future,
        expectedServer: identity,
      );
      final id = job['id'];
      if (id is! String || !RegExp(r'^[a-f0-9]{32}$').hasMatch(id)) {
        throw const FormatException('Unexpected image edit job');
      }
      for (var poll = 0; mounted && poll < 100; poll++) {
        final Json state = await server.request(
          'image-edits/$id',
          cancel: _stopped.future,
          expectedServer: identity,
        );
        if (!mounted) return;
        if (state['state'] == 'failed' || state['state'] == 'unknown') {
          if (state['state'] == 'unknown' ||
              state['error'] == 'outcome_unknown') {
            throw StateError(
              'OpenAI did not return a final result. Check API usage before approving another edit.',
            );
          }
          await widget.receipt.delete();
          throw StateError(
            'Image generation failed. Check the server or try a different edit.',
          );
        }
        if (state['state'] == 'done') {
          final asset = state['result'];
          if (asset is! String || !RegExp(r'^[a-f0-9]{32}$').hasMatch(asset)) {
            throw const FormatException('Missing image edit result');
          }
          final Uint8List data = await server.request(
            'assets/$asset',
            bytes: true,
            cancel: _stopped.future,
            expectedServer: identity,
          );
          if (mounted) setState(() => _result = data);
          return;
        }
        await Future<void>.delayed(const Duration(seconds: 3));
      }
      if (mounted) {
        throw StateError(
          'The edit is still processing. Open Generate edit again to resume.',
        );
      }
    } on Object catch (error) {
      if (mounted) {
        setState(
          () => _error = error is StateError
              ? error.message
              : 'Could not load the image edit. Reopen to resume.',
        );
      }
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _finish(bool apply) async {
    if (_working) return;
    setState(() {
      _working = true;
      _applying = true;
    });
    Piece? next;
    var committed = false;
    try {
      if (apply) {
        next = widget.source.set(
          path: '${uniqueName()}.png',
          photoStyle: widget.source.photoStyle.copyWith(
            paper: widget.source.photoStyle.paper.edit({'subject': ''}),
          ),
        );
        await widget.pool.file(next.path).writeAsBytes(_result!, flush: true);
        await widget.pool.ensure(next);
      }
      if (!mounted) return;
      if (!apply) await widget.receipt.delete();
      if (!mounted) return;
      committed = true;
      Navigator.pop(context, next);
    } on Object {
      if (mounted) {
        setState(
          () => _error =
              'Could not save this edit. Check device storage and retry.',
        );
      }
    } finally {
      if (next != null && !committed) await widget.pool.discard(next);
      if (mounted && !committed) {
        setState(() {
          _working = false;
          _applying = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final result = _result;
    final error = _error;
    return PopScope(
      canPop: !_applying,
      child: Scaffold(
        appBar: AppBar(title: const Text('Image edit')),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (_working) const LinearProgressIndicator(),
              if (_working && result == null)
                const ListTile(
                  title: Text('Generating from your approved request'),
                  subtitle: Text('You can go back and resume this edit later.'),
                ),
              if (error != null) ListTile(title: Text(error)),
              if (result != null) ...[
                const ListTile(title: Text('Before')),
                Image.file(
                  widget.pool.file(widget.source.path),
                  height: 220,
                  cacheHeight: 460,
                ),
                const ListTile(title: Text('After')),
                Image.memory(result, height: 220, cacheHeight: 460),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: _working ? null : () => _finish(true),
                  child: const Text('Apply image edit'),
                ),
                TextButton(
                  onPressed: _working ? null : () => _finish(false),
                  child: const Text('Discard result'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
