import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/lab_draw_schedule.dart' show onHospitalClock;
import 'package:icrc_fieldhospital/data/models/outpatient_clinic.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';

/// The hue an outpatient visit's state is shown in.
Color opdVisitStateHue(AppColors colors, OpdVisitState state) => switch (state) {
      OpdVisitState.booked => colors.info,
      OpdVisitState.waiting => colors.warningStrong,
      OpdVisitState.ready => colors.infoStrong,
      OpdVisitState.inConsultation => colors.accent,
      OpdVisitState.done => colors.successStrong,
      OpdVisitState.noShow => colors.dangerStrong,
      OpdVisitState.cancelled => colors.textMuted,
    };

IconData opdVisitStateIcon(OpdVisitState state) => switch (state) {
      OpdVisitState.booked => LucideIcons.calendarClock,
      OpdVisitState.waiting => LucideIcons.hourglass,
      OpdVisitState.ready => LucideIcons.bellRing,
      OpdVisitState.inConsultation => LucideIcons.stethoscope,
      OpdVisitState.done => LucideIcons.check,
      OpdVisitState.noShow => LucideIcons.userX,
      OpdVisitState.cancelled => LucideIcons.ban,
    };

/// An outpatient visit's state as a pill.
class OpdVisitStateBadge extends StatelessWidget {
  final OpdVisitState state;

  const OpdVisitStateBadge({super.key, required this.state});

  @override
  Widget build(BuildContext context) => AppBadge(
        label: state.label,
        color: opdVisitStateHue(context.colors, state),
        icon: opdVisitStateIcon(state),
      );
}

/// The order a clinic works its list in: who is with a clinician, who is
/// roomed and ready for one, who has waited longest, who is still to come,
/// then what is finished.
int _queueRank(OpdVisitState s) => switch (s) {
      OpdVisitState.inConsultation => 0,
      OpdVisitState.ready => 1,
      OpdVisitState.waiting => 2,
      OpdVisitState.booked => 3,
      OpdVisitState.done => 4,
      OpdVisitState.noShow => 5,
      OpdVisitState.cancelled => 6,
    };

/// Urgent, then priority, then routine (20261223200005).
int _priorityRank(ClinicalService v) => switch (v.opdPriority) {
      OpdPriority.urgent => 0,
      OpdPriority.priority => 1,
      null => 2,
    };

int compareOpdQueue(ClinicalService a, ClinicalService b) {
  final r = _queueRank(a.opdState).compareTo(_queueRank(b.opdState));
  if (r != 0) return r;
  // Within those still to be seen, the urgent first: the febrile child used
  // to wait behind every routine follow-up that came before them.
  if (a.opdState == OpdVisitState.booked ||
      a.opdState == OpdVisitState.waiting ||
      a.opdState == OpdVisitState.ready) {
    final p = _priorityRank(a).compareTo(_priorityRank(b));
    if (p != 0) return p;
  }
  // Finished visits latest first; everything else in arrival or booking order.
  if (a.opdState == OpdVisitState.done) {
    return b.dischargeDateTime!.compareTo(a.dischargeDateTime!);
  }
  // Ready the longest first: the doctor takes them in the order roomed.
  if (a.opdState == OpdVisitState.ready) {
    return a.readyAt!.compareTo(b.readyAt!);
  }
  return a.timestamp.compareTo(b.timestamp);
}

/// The next patient a clinician should take from [visits]: the one ready
/// the longest, else the one waiting the longest. Null when nobody is.
///
/// With [me], the clinician's own patients first, then those nobody is
/// attending, then the rest: in a clinic of three doctors, Call Next used
/// to hand one doctor the patient booked with another.
ClinicalService? nextOpdPatient(Iterable<ClinicalService> visits, {String? me}) {
  int whose(ClinicalService v) => me == null
      ? 0
      : v.attendingId == me
          ? 0
          : v.attendingId == null
              ? 1
              : 2;
  final queue = visits
      .where((v) =>
          v.opdState == OpdVisitState.ready || v.opdState == OpdVisitState.waiting)
      .toList()
    ..sort((a, b) {
      final w = whose(a).compareTo(whose(b));
      return w != 0 ? w : compareOpdQueue(a, b);
    });
  return queue.firstOrNull;
}

/// The visits a board shows for the days [from] (inclusive) to [to]
/// (exclusive), in queue order. [dayOf] is the hospital's day of a moment.
///
/// With [keepStillHere] - today's queue - a patient still waiting, ready or
/// in consultation from an earlier day is kept on it: checked in at 23:40,
/// or a consultation nobody signed off, they used to drop off the board at
/// midnight, out of every count and of Call Next.
List<ClinicalService> opdVisitsOnBoard(
  Iterable<ClinicalService> visits, {
  required DateTime from,
  required DateTime to,
  required DateTime Function(DateTime) dayOf,
  bool keepStillHere = false,
}) =>
    visits.where((e) {
      final day = dayOf(e.timestamp);
      if (!day.isBefore(from) && day.isBefore(to)) return true;
      return keepStillHere &&
          day.isBefore(from) &&
          opdArrivedStates.contains(e.opdState);
    }).toList()
      ..sort(compareOpdQueue);

/// How calling a patient in went.
enum OpdCallIn { called, takenByOthers, failed }

/// Calls [visit] in (set_opd_visit_state), from the state the board showed.
/// [OpdCallIn.takenByOthers] when it moved meanwhile - another clinician
/// called the patient first - which the caller answers by taking the next
/// patient, not by an error; any other refusal is shown.
Future<OpdCallIn> callOpdPatientIn(ClinicalService visit) async {
  try {
    await Get.find<PatientController>().patientRepo.setOpdVisitState(
      visit.id,
      OpdVisitState.inConsultation,
      expected: visit.opdState,
    );
    return OpdCallIn.called;
  } on OpdVisitMoved {
    return OpdCallIn.takenByOthers;
  } catch (e) {
    AppToast.error('Not Called In', '$e'.replaceFirst('Bad state: ', ''));
    return OpdCallIn.failed;
  }
}

/// Bookings nobody kept that nobody has dealt with: no-shows that are still
/// the patient's latest visit at that clinic - not rebooked, not closed
/// (a closed one is cancelled, no longer a no-show). Only those booked
/// after [since], when given. Most recently missed first.
///
/// A later visit that was cancelled - booked in error, opened in error - is
/// no rebooking: the patient stays on the list to be followed up.
List<ClinicalService> missedOpdVisits(
  Iterable<ClinicalService> opdVisits, {
  DateTime? since,
}) {
  final all = opdVisits.toList();
  final missed = all.where((v) {
    if (v.opdState != OpdVisitState.noShow) return false;
    if (since != null && v.timestamp.isBefore(since)) return false;
    return !all.any((w) =>
        w.id != v.id &&
        w.patientId == v.patientId &&
        w.clinicId == v.clinicId &&
        w.opdState != OpdVisitState.cancelled &&
        w.timestamp.isAfter(v.timestamp));
  }).toList()
    ..sort((a, b) => b.timestamp.compareTo(a.timestamp));
  return missed;
}

/// How a wait stands against the clinic's limits.
enum OpdWaitLevel { ok, long, tooLong }

/// How [visit]'s wait stands against its clinic's [limits]: waiting since
/// arrival, or ready for the doctor since roomed. Anything else is not
/// waiting.
OpdWaitLevel opdWaitLevel(
  ClinicalService visit, {
  DateTime? now,
  OpdWaitLimits limits = OpdWaitLimits.standard,
}) {
  final at = now ?? DateTime.now();
  final (since, long, tooLong) = switch (visit.opdState) {
    OpdVisitState.waiting => (visit.timestamp, limits.waitLong, limits.waitTooLong),
    OpdVisitState.ready => (visit.readyAt!, limits.readyLong, limits.readyTooLong),
    _ => (at, Duration.zero, Duration.zero),
  };
  if (long == Duration.zero) return OpdWaitLevel.ok;
  final waited = at.difference(since);
  if (waited >= tooLong) return OpdWaitLevel.tooLong;
  if (waited >= long) return OpdWaitLevel.long;
  return OpdWaitLevel.ok;
}

/// How long ago [since] was, as a clinic reads a wait: "8 min", "1 h 25 min".
String opdWaitLabel(DateTime since, {DateTime? now}) {
  final d = (now ?? DateTime.now()).difference(since);
  if (d.isNegative || d.inMinutes < 1) return 'just now';
  if (d.inHours < 1) return '${d.inMinutes} min';
  final m = d.inMinutes % 60;
  return m == 0 ? '${d.inHours} h' : '${d.inHours} h $m min';
}

/// The line under a visit that says where it stands in time: when it is
/// booked for, how long the patient has waited, how long they have been in.
/// Clock times read on the hospital's clock ([offset], as
/// getFacilityTimeZone gives it), the device's without one.
String opdVisitTimeLine(ClinicalService visit, {DateTime? now, Duration? offset}) {
  final fmt = DateFormat('HH:mm');
  final hm = _HospitalTime(fmt, offset);
  switch (visit.opdState) {
    case OpdVisitState.booked:
    case OpdVisitState.noShow:
      return 'Booked for ${hm.format(visit.timestamp)}';
    case OpdVisitState.waiting:
      return 'Arrived ${hm.format(visit.timestamp)} · waiting ${opdWaitLabel(visit.timestamp, now: now)}';
    case OpdVisitState.ready:
      final ready = visit.readyAt!;
      return 'Arrived ${hm.format(visit.timestamp)} · ready${_inRoom(visit)} '
          'since ${hm.format(ready)} · ${opdWaitLabel(ready, now: now)}';
    case OpdVisitState.inConsultation:
      final called = visit.consultStartedAt!;
      return 'Arrived ${hm.format(visit.timestamp)} · in since ${hm.format(called)}${_inRoom(visit)}';
    case OpdVisitState.done:
      final out = visit.dischargeDateTime!;
      return 'Arrived ${hm.format(visit.timestamp)} · signed off ${hm.format(out)}';
    case OpdVisitState.cancelled:
      final reason = visit.cancelReason;
      return 'Cancelled${reason == null ? '' : ': $reason'}';
  }
}

/// A clock-time format that reads a moment on the hospital's clock.
class _HospitalTime {
  final DateFormat _format;
  final Duration? _offset;
  const _HospitalTime(this._format, this._offset);

  String format(DateTime t) => _format.format(onHospitalClock(t, _offset));
}

String _inRoom(ClinicalService visit) {
  final room = visit.opdRoom;
  return room == null || room.isEmpty ? '' : ' in $room';
}

/// Moves [visit] to [target] (set_opd_visit_state). A cancellation asks why
/// first; marking a patient ready asks which room. Returns whether the visit
/// moved; the server's refusal is shown.
/// The reason "Left Unseen" chooses for the desk.
const opdLeftUnseenReason = 'Left without being seen';

Future<bool> changeOpdVisitState(
  BuildContext context,
  ClinicalService visit,
  OpdVisitState target, {
  String? cancelReason,
  List<String> rooms = const [],
  Map<String, String> busyRooms = const {},
}) async {
  String? reason;
  String? room;
  if (target == OpdVisitState.cancelled) {
    // "Left Unseen" opens with its reason chosen: the nurse used to pick it
    // again in a blank "Cancel Visit".
    reason = await showAppDialog<String>(
      context: context,
      builder: (_) => _CancelVisitDialog(
        reason: cancelReason,
        title: cancelReason == opdLeftUnseenReason ? 'Left Unseen' : 'Cancel Visit',
      ),
    );
    if (reason == null) return false;
  } else if (target == OpdVisitState.ready) {
    room = await showAppDialog<String>(
      context: context,
      builder: (_) => _ReadyDialog(
        room: visit.opdRoom,
        rooms: rooms,
        busyRooms: busyRooms,
      ),
    );
    if (room == null) return false;
  }
  try {
    await Get.find<PatientController>()
        .patientRepo
        .setOpdVisitState(
          visit.id,
          target,
          reason: reason,
          room: room,
          // What this card showed: a visit moved since, on another device,
          // is not moved again from here.
          expected: visit.opdState,
        );
    // No-show sits beside Check In, and the list re-sorts as it is tapped:
    // a slip is undone from the toast, not hunted for in the list.
    if (target == OpdVisitState.noShow) {
      AppToast.info(
        'Marked No-show',
        'The booking is in the Missed list.',
        duration: const Duration(seconds: 8),
        actionLabel: 'Undo',
        onAction: () => Get.find<PatientController>()
            .patientRepo
            .restoreOpdVisit(visit.id, expected: OpdVisitState.noShow)
            .catchError((Object e) {
          AppToast.error('Not Undone', '$e'.replaceFirst('Bad state: ', ''));
          return OpdVisitState.noShow;
        }),
      );
    }
    return true;
  } catch (e) {
    AppToast.error('Visit Not Changed', '$e'.replaceFirst('Bad state: ', ''));
    return false;
  }
}

/// Sets [visit]'s place in its clinic's queue (set_opd_priority); null for
/// routine. The server's refusal is shown.
Future<bool> setOpdVisitPriority(ClinicalService visit, OpdPriority? priority) async {
  try {
    await Get.find<PatientController>().patientRepo.setOpdPriority(visit.id, priority);
    return true;
  } catch (e) {
    AppToast.error('Priority Not Changed', '$e'.replaceFirst('Bad state: ', ''));
    return false;
  }
}

/// A visit's priority, as a badge: nothing for routine.
class OpdPriorityBadge extends StatelessWidget {
  final OpdPriority priority;

  const OpdPriorityBadge({super.key, required this.priority});

  @override
  Widget build(BuildContext context) => AppBadge(
        label: priority.label,
        color: switch (priority) {
          OpdPriority.urgent => context.colors.dangerStrong,
          OpdPriority.priority => context.colors.warningStrong,
        },
        icon: switch (priority) {
          OpdPriority.urgent => LucideIcons.siren,
          OpdPriority.priority => LucideIcons.chevronsUp,
        },
      );
}

/// The states of a patient who is here.
const opdArrivedStates = {
  OpdVisitState.waiting,
  OpdVisitState.ready,
  OpdVisitState.inConsultation,
};

/// The visit a walk-in for [patientId] would sit beside, or null: one they
/// are already checked in on; else a booking, or a missed visit, due by the
/// end of [now]'s day. At [clinicId] first, then the latest.
///
/// The desk checks that booking in instead, so the tests ordered for it
/// start (release_orders_on_arrival), rather than making a second visit
/// beside it that the clinic does not expect.
ClinicalService? opdVisitBesideWalkIn(
  Iterable<ClinicalService> encounters, {
  required String patientId,
  required String? clinicId,
  required DateTime now,
}) {
  final endOfToday = DateTime(now.year, now.month, now.day + 1);
  final visits = encounters
      .where((e) => e.patientId == patientId && e.type == ServiceType.opd)
      .toList();
  int byClinicThenLatest(ClinicalService a, ClinicalService b) {
    int rank(ClinicalService e) => e.clinicId == clinicId ? 0 : 1;
    final r = rank(a).compareTo(rank(b));
    return r != 0 ? r : b.timestamp.compareTo(a.timestamp);
  }

  final here = visits.where((e) => opdArrivedStates.contains(e.opdState)).toList()
    ..sort(byClinicThenLatest);
  if (here.isNotEmpty) return here.first;
  final due = visits
      .where((e) =>
          (e.opdState == OpdVisitState.booked || e.opdState == OpdVisitState.noShow) &&
          e.timestamp.isBefore(endOfToday))
      .toList()
    ..sort(byClinicThenLatest);
  return due.firstOrNull;
}

/// Undoes a no-show or a cancellation.
Future<bool> restoreOpdVisit(ClinicalService visit) async {
  try {
    await Get.find<PatientController>().patientRepo.restoreOpdVisit(
      visit.id,
      expected: visit.opdState,
    );
    return true;
  } catch (e) {
    AppToast.error('Visit Not Restored', '$e'.replaceFirst('Bad state: ', ''));
    return false;
  }
}

/// Why a visit is cancelled. Pops the reason, or null.
class _CancelVisitDialog extends StatefulWidget {
  /// The reason chosen already, still to be confirmed.
  final String? reason;
  final String title;

  const _CancelVisitDialog({this.reason, this.title = 'Cancel Visit'});

  @override
  State<_CancelVisitDialog> createState() => _CancelVisitDialogState();
}

class _CancelVisitDialogState extends State<_CancelVisitDialog> {
  late final _reason = TextEditingController(text: widget.reason ?? '');

  static const _common = [
    'Patient cancelled',
    opdLeftUnseenReason,
    'Booked in error',
    'Seen elsewhere',
    'Could not be reached',
  ];

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = _reason.text.trim();
    return AppDialog(
      title: widget.title,
      icon: LucideIcons.ban,
      color: context.colors.dangerStrong,
      maxWidth: AppDimensions.dialogSmall,
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Keep Visit'),
        ),
        FilledButton(
          key: const Key('opd-cancel-visit-confirm'),
          style: AppButtonStyles.destructive(context),
          onPressed: text.isEmpty ? null : () => Navigator.of(context).pop(text),
          child: Text(widget.title),
        ),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: AppSpacing.xsPlus,
            runSpacing: AppSpacing.xsPlus,
            children: [
              for (final c in _common)
                ChoiceChip(
                  label: Text(c),
                  selected: text == c,
                  onSelected: (_) => setState(() => _reason.text = c),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.field),
          TextField(
            key: const Key('opd-cancel-visit-reason'),
            controller: _reason,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(labelText: 'Reason'),
          ),
        ],
      ),
    );
  }
}

/// Marks a patient roomed and ready for the clinician, and where. Pops the
/// room ('' for none), or null to leave the patient waiting.
class _ReadyDialog extends StatefulWidget {
  final String? room;

  /// The clinic's rooms, offered to tap; empty for a typed room.
  final List<String> rooms;

  /// Who is in each room now, by room.
  final Map<String, String> busyRooms;

  const _ReadyDialog({this.room, this.rooms = const [], this.busyRooms = const {}});

  @override
  State<_ReadyDialog> createState() => _ReadyDialogState();
}

class _ReadyDialogState extends State<_ReadyDialog> {
  late final _room = TextEditingController(text: widget.room ?? '');

  @override
  void dispose() {
    _room.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AppDialog(
      title: 'Ready for the Doctor',
      subtitle: 'Vitals and the complaint are taken, and the patient is in a room.',
      icon: opdVisitStateIcon(OpdVisitState.ready),
      color: opdVisitStateHue(context.colors, OpdVisitState.ready),
      maxWidth: AppDimensions.dialogSmall,
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Not Yet'),
        ),
        FilledButton(
          key: const Key('opd-ready-confirm'),
          onPressed: () => Navigator.of(context).pop(_room.text.trim()),
          child: const Text('Mark Ready'),
        ),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // The clinic's rooms, the free ones plain and the taken ones
          // saying who is in them: "Room 2" and "R2" were two rooms.
          if (widget.rooms.isNotEmpty) ...[
            Wrap(
              spacing: AppSpacing.xsPlus,
              runSpacing: AppSpacing.xsPlus,
              children: [
                for (final r in widget.rooms)
                  ChoiceChip(
                    key: Key('opd-ready-room-$r'),
                    label: Text(
                      widget.busyRooms[r] == null ? r : '$r · ${widget.busyRooms[r]}',
                    ),
                    avatar: Icon(
                      widget.busyRooms[r] == null ? LucideIcons.doorOpen : LucideIcons.doorClosed,
                      size: AppDimensions.iconXs,
                    ),
                    selected: _room.text.trim() == r,
                    onSelected: (_) => setState(() => _room.text = r),
                  ),
              ],
            ),
            const SizedBox(height: AppSpacing.field),
          ],
          TextField(
            key: const Key('opd-ready-room'),
            controller: _room,
            autofocus: widget.rooms.isEmpty,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              labelText: 'Room (optional)',
              hintText: 'e.g. Room 2',
              prefixIcon: Icon(LucideIcons.doorOpen, size: AppDimensions.iconSm),
            ),
            onSubmitted: (v) => Navigator.of(context).pop(v.trim()),
          ),
        ],
      ),
    );
  }
}
