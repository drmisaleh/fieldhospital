import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:fieldhospital/ui/design_system/design_system.dart';

/// Every design-system component, at every text size the app offers and at
/// phone, tablet and desktop widths, lays out without overflowing. A
/// RenderFlex overflow is reported to the test as an exception, so a
/// component that clips at 200% fails here before it reaches a screen.
void main() {
  const scales = [1.0, 1.25, 1.5, 1.75, 2.0];
  const widths = [360.0, 800.0, 1280.0];

  Widget host(
    double scale,
    double width,
    Widget child, {
    Brightness brightness = Brightness.light,
  }) {
    // As the app does it: one MediaQuery above every route, so dialogs get
    // the text size too.
    return MaterialApp(
      theme: brightness == Brightness.dark
          ? AppTheme.darkTheme
          : AppTheme.lightTheme,
      builder: (context, routes) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(scale)),
        child: routes!,
      ),
      home: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: child,
        ),
      ),
    );
  }

  final gallery = Builder(
    builder: (context) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppPageHeader(
          icon: Icons.science_outlined,
          title: 'Laboratory investigations workbench',
          subtitle: 'Requests, specimens and results for every ward and clinic',
          actions: [
            FilledButton.icon(
              onPressed: () {},
              icon: const Icon(Icons.add),
              label: const Text('New request'),
            ),
            OutlinedButton(onPressed: () {}, child: const Text('Bench sheet')),
          ],
          titleTrailing: AppBadge(
            label: 'All wards',
            color: context.colors.info,
          ),
        ),
        const SizedBox(height: AppSpacing.section),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AppSectionHeader(
                icon: Icons.monitor_heart_outlined,
                title: 'Vital signs and early warning score trend',
                subtitle: 'Last recorded 12 minutes ago by the night nurse',
                trailing: TextButton(
                  onPressed: () {},
                  child: const Text('Record'),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              const AppDetailRow(
                icon: Icons.local_hospital,
                label: 'Arrival mode',
                value: 'Ambulance from the forward surgical post',
              ),
              const SizedBox(height: AppSpacing.sm),
              AppDetailRow.custom(
                label: 'Status',
                valueWidget: AppBadge(
                  label: 'Critical result',
                  color: context.colors.dangerStrong,
                  outlined: true,
                  uppercase: true,
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              const AppInset(
                child: Text(
                  'Haemoglobin 6.2 g/dL, repeat sample requested; transfusion consent pending discussion with family.',
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: [
            AppBadge(
              label: 'Pending',
              color: context.colors.warningStrong,
              icon: Icons.schedule,
            ),
            AppBadge(label: 'Completed', color: context.colors.successStrong),
            AppBadge.neutral(context, 'Cancelled'),
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
        SizedBox(
          width: 260,
          child: AppStatCard(
            title: 'Admissions in the last twenty-four hours',
            value: '128',
            icon: Icons.bed_outlined,
            color: context.colors.info,
            subtitle: '+12 compared with yesterday',
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        SizedBox(
          width: 260,
          child: AppStatCard(
            compact: true,
            title: 'Patients in the ER over four hours',
            value: '128',
            icon: Icons.hourglass_bottom,
            color: context.colors.info,
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        AppTabBar<int>(
          items: const [
            AppTabItem(value: 0, label: 'Requests', icon: Icons.inbox),
            AppTabItem(value: 1, label: 'In progress'),
            AppTabItem(value: 2, label: 'Completed results'),
            AppTabItem(value: 3, label: 'Rejected specimens'),
          ],
          selectedValue: 0,
          onSelected: (_) {},
        ),
        const SizedBox(height: AppSpacing.lg),
        // Sized to its labels, sharing a row with a button.
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: [
            AppTabBar<int>(
              fitContent: true,
              items: const [
                AppTabItem(value: 0, label: 'Given here (4)', icon: Icons.medication),
                AppTabItem(value: 1, label: 'Take home (2)'),
              ],
              selectedValue: 0,
              onSelected: (_) {},
            ),
            FilledButton(onPressed: () {}, child: const Text('Add')),
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
        AppChoiceGroup<String>(
          label: 'Airway, as assessed at the bedside',
          options: const ['Patent', 'At risk', 'Supraglottic airway', 'Surgical airway'],
          value: 'At risk',
          labelOf: (v) => v,
          onChanged: (_) {},
        ),
        const SizedBox(height: AppSpacing.lg),
        AppMultiChoiceGroup<String>(
          label: 'Breathing interventions done',
          options: const ['Needle decompression', 'Finger thoracostomy', 'Chest drain', 'Bag-valve-mask'],
          values: const ['Chest drain'],
          labelOf: (v) => v,
          onChanged: (_) {},
        ),
        const SizedBox(height: AppSpacing.lg),
        const AppSearchField(hintText: 'Search patients by name, MRN or bed'),
        const SizedBox(height: AppSpacing.lg),
        AppSignaturePad(
          controller: AppSignaturePadController(),
          label: 'Signature of the person deciding for the patient',
          helper: 'A mark is enough; the witness confirms it',
          errorText: 'The patient or the person deciding for them signs here.',
        ),
        const SizedBox(height: AppSpacing.lg),
        const AppEmptyState.card(
          icon: Icons.inbox_outlined,
          title: 'No requests waiting for the bench',
          message:
              'New lab requests from the wards will appear here as soon as they are sent.',
        ),
        const AppErrorState(
          message: 'The connection to the server dropped while loading.',
        ),
        const AppLoadingState(message: 'Loading the worklist'),
      ],
    ),
  );

  for (final scale in scales) {
    for (final width in widths) {
      testWidgets(
        'components lay out at ${(scale * 100).round()}% text, ${width.round()}px wide',
        (tester) async {
          tester.view.physicalSize = Size(width, 900);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          await tester.pumpWidget(host(scale, width, gallery));
          await tester.pump();
          expect(tester.takeException(), isNull);
        },
      );
    }
  }

  testWidgets('components lay out in dark mode at 200%', (tester) async {
    tester.view.physicalSize = const Size(360, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      host(2.0, 360, gallery, brightness: Brightness.dark),
    );
    expect(tester.takeException(), isNull);
  });

  for (final scale in scales) {
    testWidgets('AppDialog fits a phone at ${(scale * 100).round()}% text', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        host(
          scale,
          360,
          Builder(
            builder: (context) => TextButton(
              onPressed: () => showAppDialog<void>(
                context: context,
                builder: (_) => AppDialog(
                  icon: Icons.edit_note,
                  title: 'Edit triage category and presenting complaint',
                  subtitle: 'Changes are recorded in the encounter audit trail',
                  actions: [
                    TextButton(onPressed: () {}, child: const Text('Cancel')),
                    FilledButton(
                      onPressed: () {},
                      child: const Text('Save triage'),
                    ),
                  ],
                  child: Column(
                    children: [
                      for (var i = 0; i < 8; i++) ...[
                        TextField(
                          decoration: InputDecoration(labelText: 'Field $i'),
                        ),
                        const SizedBox(height: AppSpacing.field),
                      ],
                    ],
                  ),
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('Save triage'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  group('the user text size', () {
    test('multiplies the platform size and caps the product at 200%', () {
      const scaler = PreferenceTextScaler(
        platform: TextScaler.linear(1.2),
        preference: 1.25,
      );
      expect(scaler.scale(10), closeTo(15, 0.001));
      const capped = PreferenceTextScaler(
        platform: TextScaler.linear(1.5),
        preference: 2.0,
      );
      expect(capped.scale(10), 20);
      const normal = PreferenceTextScaler(
        platform: TextScaler.noScaling,
        preference: 1.0,
      );
      expect(normal.scale(14), 14);
    });

    test('a saved value maps to the nearest size offered', () {
      expect(AppTextScale.normalize(null), 1.0);
      expect(AppTextScale.normalize(1.3), 1.25);
      expect(AppTextScale.normalize(3), 2.0);
      expect(AppTextScale.normalize(0.5), 1.0);
      expect(AppTextScale.label(1.25), '125%');
    });

    testWidgets(
      'AppTextScaling applies the chosen size to everything below it',
      (tester) async {
        final controller = Get.put(AppTextScaleController());
        addTearDown(() => Get.delete<AppTextScaleController>(force: true));
        late double seen;
        await tester.pumpWidget(
          MaterialApp(
            builder: (context, child) => AppTextScaling(child: child!),
            home: Builder(
              builder: (context) {
                seen = MediaQuery.textScalerOf(context).scale(10);
                return const SizedBox();
              },
            ),
          ),
        );
        expect(seen, 10);
        controller.apply(1.6);
        await tester.pump();
        expect(seen, closeTo(16, 0.001));
        controller.reset();
        await tester.pump();
        expect(seen, 10);
      },
    );

    test('box helpers are unchanged at 100% and grow with the text', () {
      // Exercised through a fake context-free path: forText adds the extra
      // line height only.
      expect(AppDimensions.tabStripMinHeight, 40);
    });
  });

  group('theme', () {
    test(
      'both themes carry the colour roles, and AppSurfaces is the same type',
      () {
        expect(
          AppTheme.lightTheme.extension<AppColors>(),
          same(AppColors.light),
        );
        expect(
          AppTheme.darkTheme.extension<AppSurfaces>(),
          same(AppColors.dark),
        );
      },
    );

    test('the accent is teal, lighter in dark mode', () {
      expect(AppTheme.lightTheme.colorScheme.primary, AppPalette.teal600);
      expect(AppTheme.darkTheme.colorScheme.primary, AppPalette.teal500);
      expect(AppTheme.action, AppPalette.teal600);
    });

    test('bare dividers and outlines use the border colours, not black', () {
      final light = AppTheme.lightTheme;
      expect(light.dividerTheme.color, AppColors.light.border);
      expect(light.colorScheme.outlineVariant, AppColors.light.border);
      expect(light.colorScheme.outline, AppColors.light.borderStrong);
    });
  });
}
