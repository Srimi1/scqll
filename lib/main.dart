import 'package:file_selector/file_selector.dart' show openFile;
import 'handoff.dart';
import 'dart:io';
import 'package:image_picker/image_picker.dart';
import 'fold_editor.dart';
import 'dart:ui' as ui;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'drafts.dart';
import 'catalog.dart';
import 'scene.dart';
import 'ui.dart';
import 'editor.dart';
import 'media.dart';
import 'fonts.dart';
import 'online.dart';
import 'picker_recovery.dart';
import 'studio_layout.dart';

final library = Provider<Drafts>((_) => throw StateError('Missing library'));
void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final store = Drafts(await getApplicationSupportDirectory());
  await store.pruneInterruptedImports();
  LicenseRegistry.addLicense(() async* {
    for (final f in fonts) {
      yield LicenseEntryWithLineBreaks([
        f,
      ], await rootBundle.loadString('assets/fonts/$f/OFL.txt'));
    }
    yield LicenseEntryWithLineBreaks([
      'Rollfold',
    ], await rootBundle.loadString('LICENSE'));
  });
  runApp(
    ProviderScope(
      overrides: [library.overrideWithValue(store)],
      child: const Studio(),
    ),
  );
}

class Studio extends StatelessWidget {
  const Studio({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Rollfold',
    debugShowCheckedModeBanner: false,
    theme: studioTheme(),
    home: const Home(),
  );
}

class Home extends ConsumerStatefulWidget {
  const Home({super.key});
  @override
  ConsumerState<Home> createState() => _Home();
}

class _Home extends ConsumerState<Home> {
  Drafts get db => ref.read(library);
  List<Project> drafts = [];
  Set<String> favorites = {};
  String filter = 'Explore';
  final scroll = ScrollController();
  final mood = ValueNotifier(0.0);
  ui.Image? heroPhoto;
  ui.Image? samplePhotos;
  RecoveredMedia? recovered;
  bool checkingPicker = false, openingPicker = false;
  bool pickerFailed = false, libraryFailed = false;
  int pendingDeletions = 0, refreshSequence = 0;
  @override
  void initState() {
    super.initState();
    scroll.addListener(updateMood);
    refresh();
    loadPhotography();
    loadRecovered(retrieve: true);
    Handoff.cleanupSharedCopies();
  }

  void updateMood() {
    if (scroll.hasClients) mood.value = (scroll.offset / 340).clamp(0, 1);
  }

  @override
  void dispose() {
    heroPhoto?.dispose();
    samplePhotos?.dispose();
    scroll.dispose();
    mood.dispose();
    super.dispose();
  }

  Future<void> loadPhotography() async {
    final images = await Future.wait([
      decodePhoto('assets/studio/alpine-panorama.jpg'),
      decodePhoto('assets/studio/editorial-atlas.jpg'),
    ]);
    if (!mounted) {
      for (final image in images) {
        image?.dispose();
      }
      return;
    }
    setState(() {
      heroPhoto = images[0];
      samplePhotos = images[1];
    });
  }

  Future<ui.Image?> decodePhoto(String path) async {
    try {
      final data = await rootBundle.load(path);
      final codec = await ui.instantiateImageCodec(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      );
      try {
        return (await codec.getNextFrame()).image;
      } finally {
        codec.dispose();
      }
    } catch (_) {
      return null;
    }
  }

  Future<void> refresh() async {
    final sequence = ++refreshSequence;
    try {
      final store = db;
      final deletions = await store.retryDeletions();
      final docs = await store.list(), stars = await store.favorites();
      if (!mounted || sequence != refreshSequence) return;
      setState(() {
        drafts = docs;
        favorites = stars;
        pendingDeletions = deletions;
        libraryFailed = false;
      });
    } catch (_) {
      if (mounted && sequence == refreshSequence) {
        setState(() => libraryFailed = true);
      }
    }
  }

  Future<void> loadRecovered({bool retrieve = false}) async {
    if (!Platform.isAndroid || checkingPicker) return;
    setState(() => checkingPicker = true);
    try {
      final media = retrieve
          ? await RecoveredMedia.retrieve(db)
          : await RecoveredMedia.fromStore(db);
      if (mounted) {
        setState(() {
          recovered = media;
          pickerFailed = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => pickerFailed = true);
    } finally {
      if (mounted) setState(() => checkingPicker = false);
    }
  }

  Future<void> importFold() async {
    try {
      final file = await openFile();
      if (file == null || !mounted) return;
      final doc = await Handoff.read(File(file.path), db);
      if (mounted) await open(doc);
    } catch (_) {
      if (mounted) {
        message(
          context,
          'Could not import. Choose a valid .rollfold file up to 512 MB.',
        );
      }
    }
  }

  Future<void> pickPhotos() async {
    if (openingPicker || checkingPicker) return;
    if (recovered != null) {
      message(
        context,
        'Finish or discard your previous photo selection first.',
      );
      return;
    }
    setState(() => openingPicker = true);
    try {
      final pick = MediaPick(
        Project.blank(1, '4:5').edit(name: 'Photo story'),
        MediaPickMode.fold,
      );
      final files = await pick.select(db);
      if (!mounted || files.isEmpty) return;
      await openPickedFold(pick, files);
    } catch (e) {
      if (mounted) {
        message(
          context,
          e is StateError
              ? e.message
              : 'Could not open photos. Check photo permissions and retry.',
        );
      }
    } finally {
      if (mounted) setState(() => openingPicker = false);
    }
  }

  Future<void> openPickedFold(MediaPick pick, List<XFile> files) async {
    if (files.length < 2 || files.length > 30) {
      if (Platform.isAndroid) await db.forgetPick(pick.project.id);
      if (mounted) {
        setState(() => recovered = null);
        message(context, 'Select 2–30 photos for Magic Fold.');
      }
      return;
    }
    await open(
      pick.project.edit(slides: (files.length / 2).ceil()),
      'Photos',
      files,
    );
  }

  Future<void> resumeRecovered({bool discard = false}) async {
    final media = recovered;
    if ((!discard && media == null) || openingPicker || checkingPicker) return;
    setState(() => openingPicker = true);
    try {
      if (discard) {
        await db.discardPicker();
        if (mounted) {
          setState(() {
            recovered = null;
            pickerFailed = false;
          });
        }
      } else if (media != null) {
        await db.checkPickDestination(media.pick.project.id);
        if (!mounted) return;
        if (media.pick.mode == MediaPickMode.fold) {
          await openPickedFold(media.pick, media.files);
        } else {
          await open(media.pick.project, null, null, media);
        }
      }
    } catch (e) {
      if (mounted) {
        message(
          context,
          e is StateError
              ? e.message
              : 'Could not finish recovering the selection.',
        );
      }
    } finally {
      if (mounted) setState(() => openingPicker = false);
    }
  }

  Future<void> open(
    Project doc, [
    String? mode,
    List<XFile>? files,
    RecoveredMedia? recovery,
  ]) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => doc.fold != null || files != null || mode == 'Sample'
            ? FoldEditor(
                doc,
                db,
                files: files,
                sample: mode == 'Sample' ? samplePhotos : null,
              )
            : Editor(doc, db, mode: mode, recovered: recovery),
      ),
    );
    if (mounted) {
      await refresh();
      if (mounted) await loadRecovered();
    }
  }

  Future<void> create([String? mode]) async {
    int count = mode == 'Grid'
        ? 1
        : mode == 'Panorama'
        ? 3
        : 5;
    String ratio = '4:5';
    final doc = await sheet<Project>(context, mode ?? 'New carousel', [
      StatefulBuilder(
        builder: (ctx, update) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 8,
              children: [
                for (final r in heights.keys)
                  ChoiceChip(
                    label: Text(r),
                    selected: ratio == r,
                    onSelected: (_) => update(() => ratio = r),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              '$count ${count == 1 ? "slide" : "slides"}   ·   1080 × ${heights[ratio]} px',
            ),
            Slider(
              value: count.toDouble(),
              min: 1,
              max: 20,
              divisions: 19,
              onChanged: (v) => update(() => count = v.round()),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, Project.blank(count, ratio)),
              child: const Text('Start creating'),
            ),
          ],
        ),
      ),
    ]);
    if (doc != null && mounted) await open(doc, mode);
  }

  Widget toolbar() => Row(
    children: [
      Image.asset('assets/studio/rollfold.png', width: 42, height: 42),
      const Expanded(
        child: Text(
          'Offline by default',
          style: StudioType.label,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      IconButton(
        tooltip: 'Import editable Magic Fold',
        icon: const Icon(Icons.file_open_outlined),
        onPressed: importFold,
      ),
      IconButton(
        tooltip: 'Community and publishing',
        icon: const Icon(Icons.public),
        onPressed: () => Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => OnlinePage(
              onUse: (doc) {
                Navigator.pop(context);
                open(doc);
              },
            ),
          ),
        ),
      ),
      IconButton(
        tooltip: 'About',
        icon: const Icon(Icons.info_outline),
        onPressed: () => showAboutDialog(
          context: context,
          applicationName: 'Rollfold',
          applicationVersion: '0.1.1',
          applicationLegalese: 'AGPL-3.0-only · Offline by default',
        ),
      ),
    ],
  );

  Widget sectionHeading(String text) =>
      Semantics(header: true, child: Text(text, style: StudioType.heading));

  Widget quickActions(StudioGrid grid) => Wrap(
    spacing: grid.gutter,
    runSpacing: 8,
    children: [
      for (final name in ['New carousel', 'Panorama', 'Grid', 'Try Magic Fold'])
        SizedBox(
          width: grid.span(
            grid.compact
                ? 6
                : grid.wide
                ? 2
                : 3,
          ),
          child: OutlinedButton.icon(
            onPressed: name == 'Try Magic Fold'
                ? (samplePhotos == null
                      ? null
                      : () => open(
                          Project.blank(
                            5,
                            '4:5',
                          ).edit(name: 'Weekend · Sample'),
                          'Sample',
                        ))
                : () => create(name == 'New carousel' ? null : name),
            icon: Icon(
              name == 'Try Magic Fold'
                  ? Icons.play_circle_outline
                  : name == 'New carousel'
                  ? Icons.add
                  : name == 'Grid'
                  ? Icons.grid_view
                  : Icons.panorama_outlined,
              size: 19,
            ),
            label: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
        ),
    ],
  );

  File? draftThumbnail(Project draft) {
    final dir = db.folder(draft.id);
    final cover = File('${dir.path}/cover.png');
    if (cover.existsSync()) return cover;
    final media = MediaPool(dir);
    final firstSlide = Rect.fromLTWH(0, 0, 1080, draft.height);
    for (final layer in draft.layers.reversed) {
      if (!['image', 'video'].contains(layer.kind) ||
          !layer.bounds.overlaps(firstSlide)) {
        continue;
      }
      try {
        final original = media.still(layer);
        if (original.existsSync()) return original;
      } on FormatException {
        continue;
      }
    }
    return null;
  }

  Widget recentProjects(StudioGrid grid) {
    final nameHeight = MediaQuery.textScalerOf(context).scale(13) * 1.4;
    final cardWidth = grid.span(grid.wide ? 2 : (grid.compact ? 4 : 3));
    return SizedBox(
      height: cardWidth + nameHeight + 16,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: drafts.length,
        separatorBuilder: (_, _) => SizedBox(width: grid.gutter),
        itemBuilder: (_, i) {
          final draft = drafts[i];
          final cover = draftThumbnail(draft);
          return SizedBox(
            width: cardWidth,
            child: StudioCard(
              onTap: () {
                if (checkingPicker) return;
                if (recovered?.pick.project.id == draft.id) {
                  resumeRecovered();
                } else {
                  open(draft);
                }
              },
              onLongPress: () async {
                if (await confirm(
                  context,
                  'Delete ${draft.name}?',
                  'This removes the draft and its imported media.',
                )) {
                  if (!mounted) return;
                  try {
                    await db.remove(draft.id);
                  } catch (_) {
                    if (mounted) {
                      message(context, 'Could not finish deleting this draft.');
                    }
                  }
                  if (mounted) await refresh();
                  if (mounted) await loadRecovered();
                }
              },
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: SizedBox.expand(
                      child: cover != null
                          ? Image.file(
                              cover,
                              key: ValueKey(cover.lastModifiedSync()),
                              cacheWidth: cover.path.endsWith('/cover.png')
                                  ? null
                                  : (cardWidth *
                                            MediaQuery.devicePixelRatioOf(
                                              context,
                                            ))
                                        .ceil(),
                              fit: BoxFit.cover,
                            )
                          : SlideThumb(draft),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(8),
                    child: Text(
                      draft.name,
                      style: StudioType.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget templateCard(int i) {
    final project = preset(i);
    final composition = poster(project, i);
    final favorite = favorites.contains('$i');
    final photos = project.layers.where((layer) => layer.kind == 'slot').length;
    return StudioCard(
      onTap: () => open(preset(i), 'Template'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: SlideThumb(composition, samples: samplePhotos)),
          Padding(
            padding: const EdgeInsets.only(left: 10, top: 5, bottom: 5),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        project.name,
                        style: StudioType.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        '$photos photos · ${project.slides} slides',
                        style: StudioType.label.copyWith(
                          color: muted,
                          fontWeight: FontWeight.w500,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Favorite',
                  isSelected: favorite,
                  icon: const Icon(Icons.favorite_border, size: 19),
                  selectedIcon: const Icon(Icons.favorite, size: 19),
                  onPressed: () async {
                    await db.favorite('$i', !favorite);
                    await refresh();
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ids = [for (int k = 0; k < 100; k++) k % 10 * 10 + k ~/ 10]
        .where(
          (i) =>
              filter == 'Explore' ||
              filter == categories[i ~/ 10] ||
              (filter == 'Saved' && favorites.contains('$i')),
        )
        .toList();
    return Scaffold(
      body: Stack(
        children: [
          Positioned.fill(
            child: ValueListenableBuilder<double>(
              valueListenable: mood,
              builder: (context, progress, _) => ColoredBox(
                color: Color.lerp(
                  studioBackground,
                  const Color(0xff1b1b1b),
                  studioMotion(context) ? progress : 0,
                )!,
              ),
            ),
          ),
          SafeArea(
            bottom: false,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final grid = StudioGrid(constraints.maxWidth);
                if (constraints.maxHeight == 0 || grid.span(1) <= 0) {
                  return const SizedBox.shrink();
                }
                final padding = EdgeInsets.symmetric(horizontal: grid.inset);
                final columns = grid.templateColumns;
                final cardWidth = grid.span(12 ~/ columns);
                final captions =
                    (MediaQuery.textScalerOf(context).scale(13) * 2.6 + 10)
                        .clamp(58.0, double.infinity);
                return CustomScrollView(
                  controller: scroll,
                  slivers: [
                    SliverPadding(
                      padding: padding,
                      sliver: SliverToBoxAdapter(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            toolbar(),
                            const SizedBox(height: 15),
                            StudioHero(
                              grid: grid,
                              scrollProgress: mood,
                              photograph: heroPhoto,
                              onCreate: pickPhotos,
                            ),
                            const SizedBox(height: 16),
                            quickActions(grid),
                            if (libraryFailed || pendingDeletions > 0)
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                title: Text(
                                  libraryFailed
                                      ? 'Could not load your drafts.'
                                      : 'Some draft files still need to be deleted.',
                                ),
                                trailing: TextButton(
                                  onPressed: refresh,
                                  child: const Text('Retry'),
                                ),
                              ),
                            if (pickerFailed) ...[
                              const SizedBox(height: 16),
                              const Text(
                                'Could not recover your media selection.',
                              ),
                              Wrap(
                                spacing: 8,
                                children: [
                                  TextButton(
                                    onPressed: checkingPicker || openingPicker
                                        ? null
                                        : () => loadRecovered(retrieve: true),
                                    child: const Text('Retry recovery'),
                                  ),
                                  TextButton(
                                    onPressed: checkingPicker || openingPicker
                                        ? null
                                        : () => resumeRecovered(discard: true),
                                    child: const Text('Discard selection'),
                                  ),
                                ],
                              ),
                            ],
                            if (recovered != null) ...[
                              const SizedBox(height: 16),
                              const Text(
                                'An interrupted media selection is ready.',
                              ),
                              Wrap(
                                spacing: 8,
                                children: [
                                  FilledButton(
                                    onPressed: openingPicker
                                        ? null
                                        : () => resumeRecovered(),
                                    child: const Text('Finish import'),
                                  ),
                                  TextButton(
                                    onPressed: openingPicker
                                        ? null
                                        : () => resumeRecovered(discard: true),
                                    child: const Text('Discard selection'),
                                  ),
                                ],
                              ),
                            ],
                            if (drafts.isNotEmpty) ...[
                              const SizedBox(height: 30),
                              sectionHeading('Recent projects'),
                              const SizedBox(height: 12),
                              recentProjects(grid),
                            ],
                            const SizedBox(height: 30),
                            sectionHeading('Templates'),
                            const SizedBox(height: 8),
                            SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: Row(
                                children: [
                                  for (final cat in [
                                    'Explore',
                                    'Saved',
                                    ...categories,
                                  ])
                                    Padding(
                                      padding: const EdgeInsets.only(right: 8),
                                      child: ChoiceChip(
                                        selected: filter == cat,
                                        showCheckmark: false,
                                        onSelected: (_) =>
                                            setState(() => filter = cat),
                                        labelStyle: StudioType.label.copyWith(
                                          color: filter == cat
                                              ? accent
                                              : studioText,
                                        ),
                                        color: WidgetStateProperty.resolveWith(
                                          (states) =>
                                              filter == cat ||
                                                  states.contains(
                                                    WidgetState.hovered,
                                                  )
                                              ? studioRaised
                                              : surface,
                                        ),
                                        side: WidgetStateBorderSide.resolveWith(
                                          (states) {
                                            if (states.contains(
                                              WidgetState.focused,
                                            )) {
                                              return const BorderSide(
                                                color: accent,
                                                width: 2,
                                              );
                                            }
                                            return filter == cat
                                                ? const BorderSide(
                                                    color: accent,
                                                  )
                                                : BorderSide.none;
                                          },
                                        ),
                                        label: Text(cat),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            if (ids.isEmpty)
                              const Padding(
                                padding: EdgeInsets.symmetric(vertical: 24),
                                child: Text(
                                  'Tap a heart to save your favorite designs.',
                                ),
                              ),
                            const SizedBox(height: 12),
                          ],
                        ),
                      ),
                    ),
                    SliverPadding(
                      padding: padding.copyWith(
                        bottom: MediaQuery.paddingOf(context).bottom + 24,
                      ),
                      sliver: SliverGrid.builder(
                        key: const ValueKey('studio-template-grid'),
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: columns,
                          crossAxisSpacing: grid.gutter,
                          mainAxisSpacing: grid.gutter + 6,
                          mainAxisExtent: cardWidth * 1.25 + captions,
                        ),
                        itemCount: ids.length,
                        itemBuilder: (_, index) {
                          final i = ids[index];
                          return StudioCardReveal(
                            key: ValueKey('studio-template-$i'),
                            controller: scroll,
                            column: index % columns,
                            child: templateCard(i),
                          );
                        },
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
