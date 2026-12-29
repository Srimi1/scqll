import 'dart:async';
import 'dart:io';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:gal/gal.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';
import 'package:video_player/video_player.dart';
import 'editor_motion.dart';
import 'motion.dart';
import 'studio_layout.dart';
import 'scene.dart';
import 'media.dart';
import 'export.dart';
import 'online.dart';
import 'ui.dart';

class Preview extends StatefulWidget {
  final Project doc;
  final MediaPool pool;
  final bool export;
  final String? applyLabel;
  const Preview(
    this.doc,
    this.pool, {
    super.key,
    this.export = false,
    this.applyLabel,
  });
  @override
  State<Preview> createState() => _Preview();
}

class _Preview extends State<Preview> {
  int width = 1080, done = 0, index = 0;
  String format = 'jpg';
  bool busy = false, scroll = false, reel = false, dissolve = false;
  bool rendering = true;
  int seconds = 2;
  List<File> files = [];
  final pager = PageController(keepPage: false);
  late final peekPager = PageController(
    keepPage: false,
    // Tall slides are constrained by height on compact screens. Bring their
    // neighbors inward so the edge preview stays visible.
    viewportFraction: widget.doc.ratio == '9:16' ? .64 : .80,
  );
  bool get showSideCards =>
      !widget.export && !scroll && !reel && widget.doc.slides > 1;
  double get slideRatio => reel ? 9 / 16 : 1080 / widget.doc.height;
  bool shared = false;
  bool saved = false;
  Completer<void>? scheduleCancellation;
  Future<void> release(List<File> outputs, {bool keep = false}) async {
    if (outputs.isEmpty || keep) return;
    final root = outputs.first.parent;
    try {
      await root.delete(recursive: true);
    } on FileSystemException {
      return;
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      generate();
    });
  }

  @override
  void dispose() {
    final request = scheduleCancellation;
    if (request != null && !request.isCompleted) request.complete();
    release(files, keep: shared);
    pager.dispose();
    peekPager.dispose();
    super.dispose();
  }

  Future<void> guard(Future<void> Function() task) async {
    if (!mounted || busy) return;
    setState(() => busy = true);
    try {
      await task();
    } catch (e) {
      if (mounted) {
        message(
          context,
          e is StateError
              ? e.message
              : 'Export failed. Check storage and permissions.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> generate() => guard(() async {
    final previous = files;
    final keepPrevious = shared;
    shared = false;
    setState(() {
      saved = false;
      done = 0;
      index = 0;
      files = [];
      rendering = true;
    });
    try {
      await release(previous, keep: keepPrevious);
      if (!mounted) return;
      final results = await Exporter(widget.doc, widget.pool).run(
        width,
        format,
        (n) {
          if (mounted) setState(() => done = n);
        },
        scroll: scroll,
        reel: reel,
        seconds: reel ? seconds : 2,
        dissolve: dissolve,
      );
      if (mounted) {
        setState(() => files = results);
      } else {
        await release(results);
      }
    } finally {
      if (mounted) setState(() => rendering = false);
    }
  });
  Future<void> save() => guard(() async {
    for (final f in files) {
      if (f.path.endsWith('.mp4')) {
        await Gal.putVideo(f.path);
      } else {
        await Gal.putImage(f.path);
      }
    }
    if (!mounted) return;
    setState(() => saved = true);
    message(context, 'Saved ${files.length} to Photos');
  });

  Future<void> scheduleFiles() => guard(() async {
    final request = Completer<void>();
    setState(() => scheduleCancellation = request);
    try {
      await schedule(context, files, cancel: request.future);
    } on StateError catch (error) {
      if (!request.isCompleted ||
          error.message != 'Server request cancelled.') {
        rethrow;
      }
      if (mounted) {
        message(context, 'Request cancelled. Check Community before retrying.');
      }
    } finally {
      if (!request.isCompleted) request.complete();
      if (mounted) setState(() => scheduleCancellation = null);
    }
  });

  Widget slideFrame(Widget child) => Center(
    child: Padding(
      padding: showSideCards
          ? const EdgeInsets.symmetric(horizontal: 5, vertical: 8)
          : EdgeInsets.zero,
      child: AspectRatio(aspectRatio: slideRatio, child: child),
    ),
  );

  Widget previewPlaceholder(BuildContext context, Animation<double> reveal) {
    final scheme = Theme.of(context).colorScheme;
    final loadingCard = slideFrame(
      DecoratedBox(
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(10 * reveal.value),
        ),
      ),
    );
    if (!showSideCards) return loadingCard;
    return LayoutBuilder(
      builder: (_, constraints) {
        final width = constraints.maxWidth * peekPager.viewportFraction;
        return Stack(
          children: [
            Positioned(
              left: (constraints.maxWidth + width) / 2,
              width: width,
              top: 0,
              bottom: 0,
              child: studioMotion(context)
                  ? sideCard(loadingCard, 1)
                  : loadingCard,
            ),
            Center(
              child: SizedBox(width: width, child: loadingCard),
            ),
          ],
        );
      },
    );
  }

  void movePage(int delta) {
    final controller = showSideCards ? peekPager : pager;
    final target = index + delta;
    if (busy ||
        !controller.hasClients ||
        target < 0 ||
        target >= files.length) {
      return;
    }
    if (studioMotion(context)) {
      controller.animateToPage(
        target,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOutCubic,
      );
    } else {
      controller.jumpToPage(target);
    }
  }

  Widget previewStage(BuildContext context) {
    final motion = studioMotion(context);
    final forward = Directionality.of(context) == TextDirection.ltr ? 1 : -1;
    return CallbackShortcuts(
      bindings: {
        SingleActivator(LogicalKeyboardKey.arrowLeft): () => movePage(-forward),
        SingleActivator(LogicalKeyboardKey.arrowRight): () => movePage(forward),
      },
      child: Focus(
        autofocus: true,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (files.isNotEmpty)
              PageView.builder(
                controller: showSideCards ? peekPager : pager,
                physics: showSideCards && motion
                    ? const PreviewPagePhysics()
                    : null,
                onPageChanged: (i) => setState(() => index = i),
                itemCount: files.length,
                itemBuilder: (_, i) {
                  final file = files[i];
                  final frame = slideFrame(
                    file.path.endsWith('.mp4')
                        ? ClipPlayer(file, active: i == index)
                        : Image.file(file, fit: BoxFit.contain),
                  );
                  if (!motion) return frame;
                  if (!showSideCards) return StudioEntrance(child: frame);
                  return AnimatedBuilder(
                    animation: peekPager,
                    child: frame,
                    builder: (_, child) {
                      final page =
                          peekPager.hasClients &&
                              peekPager.position.hasContentDimensions
                          ? peekPager.page ?? index.toDouble()
                          : index.toDouble();
                      return sideCard(child!, page - i);
                    },
                  );
                },
              )
            else if (!rendering)
              Center(
                child: FilledButton(
                  onPressed: generate,
                  child: const Text('Retry'),
                ),
              ),
            if (files.length > 1 && MediaQuery.sizeOf(context).width >= 600)
              for (final next in [false, true])
                Align(
                  alignment: next
                      ? AlignmentDirectional.centerEnd
                      : AlignmentDirectional.centerStart,
                  child: Material(
                    color: Theme.of(context).colorScheme.surface,
                    borderRadius: BorderRadius.circular(12),
                    child: IconButton(
                      tooltip: next ? 'Next slide' : 'Previous slide',
                      onPressed: (next ? index == files.length - 1 : index == 0)
                          ? null
                          : () => movePage(next ? 1 : -1),
                      icon: Icon(
                        next ? Icons.chevron_right : Icons.chevron_left,
                      ),
                    ),
                  ),
                ),
            IgnorePointer(
              child: AnimatedSwitcher(
                duration: motionDuration(context),
                layoutBuilder: (current, previous) => Stack(
                  fit: StackFit.expand,
                  children: [...previous, ?current],
                ),
                transitionBuilder: (child, animation) {
                  if (child.key != const ValueKey('rendering-preview')) {
                    return child;
                  }
                  final reveal = animation.drive(
                    CurveTween(curve: studioSpring),
                  );
                  return FadeTransition(
                    opacity: reveal,
                    child: AnimatedBuilder(
                      animation: reveal,
                      builder: (context, _) =>
                          previewPlaceholder(context, reveal),
                    ),
                  );
                },
                child: rendering
                    ? const SizedBox.expand(key: ValueKey('rendering-preview'))
                    : const SizedBox.expand(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  final _stage = GlobalKey();

  Widget outputControls(BuildContext context, bool hasFiles) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      if (!StudioGrid(MediaQuery.sizeOf(context).width).wide) ...[
        const SizedBox(height: 8),
        const Divider(),
      ],
      rail([
        for (final mode in ['Slides', 'Scrolling MP4', 'Vertical reel'])
          ChoiceChip(
            label: Text(mode),
            selected:
                mode ==
                (reel
                    ? 'Vertical reel'
                    : scroll
                    ? 'Scrolling MP4'
                    : 'Slides'),
            onSelected: (v) {
              if (!v) return;
              scroll = mode == 'Scrolling MP4';
              reel = mode == 'Vertical reel';
              generate();
            },
          ),
      ]),
      StudioEntrance(
        key: ValueKey((scroll, reel)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Center(
            child: !scroll && !reel
                ? rail([
                    for (final n in [1080, 2160])
                      ChoiceChip(
                        label: Text('$n px'),
                        selected: n == width,
                        onSelected: (select) {
                          if (!select) return;
                          width = n;
                          generate();
                        },
                      ),
                    for (final s in ['jpg', 'png'])
                      ChoiceChip(
                        label: Text(s.toUpperCase()),
                        selected: s == format,
                        onSelected: (select) {
                          if (!select) return;
                          format = s;
                          generate();
                        },
                      ),
                  ])
                : reel
                ? rail([
                    const Text('Silent · '),
                    DropdownButton<int>(
                      value: seconds,
                      items: [
                        for (int i = 1; i <= 5; i++)
                          DropdownMenuItem(
                            value: i,
                            child: Text('$i s / slide'),
                          ),
                      ],
                      onChanged: (v) {
                        if (v != null) {
                          seconds = v;
                          generate();
                        }
                      },
                    ),
                    const SizedBox(width: 16),
                    DropdownButton<bool>(
                      value: dissolve,
                      items: const [
                        DropdownMenuItem(value: false, child: Text('Slide')),
                        DropdownMenuItem(value: true, child: Text('Dissolve')),
                      ],
                      onChanged: (v) {
                        if (v != null) {
                          dissolve = v;
                          generate();
                        }
                      },
                    ),
                  ])
                : const Text('Silent · 2 seconds per slide'),
          ),
        ),
      ),
      Wrap(
        spacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        alignment: WrapAlignment.center,
        children: [
          FilledButton.icon(
            onPressed: hasFiles ? save : null,
            icon: AnimatedSwitcher(
              duration: motionDuration(context, 180),
              child: Icon(
                saved ? Icons.check : Icons.save_alt,
                key: ValueKey(saved),
                size: 20,
              ),
            ),
            label: const Text('Save all'),
          ),
          tool(
            Icons.ios_share,
            'Share',
            !hasFiles
                ? null
                : () => guard(() async {
                    final box = context.findRenderObject()! as RenderBox;
                    shared = true;
                    await SharePlus.instance.share(
                      ShareParams(
                        files: files.map((f) => XFile(f.path)).toList(),
                        sharePositionOrigin:
                            box.localToGlobal(Offset.zero) & box.size,
                      ),
                    );
                  }),
          ),
          tool(Icons.event, 'Schedule', hasFiles ? scheduleFiles : null),
        ],
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final hasFiles = files.isNotEmpty;
    final slideCount = hasFiles
        ? files.length
        : (scroll || reel ? 1 : widget.doc.slides);
    return PopScope(
      canPop: !busy,
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.export ? 'Export' : 'Swipe preview'),
          actions: [
            if (widget.applyLabel case final label?)
              TextButton(
                onPressed: hasFiles && !busy
                    ? () => Navigator.pop(context, true)
                    : null,
                child: Text(label),
              ),
            if (scheduleCancellation case final request?)
              IconButton(
                icon: const Icon(Icons.close),
                tooltip: 'Cancel schedule request',
                onPressed: request.isCompleted
                    ? null
                    : () => setState(request.complete),
              ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Center(
                child: Opacity(
                  opacity: hasFiles ? 1 : 0,
                  child: StudioEntrance(
                    key: ValueKey(index),
                    child: Text(
                      '${index + 1} / $slideCount',
                      style: StudioType.label,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
        body: SafeArea(
          child: AbsorbPointer(
            absorbing: busy,
            child: Column(
              children: [
                SizedBox(
                  height: 4,
                  child: busy
                      ? LinearProgressIndicator(
                          value: done == 0 && studioMotion(context)
                              ? null
                              : done / widget.doc.slides,
                          semanticsLabel: rendering
                              ? 'Rendering preview'
                              : null,
                        )
                      : null,
                ),
                Expanded(
                  child: StudioWorkspace(
                    stage: KeyedSubtree(
                      key: _stage,
                      child: previewStage(context),
                    ),
                    controls: outputControls(context, hasFiles),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class ClipPlayer extends StatefulWidget {
  final File file;
  final bool active;
  const ClipPlayer(this.file, {super.key, required this.active});
  @override
  State<ClipPlayer> createState() => _ClipPlayer();
}

class _ClipPlayer extends State<ClipPlayer> {
  late VideoPlayerController player;
  bool failed = false;

  @override
  void initState() {
    super.initState();
    openClip();
  }

  void openClip() {
    player = VideoPlayerController.file(widget.file);
    player.addListener(checkPlaybackError);
    initialize(player);
  }

  void checkPlaybackError() {
    if (mounted && player.value.hasError && !failed) {
      setState(() => failed = true);
    }
  }

  Future<void> initialize(VideoPlayerController controller) async {
    try {
      await controller.initialize().timeout(const Duration(seconds: 20));
      if (!mounted || controller != player) return;
      await controller.setLooping(true);
      if (!mounted || controller != player) return;
      await playback(widget.active);
      if (mounted && controller == player) setState(() {});
    } catch (_) {
      if (mounted && controller == player) setState(() => failed = true);
    }
  }

  Future<void> playback(bool playing) async {
    final controller = player;
    if (!controller.value.isInitialized || failed) return;
    try {
      if (playing) {
        await controller.play();
      } else {
        await controller.pause();
      }
    } catch (_) {
      if (mounted && controller == player) setState(() => failed = true);
    }
  }

  void releasePlayer() {
    player.removeListener(checkPlaybackError);
    player.dispose();
  }

  void retry() {
    releasePlayer();
    setState(() {
      failed = false;
      openClip();
    });
  }

  @override
  void didUpdateWidget(ClipPlayer old) {
    super.didUpdateWidget(old);
    if (old.file.path != widget.file.path) {
      releasePlayer();
      failed = false;
      openClip();
    } else if (old.active != widget.active) {
      playback(widget.active);
    }
  }

  @override
  void dispose() {
    releasePlayer();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (failed) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Could not play this preview. You can still save or share the export.',
              textAlign: TextAlign.center,
            ),
            TextButton(onPressed: retry, child: const Text('Retry playback')),
          ],
        ),
      );
    }
    if (!player.value.isInitialized) {
      return Center(
        child: studioMotion(context)
            ? const CircularProgressIndicator()
            : const Icon(Icons.hourglass_top, semanticLabel: 'Loading'),
      );
    }
    return InkWell(
      onTap: widget.active ? () => playback(!player.value.isPlaying) : null,
      child: VideoPlayer(player),
    );
  }
}
