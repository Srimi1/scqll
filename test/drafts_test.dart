import 'package:flowframe/fold.dart';
import 'package:flowframe/drafts.dart';
import 'package:flowframe/scene.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'dart:io';

class _UnavailableMedia extends Drafts {
  _UnavailableMedia(super.root);

  @override
  Future<void> removeDraftMedia(Directory dir) async =>
      throw const FileSystemException('Media volume unavailable');
}

void main() {
  test(
    'undo after restart retains the draft, media and pending photo selection',
    () async {
      final root = Directory.systemTemp.createTempSync();
      addTearDown(() => root.deleteSync(recursive: true));
      var now = DateTime(2026, 12, 29, 13);
      final first = Drafts(root, clock: () => now);
      final project = Project.blank(1, '1:1').edit(name: 'Hills');
      await first.save(project);
      await first.recordPick(project.id, {'mode': 'replace'});
      final folder = await first.folder(project.id).create();
      final photo = await File(
        '${folder.path}/original.photo',
      ).writeAsString('original');

      expect(
        await first.queueDeletion(project.id),
        now.add(const Duration(seconds: 10)),
      );
      expect(await first.list(), isEmpty);
      expect(await first.retryDeletions(), 0);
      expect(await photo.exists(), isTrue);
      await expectLater(
        first.checkPickDestination(project.id),
        throwsStateError,
      );
      await first.close();

      final reopened = Drafts(root, clock: () => now);
      addTearDown(reopened.close);
      expect(
        (await reopened.undoableDeletions()).single.project.id,
        project.id,
      );
      expect(await reopened.undoDeletion(project.id), isTrue);
      expect((await reopened.list()).single.name, 'Hills');
      expect(await photo.readAsString(), 'original');
      expect(await reopened.pendingPick(), isNotNull);
      await reopened.checkPickDestination(project.id);

      await reopened.queueDeletion(project.id);
      now = now.add(const Duration(seconds: 11));
      expect(await reopened.undoDeletion(project.id), isFalse);
      expect(await reopened.retryDeletions(), 0);
      expect(await photo.exists(), isFalse);
      expect(await reopened.pendingPick(), isNull);
      expect(await reopened.contains(project.id), isFalse);
    },
  );

  test('v2 interrupted deletions still retry after upgrading', () async {
    final root = Directory.systemTemp.createTempSync();
    addTearDown(() => root.deleteSync(recursive: true));
    final dbFile = sqlite3.open('${root.path}/studio.sqlite');
    dbFile.execute('''
      CREATE TABLE drafts (id TEXT PRIMARY KEY, modified INTEGER, document TEXT, previous TEXT);
      CREATE TABLE favorites (id TEXT PRIMARY KEY);
      CREATE TABLE pending_deletions (id TEXT PRIMARY KEY);
      CREATE TABLE pending_pick (
        singleton INTEGER PRIMARY KEY, draft_id TEXT, destination TEXT,
        original_document TEXT, files TEXT
      );
      INSERT INTO pending_deletions VALUES ('123');
      PRAGMA user_version=2;
    ''');
    dbFile.close();
    final media = await Directory('${root.path}/123').create();
    final upgraded = Drafts(root);
    addTearDown(upgraded.close);
    expect(await upgraded.undoableDeletions(), isEmpty);
    expect(await upgraded.retryDeletions(), 0);
    expect(await media.exists(), isFalse);
  });

  test(
    'deletion remains queued across restart until media is removed',
    () async {
      final root = Directory.systemTemp.createTempSync();
      addTearDown(() => root.deleteSync(recursive: true));
      final first = _UnavailableMedia(root);
      final doc = Project.blank(1, '1:1');
      await first.save(doc);
      final folder = await first.folder(doc.id).create();
      final original = await File(
        '${folder.path}/original.photo',
      ).writeAsString('data');
      await expectLater(
        first.remove(doc.id),
        throwsA(isA<FileSystemException>()),
      );
      expect(await first.retryDeletions(), 1);
      expect(await original.exists(), isTrue);
      expect(await first.list(), isEmpty);
      await first.close();

      final reopened = Drafts(root);
      addTearDown(reopened.close);
      expect(await reopened.retryDeletions(), 0);
      expect(await original.exists(), isFalse);
      expect(await reopened.list(), isEmpty);
      expect(await reopened.contains(doc.id), isFalse);
    },
  );

  test('freeform copy owns its media and survives deleting source', () async {
    final root = Directory.systemTemp.createTempSync();
    final db = Drafts(root);
    addTearDown(() async {
      await db.close();
      root.deleteSync(recursive: true);
    });
    final doc = compose(
      Project.blank(2, '4:5'),
      FoldSettings(order: ['a', 'b']),
      {'a': 1, 'b': 2},
    );
    final folder = await db.folder(doc.id).create();
    for (final path in doc.fold!.order) {
      await File('${folder.path}/$path').writeAsString(path);
    }
    await db.save(doc);
    final copy = await db.copyPhotos(doc, freeform: true);
    expect(copy.fold, isNull);
    await db.remove(doc.id);
    expect((await db.list()).single.id, copy.id);
    for (final p in copy.layers) {
      expect(
        await File('${db.folder(copy.id).path}/${p.path}').readAsString(),
        p.path,
      );
    }
  });
  test(
    'draft and favorite survive closing and reopening the database',
    () async {
      final root = Directory.systemTemp.createTempSync();
      final first = Drafts(root);
      final page = Project.blank(5, '4:5').edit(
        name: 'Goa',
        layers: [
          const Piece(
            kind: 'text',
            text: 'Beach',
            x: 999,
            y: 120,
            w: 960,
            h: 110,
          ),
        ],
      );
      await first.save(page);
      await first.favorite('travel-1', true);
      await first.close();
      final reopened = Drafts(root);
      expect((await reopened.list()).single.toJson(), page.toJson());
      expect(await reopened.favorites(), contains('travel-1'));
      await reopened.close();
      root.deleteSync(recursive: true);
    },
  );
}
