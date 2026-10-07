part of '../clinical_plan_form.dart';

/// The bedside, monitoring, nursing (care order) and follow-up sections.
extension _CareOrdersSection on _ClinicalPlanFormState {
  /// The frequencies monitoring is ordered at most, as OrderPresets writes
  /// them.
  static const _commonMonitoringFrequencies = [
    'q15m',
    'q1h',
    'q2h',
    'q4h',
    'QDS',
    'BD',
    'daily',
    'continuous',
  ];

  /// One-tap frequencies for [controller], the chosen one in [hue]; any
  /// other is typed.
  /// The common frequencies for [controller], the one typed shown as
  /// chosen. Follows the field by itself: typing in it used to rebuild the
  /// whole form on every keystroke to keep these in step.
  Widget _frequencyChips(String keyPrefix, TextEditingController controller, Color hue) =>
      ListenableBuilder(
        listenable: controller,
        builder: (context, _) => _frequencyChipRow(keyPrefix, controller, hue),
      );

  Widget _frequencyChipRow(String keyPrefix, TextEditingController controller, Color hue) {
    final current = controller.text.trim().toLowerCase();
    return Wrap(
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.sm,
      children: [
        for (final f in _commonMonitoringFrequencies)
          ChoiceChip(
            key: Key('$keyPrefix-frequency-$f'),
            label: Text(f),
            selected: current == f.toLowerCase(),
            showCheckmark: false,
            color: AppChip.fill(context, selected: AppColors.tint(hue)),
            side: BorderSide(
              color: current == f.toLowerCase() ? hue : context.colors.borderStrong,
            ),
            onSelected: (_) => setState(() => controller.text = f),
          ),
      ],
    );
  }

  /// When a follow-up is commonly wanted, from now.
  static const _followUpDueChoices = [
    ('In 24 h', Duration(hours: 24)),
    ('In 48 h', Duration(hours: 48)),
    ('In 3 days', Duration(days: 3)),
    ('In 1 week', Duration(days: 7)),
    ('In 2 weeks', Duration(days: 14)),
  ];

  Widget _buildBedsideForm() {
    // As a procedure: a priority (there was none to choose), the
    // intervention from the common ones or typed - its examples used to
    // be crammed into its label - and the instructions.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _priorityChoice(
          'bedside',
          _bedsidePriority,
          (p) => setState(() => _bedsidePriority = p),
        ),
        const SizedBox(height: AppSpacing.md),
        _suggestingField(
          fieldKey: const Key('bedside-name'),
          controller: _bedsideNameController,
          focusNode: _bedsideNameFocus,
          label: 'Intervention',
          hint: 'Pick a common intervention or type one',
          options: [for (final p in OrderPresets.bedside) p.text],
          errorText: _errorText('bedside-name'),
        ),
        const SizedBox(height: AppSpacing.md),
        TextField(
          key: const Key('bedside-instructions'),
          controller: _bedsideInstructionsController,
          minLines: 1,
          maxLines: 4,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(
            labelText: 'Specific Instructions',
            hintText: 'e.g. 16 Fr, measure output hourly',
          ),
        ),
      ],
    );
  }

  Widget _buildMonitoringForm() {
    // What, then how often, each at full width: they were two half-width
    // fields side by side, the examples crammed into a label.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _formGroup('What to monitor', first: true, [
          _suggestingField(
            fieldKey: const Key('monitoring-parameter'),
            controller: _monParamController,
            focusNode: _monParamFocus,
            label: 'Parameter',
            hint: 'Pick a common one or type one',
            options: [for (final p in OrderPresets.monitoring) p.text],
            errorText: _errorText('monitoring-parameter'),
            // A common one comes with how often it is usually done.
            onPicked: (picked) {
              final usual = OrderPresets.monitoring
                  .firstWhereOrNull((p) => p.text == picked)
                  ?.frequency;
              if (usual != null) _monFreqController.text = usual;
            },
          ),
        ]),
        _formGroup('How often', [
          TextField(
            key: const Key('monitoring-frequency-field'),
            controller: _monFreqController,
            decoration: InputDecoration(
              labelText: 'Frequency',
              hintText: 'e.g. q15m, q4h, daily',
              errorText: _errorText('monitoring-frequency'),
            ),
          ),
          StandingFrequencyHint(controller: _monFreqController),
          const SizedBox(height: AppSpacing.sm),
          _frequencyChips('monitoring', _monFreqController, ActionCategory.monitoring.color),
        ]),
      ],
    );
  }

  Widget _buildNursingForm() {
    // What kind, its details, how often and any notes, each with room:
    // the first field's label ran into the chips above it, and every
    // field was dense with its examples crammed into its label.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _formGroup('Kind of order', first: true, [
          CareKindChips(
            kind: _careKind,
            onChanged: (k) => setState(() {
              _careKind = k;
              _careSpec = k == null ? null : CareSpec(k);
            }),
          ),
        ]),
        if (_careKind != null)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.md),
            child: CareOrderFields(
              key: ValueKey(_careKind),
              spec: _careSpec ?? CareSpec(_careKind!),
              onChanged: (spec) => setState(() => _careSpec = spec),
            ),
          )
        else
          _formGroup('Instruction', [
            _suggestingField(
              fieldKey: const Key('nursing-instruction'),
              controller: _nursingInstructionController,
              focusNode: _nursingInstructionFocus,
              label: 'Nursing instruction',
              hint: 'Pick a common one or type one',
              options: [for (final p in OrderPresets.nursingCare) p.text],
              errorText: _errorText('nursing-instruction'),
              // A common one comes with how often it is usually done.
              onPicked: (picked) {
                final usual = OrderPresets.nursingCare
                    .firstWhereOrNull((p) => p.text == picked)
                    ?.frequency;
                if (usual != null) _nursingFreqController.text = usual;
              },
            ),
          ]),
        _formGroup('How often, if repeated', [
          TextField(
            key: const Key('nursing-frequency-field'),
            controller: _nursingFreqController,
            decoration: const InputDecoration(
              labelText: 'Frequency',
              hintText: 'e.g. q2h, BD - leave empty for once',
            ),
          ),
          StandingFrequencyHint(
            controller: _nursingFreqController,
            fallback: _careKind == null ? _nursingInstructionController : null,
          ),
          const SizedBox(height: AppSpacing.sm),
          _frequencyChips('nursing', _nursingFreqController, ActionCategory.nursingInstruction.color),
        ]),
        _formGroup('Special notes', [
          TextField(
            key: const Key('nursing-notes'),
            controller: _nursingNotesController,
            minLines: 1,
            maxLines: 4,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(labelText: 'Notes (optional)'),
          ),
        ]),
      ],
    );
  }

  Widget _buildFollowUpForm() {
    // What, and by when: it was one dense field, its example crammed
    // into its label, and the target date the order carries could not
    // be set at all.
    final followUpNow = DateTime.now();
    bool dueIn(Duration d) =>
        _followUpTargetDate != null &&
        (_followUpTargetDate!.difference(followUpNow.add(d)).inMinutes).abs() < 30;
    final presetDue = _followUpDueChoices.any((c) => dueIn(c.$2));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _formGroup('What to follow up', first: true, [
          TextField(
            key: const Key('followup-title'),
            controller: _followUpTitleController,
            minLines: 1,
            maxLines: 3,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              labelText: 'Follow-up',
              hintText: 'e.g. Repeat CT, review the wound, recheck Hb',
              errorText: _errorText('followup-title'),
            ),
          ),
        ]),
        _formGroup('By when', [
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              for (final (label, after) in _followUpDueChoices)
                ChoiceChip(
                  key: Key('followup-due-${after.inHours}h'),
                  label: Text(label),
                  selected: dueIn(after),
                  showCheckmark: false,
                  onSelected: (_) => setState(
                    () => _followUpTargetDate = DateTime.now().add(after),
                  ),
                ),
              ChoiceChip(
                key: const Key('followup-due-pick'),
                avatar: const Icon(LucideIcons.calendarDays, size: AppDimensions.iconXs),
                label: Text(
                  _followUpTargetDate != null && !presetDue
                      ? DateFormat('EEE d MMM').format(_followUpTargetDate!)
                      : 'Pick a date…',
                ),
                selected: _followUpTargetDate != null && !presetDue,
                showCheckmark: false,
                onSelected: (_) async {
                  final picked = await showDatePicker(
                    context: context,
                    initialDate: _followUpTargetDate ?? followUpNow.add(const Duration(days: 1)),
                    firstDate: DateTime(followUpNow.year, followUpNow.month, followUpNow.day),
                    lastDate: followUpNow.add(const Duration(days: 365)),
                  );
                  if (picked != null && mounted) {
                    setState(() => _followUpTargetDate = picked);
                  }
                },
              ),
              ChoiceChip(
                key: const Key('followup-due-none'),
                label: const Text('No date'),
                selected: _followUpTargetDate == null,
                showCheckmark: false,
                onSelected: (_) => setState(() => _followUpTargetDate = null),
              ),
            ],
          ),
          if (_followUpTargetDate != null)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.sm),
              child: Text(
                'Due ${DateFormat('EEE d MMM yyyy, HH:mm').format(_followUpTargetDate!)}',
                key: const Key('followup-due-text'),
                style: context.text.caption,
              ),
            ),
        ]),
      ],
    );
  }
}
