import 'dart:typed_data';

import 'package:billing_app/core/data/hive_database.dart';
import 'package:billing_app/core/theme/app_theme.dart';
import 'package:billing_app/core/theme/pos_colors.dart';
import 'package:billing_app/core/widgets/theme_reveal.dart';
import 'package:billing_app/core/widgets/ui/app_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';

void main() {
  test('theme colours blend between light and dark', () {
    const light = PosColors.light;
    const dark = PosColors.dark;
    final mid = light.lerp(dark, 0.5);
    expect(mid.panel, Color.lerp(light.panel, dark.panel, 0.5));
    expect(mid.isDark, isTrue);
    expect(light.lerp(dark, 0.2).isDark, isFalse);
    expect(light.lerp(null, 0.5), same(light));
    expect(AppTheme.darkTheme.extension<PosColors>(), same(dark));
    expect(AppTheme.lightTheme.extension<PosColors>(), same(light));
  });

  testWidgets('cards slide in one after another, then stay put',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: EntranceScope(
        child: Column(children: [
          SectionCard(child: Text('First')),
          SectionCard(child: Text('Second')),
        ]),
      ),
    ));
    double opacityOf(String text) => tester
        .widget<Opacity>(find
            .ancestor(of: find.text(text), matching: find.byType(Opacity))
            .first)
        .opacity;

    await tester.pump(const Duration(milliseconds: 60));
    final first = opacityOf('First');
    final second = opacityOf('Second');
    expect(first, greaterThan(second));
    await tester.pumpAndSettle();
    expect(opacityOf('First'), 1);
    expect(opacityOf('Second'), 1);
  });

  testWidgets('no entrance motion when the phone asks for less motion',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: true),
        child: EntranceScope(child: SectionCard(child: Text('Card'))),
      ),
    ));
    expect(find.ancestor(of: find.text('Card'), matching: find.byType(Opacity)),
        findsNothing);
  });

  testWidgets('amounts count up to their value', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: AnimatedAmount(value: 1000, format: (v) => v.round().toString()),
    ));
    await tester.pump(const Duration(milliseconds: 200));
    final mid = int.parse(tester.widget<Text>(find.byType(Text)).data!);
    expect(mid, inExclusiveRange(0, 1000));
    await tester.pumpAndSettle();
    expect(find.text('1000'), findsOneWidget);
  });

  testWidgets('tabs fade through and keep their state', (tester) async {
    var index = 0;
    late StateSetter set;
    await tester.pumpWidget(MaterialApp(
      home: StatefulBuilder(builder: (context, setState) {
        set = setState;
        return FadeThroughTabs(
          currentIndex: index,
          children: const [
            _Counter(key: ValueKey('a'), label: 'A'),
            _Counter(key: ValueKey('b'), label: 'B'),
          ],
        );
      }),
    ));
    await tester.tap(find.text('A 0'));
    await tester.pump();
    expect(find.text('A 1'), findsOneWidget);
    expect(find.text('B 0'), findsNothing);

    set(() => index = 1);
    await tester.pump(const Duration(milliseconds: 50));
    // Both are on screen while the old tab fades out.
    expect(find.text('A 1'), findsOneWidget);
    expect(find.text('B 0'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.text('A 1'), findsNothing);

    set(() => index = 0);
    await tester.pumpAndSettle();
    expect(find.text('A 1'), findsOneWidget, reason: 'state kept');
  });

  testWidgets('the sun/moon switch changes the theme', (tester) async {
    final box = await tester.runAsync(
        () => Hive.openBox(HiveDatabase.settingsBoxName, bytes: Uint8List(0)));
    await tester.pumpWidget(ThemeReveal(
      child: ValueListenableBuilder(
        valueListenable: box!.listenable(keys: ['dark_mode']),
        builder: (context, b, _) {
          final dark = b.get('dark_mode', defaultValue: false) as bool;
          return MaterialApp(
            theme: AppTheme.lightTheme,
            darkTheme: AppTheme.darkTheme,
            themeMode: dark ? ThemeMode.dark : ThemeMode.light,
            home: Scaffold(
              body: Center(
                child: Builder(
                  builder: (context) => ThemeToggle(
                    dark: dark,
                    onTap: () =>
                        setDarkMode(context, !dark, origin: centreOf(context)),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    ));
    expect(Theme.of(tester.element(find.byType(ThemeToggle))).brightness,
        Brightness.light);
    await tester.tap(find.byType(ThemeToggle));
    await tester.pumpAndSettle(const Duration(milliseconds: 50));
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();
    expect(box.get('dark_mode'), isTrue);
    expect(Theme.of(tester.element(find.byType(ThemeToggle))).brightness,
        Brightness.dark);
    expect(
        PosColors.of(tester.element(find.byType(ThemeToggle))), PosColors.dark);

    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() => box.close());
  });
}

class _Counter extends StatefulWidget {
  final String label;

  const _Counter({super.key, required this.label});

  @override
  State<_Counter> createState() => _CounterState();
}

class _CounterState extends State<_Counter> {
  int _n = 0;

  @override
  Widget build(BuildContext context) => Center(
        child: TextButton(
          onPressed: () => setState(() => _n++),
          child: Text('${widget.label} $_n'),
        ),
      );
}
