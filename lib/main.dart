import 'package:file_selector/file_selector.dart' show openFile;
import 'handoff.dart';
import 'dart:io';
import 'dart:math' as math;
import 'package:image_picker/image_picker.dart';
import 'fold_editor.dart';
import 'dart:ui' as ui;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'drafts.dart';
import 'draft_manager.dart';
import 'catalog.dart';
import 'scene.dart';
import 'ui.dart';
import 'editor.dart';
import 'media.dart';
import 'fonts.dart';
import 'escape_mark.dart';
import 'home_motion.dart';
import 'online.dart';
import 'picker_recovery.dart';
import 'launch_motion.dart';
import 'motion.dart';
import 'studio_activity.dart';
import 'studio_appearance.dart';
import 'studio_layout.dart';
import 'ai_composer.dart';
import 'ai_layout.dart';
import 'chatgpt.dart';

final library = Provider<Drafts>((_) => throw StateError('Missing library'));
void main() async {
  final binding = WidgetsFlutterBinding.ensureInitialized();
  final store = Drafts(await getApplicationSupportDirectory());
  final themeFile = File('${store.root.path}/appearance');
  var dark = true;
  try {
    dark = await themeFile.readAsString() != 'light';
  } on FileSystemException {
    // A fresh library uses the default dark appearance.
  }
  await store.pruneInterruptedImports();
  LicenseRegistry.addLicense(() async* {
    for (final f in fonts) {
      yield LicenseEntryWithLineBreaks([
        f,
      ], await rootBundle.loadString('assets/fonts/$f/OFL.txt'));
    }
    yield LicenseEntryWithLineBreaks([
      appName,
    ], await rootBundle.loadString('LICENSE'));
  });
  runApp(
    ProviderScope(
      overrides: [library.overrideWithValue(store)],
      child: Studio(
        firstFrame: binding.waitUntilFirstFrameRasterized,
        initialDark: dark,
        themeFile: themeFile,
      ),
    ),
  );
}

class Studio extends StatefulWidget {
  const Studio({
    super.key,
    this.firstFrame,
    this.initialDark = true,
    this.themeFile,
  });

  final Future<void>? firstFrame;
  final bool initialDark;
  final File? themeFile;

  @override
  State<Studio> createState() => _StudioState();
}

class _StudioState extends State<Studio> with SingleTickerProviderStateMixin {
  static final _lightTheme = studioTheme(dark: false);
  static final _darkTheme = studioTheme();
  final _stage = GlobalKey();
  late bool _dark = widget.initialDark;
  bool _switching = false;
  Offset _origin = const Offset(.5, .5);
  ui.Image? _outgoing;
  Future<void> _save = Future<void>.value();
  late final _reveal =
      AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 370),
      )..addStatusListener((status) {
        if (status != AnimationStatus.completed) return;
        final image = _outgoing;
        setState(() {
          _outgoing = null;
          _switching = false;
        });
        WidgetsBinding.instance.addPostFrameCallback((_) => image?.dispose());
      });

  Future<void> _toggleTheme(Offset globalOrigin) async {
    if (_switching) return;
    final viewport = _stage.currentContext;
    final stage = viewport?.findRenderObject();
    ui.Image? previous;
    Offset origin = const Offset(.5, .5);
    if (viewport != null &&
        studioMotion(viewport) &&
        stage is RenderRepaintBoundary &&
        stage.hasSize &&
        !stage.size.isEmpty) {
      setState(() => _switching = true);
      final size = stage.size;
      final local = stage.globalToLocal(globalOrigin);
      origin = Offset(
        (local.dx / size.width).clamp(0, 1),
        (local.dy / size.height).clamp(0, 1),
      );
      try {
        final pixelRatio = math.min(
          MediaQuery.devicePixelRatioOf(viewport).clamp(1.0, 2.0),
          1600 / size.longestSide,
        );
        previous = await stage.toImage(pixelRatio: pixelRatio);
      } catch (_) {
        // Some surfaces cannot be snapshotted. Switch without a transition.
      }
    }
    if (!mounted) {
      previous?.dispose();
      return;
    }
    if (viewport != null && (!viewport.mounted || !studioMotion(viewport))) {
      previous?.dispose();
      previous = null;
    }
    setState(() {
      _dark = !_dark;
      _origin = origin;
      _outgoing = previous;
      _switching = previous != null;
    });
    if (previous != null) _reveal.forward(from: 0);
    _rememberTheme(_dark);
  }

  void _rememberTheme(bool dark) {
    final file = widget.themeFile;
    if (file == null) return;
    _save = _save.then((_) async {
      try {
        final temporary = File('${file.path}.tmp');
        await temporary.writeAsString(dark ? 'dark' : 'light', flush: true);
        await temporary.rename(file.path);
      } on FileSystemException {
        debugPrint('$appName could not save the appearance preference.');
      }
    });
  }

  @override
  void dispose() {
    _reveal.dispose();
    _outgoing?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: appName,
    debugShowCheckedModeBanner: false,
    theme: _lightTheme,
    darkTheme: _darkTheme,
    themeMode: _dark ? ThemeMode.dark : ThemeMode.light,
    themeAnimationStyle: AnimationStyle.noAnimation,
    builder: (_, child) => StudioAppearance(
      dark: _dark,
      switching: _switching,
      toggle: _toggleTheme,
      child: Stack(
        fit: StackFit.expand,
        children: [
          RepaintBoundary(
            key: _stage,
            child: StudioActivity(child: child ?? const SizedBox.shrink()),
          ),
          if (_outgoing case final oldFrame?)
            ThemeSpread(
              oldFrame: oldFrame,
              origin: _origin,
              progress: _reveal.drive(CurveTween(curve: studioSpring)),
            ),
        ],
      ),
    ),
    home: LaunchMotion(firstFrame: widget.firstFrame, child: const Home()),
  );
}

class Home extends ConsumerStatefulWidget {
  const Home({super.key});

  @override
  ConsumerState<Home> createState() => _Home();
}

enum _HomeMenu { importFold, manageDrafts, about }

class _Home extends ConsumerState<Home> {
  Drafts get db => ref.read(library);
  List<Project> drafts = [];
  Set<String> favorites = {};
  String filter = 'Explore';
  String query = '';
  final scroll = ScrollController();
  final mood = ValueNotifier(0.0);
  final _favoriteWrites = <String>{};
  final _drainingFavorites = <String, Object>{};
  ui.Image? heroPhoto;
  ui.Image? samplePhotos;
  RecoveredMedia? recovered;
  bool sampleLoading = true;
  bool _managingDrafts = false;
  bool checkingPicker = false, openingPicker = false;
  bool pickerFailed = false, libraryFailed = false;
  int pendingDeletions = 0, refreshSequence = 0, _favoriteRevision = 0;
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
      sampleLoading = false;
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
    final favoriteRevision = _favoriteRevision;
    try {
      final store = db;
      final docs = await store.list(), stars = await store.favorites();
      if (!mounted || sequence != refreshSequence) return;
      setState(() {
        drafts = docs;
        if (_favoriteRevision == favoriteRevision) favorites = stars;
        libraryFailed = false;
      });
      final deletions = await store.retryDeletions();
      if (mounted &&
          sequence == refreshSequence &&
          pendingDeletions != deletions) {
        setState(() => pendingDeletions = deletions);
      }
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
    if ((!discard && media == null) ||
        openingPicker ||
        checkingPicker ||
        _managingDrafts) {
      return;
    }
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
        } else if (media.pick.mode == MediaPickMode.compose) {
          await openComposer(media);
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

  Future<void> openComposer([RecoveredMedia? recovery]) async {
    if (recovery == null &&
        (recovered != null || checkingPicker || openingPicker)) {
      message(context, 'Finish or discard the previous photo selection first.');
      return;
    }
    final result = await Navigator.push<AiDraft>(
      context,
      MaterialPageRoute(builder: (_) => AiComposer(db, recovered: recovery)),
    );
    if (!mounted) return;
    if (result != null) {
      await open(result.project, null, null, null, result.idea);
    }
    if (mounted) await loadRecovered();
  }

  Future<void> open(
    Project doc, [
    String? mode,
    List<XFile>? files,
    RecoveredMedia? recovery,
    EditIdea? idea,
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
            : Editor(doc, db, mode: mode, recovered: recovery, aiIdea: idea),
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
            SlideStrip(count: count, aspect: 1080 / heights[ratio]!),
            const SizedBox(height: 12),
            LayoutBuilder(
              builder: (context, box) {
                final label = MediaQuery.textScalerOf(context).scale(13);
                final size = math.max(
                  (box.maxWidth - 4 * (heights.length - 1)) / heights.length,
                  label * 3.6,
                );
                return Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 4,
                  children: [
                    for (final r in heights.keys)
                      SizedBox(
                        width: size,
                        child: ChoiceChip(
                          label: Center(child: Text(r)),
                          padding: EdgeInsets.zero,
                          labelPadding: EdgeInsets.zero,
                          showCheckmark: false,
                          selected: ratio == r,
                          onSelected: (_) => update(() => ratio = r),
                        ),
                      ),
                  ],
                );
              },
            ),
            const SizedBox(height: 12),
            Text(
              '$count ${count == 1 ? "slide" : "slides"}   ·   1080 × ${heights[ratio]} px',
              style: StudioType.body,
              textAlign: TextAlign.center,
            ),
            Slider(
              value: count.toDouble(),
              min: 1,
              max: 20,
              divisions: 19,
              semanticFormatterCallback: (value) =>
                  '${value.round()} ${value.round() == 1 ? "slide" : "slides"}',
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

  void openCommunity() {
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => OnlinePage(
          onUse: (doc) {
            Navigator.pop(context);
            open(doc);
          },
        ),
      ),
    );
  }

  Future<void> openDraftManager({String? draftId}) async {
    if (checkingPicker || openingPicker || _managingDrafts) return;
    _managingDrafts = true;
    try {
      await manageDrafts(context, db, draftId: draftId);
      if (mounted) await refresh();
      if (mounted) await loadRecovered();
    } finally {
      _managingDrafts = false;
    }
  }

  Future<void> _about() async {
    final manifest = await rootBundle.loadString('pubspec.yaml');
    final version = RegExp(
      r'^version:\s*(\S+)',
      multiLine: true,
    ).firstMatch(manifest)?.group(1);
    if (!mounted) return;
    showAboutDialog(
      context: context,
      applicationName: appName,
      applicationVersion: version,
      applicationLegalese: 'AGPL-3.0-only · Offline by default',
    );
  }

  Widget _more({required bool compact}) => PopupMenuButton<_HomeMenu>(
    tooltip: 'More studio actions',
    onSelected: (action) {
      switch (action) {
        case _HomeMenu.importFold:
          importFold();
        case _HomeMenu.manageDrafts:
          openDraftManager();
        case _HomeMenu.about:
          _about();
      }
    },
    itemBuilder: (_) => [
      if (compact)
        const PopupMenuItem(
          value: _HomeMenu.importFold,
          child: Text('Import editable Magic Fold'),
        ),
      const PopupMenuItem(
        value: _HomeMenu.manageDrafts,
        child: Text('Manage drafts'),
      ),
      const PopupMenuItem(value: _HomeMenu.about, child: Text('About')),
    ],
  );

  Widget toolbar() => LayoutBuilder(
    builder: (context, constraints) {
      final font = MediaQuery.textScalerOf(context).scale(13);
      final compact = constraints.maxWidth < 520;
      final statusBelow = compact || font > 18;
      final themeBelow = constraints.maxWidth < 282;
      final showAccountLabel =
          font <= 18 &&
          (!compact || constraints.maxWidth >= 250 + font * 'Account'.length);
      final status = Text(
        'Offline by default',
        style: StudioType.label.copyWith(
          color: Theme.of(context).colorScheme.onSurfaceVariant,
          fontWeight: FontWeight.w500,
        ),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          HomeSearchBar(
            onChanged: (text) => setState(() => query = text.trim()),
            toolbar: Row(
              children: [
                const CustomPaint(
                  size: Size.square(42),
                  painter: EscapeMarkPainter(progress: 1),
                ),
                if (statusBelow) const Spacer() else Expanded(child: status),
                if (!compact)
                  IconButton(
                    tooltip: 'Import editable Magic Fold',
                    icon: const Icon(Icons.file_open_outlined),
                    onPressed: importFold,
                  ),
                if (!themeBelow) const StudioThemeButton(),
                if (showAccountLabel && compact)
                  Tooltip(
                    message: 'Community and publishing',
                    child: TextButton(
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                      onPressed: openCommunity,
                      child: const Text('Account'),
                    ),
                  )
                else if (showAccountLabel)
                  Tooltip(
                    message: 'Community and publishing',
                    child: TextButton.icon(
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                      onPressed: openCommunity,
                      icon: const Icon(Icons.person_outline, size: 19),
                      label: const Text('Account'),
                    ),
                  )
                else
                  IconButton(
                    tooltip: 'Community and publishing',
                    icon: const Icon(Icons.person_outline),
                    onPressed: openCommunity,
                  ),
                const ActivityButton(),
                _more(compact: compact),
              ],
            ),
          ),
          if (statusBelow)
            if (themeBelow)
              Row(
                children: [
                  Expanded(child: status),
                  const StudioThemeButton(),
                ],
              )
            else
              status,
        ],
      );
    },
  );

  Widget sectionHeading(String text) =>
      Semantics(header: true, child: Text(text, style: StudioType.heading));

  Widget quickActions(StudioGrid grid) {
    final compact =
        grid.compact || MediaQuery.textScalerOf(context).scale(13) > 18;
    final label = MediaQuery.textScalerOf(context).scale(13);
    final span = grid.span(3) < label * 5.8 ? 6 : 3;
    return Wrap(
      spacing: grid.gutter,
      runSpacing: 8,
      children: [
        for (final (name, icon) in const [
          if (aiModeEnabled) ('AI Mode', Icons.auto_awesome),
          ('New carousel', Icons.add),
          ('Panorama', Icons.panorama_outlined),
          ('Grid', Icons.grid_view),
          ('Try Magic Fold', Icons.play_circle_outline),
        ])
          SizedBox(
            width: grid.span(span),
            child: TextButton(
              style: TextButton.styleFrom(
                backgroundColor: Theme.of(context).colorScheme.surface,
                padding: const EdgeInsets.symmetric(
                  vertical: 12,
                  horizontal: 4,
                ),
              ),
              onPressed: name == 'AI Mode'
                  ? openComposer
                  : name == 'Try Magic Fold'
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
              child: compact
                  ? Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(icon, size: 22),
                        const SizedBox(height: 8),
                        SizedBox(
                          height:
                              (label * 1.3).ceilToDouble() *
                              (grid.span(span) > label * 9 ? 1 : 2),
                          child: Text(
                            name,
                            textAlign: TextAlign.center,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    )
                  : Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(icon, size: 20),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(name, textAlign: TextAlign.center),
                        ),
                      ],
                    ),
            ),
          ),
      ],
    );
  }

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

  Widget recentProjects(StudioGrid grid, List<Project> projects) {
    final nameHeight = MediaQuery.textScalerOf(context).scale(13) * 1.4;
    final cardWidth = grid.span(grid.wide ? 2 : (grid.compact ? 4 : 3));
    return SizedBox(
      height: cardWidth + nameHeight + 16,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: projects.length,
        separatorBuilder: (_, _) => SizedBox(width: grid.gutter),
        itemBuilder: (_, i) {
          final draft = projects[i];
          final cover = draftThumbnail(draft);
          return SizedBox(
            width: cardWidth,
            child: StudioCardReveal(
              controller: scroll,
              column: i % grid.templateColumns,
              child: StudioCard(
                onTap: () async {
                  if (checkingPicker || _managingDrafts) return;
                  if (await db.isDeletionQueued(draft.id) ||
                      !mounted ||
                      _managingDrafts) {
                    return;
                  }
                  if (recovered?.pick.project.id == draft.id) {
                    resumeRecovered();
                  } else {
                    open(draft);
                  }
                },
                onLongPress: () => openDraftManager(draftId: draft.id),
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
                                frameBuilder:
                                    (context, child, frame, synchronous) =>
                                        synchronous
                                        ? child
                                        : TemplateArtwork(
                                            project: draft,
                                            loading: frame == null,
                                            child: child,
                                          ),
                                errorBuilder: (_, _, _) => SlideThumb(draft),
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
            ),
          );
        },
      ),
    );
  }

  Future<void> toggleFavorite(String id) async {
    if (!_favoriteWrites.add(id)) return;
    final revision = _favoriteRevision;
    try {
      final stored = await db.favorites();
      final favorite = !stored.contains(id);
      await db.favorite(id, favorite);
      if (!mounted) return;
      final duration = motionDuration(context, 290);
      final draining =
          !favorite && filter == 'Saved' && duration != Duration.zero
          ? Object()
          : null;
      setState(() {
        if (_favoriteRevision == revision) favorites = stored;
        _favoriteRevision++;
        if (favorite) {
          favorites.add(id);
        } else {
          favorites.remove(id);
        }
        if (draining != null) {
          _drainingFavorites[id] = draining;
        } else {
          _drainingFavorites.remove(id);
        }
      });
      if (draining != null) {
        Future<void>.delayed(duration, () {
          if (mounted && identical(_drainingFavorites[id], draining)) {
            setState(() => _drainingFavorites.remove(id));
          }
        });
      }
    } catch (_) {
      if (mounted) message(context, 'Could not update favorites. Try again.');
    } finally {
      _favoriteWrites.remove(id);
    }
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
          Expanded(
            child: TemplateArtwork(
              project: composition,
              loading: sampleLoading,
              child: SlideThumb(composition, samples: samplePhotos),
            ),
          ),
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
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                          fontWeight: FontWeight.w500,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                FavoriteHeart(
                  key: ValueKey('template-favorite-$i'),
                  favorite: favorite,
                  onPressed: () => toggleFavorite('$i'),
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
    final terms = query.toLowerCase().split(RegExp(r'\s+'));
    bool matches(String value) => terms.every(value.toLowerCase().contains);
    final projects = drafts.where((draft) => matches(draft.name)).toList();
    final ids = [for (int k = 0; k < 100; k++) k % 10 * 10 + k ~/ 10]
        .where(
          (i) =>
              (filter == 'Explore' ||
                  filter == categories[i ~/ 10] ||
                  (filter == 'Saved' &&
                      (favorites.contains('$i') ||
                          _drainingFavorites.containsKey('$i')))) &&
              matches('${categories[i ~/ 10]} · ${editions[i % 10]}'),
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
                  Theme.of(context).scaffoldBackgroundColor,
                  Theme.of(context).colorScheme.surfaceContainerHigh,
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
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  slivers: [
                    SliverPadding(
                      padding: padding,
                      sliver: SliverToBoxAdapter(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            toolbar(),
                            if (query.isEmpty) ...[
                              const SizedBox(height: 16),
                              StudioHero(
                                grid: grid,
                                scrollProgress: mood,
                                photograph: heroPhoto,
                                onCreate: openingPicker || checkingPicker
                                    ? null
                                    : pickPhotos,
                              ),
                              const SizedBox(height: 16),
                              quickActions(grid),
                            ],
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
                            if (projects.isNotEmpty) ...[
                              const SizedBox(height: 24),
                              Wrap(
                                crossAxisAlignment: WrapCrossAlignment.center,
                                spacing: 10,
                                children: [
                                  sectionHeading('Recent projects'),
                                  TextButton(
                                    onPressed: () => openDraftManager(),
                                    child: const Text('Manage drafts'),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 12),
                              recentProjects(grid, projects),
                            ],
                            const SizedBox(height: 24),
                            sectionHeading('Templates'),
                            const SizedBox(height: 8),
                            HomeCategoryStrip(
                              labels: const ['Explore', 'Saved', ...categories],
                              selected: filter,
                              onSelect: (category) =>
                                  setState(() => filter = category),
                            ),
                            if (ids.isEmpty)
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 24,
                                ),
                                child: Text(
                                  query.isNotEmpty
                                      ? 'No templates match your search in $filter.'
                                      : 'Tap a heart to save your favorite designs.',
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
                          mainAxisSpacing: grid.gutter + 4,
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
