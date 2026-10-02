import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../data/models/care_order_kind.dart';
import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/models/clinical_plan_model.dart';
import '../../../../data/models/order_repeat.dart';
import '../../../../data/services/database_service.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../common/widgets/app_toast.dart';
import 'standing_frequency_hint.dart';

// Repeat and Modify, offered on an order's history to whoever may place
// orders. Each returns whether the order was changed, so the sheet it was
// opened from can close.

bool _isOpen(ClinicalPlan p) => p.status == PlanStatus.active || p.status == PlanStatus.draft;

/// Orders [action] again: into its own plan while that is open, another
/// open plan of the encounter's, or outside any plan - which is always there,
/// so a closed plan is no longer a dead end.
Future<bool> repeatOrder(BuildContext context, ClinicalAction action) async {
  final db = Get.find<DatabaseService>();
  final plans = (await db.getPlansForEncounterStream(action.encounterId).first)
      .where((p) => _isOpen(p) && !p.isOrderList)
      .toList();
  if (!context.mounted) return false;
  final choice = await showDialog<_RepeatInto>(
    context: context,
    builder: (_) => _RepeatDialog(action: action, plans: plans),
  );
  if (choice == null) return false;
  final plan = choice.plan;

  final user = Get.isRegistered<AuthController>() ? Get.find<AuthController>().user.value : null;
  final copy = repeatOf(
    action,
    planId: plan?.id ?? '',
    now: DateTime.now(),
    requestedById: user?.uid,
    requestedBy: user?.name,
  );
  if (copy == null) return false;
  try {
    if (plan == null) {
      await db.placeOrders(
        patientId: action.patientId,
        encounterId: action.encounterId,
        actions: [copy],
      );
    } else {
      await db.addToClinicalPlan(plan: plan, actions: [copy]);
    }
    AppToast.success(
      'Order repeated',
      '${copy.title} added to ${plan?.title ?? ClinicalPlan.orderListTitle}.',
      duration: const Duration(seconds: 2),
    );
    return true;
  } catch (e) {
    AppToast.error('Order not repeated', '$e'.replaceFirst('Bad state: ', ''));
    return false;
  }
}

/// Where a repeated order goes: an open plan, or (null) outside any plan.
class _RepeatInto {
  final ClinicalPlan? plan;
  const _RepeatInto(this.plan);
}

class _RepeatDialog extends StatefulWidget {
  final ClinicalAction action;

  /// The encounter's open plans, not counting the orders outside a plan.
  final List<ClinicalPlan> plans;

  const _RepeatDialog({required this.action, required this.plans});

  @override
  State<_RepeatDialog> createState() => _RepeatDialogState();
}

class _RepeatDialogState extends State<_RepeatDialog> {
  /// Its own plan while that is open, else outside any plan.
  late ClinicalPlan? _plan =
      widget.plans.where((p) => p.id == widget.action.planId).firstOrNull;

  @override
  Widget build(BuildContext context) {
    Widget option(ClinicalPlan? p) => ListTile(
          key: Key('repeat-into-${p?.id ?? 'outside'}'),
          dense: true,
          contentPadding: EdgeInsets.zero,
          leading: Icon(
            p?.id == _plan?.id ? Icons.radio_button_checked : Icons.radio_button_unchecked,
          ),
          title: Text(p?.title ?? ClinicalPlan.orderListTitle),
          onTap: () => setState(() => _plan = p),
        );
    return AlertDialog(
      title: Text('Repeat ${widget.action.title}?'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('A new order, as this one was written, waiting to be done.'),
            if (widget.plans.isNotEmpty) ...[
              const SizedBox(height: 12),
              const Text('Add it to', style: TextStyle(fontWeight: FontWeight.w600)),
              for (final p in widget.plans) option(p),
              option(null),
            ] else ...[
              const SizedBox(height: 8),
              const Text('Outside any plan: no plan on this encounter is open.'),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(
          key: const Key('confirm-repeat'),
          onPressed: () => Navigator.of(context).pop(_RepeatInto(_plan)),
          child: const Text('Repeat'),
        ),
      ],
    );
  }
}

/// Changes standing order [action] - its frequency, its wording - by
/// stopping it with a reason and writing the changed order in its place, in
/// one step.
Future<bool> modifyStandingOrder(BuildContext context, ClinicalAction action) async {
  final changes = await showDialog<(Map<String, String?>, String)>(
    context: context,
    builder: (_) => _ModifyDialog(action: action),
  );
  if (changes == null) return false;
  final (fields, reason) = changes;
  final user = Get.isRegistered<AuthController>() ? Get.find<AuthController>().user.value : null;
  final replacement = modifiedStandingOrder(
    action,
    fields,
    now: DateTime.now(),
    requestedById: user?.uid,
    requestedBy: user?.name,
  );
  try {
    await Get.find<DatabaseService>().replaceOrder(action.id, reason, replacement);
    AppToast.success('Order modified', '${replacement.title} replaces ${action.title}.',
        duration: const Duration(seconds: 2));
    return true;
  } catch (e) {
    AppToast.error('Order not modified', '$e'.replaceFirst('Bad state: ', ''));
    return false;
  }
}

class _ModifyDialog extends StatefulWidget {
  final ClinicalAction action;

  const _ModifyDialog({required this.action});

  @override
  State<_ModifyDialog> createState() => _ModifyDialogState();
}

class _ModifyDialogState extends State<_ModifyDialog> {
  late final bool _monitoring = widget.action is MonitoringActionOrder;

  /// A care order - a code status, a diet - says what it is in its kind,
  /// which free text would leave behind. It is changed by ordering the new
  /// one, which replaces it; here only its frequency and notes change.
  late final CareOrderKind? _care = switch (widget.action) {
    NursingInstructionActionOrder a => a.careKind,
    _ => null,
  };
  late final _what = TextEditingController(
    text: switch (widget.action) {
      MonitoringActionOrder a => a.parameter,
      NursingInstructionActionOrder a => a.instruction,
      _ => widget.action.title,
    },
  );
  late final _frequency = TextEditingController(
    text: switch (widget.action) {
      MonitoringActionOrder a => a.frequency,
      NursingInstructionActionOrder a => a.frequency ?? '',
      _ => '',
    },
  );
  late final _notes = TextEditingController(
    text: switch (widget.action) {
      MonitoringActionOrder a => a.instructions ?? '',
      NursingInstructionActionOrder a => a.notes ?? '',
      _ => '',
    },
  );
  final _reason = TextEditingController();

  @override
  void dispose() {
    for (final c in [_what, _frequency, _notes, _reason]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ready = _what.text.trim().isNotEmpty && _reason.text.trim().isNotEmpty;
    void changed(_) => setState(() {});
    return AlertDialog(
      title: const Text('Modify this order'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '"${widget.action.title}" is discontinued and the changed order written in its '
                'place. Nursing acknowledges it again.',
              ),
              const SizedBox(height: 16),
              TextField(
                key: const Key('modify-what-field'),
                controller: _what,
                onChanged: changed,
                enabled: _care == null,
                decoration: InputDecoration(
                  labelText: _monitoring ? 'Monitoring parameter' : 'Instruction',
                  helperText: _care == null
                      ? null
                      : 'To change the ${_care.label.toLowerCase()}, order the new one - it replaces this.',
                  helperMaxLines: 2,
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('modify-frequency-field'),
                controller: _frequency,
                onChanged: changed,
                decoration: const InputDecoration(
                  labelText: 'Frequency (e.g. q1h, q4h, BD)',
                  border: OutlineInputBorder(),
                ),
              ),
              StandingFrequencyHint(controller: _frequency, fallback: _monitoring ? null : _what),
              const SizedBox(height: 12),
              TextField(
                controller: _notes,
                decoration: InputDecoration(
                  labelText: _monitoring ? 'Instructions' : 'Notes',
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('modify-reason-field'),
                controller: _reason,
                onChanged: changed,
                decoration: const InputDecoration(
                  labelText: 'Reason for the change',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(
          key: const Key('confirm-modify'),
          onPressed: !ready
              ? null
              : () => Navigator.of(context).pop((
                    _monitoring
                        ? <String, String?>{
                            'parameter': _what.text,
                            'frequency': _frequency.text,
                            'instructions': _notes.text,
                          }
                        : <String, String?>{
                            'instruction': _what.text,
                            'frequency': _frequency.text,
                            'notes': _notes.text,
                          },
                    _reason.text.trim(),
                  )),
          child: const Text('Modify'),
        ),
      ],
    );
  }
}
