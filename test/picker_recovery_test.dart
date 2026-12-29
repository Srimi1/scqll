import 'dart:io';

import 'package:flowframe/drafts.dart';
import 'package:flowframe/picker_recovery.dart';
import 'package:flowframe/scene.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';

void main() {
  test(
    'stages interrupted picker media and preserves the replacement target',
    () async {
      final root = Directory.systemTemp.createTempSync();
      addTearDown(() => root.deleteSync(recursive: true));
      final project = Project.blank(2, '4:5').edit(
        layers: [const Piece(kind: 'slot', x: 1110, y: 0, w: 500, h: 500)],
      );
      final intent = MediaPick(
        project,
        MediaPickMode.replace,
        page: 1,
        layer: 0,
      );
      final source = await File(
        '${root.path}/plugin-cache.mov',
      ).writeAsString('sample');

      final first = Drafts(root);
      await first.save(project);
      await first.recordPick(project.id, intent.toJson());
      await first.close();

      final second = Drafts(root);
      final recovered = await RecoveredMedia.retrieve(
        second,
        recover: () async => LostDataResponse(
          files: [XFile(source.path, mimeType: 'video/quicktime')],
        ),
      );
      expect(recovered?.pick.toJson(), intent.toJson());
      expect(recovered?.files.single.path, endsWith('.mov'));
      expect(recovered?.files.single.mimeType, 'video/quicktime');
      await source.delete();
      await second.close();

      final third = Drafts(root);
      addTearDown(third.close);
      final saved = await RecoveredMedia.retrieve(
        third,
        recover: () async =>
            throw StateError('Picker unavailable after restart'),
      );
      expect(await saved?.files.single.readAsString(), 'sample');
      final updated = project.edit(name: 'Photo filled');
      await third.finishPickedDraft(updated);
      expect((await third.list()).single.name, 'Photo filled');
      expect(await third.pendingPick(), isNull);
      expect(await third.pickerFolder(project.id).exists(), isFalse);
    },
  );

  test(
    'a recovered request cannot replace edits written after the picker opened',
    () async {
      final root = Directory.systemTemp.createTempSync();
      final db = Drafts(root);
      addTearDown(() async {
        await db.close();
        root.deleteSync(recursive: true);
      });
      final doc = Project.blank(1, '1:1');
      await db.save(doc);
      await db.recordPick(doc.id, MediaPick(doc, MediaPickMode.add).toJson());
      await db.save(doc.edit(name: 'Newer edits'));
      await expectLater(db.finishPickedDraft(doc), throwsStateError);
      expect((await db.list()).single.name, 'Newer edits');
      expect(await db.pendingPick(), isNotNull);
    },
  );
}
