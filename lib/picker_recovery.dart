import 'dart:io';

import 'package:image_picker/image_picker.dart';

import 'drafts.dart';
import 'scene.dart';

enum MediaPickMode { fold, add, span, fill, replace, compose }

/// Records enough of the destination to reconstruct it after Android restarts
/// the activity. A template may not have a saved draft when its picker opens.
class MediaPick {
  final Project project;
  final MediaPickMode mode;
  final int page;
  final int? layer;

  const MediaPick(this.project, this.mode, {this.page = 0, this.layer});

  factory MediaPick.fromJson(Json json) => MediaPick(
    Project.fromJson(json['project'] as Json),
    MediaPickMode.values.byName(json['mode'] as String),
    page: json['page'] as int,
    layer: json['layer'] as int?,
  );

  Json toJson() => {
    'project': project.toJson(),
    'mode': mode.name,
    'page': page,
    'layer': layer,
  };

  Future<List<XFile>> select(Drafts db) async {
    final picker = ImagePicker();
    final persistent = Platform.isAndroid;
    if (persistent) await db.recordPick(project.id, toJson());
    try {
      final files = switch (mode) {
        MediaPickMode.fold => await picker.pickMultiImage(
          requestFullMetadata: false,
          limit: 30,
        ),
        MediaPickMode.compose => await picker.pickMultiImage(
          requestFullMetadata: false,
          limit: 20,
        ),
        MediaPickMode.span || MediaPickMode.replace => [
          ?await picker.pickMedia(requestFullMetadata: false),
        ],
        _ => await picker.pickMultipleMedia(requestFullMetadata: false),
      };
      if (!persistent) return files;
      if (files.isNotEmpty) return await _stageFiles(db, project.id, files);
      await db.forgetPick(project.id);
      return const [];
    } catch (_) {
      if (persistent) await db.forgetPick(project.id);
      rethrow;
    }
  }
}

class RecoveredMedia {
  final MediaPick pick;
  final List<XFile> files;
  const RecoveredMedia(this.pick, this.files);

  static Future<RecoveredMedia?> fromStore(Drafts db) async {
    final pending = await db.pendingPick();
    if (pending == null || pending.files.isEmpty) return null;
    final pick = MediaPick.fromJson(pending.destination);
    return RecoveredMedia(pick, [
      for (final file in pending.files)
        XFile(file['path'] as String, mimeType: file['mime'] as String?),
    ]);
  }

  static Future<RecoveredMedia?> retrieve(
    Drafts db, {
    Future<LostDataResponse> Function()? recover,
  }) async {
    if (!Platform.isAndroid && recover == null) return null;
    final pending = await db.pendingPick();
    await db.prunePickerFiles();
    if (pending != null && pending.files.isNotEmpty) return fromStore(db);
    final result = await (recover ?? ImagePicker().retrieveLostData)();
    if (pending == null) return null;

    final pick = MediaPick.fromJson(pending.destination);
    final files = result.files;
    if (files != null && files.isNotEmpty) {
      return RecoveredMedia(
        pick,
        await _stageFiles(db, pick.project.id, files),
      );
    }
    await db.forgetPick(pick.project.id);
    if (result.exception case final error?) throw error;
    return null;
  }
}

Future<List<XFile>> _stageFiles(Drafts db, String id, List<XFile> files) async {
  final folder = await db.pickerFolder(id).create(recursive: true);
  final batch = await folder.createTemp('selection-');
  try {
    final copies = <XFile>[];
    for (var i = 0; i < files.length; i++) {
      final file = files[i];
      final suffix =
          RegExp(r'\.[a-zA-Z0-9]{1,10}$').stringMatch(file.path) ?? '';
      final path = '${batch.path}/$i$suffix';
      await file.saveTo(path);
      copies.add(XFile(path, mimeType: file.mimeType));
    }
    await db.recordPickedFiles(id, [
      for (final file in copies) {'path': file.path, 'mime': file.mimeType},
    ]);
    return copies;
  } catch (_) {
    try {
      await batch.delete(recursive: true);
    } on FileSystemException {
      // Keep the original error. Startup cleanup can remove incomplete files.
    }
    rethrow;
  }
}
