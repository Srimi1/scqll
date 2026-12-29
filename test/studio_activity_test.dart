import 'package:flowframe/studio_activity.dart';
import 'package:flowframe/ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final reduced in [false, true]) {
    testWidgets(
      'activities stack across routes on a small phone, reduced motion $reduced',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(320, 568);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        await tester.pumpWidget(
          MaterialApp(
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                disableAnimations: reduced,
                textScaler: const TextScaler.linear(1.3),
              ),
              child: StudioActivity(child: child!),
            ),
            home: Builder(
              builder: (context) => Scaffold(
                body: Column(
                  children: [
                    const ActivityButton(),
                    TextButton(
                      onPressed: () => Navigator.of(context).push<void>(
                        MaterialPageRoute(
                          builder: (context) => Scaffold(
                            appBar: AppBar(title: const Text('Nested')),
                            body: Column(
                              children: [
                                TextButton(
                                  onPressed: () =>
                                      message(context, 'First notice'),
                                  child: const Text('Notify one'),
                                ),
                                TextButton(
                                  onPressed: () =>
                                      message(context, 'Second notice'),
                                  child: const Text('Notify two'),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      child: const Text('Nested route'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Nested route'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Notify one'));
        await tester.pumpAndSettle();
        expect(find.text('First notice'), findsOneWidget);

        await tester.tap(find.text('Notify two'));
        await tester.pumpAndSettle();
        expect(find.text('Second notice'), findsOneWidget);
        expect(find.text('First notice'), findsNothing);
        await tester.tap(find.text('Second notice'));
        await tester.pumpAndSettle();
        expect(find.text('Activity'), findsOneWidget);
        expect(find.text('First notice'), findsOneWidget);
        expect(find.text('Second notice'), findsOneWidget);
        await tester.tap(find.text('Close'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Notify two'));
        await tester.pump(const Duration(seconds: 7));
        await tester.pumpAndSettle();
        expect(find.text('Second notice'), findsNothing);
        await tester.pageBack();
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Activity notifications'));
        await tester.pumpAndSettle();
        expect(find.text('First notice'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
