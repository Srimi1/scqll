import 'package:material_ui/material_ui.dart';

import 'escape_mark.dart';
import 'motion.dart' show studioSpring;
import 'studio_layout.dart';
import 'ui.dart';

class CommunitySignIn extends StatelessWidget {
  final TextEditingController url, name, password;
  final bool busy;
  final String? authenticating;
  final ValueChanged<String> onSubmit;

  const CommunitySignIn({
    super.key,
    required this.url,
    required this.name,
    required this.password,
    required this.busy,
    required this.authenticating,
    required this.onSubmit,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final shape = RoundedRectangleBorder(
      borderRadius: const BorderRadius.all(Radius.circular(16)),
      side: BorderSide(color: scheme.outlineVariant),
    );
    final motion = studioMotion(context);
    final status = switch (authenticating) {
      'login' => 'Signing in…',
      'register' => 'Creating account…',
      _ => null,
    };
    final card = Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      color: scheme.surfaceContainer,
      shape: shape,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: SizedBox.square(
                dimension: 64,
                child: ExcludeSemantics(
                  child: motion
                      ? TweenAnimationBuilder<double>(
                          duration: const Duration(milliseconds: 420),
                          curve: studioSpring,
                          tween: Tween(begin: 0, end: 1),
                          builder: (context, progress, _) => CustomPaint(
                            painter: EscapeMarkPainter(progress: progress),
                          ),
                        )
                      : CustomPaint(painter: EscapeMarkPainter(progress: 1)),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Semantics(
              header: true,
              child: const Text(
                'Sign in to Community',
                style: StudioType.heading,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Connect your own server for shared templates, AI effects and '
              'Instagram scheduling. Your editing stays on this device.',
              style: StudioType.label.copyWith(
                color: scheme.onSurfaceVariant,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: 20),
            TextField(
              controller: url,
              enabled: !busy,
              keyboardType: TextInputType.url,
              textInputAction: TextInputAction.next,
              autocorrect: false,
              decoration: const InputDecoration(
                labelText: 'Server URL',
                hintText: 'https://studio.example.org',
                prefixIcon: Icon(Icons.link_outlined),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: name,
              enabled: !busy,
              textInputAction: TextInputAction.next,
              autocorrect: false,
              enableSuggestions: false,
              decoration: const InputDecoration(
                labelText: 'Username',
                hintText: 'Lowercase letters, digits or _',
                prefixIcon: Icon(Icons.person_outline_rounded),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: password,
              enabled: !busy,
              obscureText: true,
              textInputAction: TextInputAction.go,
              onSubmitted: busy ? null : (_) => onSubmit('login'),
              decoration: const InputDecoration(
                labelText: 'Password',
                hintText: 'At least 12 characters',
                prefixIcon: Icon(Icons.lock_outline_rounded),
              ),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: busy ? null : () => onSubmit('login'),
              child: AnimatedSwitcher(
                duration: motion
                    ? const Duration(milliseconds: 220)
                    : Duration.zero,
                child: Semantics(
                  key: ValueKey(status),
                  liveRegion: status != null,
                  child: status == null
                      ? const Text('Sign in')
                      : Wrap(
                          spacing: 10,
                          alignment: WrapAlignment.center,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            if (motion)
                              SizedBox.square(
                                dimension: 15,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            Text(status, textAlign: TextAlign.center),
                          ],
                        ),
                ),
              ),
            ),
            TextButton(
              onPressed: busy ? null : () => onSubmit('register'),
              child: const Text('Create account'),
            ),
          ],
        ),
      ),
    );
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: motion
            ? TweenAnimationBuilder<double>(
                duration: const Duration(milliseconds: 340),
                tween: Tween(begin: 0, end: 1),
                curve: studioSpring,
                child: card,
                builder: (_, progress, child) => Opacity(
                  opacity: progress,
                  child: Transform.translate(
                    offset: Offset(0, 12 * (1 - progress)),
                    child: child,
                  ),
                ),
              )
            : card,
      ),
    );
  }
}

class CommunityConnection extends StatelessWidget {
  final String host;

  const CommunityConnection({super.key, required this.host});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        border: Border.all(color: scheme.outlineVariant),
        borderRadius: const BorderRadius.all(Radius.circular(18)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(15),
        child: Row(
          children: [
            ExcludeSemantics(
              child: Icon(
                Icons.check_circle_outline_rounded,
                color: scheme.primary,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Semantics(
                liveRegion: true,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Signed in', style: StudioType.heading),
                    Text(
                      host,
                      style: StudioType.label.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
