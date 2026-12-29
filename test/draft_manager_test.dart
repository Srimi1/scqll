import 'dart:async';
import 'dart:io';

import 'package:flowframe/draft_manager.dart';
import 'package:flowframe/drafts.dart';
import 'package:flowframe/scene.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _DraftList extends Drafts {
  _DraftList(super.root, this.projects, {this.whenLoaded});

  final List<Project> projects;
  final Future<void>? whenLoaded;
  final pending = <String, DateTime>{};

  @override
  Future<List<Project>> list() async {
    if (whenLoaded case final loaded?) await loaded;
    return [
      for (final project in projects)
        if (!pending.containsKey(project.id)) project,
    ];
  }

  @override
  Future<List<({Project project, DateTime deadline})>>
  undoableDeletions() async => [
    for (final project in projects)
      if (pending[project.id] case final expiry?)
        (project: project, deadline: expiry),
  ];

  @override
  Future<DateTime?> queueDeletion(
    String id, {
    Duration undoWindow = const Duration(seconds: 10),
  }) async {
    return pending[id] = DateTime.now().add(undoWindow);
  }

  @override
  Future<bool> undoDeletion(String id) async => pending.remove(id) != null;
}

void main() {
  for (final reduced in [false, true]) {
    testWidgets(
      'draft skeletons reserve the real row slots, reduced motion $reduced',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(320, 568);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        final root = Directory.systemTemp.createTempSync();
        final ready = Completer<void>();
        final projects = [
          Project.blank(1, '1:1').edit(name: 'A long draft title that wraps'),
          Project.blank(2, '4:5').edit(name: 'Next draft'),
        ];
        final drafts = _DraftList(root, projects, whenLoaded: ready.future);
        addTearDown(() async {
          await drafts.close();
          root.deleteSync(recursive: true);
        });
        await tester.pumpWidget(
          MaterialApp(
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                disableAnimations: reduced,
                textScaler: const TextScaler.linear(1.4),
              ),
              child: child!,
            ),
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => manageDrafts(context, drafts),
                  child: const Text('Open draft manager'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open draft manager'));
        await tester.pumpAndSettle();
        final placeholders = [
          for (var i = 0; i < projects.length; i++)
            find.byKey(ValueKey('draft-loading-row-$i')),
        ];
        final slots = placeholders.map(tester.getRect).toList();
        final transition = tester.widget<AnimatedSwitcher>(
          find
              .ancestor(
                of: placeholders.first,
                matching: find.byType(AnimatedSwitcher),
              )
              .first,
        );
        expect(
          transition.duration,
          reduced ? Duration.zero : const Duration(milliseconds: 270),
        );

        ready.complete();
        await tester.pumpAndSettle();
        for (var i = 0; i < projects.length; i++) {
          expect(placeholders[i], findsNothing);
          expect(
            tester.getRect(find.byKey(ValueKey('draft-row-${projects[i].id}'))),
            slots[i],
          );
        }
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'draft deletion closes the gap and can be undone, reduced motion $reduced',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(320, 568);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        final root = Directory.systemTemp.createTempSync();
        final drafts = _DraftList(root, [
          Project.blank(1, '1:1').edit(name: 'First draft'),
          Project.blank(2, '4:5').edit(name: 'Next draft'),
        ]);
        addTearDown(() async {
          await drafts.close();
          root.deleteSync(recursive: true);
        });
        await tester.pumpWidget(
          MaterialApp(
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: reduced),
              child: child!,
            ),
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => manageDrafts(
                    context,
                    drafts,
                    draftId: drafts.projects.first.id,
                  ),
                  child: const Text('Manage drafts'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Manage drafts'));
        await tester.pumpAndSettle();
        expect(find.text('Delete First draft?'), findsOneWidget);
        final initialPosition = tester.getTopLeft(find.text('Next draft')).dy;
        await tester.tap(find.text('Continue'));
        await tester.pumpAndSettle();

        expect(find.text('First draft'), findsNothing);
        expect(find.text('First draft removed'), findsOneWidget);
        // The footer adds a little room below, but the remaining list row
        // keeps the first slot instead of leaving a second empty slot.
        expect(
          tester.getTopLeft(find.text('Next draft')).dy,
          lessThan(initialPosition),
        );
        await tester.tap(find.text('Undo'));
        await tester.pumpAndSettle();
        expect(find.text('First draft'), findsOneWidget);
        expect(find.text('First draft removed'), findsNothing);
        expect(tester.takeException(), isNull);
        await tester.tap(find.byTooltip('Close draft manager'));
        await tester.pumpAndSettle();
      },
    );
  }
}
