import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'scene.dart';

class Drafts extends GeneratedDatabase {
  final Directory root;
  final DateTime Function() _clock;
  final _deletions = <String, Future<void>>{};
  final _undoTimers = <String, ({DateTime deadline, Timer timer})>{};
  bool _closing = false;
  Drafts(this.root, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now,
      super(NativeDatabase(File('${root.path}/studio.sqlite')));
  @override
  int get schemaVersion => 3;
  @override
  Iterable<TableInfo> get allTables => const [];
  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await customStatement(
        'CREATE TABLE drafts (id TEXT PRIMARY KEY, modified INTEGER, document TEXT, previous TEXT)',
      );
      await customStatement('CREATE TABLE favorites (id TEXT PRIMARY KEY)');
      await _createRecoveryTables();
    },
    onUpgrade: (m, from, to) async {
      if (from < 2) {
        await _createRecoveryTables();
      } else if (from < 3) {
        await customStatement(
          'ALTER TABLE pending_deletions ADD COLUMN undo_until INTEGER NOT NULL DEFAULT 0',
        );
      }
    },
  );

  Future<void> _createRecoveryTables() async {
    await customStatement(
      'CREATE TABLE pending_deletions (id TEXT PRIMARY KEY, undo_until INTEGER NOT NULL DEFAULT 0)',
    );
    await customStatement('''
      CREATE TABLE pending_pick (
        singleton INTEGER PRIMARY KEY CHECK (singleton = 1),
        draft_id TEXT NOT NULL,
        destination TEXT NOT NULL,
        original_document TEXT,
        files TEXT
      )
    ''');
  }

  Future<({Json destination, List<Json> files})?> pendingPick() async {
    final row = await customSelect(
      'SELECT destination, files FROM pending_pick WHERE singleton=1',
    ).getSingleOrNull();
    if (row == null) return null;
    return (
      destination: jsonDecode(row.read<String>('destination')) as Json,
      files: (jsonDecode(row.readNullable<String>('files') ?? '[]') as List)
          .cast<Json>(),
    );
  }

  Future<void> recordPick(String id, Json destination) => transaction(() async {
    if (await pendingPick() != null) {
      throw StateError('Finish or discard the recovered selection from Home.');
    }
    await customStatement(
      '''
      INSERT INTO pending_pick (singleton, draft_id, destination, original_document)
      VALUES (1, ?, ?, (SELECT document FROM drafts WHERE id=?))
      ''',
      [id, jsonEncode(destination), id],
    );
  });

  Future<void> recordPickedFiles(String id, List<Json> files) =>
      customStatement('UPDATE pending_pick SET files=? WHERE draft_id=?', [
        jsonEncode(files),
        id,
      ]);

  Future<void> _forgetPick(String id) =>
      customStatement('DELETE FROM pending_pick WHERE draft_id=?', [id]);

  Future<void> forgetPick(String id) async {
    await _forgetPick(id);
    await _deletePickFiles(pickerFolder(id));
  }

  Future<void> discardPicker() async {
    final row = await customSelect(
      'SELECT draft_id FROM pending_pick WHERE singleton=1',
    ).getSingleOrNull();
    if (row == null) return;
    final id = row.read<String>('draft_id');
    await _forgetPick(id);
    if (int.tryParse(id) != null) await _deletePickFiles(pickerFolder(id));
  }

  Future<void> checkPickDestination(String id) async {
    if (await isDeletionQueued(id)) {
      throw StateError(
        'Undo this draft’s deletion from Manage drafts before finishing the selection.',
      );
    }
    final changed = await customSelect(
      '''
      SELECT draft_id FROM pending_pick
      WHERE draft_id=? AND original_document IS NOT (
        SELECT document FROM drafts WHERE id=?
      )
      ''',
      variables: [Variable(id), Variable(id)],
    ).getSingleOrNull();
    if (changed != null) {
      throw StateError(
        'This draft has changed. Discard the recovered selection to keep your edits.',
      );
    }
  }

  /// Persist the imported layers and acknowledge the picker in one transaction.
  Future<void> finishPickedDraft(Project doc) async {
    await transaction(() async {
      await checkPickDestination(doc.id);
      await save(doc);
      await _forgetPick(doc.id);
    });
    await _deletePickFiles(pickerFolder(doc.id));
  }

  Directory get _pickerRoot => Directory('${root.path}/pending-media');

  Directory pickerFolder(String id) =>
      Directory('${_pickerRoot.path}/${int.parse(id)}');

  Future<void> _deletePickFiles(Directory dir) async {
    try {
      if (await dir.exists()) await dir.delete(recursive: true);
    } on FileSystemException {
      // Interrupted cleanup is retried by prunePickerFiles on startup.
    }
  }

  Future<void> prunePickerFiles() async {
    try {
      if (!await _pickerRoot.exists()) return;
      final row = await customSelect(
        'SELECT draft_id FROM pending_pick WHERE singleton=1',
      ).getSingleOrNull();
      final active = row?.read<String>('draft_id');
      await for (final dir in _pickerRoot.list(followLinks: false)) {
        if (dir is Directory &&
            dir.path.split(Platform.pathSeparator).last != active) {
          await _deletePickFiles(dir);
        }
      }
    } on FileSystemException {
      // Missing cache or a filesystem error must not block recovery.
    }
  }

  /// Run once at launch before opening editors. Stages are never draft assets.
  Future<void> pruneInterruptedImports() async {
    try {
      await for (final entry in root.list(followLinks: false)) {
        if (entry is! Directory) continue;
        final name = entry.path.split(Platform.pathSeparator).last;
        if (name.startsWith('.fold-import-') ||
            name.startsWith('.ai-compose-')) {
          await _deletePickFiles(entry);
        } else if (RegExp(r'^[0-9]+$').hasMatch(name)) {
          final marker = File('${entry.path}/.composer-pending');
          if (await marker.exists()) {
            if (!await contains(name)) {
              await _deletePickFiles(entry);
              continue;
            }
            await marker.delete();
          }
          await for (final child in entry.list(followLinks: false)) {
            if (child is Directory &&
                child.path
                    .split(Platform.pathSeparator)
                    .last
                    .startsWith('.import-')) {
              await _deletePickFiles(child);
            }
          }
        }
      }
    } on FileSystemException {
      // A missing data directory or a failed cleanup does not block launch.
    }
  }

  Future<Map<String, Json>> styles() async {
    await customStatement(
      'CREATE TABLE IF NOT EXISTS personal_styles (name TEXT PRIMARY KEY, data TEXT NOT NULL)',
    );
    final rows = await customSelect(
      'SELECT * FROM personal_styles ORDER BY name',
    ).get();
    return {
      for (final r in rows)
        r.read<String>('name'): jsonDecode(r.read<String>('data')) as Json,
    };
  }

  Future<void> saveStyle(String name, Json data) => customStatement(
    'INSERT OR REPLACE INTO personal_styles VALUES (?,?)',
    [name, jsonEncode(data)],
  );
  Future<void> removeStyle(String name) =>
      customStatement('DELETE FROM personal_styles WHERE name=?', [name]);
  Future<void> save(Project doc) => customStatement(
    'INSERT INTO drafts (id,modified,document) VALUES (?,?,?) ON CONFLICT(id) DO UPDATE SET previous=document,document=excluded.document,modified=excluded.modified',
    [doc.id, DateTime.now().microsecondsSinceEpoch, jsonEncode(doc.toJson())],
  );

  Future<void> saveComposition(Project doc, Directory stage) async {
    final destination = folder(doc.id);
    if (await destination.exists()) {
      throw StateError('Draft already exists. Try again.');
    }
    await File(
      '${stage.path}/.composer-pending',
    ).writeAsString('', flush: true);
    // The marker lets startup distinguish an interrupted move from a saved draft.
    await stage.rename(destination.path);
    try {
      await save(doc);
    } on Object {
      await destination.rename(stage.path);
      rethrow;
    }
    try {
      await File('${destination.path}/.composer-pending').delete();
    } on FileSystemException {
      // Startup will retry marker cleanup after checking the saved draft.
    }
  }

  Future<List<Project>> list() async {
    final rows = await customSelect(
      'SELECT * FROM drafts WHERE id NOT IN (SELECT id FROM pending_deletions) ORDER BY modified DESC',
    ).get();
    return rows.map(_decodeDraft).nonNulls.toList();
  }

  Project? _decodeDraft(QueryRow row) {
    for (final key in ['document', 'previous']) {
      try {
        return Project.fromJson(jsonDecode(row.read<String>(key)));
      } on Object {
        continue;
      }
    }
    return null;
  }

  Future<Set<String>> favorites() async => (await customSelect(
    'SELECT id FROM favorites',
  ).get()).map((r) => r.read<String>('id')).toSet();
  Future<void> favorite(String id, bool value) => customStatement(
    value
        ? 'INSERT OR IGNORE INTO favorites VALUES (?)'
        : 'DELETE FROM favorites WHERE id=?',
    [id],
  );
  Directory folder(String id) => Directory('${root.path}/${int.parse(id)}');

  Future<bool> contains(String id) async =>
      await customSelect(
        'SELECT id FROM drafts WHERE id=?',
        variables: [Variable(id)],
      ).getSingleOrNull() !=
      null;

  Future<Project> copyPhotos(
    Project source, {
    required bool freeform,
    String? name,
  }) async {
    final copy = Project(
      DateTime.now().microsecondsSinceEpoch.toString(),
      name ?? '${source.name} · Freeform',
      source.slides,
      source.ratio,
      source.layers,
      canvasPaper: source.canvasPaper,
      bg: source.bg,
      end: source.end,
      fold: freeform ? null : source.fold,
    );
    final dir = folder(copy.id);
    if (await dir.exists()) throw StateError('Draft already exists');
    await dir.create(recursive: true);
    try {
      for (final path
          in source.layers
              .expand((p) => [p.path, p.photoStyle.paper.subject])
              .where((p) => p.isNotEmpty)
              .toSet()) {
        if (path.contains('/') || path.contains('..') || path == '.') {
          throw const FormatException('Invalid asset');
        }
        await File('${folder(source.id).path}/$path').copy('${dir.path}/$path');
      }
      await save(copy);
      return copy;
    } catch (_) {
      await dir.delete(recursive: true);
      rethrow;
    }
  }

  /// Hide the draft immediately, but keep its document, media and picker state
  /// until the persisted undo deadline. A null result means nothing was queued.
  Future<DateTime?> queueDeletion(
    String id, {
    Duration undoWindow = const Duration(seconds: 10),
  }) async {
    folder(id);
    final deadline = _clock().add(undoWindow);
    final changed = await customUpdate(
      'INSERT OR IGNORE INTO pending_deletions (id, undo_until) '
      'SELECT id, ? FROM drafts WHERE id=?',
      variables: [Variable(deadline.microsecondsSinceEpoch), Variable(id)],
    );
    if (changed == 0) return null;
    _scheduleCleanup(id, deadline);
    return deadline;
  }

  Future<bool> undoDeletion(String id) async {
    final pending = _undoTimers[id]?.timer;
    final changed = await customUpdate(
      'DELETE FROM pending_deletions WHERE id=? AND undo_until>?',
      variables: [Variable(id), Variable(_clock().microsecondsSinceEpoch)],
    );
    if (changed > 0 && identical(pending, _undoTimers[id]?.timer)) {
      _undoTimers.remove(id)?.timer.cancel();
    }
    return changed > 0;
  }

  Future<List<({Project project, DateTime deadline})>>
  undoableDeletions() async {
    final rows = await customSelect(
      'SELECT drafts.*, undo_until FROM pending_deletions JOIN drafts USING (id) '
      'WHERE undo_until>? ORDER BY undo_until DESC',
      variables: [Variable(_clock().microsecondsSinceEpoch)],
    ).get();
    return [
      for (final row in rows)
        if (_decodeDraft(row) case final project?)
          (project: project, deadline: _deadline(row)),
    ];
  }

  DateTime _deadline(QueryRow row) =>
      DateTime.fromMicrosecondsSinceEpoch(row.read<int>('undo_until'));

  void _scheduleCleanup(String id, DateTime deadline) {
    final pending = _undoTimers[id];
    if (_closing || pending?.deadline == deadline) return;
    pending?.timer.cancel();
    _undoTimers[id] = (
      deadline: deadline,
      timer: Timer(deadline.difference(_clock()), () async {
        _undoTimers.remove(id);
        if (_closing) return;
        try {
          await retryDeletions();
        } catch (_) {
          // Keep the durable queue intact for the next refresh or launch.
        }
      }),
    );
  }

  Future<void> remove(String id) => _completeDeletion(id, onlyExpired: false);

  Future<bool> isDeletionQueued(String id) async =>
      await customSelect(
        'SELECT id FROM pending_deletions WHERE id=?',
        variables: [Variable(id)],
      ).getSingleOrNull() !=
      null;

  Future<void> _completeDeletion(String id, {required bool onlyExpired}) {
    final dir = folder(id);
    return _deletions.putIfAbsent(id, () async {
      try {
        final claimed = await transaction(() async {
          if (onlyExpired) {
            final changed = await customUpdate(
              'UPDATE pending_deletions SET undo_until=0 WHERE id=? AND undo_until<=?',
              variables: [
                Variable(id),
                Variable(_clock().microsecondsSinceEpoch),
              ],
            );
            if (changed == 0) return false;
          } else {
            await customStatement(
              'INSERT INTO pending_deletions (id, undo_until) VALUES (?, 0) '
              'ON CONFLICT(id) DO UPDATE SET undo_until=0',
              [id],
            );
          }
          await _forgetPick(id);
          return true;
        });
        if (!claimed) return;
        _undoTimers.remove(id)?.timer.cancel();
        await removeDraftMedia(dir);
        await removeDraftMedia(pickerFolder(id));
        await transaction(() async {
          await customStatement('DELETE FROM drafts WHERE id=?', [id]);
          await customStatement('DELETE FROM pending_deletions WHERE id=?', [
            id,
          ]);
        });
      } finally {
        _deletions.remove(id);
      }
    });
  }

  Future<void> removeDraftMedia(Directory dir) async {
    if (await dir.exists()) await dir.delete(recursive: true);
  }

  /// Retry interrupted deletions without preventing access to other drafts.
  Future<int> retryDeletions() async {
    final rows = await customSelect(
      'SELECT id, undo_until FROM pending_deletions',
    ).get();
    var remaining = 0;
    for (final row in rows) {
      if (_closing) break;
      final id = row.read<String>('id');
      final deadline = _deadline(row);
      if (deadline.isAfter(_clock())) {
        _scheduleCleanup(id, deadline);
        continue;
      }
      try {
        await _completeDeletion(id, onlyExpired: true);
      } catch (_) {
        remaining++;
      }
    }
    return remaining;
  }

  @override
  Future<void> close() async {
    _closing = true;
    for (final pending in _undoTimers.values) {
      pending.timer.cancel();
    }
    _undoTimers.clear();
    await Future.wait([
      for (final deletion in _deletions.values)
        deletion.catchError((Object _) {}),
    ]);
    await super.close();
  }
}
