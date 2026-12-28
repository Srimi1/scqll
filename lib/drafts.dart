import 'dart:convert';
import 'dart:io';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'scene.dart';

class Drafts extends GeneratedDatabase {
  final Directory root;
  Drafts(this.root) : super(NativeDatabase(File('${root.path}/studio.sqlite')));
  @override
  int get schemaVersion => 1;
  @override
  Iterable<TableInfo> get allTables => const [];
  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await customStatement(
        'CREATE TABLE drafts (id TEXT PRIMARY KEY, modified INTEGER, document TEXT, previous TEXT)',
      );
      await customStatement('CREATE TABLE favorites (id TEXT PRIMARY KEY)');
    },
  );
  Future<void> save(Project doc) => customStatement(
    'INSERT INTO drafts (id,modified,document) VALUES (?,?,?) ON CONFLICT(id) DO UPDATE SET previous=document,document=excluded.document,modified=excluded.modified',
    [doc.id, DateTime.now().microsecondsSinceEpoch, jsonEncode(doc.toJson())],
  );
  Future<List<Project>> list() async {
    final rows = await customSelect(
      'SELECT * FROM drafts ORDER BY modified DESC',
    ).get();
    final projects = <Project>[];
    for (final r in rows) {
      for (final key in ['document', 'previous']) {
        try {
          projects.add(Project.fromJson(jsonDecode(r.read<String>(key))));
          break;
        } on Object {
          continue;
        }
      }
    }
    return projects;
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
  Future<void> remove(String id) async {
    await customStatement('DELETE FROM drafts WHERE id=?', [id]);
    final dir = folder(id);
    if (await dir.exists()) await dir.delete(recursive: true);
  }
}
