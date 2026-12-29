import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'motion.dart';

/// Keeps a short, in-memory history of messages from the studio's real actions.
class StudioActivity extends StatefulWidget {
  const StudioActivity({super.key, required this.child});

  final Widget child;

  /// Hosts can still use the standard snackbar when no activity scope is present.
  static bool post(BuildContext context, String message) {
    final scope = context.getInheritedWidgetOfExactType<_ActivityScope>();
    if (scope == null) return false;
    scope.notifier!.post(message);
    return true;
  }

  @override
  State<StudioActivity> createState() => _StudioActivityState();
}

class _StudioActivityState extends State<StudioActivity> {
  final _activity = _ActivityFeed();

  @override
  void dispose() {
    _activity.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _ActivityScope(
    notifier: _activity,
    child: Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        Positioned(
          left: 16,
          right: 16,
          bottom: MediaQuery.viewInsetsOf(context).bottom + 12,
          child: SafeArea(
            top: false,
            child: Align(
              alignment: Alignment.bottomCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: _ActivityOverlay(feed: _activity),
              ),
            ),
          ),
        ),
      ],
    ),
  );
}

class ActivityButton extends StatelessWidget {
  const ActivityButton({super.key});

  @override
  Widget build(BuildContext context) {
    final feed = context
        .dependOnInheritedWidgetOfExactType<_ActivityScope>()
        ?.notifier;
    if (feed == null) return const SizedBox.shrink();
    return IconButton(
      tooltip: 'Activity notifications',
      onPressed: feed.open,
      icon: Badge(
        isLabelVisible: feed.unseen > 0,
        label: Text('${feed.unseen}'),
        child: const Icon(Icons.notifications_outlined),
      ),
    );
  }
}

class _ActivityScope extends InheritedNotifier<_ActivityFeed> {
  const _ActivityScope({required super.notifier, required super.child});
}

typedef _Notice = ({int id, String message});

class _ActivityFeed extends ChangeNotifier {
  static const _limit = 10;
  final List<_Notice> notices = [];
  int _nextId = 0, unseen = 0;
  bool showing = false, expanded = false;
  Timer? _hide;

  void post(String message) {
    notices.insert(0, (id: _nextId++, message: message));
    if (notices.length > _limit) notices.removeLast();
    showing = true;
    if (!expanded) {
      unseen = math.min(unseen + 1, _limit);
      _hide?.cancel();
      _hide = Timer(const Duration(seconds: 6), dismiss);
    }
    notifyListeners();
  }

  void open() {
    _hide?.cancel();
    expanded = showing = true;
    unseen = 0;
    notifyListeners();
  }

  void dismiss() {
    _hide?.cancel();
    showing = expanded = false;
    notifyListeners();
  }

  @override
  void dispose() {
    _hide?.cancel();
    super.dispose();
  }
}

class _ActivityOverlay extends StatelessWidget {
  const _ActivityOverlay({required this.feed});

  final _ActivityFeed feed;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: feed,
    builder: (context, _) {
      final child = !feed.showing
          ? const SizedBox.shrink(key: ValueKey('hidden-activity'))
          : feed.expanded
          ? _ExpandedActivity(key: const ValueKey('activity-list'), feed: feed)
          : _ActivityStack(key: ValueKey(feed.notices.first.id), feed: feed);
      return AnimatedSwitcher(
        duration: motionDuration(context, 300),
        switchInCurve: studioSpring,
        switchOutCurve: Curves.easeOut,
        layoutBuilder: (current, outgoing) => Stack(
          alignment: Alignment.bottomCenter,
          children: [
            for (final old in outgoing)
              ExcludeSemantics(child: IgnorePointer(child: old)),
            ?current,
          ],
        ),
        transitionBuilder: (child, animation) => AnimatedBuilder(
          animation: animation,
          child: child,
          builder: (context, child) => Opacity(
            opacity: animation.value.clamp(0.0, 1.0),
            child: Transform.translate(
              offset: Offset(0, 14 * (1 - animation.value)),
              child: child,
            ),
          ),
        ),
        child: child,
      );
    },
  );
}

class _ActivityStack extends StatelessWidget {
  const _ActivityStack({super.key, required this.feed});

  final _ActivityFeed feed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final layers = math.min(feed.notices.length - 1, 2);
    return Stack(
      children: [
        for (var depth = layers; depth > 0; depth--)
          Positioned(
            top: 6.0 * (layers - depth),
            bottom: 0,
            left: 7.0 * depth,
            right: 7.0 * depth,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: Color.lerp(
                  scheme.surfaceContainerHigh,
                  scheme.surface,
                  .24 * depth,
                ),
                borderRadius: BorderRadius.circular(15),
                border: Border.all(color: scheme.outlineVariant),
              ),
            ),
          ),
        Padding(
          padding: EdgeInsets.only(top: 6.0 * layers),
          child: Material(
            color: scheme.surfaceContainerHigh,
            elevation: 7,
            shape: const RoundedRectangleBorder(
              borderRadius: BorderRadius.all(Radius.circular(15)),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: feed.open,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.notifications_outlined,
                      color: scheme.primary,
                      size: 21,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Semantics(
                        liveRegion: true,
                        child: Text(
                          feed.notices.first.message,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (feed.notices.length > 1) Text('${feed.notices.length}'),
                    const Icon(Icons.expand_less),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _ExpandedActivity extends StatelessWidget {
  const _ExpandedActivity({super.key, required this.feed});

  final _ActivityFeed feed;

  @override
  Widget build(BuildContext context) {
    final available =
        MediaQuery.sizeOf(context).height -
        MediaQuery.viewInsetsOf(context).bottom -
        MediaQuery.paddingOf(context).vertical -
        24;
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainerHigh,
      elevation: 10,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(18)),
      ),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: math.max(0, math.min(350, available)),
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.only(left: 16, right: 4, top: 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: Text(
                          'Activity',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: feed.dismiss,
                      child: const Text('Close'),
                    ),
                  ],
                ),
              ),
              if (feed.notices.isEmpty)
                const Padding(
                  padding: EdgeInsets.fromLTRB(16, 4, 16, 16),
                  child: Text('No notifications yet.'),
                ),
              for (final notice in feed.notices)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 7, 16, 10),
                  child: Text(notice.message),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
