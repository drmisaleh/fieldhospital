import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../app/routes/app_links.dart';
import '../../../../app/routes/app_routes.dart';
import '../../../../data/models/app_permissions.dart';
import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/models/clinical_service.dart';
import '../../../../data/models/radiology_worklist.dart';
import '../../../../data/services/database_service.dart';
import '../../../design_system/design_system.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../patient/controllers/patient_controller.dart';
import '../../patient/widgets/schedule_study_dialog.dart';
import '../../radiology/widgets/imaging_catalog_panel.dart';
import '../../radiology/widgets/imaging_findings_dialogs.dart';
import '../../radiology/widgets/imaging_order_actions.dart';
import '../../radiology/widgets/radiology_request_card.dart';
import '../../workspace/widgets/remembers_portal_view.dart';
import '../controllers/dashboard_controller.dart';

/// The radiology portal: each imaging order where its study is done
/// (imaging_studies, 20261224300000). The radiographers' department list
/// and portable round, the doctors' ultrasound, the studies referred to
/// another hospital, what was completed on a day, and the study catalog.
///
/// It was one list of every imaging order, ultrasound and CT included, all
/// of it the radiographers' to schedule and report.
class RadiologyPortalTab extends StatefulWidget {
  const RadiologyPortalTab({super.key});

  @override
  State<RadiologyPortalTab> createState() => _RadiologyPortalTabState();
}

class _RadiologyPortalTabState extends State<RadiologyPortalTab> with RemembersPortalView {
  final DashboardController dashCtrl = Get.find<DashboardController>();
  final PatientController patientCtrl = Get.find<PatientController>();

  late RadiologyView _view = _views.first;
  DateTime _day = DateTime.now();

  /// The day's completed and cancelled studies, read for whichever day is
  /// shown: the live worklist holds only the last few days.
  List<RadiologyActionOrder> _done = const [];
  bool _doneLoading = false;
  String? _doneError;
  int _doneRequest = 0;

  static final _firstDay = DateTime(2020);

  /// [d], kept to a day the record can hold: none before 2020, none to come.
  static DateTime _clampDay(DateTime d) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(d.year, d.month, d.day);
    if (day.isBefore(_firstDay)) return _firstDay;
    return day.isAfter(today) ? today : day;
  }

  Future<void> _loadDone() async {
    final request = ++_doneRequest;
    final from = DateTime(_day.year, _day.month, _day.day);
    setState(() {
      _doneLoading = true;
      _doneError = null;
    });
    try {
      final rows = await Get.find<DatabaseService>().getRadiologyDoneBetween(from, from.add(const Duration(days: 1)));
      if (!mounted || request != _doneRequest) return;
      setState(() {
        _done = rows;
        _doneLoading = false;
      });
    } catch (e) {
      if (!mounted || request != _doneRequest) return;
      setState(() {
        _doneLoading = false;
        _doneError = e is StateError ? e.message : '$e';
      });
    }
  }
  final _searchCtrl = TextEditingController();
  String _query = '';
  bool _urlRead = false;

  bool _can(String permission) =>
      Get.isRegistered<AuthController>() && Get.find<AuthController>().can(permission);

  /// The views this user has a use for: the doctors' ultrasound only to
  /// whoever performs it, and the radiographers' lists only to radiology. A
  /// doctor who performs ultrasound opens the portal for that alone.
  List<RadiologyView> get _views {
    final radiology = _can(AppPermissions.accessRadiologyPortal);
    return [
      for (final v in RadiologyView.values)
        if (switch (v) {
          RadiologyView.department || RadiologyView.portable => radiology,
          RadiologyView.ultrasound => _can(AppPermissions.performUltrasound),
          _ => true,
        })
          v,
    ];
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_urlRead) return;
    _urlRead = true;
    // The search box is not in the URL: it is usually a patient's name.
    _searchCtrl.text = portalMemory.search;
    _query = portalMemory.search.trim();
    try {
      final q = GoRouterState.of(context).uri.queryParameters;
      // Before the views, a link said scope=allPending or status=completed.
      final asked = q['status'] == 'completed'
          ? RadiologyView.completed
          : q['view'] == null
              ? _views.first
              : RadiologyView.fromSlug(q['view']);
      _view = _views.contains(asked) ? asked : _views.first;
      if (DateTime.tryParse(q['date'] ?? '') case final d?) _day = _clampDay(d);
    } catch (_) {}
    if (_view == RadiologyView.completed) WidgetsBinding.instance.addPostFrameCallback((_) => _loadDone());
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _show(RadiologyView view, {DateTime? day}) {
    setState(() {
      _view = view;
      if (day != null) _day = _clampDay(day);
    });
    if (view == RadiologyView.completed) _loadDone();
    try {
      context.replace(Uri(path: Routes.RADIOLOGY_PORTAL, queryParameters: {
        'view': _view.slug,
        if (_view == RadiologyView.completed) 'date': DateFormat('yyyy-MM-dd').format(_day),
      }).toString());
    } catch (_) {}
  }

  Future<void> _pickDay() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _clampDay(_day),
      firstDate: _firstDay,
      lastDate: DateTime.now(),
    );
    if (picked != null) _show(RadiologyView.completed, day: picked);
  }

  ClinicalService _encounterOf(RadiologyActionOrder o) =>
      dashCtrl.allEncounters.firstWhereOrNull((e) => e.id == o.encounterId) ??
      ClinicalService(id: o.encounterId, patientId: o.patientId, type: ServiceType.opd, timestamp: o.createdAt);

  bool _matches(RadiologyActionOrder o, String q) {
    if (q.isEmpty) return true;
    final patient = patientCtrl.patients.firstWhereOrNull((p) => p.id == o.patientId);
    return [
      o.title,
      patient?.name ?? '',
      patient?.mrn ?? '',
      _encounterOf(o).visitId ?? '',
      o.referralFacility ?? '',
    ].any((s) => s.toLowerCase().contains(q));
  }

  /// The radiographer writes the report on the report page. A patient not
  /// yet in the list is read by the page itself: the button used to do
  /// nothing at all.
  void _openReport(RadiologyActionOrder o) {
    final patient = patientCtrl.patients.firstWhereOrNull((p) => p.id == o.patientId);
    context.push('${Routes.RADIOLOGY_PORTAL}/${o.id}', extra: {
      'patient': ?patient,
      'encounter': _encounterOf(o),
      'existingRequest': o,
      'isRequestingMode': false,
    });
  }

  /// A bedside study is booked for a time, which the ward then sees.
  Future<void> _book(RadiologyActionOrder o) async {
    final at = await ScheduleStudyDialog.show(context, orderTitle: o.title);
    if (at == null) return;
    try {
      await Get.find<DatabaseService>().updateActionStatus(
        collectionName: ActionCategory.radiology.collectionName,
        actionId: o.id,
        newStatus: 'scheduled',
        scheduledAt: at,
      );
      AppToast.success('Booked', '${o.title} for ${DateFormat('EEE d MMM HH:mm').format(at)}');
    } catch (e) {
      AppToast.error('Not booked', e is StateError ? e.message : '$e');
    }
  }

  List<Widget> _actionsFor(RadiologyActionOrder o) {
    final patient = patientCtrl.patients.firstWhereOrNull((p) => p.id == o.patientId);
    final mayRefer = _can(AppPermissions.createClinicalPlan) || _can(AppPermissions.uploadImaging);
    final open = RadiologyWorklist.isOpen(o);
    return [
      if (_can(AppPermissions.viewPatientChart))
        TextButton.icon(
          key: Key('radiology-chart-${o.id}'),
          icon: const Icon(LucideIcons.arrowUpRight, size: AppDimensions.iconSm),
          label: const Text('Open chart'),
          onPressed: () => context.go(AppLinks.encounter(o.encounterId)),
        ),
      if (open && o.isReferral && mayRefer) ...[
        if (!o.isReferredOut)
          FilledButton.icon(
            key: Key('radiology-refer-${o.id}'),
            icon: const Icon(LucideIcons.truck, size: AppDimensions.iconSm),
            label: const Text('Refer out'),
            onPressed: () => referImagingOrder(context, o, patient: patient),
          )
        else ...[
          OutlinedButton(
            key: Key('radiology-letter-${o.id}'),
            onPressed: () => printImagingReferral(
              o,
              patient: patient,
              facility: o.referralFacility ?? 'Receiving hospital',
              appointmentAt: o.appointmentAt,
            ),
            child: const Text('Print letter'),
          ),
          FilledButton(
            key: Key('radiology-outside-report-${o.id}'),
            onPressed: () => enterOutsideImagingReport(context, o),
            child: const Text('Enter outside report'),
          ),
        ],
      ],
      if (open && !o.isReferral && o.isDoctorPerformed && mayReportUltrasound(_can))
        FilledButton(
          key: Key('radiology-record-us-${o.id}'),
          onPressed: () => reportUltrasound(context, o),
          child: const Text('Record findings'),
        ),
      if (open && o.isRadiographerWork) ...[
        // Booked, or booked again when the time is missed or moved.
        if (o.portable && (_can(AppPermissions.uploadImaging) || _can(AppPermissions.createClinicalPlan)))
          OutlinedButton.icon(
            key: Key(o.isBooked ? 'radiology-rebook-${o.id}' : 'radiology-book-${o.id}'),
            icon: const Icon(LucideIcons.calendarClock, size: AppDimensions.iconSm),
            label: Text(o.isBooked ? 'Rebook' : 'Book'),
            onPressed: () => _book(o),
          ),
        if (_can(AppPermissions.uploadImaging))
          FilledButton(
            key: Key('radiology-write-report-${o.id}'),
            onPressed: () => _openReport(o),
            child: const Text('Write report'),
          ),
      ],
      // A report already written is opened again to correct it, or to see
      // what was attached to it.
      if (o.isCompleted && o.isRadiographerWork && _can(AppPermissions.uploadImaging))
        OutlinedButton(
          key: Key('radiology-open-report-${o.id}'),
          onPressed: () => _openReport(o),
          child: const Text('Open report'),
        ),
    ];
  }

  String _emptyText(RadiologyView v) => switch (v) {
        RadiologyView.department => 'No department studies are waiting.',
        RadiologyView.portable => 'No bedside studies are waiting.',
        RadiologyView.ultrasound => 'No ultrasound is waiting for a doctor.',
        RadiologyView.referrals => 'No study is waiting to be referred or reported.',
        RadiologyView.completed => 'No study was completed on ${DateFormat('EEE d MMM yyyy').format(_day)}.',
        RadiologyView.catalog => '',
      };

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final orders = dashCtrl.allRadiologyRequests.toList();
      final counts = RadiologyWorklist.counts(orders);
      final q = _query.toLowerCase();
      final views = _views;
      // The view chosen, unless whoever is signed in now may not see it - a
      // badge switch keeps the portal open - when it is their first.
      final view = views.contains(_view) ? _view : views.first;
      // The day's record: what was read for it, with anything finished since
      // from the live worklist.
      final source = view == RadiologyView.completed
          ? {for (final o in _done) o.id: o, for (final o in orders) o.id: o}.values
          : orders;
      final shown = RadiologyWorklist.of(source, view, day: _day).where((o) => _matches(o, q)).toList();
      final error = view == RadiologyView.completed ? _doneError : dashCtrl.radiologyError.value;
      final loading = view == RadiologyView.completed
          ? _doneLoading && shown.isEmpty
          : !dashCtrl.radiologyLoaded.value;

      final top = <Widget>[
        AppPageHeader(
          title: 'Radiology Portal',
          subtitle: view == RadiologyView.catalog
              ? 'The imaging studies that may be ordered, and where each is done.'
              : 'Imaging across the hospital: in the department, at the bedside, by doctors, and referred out.',
          icon: LucideIcons.scanLine,
        ),
        const SizedBox(height: AppSpacing.lg),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: AppTabBar<RadiologyView>(
            tabKey: const Key('radiology-view'),
            isScrollable: true,
            selectedValue: view,
            items: [
              for (final v in views)
                AppTabItem(
                  value: v,
                  label: v.label,
                  customTab: Text(
                    v == RadiologyView.completed || v == RadiologyView.catalog
                        ? v.label
                        : '${v.label} · ${counts[v] ?? 0}',
                    key: Key('radiology-view-${v.slug}'),
                  ),
                ),
            ],
            onSelected: _show,
          ),
        ),
        if (view != RadiologyView.catalog) ...[
          const SizedBox(height: AppSpacing.md),
          Wrap(
            spacing: AppSpacing.md,
            runSpacing: AppSpacing.sm,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: AppDimensions.scaled(context, 420)),
                child: AppSearchField(
                  controller: _searchCtrl,
                  hintText: 'Search patient, record number, study or hospital',
                  onChanged: (v) {
                    portalMemory.search = v;
                    setState(() => _query = v.trim());
                  },
                ),
              ),
              if (view == RadiologyView.completed)
                OutlinedButton.icon(
                  key: const Key('radiology-day'),
                  icon: const Icon(LucideIcons.calendar, size: AppDimensions.iconSm),
                  label: Text(DateFormat('EEE d MMM yyyy').format(_day)),
                  onPressed: _pickDay,
                ),
            ],
          ),
        ],
        const SizedBox(height: AppSpacing.lg),
      ];

      final Widget body;
      if (view == RadiologyView.catalog) {
        body = const SliverToBoxAdapter(child: ImagingCatalogPanel());
      } else if (error != null) {
        body = SliverToBoxAdapter(
          child: AppErrorState(
            key: const Key('radiology-worklist-error'),
            title: 'The imaging worklist could not be loaded',
            message: error,
            onRetry: view == RadiologyView.completed ? _loadDone : dashCtrl.retryRadiologyRequests,
          ),
        );
      } else if (loading) {
        body = const SliverToBoxAdapter(
          child: AppLoadingState(
            key: Key('radiology-worklist-loading'),
            message: 'Loading the imaging worklist…',
          ),
        );
      } else if (shown.isEmpty) {
        body = SliverToBoxAdapter(
          child: AppEmptyState.card(
            key: const Key('radiology-empty'),
            icon: LucideIcons.scanLine,
            title: q.isEmpty ? _emptyText(view) : 'No study matches "$_query".',
          ),
        );
      } else {
        body = SliverList.builder(
          itemCount: shown.length,
          itemBuilder: (_, i) {
            final o = shown[i];
            return Padding(
              key: ValueKey(o.id),
              padding: const EdgeInsets.only(bottom: AppSpacing.sm),
              child: RadiologyRequestCard(
                order: o,
                encounter: _encounterOf(o),
                patient: patientCtrl.patients.firstWhereOrNull((p) => p.id == o.patientId),
                actions: _actionsFor(o),
              ),
            );
          },
        );
      }

      return CustomScrollView(
        controller: rememberedScroll('page'),
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(AppSpacing.xl, AppSpacing.xl, AppSpacing.xl, 0),
            sliver: SliverList.list(children: top),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(AppSpacing.xl, 0, AppSpacing.xl, AppSpacing.xl),
            sliver: body,
          ),
        ],
      );
    });
  }
}
