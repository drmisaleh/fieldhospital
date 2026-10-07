part of '../clinical_plan_form.dart';

/// The consult section: how soon, which team, and why.
extension _ConsultSection on _ClinicalPlanFormState {
  /// The hospital's service lines a consult may be sent to: every active
  /// one but the team that already owns this patient.
  List<ConsultSpecialty> _consultTeams() {
    if (!Get.isRegistered<PatientController>()) return const [];
    final own = widget.encounter?.serviceLineId;
    final lines = Get.find<PatientController>()
        .serviceLines
        .where((l) => l.isActive && l.id != own && l.code.trim().isNotEmpty)
        .toList()
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    return [for (final l in lines) ConsultSpecialty.forLine(l.code, l.name)];
  }
  Widget _buildConsultForm() {
    // How soon, who, and why - a priority there was none to choose,
    // with the specialty and the question at full size.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _priorityChoice(
          'consult',
          _consultPriority,
          (p) => setState(() => _consultPriority = p),
        ),
        const SizedBox(height: AppSpacing.md),
        DropdownButtonFormField<String>(
          key: const Key('consult-specialty'),
          // Follows the state, as an edited consult's must.
          // ignore: deprecated_member_use
          value: _consultSpecialty,
          isExpanded: true,
          hint: const Text('Choose the specialty'),
          decoration: InputDecoration(
            labelText: 'Specialty *',
            errorText: _errorText('consult-specialty', stillMissing: _consultSpecialty == null),
          ),
          // The wire value is what a discipline portal filters on, so
          // this dropdown is deliberately the only thing that writes one.
          // A specialty loaded from an older order that the catalogue has
          // never heard of is appended rather than dropped: silently
          // losing it would rewrite somebody's order on edit.
          //
          // The hospital's own teams come first: a consult to one of them
          // is read back on that team's census.
          items: [
            for (final t in _consultTeams())
              DropdownMenuItem(
                value: t.wire,
                child: Text(t.displayName),
              ),
            if (_consultTeams().isNotEmpty)
              DropdownMenuItem(
                value: '_other-specialties',
                enabled: false,
                child: Text('Other specialties',
                    style: context.text.caption),
              ),
            ...ConsultSpecialty.all.map(
              (s) => DropdownMenuItem(
                value: s.wire,
                child: Text(s.displayName),
              ),
            ),
            if (_consultSpecialty != null &&
                !ConsultSpecialty.all
                    .any((s) => s.wire == _consultSpecialty) &&
                !_consultTeams().any((t) => t.wire == _consultSpecialty))
              DropdownMenuItem(
                value: _consultSpecialty,
                child:
                    Text(ConsultSpecialty.labelFor(_consultSpecialty!)),
              ),
          ],
          onChanged: (v) => setState(() => _consultSpecialty = v),
        ),
        const SizedBox(height: AppSpacing.md),
        TextField(
          key: const Key('consult-reason'),
          controller: _consultReasonController,
          minLines: 2,
          maxLines: 5,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(
            labelText: 'Reason for Consultation',
            hintText: 'The question for the specialist',
            errorText: _errorText('consult-reason'),
          ),
        ),
      ],
    );
  }
}
