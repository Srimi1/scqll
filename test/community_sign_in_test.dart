import 'package:flowframe/community_sign_in.dart';
import 'package:flowframe/escape_mark.dart';
import 'package:flowframe/studio_theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final reduceMotion in [false, true]) {
    testWidgets('sign-in progress with reduce motion $reduceMotion', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 640);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      final url = TextEditingController();
      final name = TextEditingController();
      final password = TextEditingController();
      final request = ValueNotifier<String?>(null);
      addTearDown(url.dispose);
      addTearDown(name.dispose);
      addTearDown(password.dispose);
      addTearDown(request.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: studioTheme(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              disableAnimations: reduceMotion,
              textScaler: TextScaler.linear(reduceMotion ? 2 : 1),
            ),
            child: child!,
          ),
          home: Scaffold(
            body: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                ValueListenableBuilder(
                  valueListenable: request,
                  builder: (context, action, _) => CommunitySignIn(
                    url: url,
                    name: name,
                    password: password,
                    busy: action != null,
                    authenticating: action,
                    onSubmit: (value) => request.value = value,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      final mark = find.byWidgetPredicate(
        (widget) =>
            widget is CustomPaint && widget.painter is EscapeMarkPainter,
      );
      double markProgress() =>
          (tester.widget<CustomPaint>(mark).painter! as EscapeMarkPainter)
              .progress;
      expect(markProgress(), reduceMotion ? 1 : 0);
      if (!reduceMotion) {
        await tester.pump(const Duration(milliseconds: 180));
        expect(markProgress(), allOf(greaterThan(0), lessThan(1)));
      }
      await tester.pumpAndSettle();
      expect(markProgress(), 1);
      final signIn = find.text('Sign in');
      await tester.ensureVisible(signIn);
      await tester.pump();
      await tester.tap(signIn);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(markProgress(), 1);
      expect(request.value, 'login');
      expect(find.text('Signing in…'), findsOneWidget);
      expect(
        find.byType(CircularProgressIndicator),
        reduceMotion ? findsNothing : findsOneWidget,
      );
      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull,
      );

      request.value = null;
      await tester.pumpAndSettle();
      final create = find.text('Create account');
      await tester.ensureVisible(create);
      await tester.pump();
      await tester.tap(create);
      await tester.pump();
      expect(request.value, 'register');
      expect(find.text('Creating account…'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
