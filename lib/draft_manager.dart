import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'drafts.dart';
import 'motion.dart';
import 'scene.dart';
import 'ui.dart';

Future<void> manageDrafts(
  BuildContext context,
  Drafts drafts, {
  String? draftId,
}) {
  final duration = motionDuration(context, 240);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    sheetAnimationStyle: AnimationStyle(
      duration: duration,
      reverseDuration: motionDuration(context, 180),
    ),
    builder: (_) => FractionallySizedBox(
      heightFactor: .8,
      child: _DraftManager(store: drafts, requestedDraft: draftId),
    ),
  );
}

typedef _UndoDraft = ({Project project, DateTime deadline});

class _DraftManager extends StatefulWidget {
  const _DraftManager({required this.store, this.requestedDraft});

  final Drafts store;
  final String? requestedDraft;

  @override
  State<_DraftManager> createState() => _DraftManagerState();
}

class _DraftManagerState extends State<_DraftManager> {
  final _list = GlobalKey<SliverAnimatedListState>();
  final _drafts = <Project>[];
  final _undo = <_UndoDraft>[];
  final _busy = <String>{};
  Timer? _expire;
  bool _loading = true, _failed = false, _requested = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _expire?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final drafts = await widget.store.list();
      final undo = await widget.store.undoableDeletions();
      if (!mounted) return;
      setState(() {
        _drafts
          ..clear()
          ..addAll(drafts);
        _undo
          ..clear()
          ..addAll(undo);
        _loading = _failed = false;
      });
      _watchDeadline();
      final request = drafts
          .where((project) => project.id == widget.requestedDraft)
          .firstOrNull;
      if (!_requested && request != null) {
        _requested = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _remove(request);
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _failed = true;
        });
      }
    }
  }

  void _watchDeadline() {
    _expire?.cancel();
    if (_undo.isEmpty) return;
    final deadline = _undo.last.deadline;
    _expire = Timer(deadline.difference(DateTime.now()), () {
      if (!mounted) return;
      setState(
        () => _undo.removeWhere(
          (entry) => !entry.deadline.isAfter(DateTime.now()),
        ),
      );
      _watchDeadline();
    });
  }

  Future<void> _remove(Project draft) async {
    if (_busy.contains(draft.id)) return;
    setState(() => _busy.add(draft.id));
    try {
      final approved = await confirm(
        context,
        'Delete ${draft.name}?',
        'You can undo for 10 seconds before its imported media is removed.',
      );
      if (!mounted || !approved) return;
      final deadline = await widget.store.queueDeletion(draft.id);
      if (!mounted) return;
      if (deadline == null) {
        message(
          context,
          'This draft is already queued for deletion or unavailable.',
        );
        return;
      }
      final index = _drafts.indexWhere((project) => project.id == draft.id);
      setState(() {
        _undo.insert(0, (project: draft, deadline: deadline));
        if (index >= 0) _drafts.removeAt(index);
      });
      if (index >= 0) {
        _list.currentState?.removeItem(
          index,
          (context, animation) => _FoldAway(
            animation: animation,
            child: _DraftRow(
              draft: draft,
              onDelete: null,
              rowHeight: _draftRowHeight(context),
            ),
          ),
          duration: motionDuration(context, 380),
        );
      }
      _watchDeadline();
    } catch (_) {
      if (mounted) message(context, 'Could not start deleting this draft.');
    } finally {
      if (mounted) setState(() => _busy.remove(draft.id));
    }
  }

  Future<void> _restore(_UndoDraft entry) async {
    final id = entry.project.id;
    if (_busy.contains(id)) return;
    setState(() => _busy.add(id));
    try {
      final restored = await widget.store.undoDeletion(id);
      if (!mounted) return;
      if (restored) {
        // Match the library's saved order without reading any draft media.
        final current = await widget.store.list();
        if (!mounted) return;
        final position = current.indexWhere((project) => project.id == id);
        final index = position < 0 ? 0 : position.clamp(0, _drafts.length);
        setState(() => _drafts.insert(index, entry.project));
        _list.currentState?.insertItem(
          index,
          duration: motionDuration(context, 300),
        );
      } else {
        message(context, 'The undo window has ended.');
      }
      setState(() => _undo.removeWhere((item) => item.project.id == id));
      _watchDeadline();
    } catch (_) {
      if (mounted) message(context, 'Could not restore this draft.');
    } finally {
      if (mounted) setState(() => _busy.remove(id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final duration = motionDuration(context, 270);
    final rowHeight = _draftRowHeight(context);
    return SafeArea(
      top: false,
      child: LayoutBuilder(
        builder: (context, constraints) => Column(
          children: [
            Padding(
              padding: const EdgeInsets.only(left: 16, right: 8),
              child: Row(
                children: [
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text(
                        'Manage drafts',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close draft manager',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),
            Expanded(
              child: AnimatedSwitcher(
                duration: duration,
                switchInCurve: studioSpring,
                switchOutCurve: studioSpring,
                layoutBuilder: (current, previous) => Stack(
                  fit: StackFit.expand,
                  children: [
                    for (final child in previous)
                      ExcludeSemantics(child: IgnorePointer(child: child)),
                    ?current,
                  ],
                ),
                child: _loading
                    ? _DraftSkeletons(
                        key: const ValueKey('loading-drafts'),
                        rowHeight: rowHeight,
                      )
                    : _failed
                    ? Center(
                        key: const ValueKey('draft-load-failed'),
                        child: FilledButton(
                          onPressed: () {
                            setState(() => _loading = true);
                            _load();
                          },
                          child: const Text('Retry'),
                        ),
                      )
                    : CustomScrollView(
                        key: const ValueKey('draft-list'),
                        slivers: [
                          SliverAnimatedList(
                            key: _list,
                            initialItemCount: _drafts.length,
                            itemBuilder: (context, index, animation) {
                              final draft = _drafts[index];
                              return SizeTransition(
                                sizeFactor: animation.drive(
                                  CurveTween(curve: studioSpring),
                                ),
                                child: _DraftRow(
                                  draft: draft,
                                  rowHeight: rowHeight,
                                  onDelete: _busy.contains(draft.id)
                                      ? null
                                      : () => _remove(draft),
                                ),
                              );
                            },
                          ),
                          if (_drafts.isEmpty)
                            const SliverToBoxAdapter(
                              child: Padding(
                                padding: EdgeInsets.all(20),
                                child: Text('No drafts.'),
                              ),
                            ),
                        ],
                      ),
              ),
            ),
            if (_undo.isNotEmpty)
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: constraints.maxHeight * .32,
                ),
                child: Material(
                  color: scheme.surfaceContainerHigh,
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: _undo.length,
                    padding: EdgeInsets.zero,
                    itemBuilder: (_, index) {
                      final entry = _undo[index];
                      return ListTile(
                        key: ValueKey(entry.project.id),
                        title: Text(
                          '${entry.project.name} removed',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: TextButton(
                          onPressed: _busy.contains(entry.project.id)
                              ? null
                              : () => _restore(entry),
                          child: const Text('Undo'),
                        ),
                      );
                    },
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

double _draftRowHeight(BuildContext context) {
  final text = Theme.of(context).textTheme;
  final scaler = MediaQuery.textScalerOf(context);
  final direction = Directionality.of(context);
  double measure(String value, TextStyle? style) {
    final painter = TextPainter(
      text: TextSpan(text: value, style: style),
      textScaler: scaler,
      textDirection: direction,
    )..layout();
    final height = painter.height;
    painter.dispose();
    return height;
  }

  return math.max(
    72.0,
    (measure('Draft\nDraft', text.bodyLarge) +
            measure('1 slide', text.bodyMedium) +
            16)
        .ceilToDouble(),
  );
}

class _DraftSkeletons extends StatelessWidget {
  const _DraftSkeletons({super.key, required this.rowHeight});

  final double rowHeight;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Widget shape(double width, double height) => Align(
      alignment: AlignmentDirectional.centerStart,
      child: Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(5),
        ),
      ),
    );

    return Semantics(
      label: 'Loading drafts',
      child: ExcludeSemantics(
        child: ListView.builder(
          padding: EdgeInsets.zero,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: 4,
          itemBuilder: (_, index) => _DraftTile(
            key: ValueKey('draft-loading-row-$index'),
            height: rowHeight,
            leading: shape(24, 24),
            title: shape(126, 14),
            subtitle: shape(62, 11),
            trailing: Center(
              child: SizedBox.square(dimension: 22, child: shape(22, 22)),
            ),
          ),
        ),
      ),
    );
  }
}

class _DraftRow extends StatelessWidget {
  const _DraftRow({
    required this.draft,
    required this.onDelete,
    required this.rowHeight,
  });

  final Project draft;
  final VoidCallback? onDelete;
  final double rowHeight;

  @override
  Widget build(BuildContext context) => _DraftTile(
    key: ValueKey('draft-row-${draft.id}'),
    height: rowHeight,
    leading: ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: SlideThumb(draft),
    ),
    title: Text(
      draft.name,
      style: Theme.of(context).textTheme.bodyLarge,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
    ),
    subtitle: Text(
      '${draft.slides} ${draft.slides == 1 ? 'slide' : 'slides'}',
      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    ),
    trailing: IconButton(
      tooltip: 'Delete ${draft.name}',
      icon: const Icon(Icons.delete_outline),
      onPressed: onDelete,
    ),
  );
}

class _DraftTile extends StatelessWidget {
  const _DraftTile({
    super.key,
    required this.height,
    required this.leading,
    required this.title,
    required this.subtitle,
    required this.trailing,
  });

  final double height;
  final Widget leading, title, subtitle, trailing;

  @override
  Widget build(BuildContext context) => Material(
    color: Theme.of(context).colorScheme.surfaceContainerLow,
    child: SizedBox(
      height: height,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          children: [
            SizedBox.square(dimension: 24, child: leading),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [title, const SizedBox(height: 4), subtitle],
              ),
            ),
            const SizedBox(width: 12),
            SizedBox.square(dimension: 48, child: trailing),
          ],
        ),
      ),
    ),
  );
}

class _FoldAway extends StatelessWidget {
  const _FoldAway({required this.animation, required this.child});

  final Animation<double> animation;
  final Widget child;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: IgnorePointer(
      child: AnimatedBuilder(
        animation: animation,
        child: child,
        builder: (context, child) {
          final t = 1 - animation.value;
          final fold = Curves.easeIn.transform((t / .7).clamp(0.0, 1.0));
          final close = studioSpring
              .transform(((t - .24) / .76).clamp(0.0, 1.0))
              .clamp(0.0, 1.0);
          return ClipRect(
            child: Align(
              alignment: Alignment.topCenter,
              heightFactor: 1 - close,
              child: Opacity(
                opacity: 1 - fold * .7,
                child: Transform(
                  alignment: Alignment.topCenter,
                  transform: Matrix4.identity()
                    ..setEntry(3, 2, .0025)
                    ..rotateX(-1.45 * fold),
                  child: child,
                ),
              ),
            ),
          );
        },
      ),
    ),
  );
}
