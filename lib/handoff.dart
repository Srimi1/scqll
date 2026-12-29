import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

import 'drafts.dart';
import 'fold.dart';
import 'media.dart';
import 'scene.dart';

/// A bounded manifest followed by length-prefixed originals. No extraction
/// paths come from the sender outside the whitelisted photo and matte IDs.
class Handoff {
  static const _signature = 'ROLLFOLD1';
  static const _maxSize = 512 * 1024 * 1024;
  static const _maxManifest = 2 * 1024 * 1024;
  static const _maxSlideStickers = 300, _maxPhotoStickers = 100;
  static const _shareFolder = 'rollfold-share-';
  static const _shareLifetime = Duration(days: 1);
  static const _invalid = FormatException(
    'Invalid or oversized Magic Fold file',
  );
  static const _tooLarge = FormatException(
    'Editable copies must be under 512 MB. Remove photos and try again.',
  );

  static Set<String> _files(Project doc) {
    if (doc.fold == null || doc.layers.length > 30) {
      throw _invalid;
    }
    if (doc.canvasPaper.scraps.length > _maxSlideStickers) {
      throw const FormatException(
        'Remove slide stickers until $_maxSlideStickers or fewer remain, then share again.',
      );
    }
    final keys = <String>{};
    for (final (index, p) in doc.layers.indexed) {
      if (!RegExp(r'^photo-[0-9]{1,3}\.photo$').hasMatch(p.path)) {
        throw _invalid;
      }
      if (p.photoStyle.paper.scraps.length > _maxPhotoStickers) {
        throw FormatException(
          'Photo ${index + 1} has too many stickers. Keep $_maxPhotoStickers or fewer, then share again.',
        );
      }
      keys.add(p.path);
      final subject = p.photoStyle.paper.subject;
      if (subject.isNotEmpty) {
        if (!RegExp(r'^[0-9]{1,24}\.png$').hasMatch(subject)) throw _invalid;
        keys.add(subject);
      }
    }
    return keys;
  }

  /// A native share picker can return as soon as a destination is selected.
  /// Retain the file in the app cache while that destination reads it.
  static Future<File> prepareShare(Project doc, MediaPool pool) async {
    final cache = await getTemporaryDirectory();
    await _pruneShares(cache);
    final scratch = await cache.createTemp(_shareFolder);
    final file = File('${scratch.path}/Story.rollfold');
    try {
      await write(doc, pool, file);
      return file;
    } catch (_) {
      await _deleteShare(scratch);
      rethrow;
    }
  }

  /// Runs opportunistically when the app opens or prepares another share.
  static Future<void> cleanupSharedCopies() async {
    try {
      await _pruneShares(await getTemporaryDirectory());
    } on Exception {
      // A cache lookup must never block the library from opening.
    }
  }

  static Future<void> _pruneShares(Directory cache) async {
    try {
      final cutoff = DateTime.now().subtract(_shareLifetime);
      await for (final entry in cache.list(followLinks: false)) {
        if (entry is Directory &&
            entry.uri.pathSegments.reversed
                .firstWhere((part) => part.isNotEmpty)
                .startsWith(_shareFolder) &&
            (await entry.stat()).modified.isBefore(cutoff)) {
          await _deleteShare(entry);
        }
      }
    } on FileSystemException {
      // Cache eviction can race us. Future launches can retry cleanup.
    }
  }

  static Future<void> _deleteShare(Directory directory) async {
    try {
      await directory.delete(recursive: true);
    } on FileSystemException {
      // Treat cache cleanup separately from share errors.
    }
  }

  static Future<void> write(
    Project doc,
    MediaPool pool,
    File destination,
  ) async {
    final keys = _files(doc);
    final manifest = utf8.encode(jsonEncode(doc.toJson()));
    if (manifest.length > _maxManifest) {
      throw const FormatException(
        'The editable layout is too large. Remove decorations and try again.',
      );
    }
    final output = destination.openWrite();
    void length(int n) =>
        output.add((ByteData(4)..setUint32(0, n)).buffer.asUint8List());
    try {
      output.add(ascii.encode(_signature));
      length(manifest.length);
      output.add(manifest);
      var total = manifest.length + _signature.length + 4;
      for (final key in keys) {
        final file = pool.file(key);
        final size = await file.length();
        total += 4 + size;
        if (size <= 0) throw _invalid;
        if (total > _maxSize) throw _tooLarge;
        length(size);
        await output.addStream(file.openRead());
      }
    } finally {
      await output.close();
    }
  }

  static Future<Project> read(File source, Drafts db) async {
    final size = await source.length();
    if (size > _maxSize) throw _invalid;
    final input = await source.open();
    Directory? created;
    Future<int> length() async {
      final bytes = await input.read(4);
      if (bytes.length != 4) throw _invalid;
      return ByteData.sublistView(bytes).getUint32(0);
    }

    try {
      if (ascii.decode(await input.read(_signature.length)) != _signature) {
        throw _invalid;
      }
      final n = await length();
      if (n > _maxManifest) throw _invalid;
      final data = jsonDecode(utf8.decode(await input.read(n)));
      final doc = Project.fromJson(data);
      final keys = _files(doc);
      final id = DateTime.now().microsecondsSinceEpoch.toString();
      final folder = db.folder(id);
      if (await folder.exists()) throw StateError('Draft already exists');
      await folder.create(recursive: true);
      created = folder;
      final pool = MediaPool(folder);
      final ratios = <String, double>{};
      for (final key in keys) {
        final count = await length();
        final start = await input.position();
        if (count <= 0 || start + count > size) throw _invalid;
        final file = pool.file(key);
        await source.openRead(start, start + count).pipe(file.openWrite());
        await input.setPosition(start + count);
        final image = await decode(file, 480);
        try {
          final aspect = image.width / image.height;
          if (aspect < .03 || aspect > 40) throw _invalid;
          ratios[key] = aspect;
        } finally {
          image.dispose();
        }
      }
      if (await input.position() != size) throw _invalid;
      // Rebuild geometry locally. Only portable styles and focus settings travel.
      final safe = Project(
        id,
        doc.name,
        doc.slides,
        doc.ratio,
        [
          for (final p in doc.layers)
            Piece(
              kind: 'image',
              path: p.path,
              x: 0,
              y: 0,
              w: 1,
              h: 1,
              photoStyle: p.photoStyle,
              exposure: p.exposure.clamp(-1, 1),
            ),
        ],
        bg: doc.bg,
        end: doc.end,
        canvasPaper: doc.canvasPaper,
      );
      final result = compose(safe, doc.fold!, ratios);
      await db.save(result);
      return result;
    } catch (_) {
      if (created != null) await created.delete(recursive: true);
      rethrow;
    } finally {
      await input.close();
    }
  }
}
