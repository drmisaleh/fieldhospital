part of '../clinical_plan_form.dart';

/// The procedure and surgery sections.
extension _ProcedureSurgerySection on _ClinicalPlanFormState {
  /// The teams an operation may be done by, to suggest for its specialty:
  /// the hospital's own active service lines.
  List<String> _surgicalSpecialtyOptions() {
    if (!Get.isRegistered<PatientController>()) return const [];
    final lines = Get.find<PatientController>()
        .serviceLines
        .where((l) => l.isActive && l.name.trim().isNotEmpty)
        .toList()
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    return [for (final l in lines) l.name.trim()];
  }

  static const _commonSurgicalProcedures = [
    'Exploratory Laparotomy',
    'Appendectomy',
    'Debridement & Irrigation',
    'ORIF / Fracture Fixation',
    'Cesarean Section',
    'Chest Tube Insertion',
    'Wound Debridement',
    'External Fixation',
    'Hernia Repair',
    'Amputation',
  ];

  Widget _buildProcedureForm() {
    // Priority, what, why, and consent, each on its own line: the name
    // had its examples crammed into its label and the consent squeezed
    // beside it, and there was no priority to choose at all.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _priorityChoice(
          'procedure',
          _procPriority,
          (p) => setState(() => _procPriority = p),
        ),
        const SizedBox(height: AppSpacing.md),
        _suggestingField(
          fieldKey: const Key('procedure-name'),
          controller: _procNameController,
          focusNode: _procNameFocus,
          label: 'Procedure',
          hint: 'Pick a common procedure or type one',
          options: [for (final p in OrderPresets.procedures) p.text],
          errorText: _errorText('procedure-name'),
        ),
        const SizedBox(height: AppSpacing.md),
        TextField(
          key: const Key('procedure-indication'),
          controller: _procIndicationController,
          minLines: 1,
          maxLines: 4,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(
            labelText: 'Indication / Notes',
            hintText: 'e.g. Left haemothorax on chest X-ray',
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        // Consent is a record, not a tick on the order (20261116100000):
        // it is asked for before the procedure is marked done.
        Text(
          'Consent is recorded on the chart\'s Consents card, and is '
          'asked for before the procedure is marked done.',
          key: const Key('procedure-consent-note'),
          style: context.text.helper,
        ),
      ],
    );
  }

  Widget _buildSurgeryForm() {
    final currentUserName = Get.isRegistered<AuthController>()
        ? Get.find<AuthController>().user.value?.name ?? ''
        : '';

    final surgeryCtrl = Get.isRegistered<SurgeryController>()
        ? Get.find<SurgeryController>()
        : null;
    final systemOTs = surgeryCtrl?.operationTheaters.toList() ?? [];

    // Build list of OT Dropdown items
    final List<DropdownMenuItem<String>> otDropdownItems = [
      const DropdownMenuItem(
        value: 'TBD',
        child: Text(
          'TBD (Unassigned)',
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
      ),
    ];

    if (systemOTs.isNotEmpty) {
      for (final ot in systemOTs) {
        otDropdownItems.add(
          DropdownMenuItem(
            value: ot.name,
            child: Text(
              ot.code.isNotEmpty ? '${ot.name} (${ot.code})' : ot.name,
              style: const TextStyle(fontSize: 13),
            ),
          ),
        );
      }
    } else {
      for (final otName in [
        'OT 1 (Main)',
        'OT 2',
        'OT 3',
        'Minor OR',
        'Emergency OR',
      ]) {
        otDropdownItems.add(
          DropdownMenuItem(
            value: otName,
            child: Text(otName, style: const TextStyle(fontSize: 13)),
          ),
        );
      }
    }

    final otItemValues = otDropdownItems.map((e) => e.value).toSet();
    final selectedOtValue = otItemValues.contains(_surgeryRoom)
        ? _surgeryRoom
        : 'TBD';

    // The encounter's diagnoses and the patient's chronic problems, to
    // choose the pre-op diagnoses from. Only this encounter's own are
    // ticked to start with.
    final diagnoses = _diagnoses();
    final List<String> availableDiagnoses = diagnoses.offered;
    if (!_hasInitialSurgeryDiagnosisPopulated &&
        diagnoses.encounter.isNotEmpty) {
      // Runs during build: pre-select, but not as the clinician's edit.
      _autoFill(() {
        _selectedSurgeryDiagnoses.addAll(diagnoses.encounter);
        _hasInitialSurgeryDiagnosisPopulated = true;
      });
    }

    bool atSession(int hour) =>
        !_surgeryIsTimeTBD &&
        _surgeryTime == TimeOfDay(hour: hour, minute: 0);
    final customTime = !_surgeryIsTimeTBD &&
        _surgeryTime != null &&
        !atSession(8) &&
        !atSession(16);
    void setSession(int hour, int minute) => setState(() {
          _surgeryIsTimeTBD = false;
          _surgeryTime = TimeOfDay(hour: hour, minute: minute);
        });
    final accent = context.colors.accent;
    ChoiceChip choice({
      required Key key,
      required String label,
      required bool selected,
      required VoidCallback onSelected,
      IconData? icon,
      Color? hue,
    }) {
      final c = hue ?? accent;
      return ChoiceChip(
        key: key,
        avatar: icon == null ? null : Icon(icon, size: AppDimensions.iconXs, color: c),
        label: Text(label, softWrap: true, maxLines: 2, overflow: TextOverflow.ellipsis),
        selected: selected,
        showCheckmark: false,
        color: AppChip.fill(context, selected: AppColors.tint(c)),
        side: BorderSide(color: selected ? c : context.colors.borderStrong),
        labelStyle: selected ? TextStyle(color: c, fontWeight: FontWeight.w600) : null,
        onSelected: (_) => onSelected(),
      );
    }
    Color urgencyColor(String u) => switch (u) {
          'emergency' => const Color(0xFFDC2626),
          'urgent' => const Color(0xFFD97706),
          _ => const Color(0xFF2563EB),
        };

    // Labelled groups, one after another: what used to be three bordered
    // cards inside this one, in 10-12pt print, with an emoji beside each
    // icon and the consent squeezed into a heading.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _formGroup('Urgency *', first: true, [
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              for (final (u, label) in const [
                ('elective', 'Elective'),
                ('urgent', 'Urgent'),
                ('emergency', 'Emergency'),
              ])
                choice(
                  key: Key('surgery-urgency-$u'),
                  label: label,
                  selected: _surgeryUrgency == u,
                  hue: urgencyColor(u),
                  onSelected: () => setState(() => _surgeryUrgency = u),
                ),
            ],
          ),
          _fieldError('surgery-urgency', stillMissing: _surgeryUrgency == null),
        ]),
        _formGroup('Procedure', [
          _suggestingField(
            fieldKey: const Key('surgery-procedure'),
            controller: _surgeryProcedureController,
            focusNode: _surgeryProcedureFocus,
            label: 'Surgical procedure',
            hint: 'Pick a common procedure or type one',
            options: _commonSurgicalProcedures,
            errorText: _errorText('surgery-procedure'),
          ),
          const SizedBox(height: AppSpacing.md),
          _fieldsSideBySide(
            DropdownButtonFormField<AnatomicalRegion>(
              key: const Key('surgery-region'),
              // Follows the state, as an edited operation's must.
              // ignore: deprecated_member_use
              value: _surgeryRegion,
              isExpanded: true,
              hint: const Text('Choose the region'),
              decoration: InputDecoration(
                labelText: 'Region *',
                errorText: _errorText('surgery-region', stillMissing: _surgeryRegion == null),
              ),
              items: [
                for (final r in AnatomicalRegion.values)
                  DropdownMenuItem(
                    value: r,
                    child: Text(r.label, overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: (r) => setState(() => _surgeryRegion = r),
            ),
            _suggestingField(
              fieldKey: const Key('surgery-specialty'),
              optionKeyPrefix: 'surgery-specialty',
              controller: _surgerySpecialtyController,
              focusNode: _surgerySpecialtyFocus,
              label: 'Specialty',
              hint: 'The operating team, if known',
              options: _surgicalSpecialtyOptions(),
            ),
          ),
        ]),
        _formGroup('When and where *', [
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              choice(
                key: const Key('surgery-session-morning'),
                icon: LucideIcons.sun,
                label: 'Morning (08:00)',
                selected: atSession(8),
                onSelected: () => setSession(8, 0),
              ),
              choice(
                key: const Key('surgery-session-evening'),
                icon: LucideIcons.sunset,
                label: 'Evening (16:00)',
                selected: atSession(16),
                onSelected: () => setSession(16, 0),
              ),
              choice(
                key: const Key('surgery-session-custom'),
                icon: LucideIcons.clock,
                label: customTime
                    ? 'At ${_surgeryTime!.format(context)}'
                    : 'Another time…',
                selected: customTime,
                onSelected: () async {
                  final picked = await showTimePicker(
                    context: context,
                    initialTime: _surgeryTime ?? TimeOfDay.now(),
                  );
                  if (picked != null && mounted) setSession(picked.hour, picked.minute);
                },
              ),
              choice(
                key: const Key('surgery-session-queue'),
                icon: LucideIcons.listOrdered,
                label: 'Queue (time to be set)',
                selected: _surgeryIsTimeTBD,
                onSelected: () => setState(() {
                  _surgeryIsTimeTBD = true;
                  _surgeryTime = null;
                }),
              ),
            ],
          ),
          _fieldError(
            'surgery-session',
            stillMissing: !_surgeryIsTimeTBD && _surgeryTime == null,
          ),
          const SizedBox(height: AppSpacing.md),
          _fieldsSideBySide(
            InkWell(
              key: const Key('surgery-date'),
              onTap: () => _showSurgeryDateDistributionSheet(context),
              borderRadius: AppRadius.inputAll,
              child: InputDecorator(
                decoration: InputDecoration(
                  labelText: 'Date *',
                  errorText: _errorText('surgery-date', stillMissing: _surgeryScheduledDate == null),
                  prefixIcon: const Icon(LucideIcons.calendarDays, size: AppDimensions.iconMd),
                  suffixIcon: const Icon(LucideIcons.calendarSearch, size: AppDimensions.iconSm),
                ),
                child: Text(
                  _surgeryScheduledDate == null
                      ? 'Choose the day'
                      : DateFormat('EEE, MMM d, yyyy').format(_surgeryScheduledDate!),
                  style: _surgeryScheduledDate == null
                      ? context.text.body.copyWith(color: context.colors.textFaint)
                      : null,
                ),
              ),
            ),
            DropdownButtonFormField<String>(
              key: const Key('surgery-theatre'),
              initialValue: selectedOtValue,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Operating theatre',
                prefixIcon: Icon(LucideIcons.doorOpen, size: AppDimensions.iconMd),
              ),
              items: otDropdownItems,
              onChanged: (v) => setState(() => _surgeryRoom = v ?? 'TBD'),
            ),
          ),
        ]),
        _formGroup('Surgical team', [
          _fieldsSideBySide(
            TextField(
              key: const Key('surgery-surgeon'),
              controller: _surgerySurgeonController,
              // A typed name is no chosen staff member. Not a rebuild
              // per keystroke: the chips below follow the text on their
              // own, and the draft follows the controller.
              onChanged: (_) => _leadSurgeonId = null,
              decoration: InputDecoration(
                labelText: 'Lead surgeon *',
                hintText: 'On-Duty Surgeon, or a name',
                errorText: _errorText('surgery-surgeon'),
                prefixIcon: const Icon(LucideIcons.userCheck, size: AppDimensions.iconMd),
              ),
            ),
            OutlinedButton.icon(
              onPressed: () => _showSurgeonSelectionSheet(context, isAssistant: false),
              icon: const Icon(LucideIcons.users, size: AppDimensions.iconSm),
              label: const Text('Choose staff'),
            ),
            besideFlex: false,
          ),
          const SizedBox(height: AppSpacing.sm),
          ListenableBuilder(
            listenable: _surgerySurgeonController,
            builder: (context, _) => Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              choice(
                key: const Key('surgery-surgeon-on-duty'),
                icon: LucideIcons.userCheck,
                label: 'On-Duty Surgeon',
                selected: _surgerySurgeonController.text == 'On-Duty Surgeon',
                onSelected: () => setState(() {
                  _surgerySurgeonController.text = 'On-Duty Surgeon';
                  _leadSurgeonId = null;
                }),
              ),
              if (currentUserName.isNotEmpty)
                choice(
                  key: const Key('surgery-surgeon-me'),
                  icon: LucideIcons.user,
                  label: '$currentUserName (me)',
                  selected: _surgerySurgeonController.text == currentUserName,
                  onSelected: () => setState(() {
                    _surgerySurgeonController.text = currentUserName;
                    _leadSurgeonId = Get.find<AuthController>().user.value?.uid;
                  }),
                ),
              choice(
                key: const Key('surgery-surgeon-tbd'),
                icon: LucideIcons.clock,
                label: 'To be assigned',
                selected: _surgerySurgeonController.text == 'TBD',
                onSelected: () => setState(() {
                  _surgerySurgeonController.text = 'TBD';
                  _leadSurgeonId = null;
                }),
              ),
            ],
          ),
          ),
          const SizedBox(height: AppSpacing.md),
          if (_showAssistantSurgeonField)
            _fieldsSideBySide(
              TextField(
                key: const Key('surgery-assistant'),
                controller: _surgeryAssistantSurgeonController,
                onChanged: (_) => _assistantSurgeonId = null,
                decoration: InputDecoration(
                  labelText: 'Assistant / co-surgeon',
                  hintText: 'A name',
                  prefixIcon: const Icon(LucideIcons.userPlus, size: AppDimensions.iconMd),
                  suffixIcon: IconButton(
                    icon: Icon(LucideIcons.x, size: AppDimensions.iconSm, color: context.colors.textMuted),
                    tooltip: 'Remove the assistant',
                    onPressed: () => setState(() {
                      _surgeryAssistantSurgeonController.clear();
                      _assistantSurgeonId = null;
                      _showAssistantSurgeonField = false;
                    }),
                  ),
                ),
              ),
              OutlinedButton.icon(
                onPressed: () => _showSurgeonSelectionSheet(context, isAssistant: true),
                icon: const Icon(LucideIcons.users, size: AppDimensions.iconSm),
                label: const Text('Choose staff'),
              ),
              besideFlex: false,
            )
          else
            TextButton.icon(
              key: const Key('surgery-add-assistant'),
              onPressed: () => setState(() => _showAssistantSurgeonField = true),
              icon: const Icon(LucideIcons.userPlus, size: AppDimensions.iconSm),
              label: const Text('Add an assistant / co-surgeon'),
            ),
        ]),
        _formGroup(
          'Pre-op diagnoses (${_selectedSurgeryDiagnoses.length} selected)',
          trailing: availableDiagnoses.length > 1
              ? TextButton(
                  key: const Key('surgery-diagnoses-all'),
                  onPressed: () => setState(() {
                    if (_selectedSurgeryDiagnoses.length == availableDiagnoses.length) {
                      _selectedSurgeryDiagnoses.clear();
                    } else {
                      _selectedSurgeryDiagnoses.addAll(availableDiagnoses);
                    }
                  }),
                  child: Text(
                    _selectedSurgeryDiagnoses.length == availableDiagnoses.length
                        ? 'Clear all'
                        : 'Select all',
                  ),
                )
              : null,
          [
            if (availableDiagnoses.isNotEmpty)
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: [
                  for (final diag in availableDiagnoses)
                    FilterChip(
                      key: Key('surgery-diagnosis-$diag'),
                      label: Text(diag, softWrap: true, maxLines: 3, overflow: TextOverflow.ellipsis),
                      selected: _selectedSurgeryDiagnoses.contains(diag),
                      color: AppChip.fill(context, selected: AppColors.tint(ActionCategory.surgery.color)),
                      checkmarkColor: ActionCategory.surgery.color,
                      onSelected: (val) => setState(() {
                        if (val) {
                          _selectedSurgeryDiagnoses.add(diag);
                        } else {
                          _selectedSurgeryDiagnoses.remove(diag);
                        }
                      }),
                    ),
                ],
              )
            else
              Text(
                'No diagnoses on this encounter yet: give the indication below.',
                style: context.text.bodySmall,
              ),
            const SizedBox(height: AppSpacing.md),
            TextField(
              key: const Key('surgery-indication'),
              controller: _surgeryPreOpDiagController,
              minLines: 1,
              maxLines: 3,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Other indication (optional)',
                hintText: 'e.g. Acute peritonitis, Open fracture grade II',
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            // Consent is a record, not a tick on the order
            // (20261116100000): theatre asks for it at check-in.
            Text(
              'Consent is recorded on the chart\'s Consents card; '
              'theatre asks for it before pre-op check-in.',
              key: const Key('surgery-consent-note'),
              style: context.text.helper,
            ),
          ],
        ),
        _formGroup('Notes', [
          TextField(
            key: const Key('surgery-notes'),
            controller: _surgeryNotesController,
            minLines: 2,
            maxLines: 5,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              labelText: 'Special pre-op requirements / surgical notes',
              hintText: 'e.g. NPO after midnight, crossmatch 2 units, C-arm in theatre',
            ),
          ),
        ]),
        if (_editingSurgeryId != null)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: () => setState(() {
                _editingSurgeryId = null;
                _surgeryProcedureController.clear();
                _surgeryNotesController.clear();
              }),
              icon: const Icon(LucideIcons.x, size: AppDimensions.iconSm),
              label: const Text('Cancel editing'),
            ),
          ),
      ],
    );
  }
}
