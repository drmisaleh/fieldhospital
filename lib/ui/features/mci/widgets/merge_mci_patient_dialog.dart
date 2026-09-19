import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../data/models/patient.dart';
import '../../patient/controllers/patient_controller.dart';

void showMergeMciPatientDialog(
  BuildContext context,
  Patient sourcePatient, {
  VoidCallback? onMerged,
}) {
  showDialog(
    context: context,
    builder: (dialogContext) => MergeMciPatientDialog(
      sourcePatient: sourcePatient,
      onMerged: onMerged,
    ),
  );
}

class MergeMciPatientDialog extends StatefulWidget {
  final Patient sourcePatient;
  final VoidCallback? onMerged;

  const MergeMciPatientDialog({
    super.key,
    required this.sourcePatient,
    this.onMerged,
  });

  @override
  State<MergeMciPatientDialog> createState() => _MergeMciPatientDialogState();
}

class _MergeMciPatientDialogState extends State<MergeMciPatientDialog> {
  final TextEditingController _searchController = TextEditingController();
  final TextEditingController _notesController = TextEditingController();

  // Create new profile state & controllers
  bool _isCreatingProfile = false;
  final _createFormKey = GlobalKey<FormState>();
  final TextEditingController _newNameController = TextEditingController();
  final TextEditingController _newNationalIdController = TextEditingController();
  final TextEditingController _newPhoneController = TextEditingController();
  late Gender _newGender;
  DateTime? _newDob;
  String? _newBloodGroup;
  bool _isSavingProfile = false;

  Patient? _selectedTarget;
  bool _isSubmitting = false;

  @override
  void initState() {
    super.initState();
    _newGender = widget.sourcePatient.gender;
    _newDob = widget.sourcePatient.dateOfBirth;
    _newBloodGroup = widget.sourcePatient.bloodGroup;
  }

  @override
  void dispose() {
    _searchController.dispose();
    _notesController.dispose();
    _newNameController.dispose();
    _newNationalIdController.dispose();
    _newPhoneController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final patientCtrl = Get.find<PatientController>();

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 820, maxHeight: 720),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFF1E88E5).withAlpha(30),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(LucideIcons.gitMerge,
                        color: Color(0xFF1E88E5), size: 24),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Reconcile MCI Casualty Record',
                          style: TextStyle(
                              fontSize: 18, fontWeight: FontWeight.bold),
                        ),
                        Text(
                          'Merge temporary casualty ${widget.sourcePatient.name} into an official permanent patient profile',
                          style:
                              const TextStyle(fontSize: 12, color: Colors.grey),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, size: 20),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // Forensic Wristband Traceability Notice
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: Colors.amber.shade50,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.amber.shade300),
                ),
                child: Row(
                  children: [
                    Icon(LucideIcons.shieldAlert,
                        size: 18, color: Colors.amber.shade800),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'All clinical encounters, vitals, lab orders, blood transfusions, and surgical records '
                        'will be moved to the target patient. The temporary casualty tag will be permanently '
                        'retained in the chart for wristband audit trail verification.',
                        style: TextStyle(
                            fontSize: 12, color: Colors.amber.shade900),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // Side-by-side comparison
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // LEFT: Source Temporary Casualty
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: Colors.grey.shade50,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: Colors.grey.shade300),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                const Icon(Icons.emergency_outlined,
                                    size: 16, color: Color(0xFFD32F2F)),
                                const SizedBox(width: 6),
                                Text(
                                  'TEMPORARY CASUALTY',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w900,
                                    color: Colors.grey.shade700,
                                    letterSpacing: 0.5,
                                  ),
                                ),
                              ],
                            ),
                            const Divider(height: 16),
                            _buildInfoRow('Identifier / Tag',
                                widget.sourcePatient.displayIdentifier),
                            _buildInfoRow('Gender',
                                widget.sourcePatient.gender.name.toUpperCase()),
                            _buildInfoRow(
                                'Age', '${widget.sourcePatient.age} yrs (est)'),
                            _buildInfoRow(
                              'Wristband Label',
                              widget.sourcePatient.unidentifiedLabel ?? 'None',
                            ),
                            _buildInfoRow(
                              'Registered',
                              '${widget.sourcePatient.createdAt.hour.toString().padLeft(2, '0')}:${widget.sourcePatient.createdAt.minute.toString().padLeft(2, '0')}',
                            ),
                            const Spacer(),
                            Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: const Color(0xFFD32F2F).withAlpha(20),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: const Row(
                                children: [
                                  Icon(Icons.archive_outlined,
                                      size: 16, color: Color(0xFFD32F2F)),
                                  SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      'Will be deactivated & archived',
                                      style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.bold,
                                          color: Color(0xFFD32F2F)),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 14),

                    // RIGHT: Target Patient Search & Selection / Creation
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: _selectedTarget != null
                              ? const Color(0xFF1E88E5).withAlpha(10)
                              : Colors.white,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: _selectedTarget != null
                                ? const Color(0xFF1E88E5)
                                : Colors.grey.shade300,
                            width: _selectedTarget != null ? 1.5 : 1.0,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Expanded(
                                  child: Row(
                                    children: [
                                      Icon(
                                        _isCreatingProfile
                                            ? Icons.person_add_alt_1
                                            : Icons.person_outline,
                                        size: 16,
                                        color: const Color(0xFF1E88E5),
                                      ),
                                      const SizedBox(width: 6),
                                      Expanded(
                                        child: Text(
                                          _selectedTarget != null
                                              ? 'TARGET PROFILE'
                                              : (_isCreatingProfile
                                                  ? 'NEW PATIENT PROFILE'
                                                  : 'TARGET PROFILE'),
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w900,
                                            color: Colors.grey.shade700,
                                            letterSpacing: 0.5,
                                          ),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                if (_selectedTarget != null)
                                  InkWell(
                                    onTap: () => setState(
                                        () => _selectedTarget = null),
                                    child: const Text(
                                      'Change',
                                      style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.bold,
                                          color: Color(0xFF1E88E5)),
                                    ),
                                  )
                                else if (_isCreatingProfile)
                                  InkWell(
                                    onTap: () => setState(
                                        () => _isCreatingProfile = false),
                                    child: const Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(Icons.search,
                                            size: 13,
                                            color: Color(0xFF1E88E5)),
                                        SizedBox(width: 4),
                                        Text(
                                          'Search Existing',
                                          style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.bold,
                                              color: Color(0xFF1E88E5)),
                                        ),
                                      ],
                                    ),
                                  )
                                else
                                  InkWell(
                                    onTap: () => setState(
                                        () => _isCreatingProfile = true),
                                    child: const Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(Icons.person_add_alt_1,
                                            size: 13,
                                            color: Color(0xFF1E88E5)),
                                        SizedBox(width: 4),
                                        Text(
                                          'Create New',
                                          style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.bold,
                                              color: Color(0xFF1E88E5)),
                                        ),
                                      ],
                                    ),
                                  ),
                              ],
                            ),
                            const Divider(height: 16),
                            if (_selectedTarget != null) ...[
                              _buildInfoRow('Full Name', _selectedTarget!.name),
                              _buildInfoRow('National ID',
                                  _selectedTarget!.nationalId.isNotEmpty
                                      ? _selectedTarget!.nationalId
                                      : 'N/A'),
                              _buildInfoRow('Gender',
                                  _selectedTarget!.gender.name.toUpperCase()),
                              _buildInfoRow(
                                  'Age', '${_selectedTarget!.age} yrs'),
                              _buildInfoRow(
                                'Blood Group',
                                _selectedTarget!.bloodGroup ?? 'Unknown',
                              ),
                              _buildInfoRow(
                                'Allergies',
                                _selectedTarget!.allergiesDisplay,
                              ),
                              const Spacer(),
                              Container(
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF2E7D32).withAlpha(20),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: const Row(
                                  children: [
                                    Icon(Icons.check_circle_outline,
                                        size: 16, color: Color(0xFF2E7D32)),
                                    SizedBox(width: 6),
                                    Expanded(
                                      child: Text(
                                        'Target profile selected for merge',
                                        style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.bold,
                                            color: Color(0xFF2E7D32)),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ] else if (_isCreatingProfile) ...[
                              // INLINE REGISTRATION FORM
                              Expanded(
                                child: Form(
                                  key: _createFormKey,
                                  child: SingleChildScrollView(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        TextFormField(
                                          controller: _newNameController,
                                          autofocus: true,
                                          decoration: InputDecoration(
                                            labelText: 'Full Name *',
                                            hintText: 'e.g. Fatima Ali',
                                            isDense: true,
                                            border: OutlineInputBorder(
                                                borderRadius:
                                                    BorderRadius.circular(8)),
                                            contentPadding:
                                                const EdgeInsets.symmetric(
                                                    horizontal: 10,
                                                    vertical: 9),
                                          ),
                                          style: const TextStyle(fontSize: 12),
                                          validator: (v) =>
                                              (v == null || v.trim().isEmpty)
                                                  ? 'Full name is required'
                                                  : null,
                                        ),
                                        const SizedBox(height: 8),
                                        Row(
                                          children: [
                                            Expanded(
                                              child: TextFormField(
                                                controller:
                                                    _newNationalIdController,
                                                decoration: InputDecoration(
                                                  labelText:
                                                      'National ID / Iqama',
                                                  isDense: true,
                                                  border: OutlineInputBorder(
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              8)),
                                                  contentPadding:
                                                      const EdgeInsets.symmetric(
                                                          horizontal: 10,
                                                          vertical: 9),
                                                ),
                                                style: const TextStyle(
                                                    fontSize: 12),
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            Expanded(
                                              child: TextFormField(
                                                controller: _newPhoneController,
                                                keyboardType:
                                                    TextInputType.phone,
                                                decoration: InputDecoration(
                                                  labelText: 'Phone Number',
                                                  isDense: true,
                                                  border: OutlineInputBorder(
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              8)),
                                                  contentPadding:
                                                      const EdgeInsets.symmetric(
                                                          horizontal: 10,
                                                          vertical: 9),
                                                ),
                                                style: const TextStyle(
                                                    fontSize: 12),
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 8),
                                        Row(
                                          children: [
                                            Expanded(
                                              child: DropdownButtonFormField<
                                                  Gender>(
                                                initialValue: _newGender,
                                                decoration: InputDecoration(
                                                  labelText: 'Gender',
                                                  isDense: true,
                                                  border: OutlineInputBorder(
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              8)),
                                                  contentPadding:
                                                      const EdgeInsets.symmetric(
                                                          horizontal: 10,
                                                          vertical: 9),
                                                ),
                                                items: Gender.values.map((g) {
                                                  return DropdownMenuItem(
                                                    value: g,
                                                    child: Text(g.displayName,
                                                        style: const TextStyle(
                                                            fontSize: 12)),
                                                  );
                                                }).toList(),
                                                onChanged: (v) {
                                                  if (v != null) {
                                                    setState(
                                                        () => _newGender = v);
                                                  }
                                                },
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            Expanded(
                                              child: InkWell(
                                                onTap: () async {
                                                  final picked =
                                                      await showDatePicker(
                                                    context: context,
                                                    initialDate: _newDob ??
                                                        DateTime.now(),
                                                    firstDate: DateTime(1900),
                                                    lastDate: DateTime.now(),
                                                  );
                                                  if (picked != null) {
                                                    setState(() =>
                                                        _newDob = picked);
                                                  }
                                                },
                                                child: InputDecorator(
                                                  decoration: InputDecoration(
                                                    labelText: 'Date of Birth',
                                                    isDense: true,
                                                    border: OutlineInputBorder(
                                                        borderRadius:
                                                            BorderRadius.circular(
                                                                8)),
                                                    contentPadding:
                                                        const EdgeInsets.symmetric(
                                                            horizontal: 10,
                                                            vertical: 9),
                                                  ),
                                                  child: Text(
                                                    _newDob != null
                                                        ? '${_newDob!.year}-${_newDob!.month.toString().padLeft(2, '0')}-${_newDob!.day.toString().padLeft(2, '0')}'
                                                        : 'Select Date',
                                                    style: const TextStyle(
                                                        fontSize: 12),
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 8),
                                        DropdownButtonFormField<String>(
                                          initialValue: _newBloodGroup,
                                          decoration: InputDecoration(
                                            labelText: 'Blood Group (Optional)',
                                            isDense: true,
                                            border: OutlineInputBorder(
                                                borderRadius:
                                                    BorderRadius.circular(8)),
                                            contentPadding:
                                                const EdgeInsets.symmetric(
                                                    horizontal: 10,
                                                    vertical: 9),
                                          ),
                                          items: const [
                                            DropdownMenuItem(
                                                value: null,
                                                child: Text('Unknown',
                                                    style: TextStyle(
                                                        fontSize: 12))),
                                            DropdownMenuItem(
                                                value: 'A+',
                                                child: Text('A+',
                                                    style: TextStyle(
                                                        fontSize: 12))),
                                            DropdownMenuItem(
                                                value: 'A-',
                                                child: Text('A-',
                                                    style: TextStyle(
                                                        fontSize: 12))),
                                            DropdownMenuItem(
                                                value: 'B+',
                                                child: Text('B+',
                                                    style: TextStyle(
                                                        fontSize: 12))),
                                            DropdownMenuItem(
                                                value: 'B-',
                                                child: Text('B-',
                                                    style: TextStyle(
                                                        fontSize: 12))),
                                            DropdownMenuItem(
                                                value: 'AB+',
                                                child: Text('AB+',
                                                    style: TextStyle(
                                                        fontSize: 12))),
                                            DropdownMenuItem(
                                                value: 'AB-',
                                                child: Text('AB-',
                                                    style: TextStyle(
                                                        fontSize: 12))),
                                            DropdownMenuItem(
                                                value: 'O+',
                                                child: Text('O+',
                                                    style: TextStyle(
                                                        fontSize: 12))),
                                            DropdownMenuItem(
                                                value: 'O-',
                                                child: Text('O-',
                                                    style: TextStyle(
                                                        fontSize: 12))),
                                          ],
                                          onChanged: (v) => setState(
                                              () => _newBloodGroup = v),
                                        ),
                                        const SizedBox(height: 12),
                                        SizedBox(
                                          height: 38,
                                          child: ElevatedButton.icon(
                                            style: ElevatedButton.styleFrom(
                                              backgroundColor:
                                                  const Color(0xFF1E88E5),
                                              foregroundColor: Colors.white,
                                              shape: RoundedRectangleBorder(
                                                  borderRadius:
                                                      BorderRadius.circular(8)),
                                            ),
                                            icon: _isSavingProfile
                                                ? const SizedBox(
                                                    width: 14,
                                                    height: 14,
                                                    child:
                                                        CircularProgressIndicator(
                                                            strokeWidth: 2,
                                                            color:
                                                                Colors.white),
                                                  )
                                                : const Icon(Icons.check,
                                                    size: 16),
                                            label: const Text(
                                                'Save & Select Profile',
                                                style: TextStyle(
                                                    fontSize: 12,
                                                    fontWeight:
                                                        FontWeight.bold)),
                                            onPressed: _isSavingProfile
                                                ? null
                                                : () async {
                                                    if (!_createFormKey
                                                        .currentState!
                                                        .validate()) {
                                                      return;
                                                    }
                                                    setState(() =>
                                                        _isSavingProfile =
                                                            true);
                                                    try {
                                                      final phone =
                                                          _newPhoneController
                                                              .text
                                                              .trim();
                                                      final created =
                                                          await patientCtrl
                                                              .registerPatient(
                                                        name:
                                                            _newNameController
                                                                .text
                                                                .trim(),
                                                        dateOfBirth: _newDob ??
                                                            DateTime(
                                                                DateTime.now()
                                                                        .year -
                                                                    widget
                                                                        .sourcePatient
                                                                        .age,
                                                                1,
                                                                1),
                                                        nationalId:
                                                            _newNationalIdController
                                                                .text
                                                                .trim(),
                                                        gender: _newGender,
                                                        phoneNumbers:
                                                            phone.isNotEmpty
                                                                ? [phone]
                                                                : [],
                                                        bloodGroup:
                                                            _newBloodGroup,
                                                      );
                                                      if (created != null) {
                                                        setState(() {
                                                          _selectedTarget =
                                                              created;
                                                          _isCreatingProfile =
                                                              false;
                                                        });
                                                      }
                                                    } finally {
                                                      if (mounted) {
                                                        setState(() =>
                                                            _isSavingProfile =
                                                                false);
                                                      }
                                                    }
                                                  },
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ] else ...[
                              // SEARCH VIEW (Rapid intake profiles are strictly hidden)
                              TextField(
                                controller: _searchController,
                                decoration: InputDecoration(
                                  hintText: 'Search by name, ID, phone...',
                                  hintStyle: TextStyle(
                                      fontSize: 12,
                                      color: Colors.grey.shade400),
                                  prefixIcon:
                                      const Icon(Icons.search, size: 18),
                                  isDense: true,
                                  border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(8)),
                                  contentPadding: const EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 8),
                                ),
                                onChanged: (_) => setState(() {}),
                              ),
                              const SizedBox(height: 8),
                              Expanded(
                                child: Obx(() {
                                  final q =
                                      _searchController.text.trim().toLowerCase();
                                  // HIDE other rapid intake and unidentified casualty profiles
                                  final matches = patientCtrl.patients
                                      .where((p) =>
                                          p.id != widget.sourcePatient.id &&
                                          !p.isMerged &&
                                          !p.createdViaRapidIntake &&
                                          !p.isUnidentified &&
                                          (q.isEmpty ||
                                              p.name
                                                  .toLowerCase()
                                                  .contains(q) ||
                                              p.nationalId
                                                  .toLowerCase()
                                                  .contains(q) ||
                                              p.phoneNumbers.any((pn) =>
                                                  pn.contains(q))))
                                      .take(6)
                                      .toList();

                                  if (matches.isEmpty) {
                                    return Center(
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          const Text(
                                            'No matching permanent patients found',
                                            style: TextStyle(
                                                fontSize: 11,
                                                color: Colors.grey),
                                          ),
                                          const SizedBox(height: 10),
                                          OutlinedButton.icon(
                                            style: OutlinedButton.styleFrom(
                                              foregroundColor:
                                                  const Color(0xFF1E88E5),
                                              side: const BorderSide(
                                                  color: Color(0xFF1E88E5)),
                                              shape: RoundedRectangleBorder(
                                                  borderRadius:
                                                      BorderRadius.circular(8)),
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 12,
                                                      vertical: 8),
                                            ),
                                            icon: const Icon(
                                                Icons.person_add_alt_1,
                                                size: 14),
                                            label: const Text(
                                              'Create New Patient Profile',
                                              style: TextStyle(
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.bold),
                                            ),
                                            onPressed: () => setState(() =>
                                                _isCreatingProfile = true),
                                          ),
                                        ],
                                      ),
                                    );
                                  }

                                  return ListView.builder(
                                    itemCount: matches.length,
                                    itemBuilder: (context, idx) {
                                      final p = matches[idx];
                                      return Material(
                                        type: MaterialType.transparency,
                                        child: ListTile(
                                          dense: true,
                                          contentPadding:
                                              const EdgeInsets.symmetric(
                                                  horizontal: 6, vertical: 2),
                                          title: Text(
                                            p.name,
                                            style: const TextStyle(
                                                fontWeight: FontWeight.bold,
                                                fontSize: 13),
                                          ),
                                          subtitle: Text(
                                            'ID: ${p.nationalId.isNotEmpty ? p.nationalId : "N/A"} • ${p.age}y • ${p.gender.name}',
                                            style: const TextStyle(fontSize: 11),
                                          ),
                                          trailing: const Icon(
                                              Icons.chevron_right,
                                              size: 16),
                                          onTap: () => setState(
                                              () => _selectedTarget = p),
                                        ),
                                      );
                                    },
                                  );
                                }),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // Merge Reconciliation Notes
              TextField(
                controller: _notesController,
                decoration: InputDecoration(
                  labelText: 'Reconciliation Notes (Optional)',
                  hintText:
                      'e.g. Identity confirmed by brother; matched wristband #MCI-2-004',
                  hintStyle:
                      TextStyle(fontSize: 12, color: Colors.grey.shade400),
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8)),
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  isDense: true,
                ),
                style: const TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 16),

              // Actions
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: _isSubmitting
                        ? null
                        : () => Navigator.of(context).pop(),
                    child: const Text('Cancel'),
                  ),
                  const SizedBox(width: 12),
                  SizedBox(
                    height: 44,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF1E88E5),
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8)),
                      ),
                      icon: _isSubmitting
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                  strokeWidth: 2, color: Colors.white),
                            )
                          : const Icon(LucideIcons.gitMerge, size: 16),
                      label: const Text('Confirm & Merge Records',
                          style: TextStyle(fontWeight: FontWeight.bold)),
                      onPressed: (_selectedTarget == null || _isSubmitting)
                          ? null
                          : () async {
                              setState(() => _isSubmitting = true);
                              try {
                                await patientCtrl.mergeMciPatient(
                                  sourcePatientId: widget.sourcePatient.id,
                                  targetPatientId: _selectedTarget!.id,
                                  notes: _notesController.text.trim(),
                                );
                                if (context.mounted) {
                                  Navigator.of(context).pop();
                                  widget.onMerged?.call();
                                }
                              } finally {
                                if (context.mounted) {
                                  setState(() => _isSubmitting = false);
                                }
                              }
                            },
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildInfoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3.0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 110,
            child: Text(
              label,
              style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
  }
}
