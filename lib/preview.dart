import 'dart:io';
import 'package:gal/gal.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';
import 'package:video_player/video_player.dart';
import 'scene.dart';
import 'media.dart';
import 'export.dart';
import 'online.dart';
import 'ui.dart';

class Preview extends StatefulWidget {
  final Project doc;
  final MediaPool pool;
  final bool export;
  const Preview(this.doc, this.pool, {super.key, this.export = false});
  @override
  State<Preview> createState() => _Preview();
}

class _Preview extends State<Preview> {
  int width = 1080, done = 0, index = 0;
  String format = 'jpg';
  bool busy = false, scroll = false, reel = false, dissolve = false;
  int seconds = 2;
  List<File> files = [];
  final pager = PageController(keepPage: false);
  bool shared = false;
  Future<void> release() async {
    if (files.isEmpty || shared) return;
    final root = files.first.parent;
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
    release();
    pager.dispose();
    super.dispose();
  }

  Future<void> guard(Future<void> Function() task) async {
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
    await release();
    shared = false;
    if (!mounted) return;
    setState(() {
      done = 0;
      index = 0;
      files = [];
    });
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
    if (mounted) setState(() => files = results);
  });
  Future<void> save() => guard(() async {
    for (final f in files) {
      if (f.path.endsWith('.mp4')) {
        await Gal.putVideo(f.path);
      } else {
        await Gal.putImage(f.path);
      }
    }
    if (mounted) message(context, 'Saved ${files.length} to Photos');
  });
  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !busy,
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.export ? 'Export' : 'Swipe preview'),
          actions: [
            if (files.isNotEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Center(
                  child: Text(
                    '${index + 1} / ${files.length}',
                    style: StudioType.label,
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
                if (busy)
                  LinearProgressIndicator(
                    value: done == 0 ? null : done / widget.doc.slides,
                  ),
                Expanded(
                  child: files.isEmpty
                      ? Center(
                          child: busy
                              ? Text('Rendering $done of ${widget.doc.slides}')
                              : FilledButton(
                                  onPressed: generate,
                                  child: const Text('Retry'),
                                ),
                        )
                      : PageView.builder(
                          controller: pager,
                          onPageChanged: (i) => setState(() => index = i),
                          itemCount: files.length,
                          itemBuilder: (_, i) => Center(
                            child: AspectRatio(
                              aspectRatio: reel
                                  ? 9 / 16
                                  : 1080 / widget.doc.height,
                              child: files[i].path.endsWith('.mp4')
                                  ? ClipPlayer(files[i], active: i == index)
                                  : Image.file(files[i]),
                            ),
                          ),
                        ),
                ),
                if (!scroll && !reel)
                  rail([
                    for (final n in [1080, 2160])
                      ChoiceChip(
                        label: Text('$n px'),
                        selected: n == width,
                        onSelected: (_) {
                          width = n;
                          generate();
                        },
                      ),
                    for (final s in ['jpg', 'png'])
                      ChoiceChip(
                        label: Text(s.toUpperCase()),
                        selected: s == format,
                        onSelected: (_) {
                          format = s;
                          generate();
                        },
                      ),
                  ]),
                rail([
                  for (final mode in [
                    'Slides',
                    'Scrolling MP4',
                    'Vertical reel',
                  ])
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
                if (reel)
                  rail([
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
                else if (scroll)
                  const Text('Silent · 2 seconds per slide'),
                if (files.isNotEmpty)
                  Wrap(
                    spacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    alignment: WrapAlignment.center,
                    children: [
                      FilledButton.icon(
                        onPressed: save,
                        icon: const Icon(Icons.save_alt, size: 19),
                        label: const Text('Save all'),
                      ),
                      tool(
                        Icons.ios_share,
                        'Share',
                        () => guard(() async {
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
                      tool(
                        Icons.event,
                        'Schedule',
                        () => guard(() async {
                          await schedule(context, files);
                        }),
                      ),
                    ],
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
  late final player = VideoPlayerController.file(widget.file);
  @override
  void initState() {
    super.initState();
    player.initialize().then((_) {
      if (!mounted) return;
      player.setLooping(true);
      if (widget.active) player.play();
      setState(() {});
    });
  }

  @override
  void didUpdateWidget(ClipPlayer old) {
    super.didUpdateWidget(old);
    if (old.active != widget.active) {
      if (widget.active) {
        player.play();
      } else {
        player.pause();
      }
    }
  }

  @override
  void dispose() {
    player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => player.value.isInitialized
      ? GestureDetector(
          onTap: () => player.value.isPlaying ? player.pause() : player.play(),
          child: VideoPlayer(player),
        )
      : const Center(child: CircularProgressIndicator());
}
