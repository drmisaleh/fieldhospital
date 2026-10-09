import 'package:flutter/material.dart';
import 'package:icrc_fieldhospital/ui/features/common/widgets/app_toast.dart';
import 'package:go_router/go_router.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:intl/intl.dart';
import 'package:board_datetime_picker/board_datetime_picker.dart';
import '../controllers/patient_controller.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../../../data/models/patient.dart';
import '../../../../data/models/app_permissions.dart';
import '../../../../app/routes/app_routes.dart';
import '../../../../app/routes/app_links.dart';
import '../../../../app/theme/app_theme.dart' show AppDimensions;

class PatientListView extends StatefulWidget {
  const PatientListView({super.key});

  @override
  State<PatientListView> createState() => _PatientListViewState();
}

class _PatientListViewState extends State<PatientListView> {
  final PatientController patientCtrl = Get.find<PatientController>();
  final AuthController authCtrl = Get.find<AuthController>();
  late final TextEditingController _searchCtrl;
  late final ScrollController _scrollController;
  bool _urlSynced = false;

  @override
  void initState() {
    super.initState();
    _searchCtrl = TextEditingController(text: patientCtrl.searchQuery.value);

    _scrollController = ScrollController(
      initialScrollOffset: patientCtrl.scrollOffset.value,
    );
    _scrollController.addListener(_onScroll);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients && patientCtrl.scrollOffset.value > 0) {
        final maxScroll = _scrollController.position.maxScrollExtent;
        final target = patientCtrl.scrollOffset.value.clamp(0.0, maxScroll);
        if ((_scrollController.offset - target).abs() > 1.0) {
          _scrollController.jumpTo(target);
        }
      }
    });
  }

  void _onScroll() {
    if (_scrollController.hasClients) {
      patientCtrl.scrollOffset.value = _scrollController.offset;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_urlSynced) {
      _urlSynced = true;
      try {
        final queryParams = GoRouterState.of(context).uri.queryParameters;
        if (queryParams.containsKey('q')) {
          final q = queryParams['q']!;
          patientCtrl.searchQuery.value = q;
          _searchCtrl.text = q;
        }
      } catch (_) {}
    }
  }

  void _updateUrl() {
    final params = <String, String>{};
    if (patientCtrl.searchQuery.value.isNotEmpty) {
      params['q'] = patientCtrl.searchQuery.value;
    }

    final uri = Uri(path: Routes.PATIENTS, queryParameters: params);
    context.replace(uri.toString());
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Patient Registry'),
        actions: [
          Obx(() {
            // Check permission to register patients
            if (authCtrl.can(AppPermissions.createEncounter)) {
              return Padding(
                padding: const EdgeInsets.only(right: 16.0),
                child: ElevatedButton.icon(
                  onPressed: () =>
                      _showRegisterPatientDialog(context, patientCtrl),
                  icon: const Icon(LucideIcons.userPlus, size: 16),
                  label: const Text('New Patient'),
                  style: ElevatedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                  ),
                ),
              );
            }
            return const SizedBox.shrink();
          }),
        ],
      ),
      floatingActionButton: Obx(() {
        if (authCtrl.can(AppPermissions.createEncounter)) {
          return FloatingActionButton(
            onPressed: () => _showRegisterPatientDialog(context, patientCtrl),
            tooltip: 'Register New Patient',
            child: const Icon(LucideIcons.userPlus),
          );
        }
        return const SizedBox.shrink();
      }),
      body: Column(
        children: [
          // Search & Filters panel
          Padding(
            padding: const EdgeInsets.all(16.0),
            child: TextField(
              controller: _searchCtrl,
              onChanged: (val) {
                patientCtrl.searchQuery.value = val.trim();
                _updateUrl();
              },
              decoration: InputDecoration(
                hintText:
                    'Search patients by name, MRN, or National ID...',
                prefixIcon: const Icon(LucideIcons.search, size: 20),
                suffixIcon: Obx(
                  () => patientCtrl.searchQuery.value.isNotEmpty
                      ? IconButton(
                          icon: const Icon(LucideIcons.x, size: 16),
                          onPressed: () {
                            _searchCtrl.clear();
                            patientCtrl.searchQuery.value = '';
                            _updateUrl();
                          },
                        )
                      : const SizedBox.shrink(),
                ),
              ),
            ),
          ),

          // Patient List
          Expanded(
            child: Obx(() {
              if (patientCtrl.filteredPatients.isEmpty) {
                return Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        LucideIcons.users,
                        size: 64,
                        color: isDark
                            ? const Color(0xFF334155)
                            : const Color(0xFFCBD5E1),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        patientCtrl.searchQuery.value.isEmpty
                            ? 'No Patients Registered'
                            : 'No Patients Match Search',
                        style: theme.textTheme.titleLarge?.copyWith(
                          color: isDark ? Colors.white60 : Colors.black45,
                        ),
                      ),
                    ],
                  ),
                );
              }

              return LayoutBuilder(
                builder: (context, constraints) {
                  final isWide = constraints.maxWidth > 800;

                  if (isWide) {
                    return GridView.builder(
                      controller: _scrollController,
                      padding: const EdgeInsets.only(
                        left: 16,
                        right: 16,
                        bottom: 16,
                        top: 0,
                      ),
                      gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                        maxCrossAxisExtent: 450,
                        mainAxisExtent: AppDimensions.scaled(context, 140),
                        crossAxisSpacing: 16,
                        mainAxisSpacing: 16,
                      ),
                      itemCount: patientCtrl.filteredPatients.length,
                      itemBuilder: (context, index) {
                        final patient = patientCtrl.filteredPatients[index];
                        return _PatientCard(
                          key: ValueKey(patient.id),
                          patient: patient,
                        );
                      },
                    );
                  }

                  return ListView.separated(
                    controller: _scrollController,
                    padding: const EdgeInsets.only(
                      left: 16,
                      right: 16,
                      bottom: 8,
                      top: 0,
                    ),
                    itemCount: patientCtrl.filteredPatients.length,
                    separatorBuilder: (context, index) =>
                        const SizedBox(height: 12),
                    itemBuilder: (context, index) {
                      final patient = patientCtrl.filteredPatients[index];
                      return _PatientCard(
                        key: ValueKey(patient.id),
                        patient: patient,
                      );
                    },
                  );
                },
              );
            }),
          ),
        ],
      ),
    );
  }

  void _showRegisterPatientDialog(
    BuildContext context,
    PatientController patientCtrl,
  ) {
    showGeneralDialog(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Register Patient',
      transitionDuration: const Duration(milliseconds: 300),
      pageBuilder: (context, animation, secondaryAnimation) {
        return Align(
          alignment: Alignment.centerRight,
          child: SlideTransition(
            position: Tween<Offset>(begin: const Offset(1, 0), end: Offset.zero)
                .animate(
                  CurvedAnimation(
                    parent: animation,
                    curve: Curves.easeOutCubic,
                  ),
                ),
            child: _RegisterPatientForm(patientCtrl: patientCtrl),
          ),
        );
      },
    );
  }
}

class _PatientCard extends StatelessWidget {
  final Patient patient;

  const _PatientCard({super.key, required this.patient});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    final dobFormatted = DateFormat('MMM dd, yyyy').format(patient.dateOfBirth);

    return RepaintBoundary(
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTap: () {
            // Navigation alone opens the chart. Writing a selection here would
            // land in whichever chart is focused, so tapping a row while
            // reading another patient overwrote that patient.
            context.go(AppLinks.patient(patient.id));
          },
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1E293B) : Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: isDark
                    ? const Color(0xFF334155)
                    : const Color(0xFFE2E8F0),
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.02),
                  blurRadius: 10,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Row(
              children: [
                // Avatar
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: patient.gender == Gender.male
                        ? const Color(0xFF3B82F6).withValues(alpha: 0.1)
                        : patient.gender == Gender.female
                        ? const Color(0xFFEC4899).withValues(alpha: 0.1)
                        : const Color(0xFF8B5CF6).withValues(alpha: 0.1),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    patient.gender == Gender.male
                        ? LucideIcons.user
                        : patient.gender == Gender.female
                        ? LucideIcons.user2
                        : LucideIcons.users,
                    color: patient.gender == Gender.male
                        ? const Color(0xFF3B82F6)
                        : patient.gender == Gender.female
                        ? const Color(0xFFEC4899)
                        : const Color(0xFF8B5CF6),
                  ),
                ),
                const SizedBox(width: 16),

                // Patient Core Details
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        patient.name,
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontSize: 16,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Wrap(
                        children: [
                          Text(
                            'DOB: $dobFormatted (${patient.ageString})',
                            style: theme.textTheme.bodyMedium,
                          ),
                          const SizedBox(width: 12),
                          Container(
                            width: 4,
                            height: 4,
                            decoration: BoxDecoration(
                              color: isDark ? Colors.white24 : Colors.black26,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Text(
                            'ID: ${patient.nationalId}',
                            style: theme.textTheme.bodyMedium,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),

                const Icon(
                  LucideIcons.chevronRight,
                  size: 16,
                  color: Colors.grey,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RegisterPatientForm extends StatefulWidget {
  final PatientController patientCtrl;

  const _RegisterPatientForm({required this.patientCtrl});

  @override
  State<_RegisterPatientForm> createState() => _RegisterPatientFormState();
}

class _RegisterPatientFormState extends State<_RegisterPatientForm> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _nationalIdCtrl = TextEditingController();
  final List<TextEditingController> _phoneCtrls = [TextEditingController()];

  DateTime? _dob;
  // Asked, never assumed: a default of male passed every pregnancy check
  // for a woman registered in a hurry.
  Gender? _gender;

  @override
  void initState() {
    super.initState();
    final query = widget.patientCtrl.searchQuery.value.trim();
    if (query.isNotEmpty) {
      final hasLetters = RegExp(r'[a-zA-Z\u0600-\u06FF]').hasMatch(query);
      final hasDigits = RegExp(r'[0-9]').hasMatch(query);

      if (hasDigits && !hasLetters) {
        _nationalIdCtrl.text = query;
      } else {
        _nameCtrl.text = query;
      }
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _nationalIdCtrl.dispose();
    for (var ctrl in _phoneCtrls) {
      ctrl.dispose();
    }
    super.dispose();
  }

  void _addPhone() {
    setState(() {
      _phoneCtrls.add(TextEditingController());
    });
  }

  void _removePhone(int index) {
    if (_phoneCtrls.length > 1) {
      setState(() {
        _phoneCtrls[index].dispose();
        _phoneCtrls.removeAt(index);
      });
    }
  }

  void _selectDate(BuildContext context) async {
    final picked = await showBoardDateTimePicker(
      context: context,
      pickerType: DateTimePickerType.date,
      initialDate:
          _dob ?? DateTime.now().subtract(const Duration(days: 365 * 30)),
      maximumDate: DateTime.now(),
      minimumDate: DateTime(1900),
    );
    if (picked != null) {
      setState(() {
        _dob = picked;
      });
    }
  }

  void _submit() async {
    if (_formKey.currentState!.validate()) {
      if (_dob == null) {
        AppToast.snackbar(
          'Input Required',
          'Please select a Date of Birth',
          snackPosition: SnackPosition.BOTTOM,
        );
        return;
      }

      final phoneNumbers = _phoneCtrls
          .map((c) => c.text.trim())
          .where((t) => t.isNotEmpty)
          .toList();

      if (phoneNumbers.isEmpty) {
        AppToast.snackbar(
          'Input Required',
          'Please provide at least one phone number',
          snackPosition: SnackPosition.BOTTOM,
        );
        return;
      }

      await widget.patientCtrl.registerPatient(
        name: _nameCtrl.text.trim(),
        dateOfBirth: _dob!,
        nationalId: _nationalIdCtrl.text.trim(),
        gender: _gender!,
        phoneNumbers: phoneNumbers,
      );

      if (mounted) {
        Navigator.pop(context);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Material(
      color: Colors.transparent,
      child: Container(
        width: MediaQuery.of(context).size.width * 0.45,
        constraints: const BoxConstraints(minWidth: 320, maxWidth: 500),
        decoration: BoxDecoration(
          color: theme.scaffoldBackgroundColor,
          border: Border(
            left: BorderSide(
              color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
            ),
          ),
        ),
        padding: const EdgeInsets.all(24.0),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Register New Patient',
                    style: theme.textTheme.headlineMedium,
                  ),
                  IconButton(
                    icon: const Icon(LucideIcons.x),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
              const Divider(height: 32),

              // Fields
              Expanded(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TextFormField(
                        controller: _nameCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Full Name',
                          prefixIcon: Icon(LucideIcons.user, size: 20),
                        ),
                        validator: (val) => val == null || val.isEmpty
                            ? 'Enter full name'
                            : null,
                      ),
                      const SizedBox(height: 20),

                      // DOB Selector
                      InkWell(
                        onTap: () => _selectDate(context),
                        borderRadius: BorderRadius.circular(12),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 14,
                          ),
                          decoration: BoxDecoration(
                            color: isDark
                                ? const Color(0xFF0F172A)
                                : const Color(0xFFF1F5F9),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: isDark
                                  ? const Color(0xFF334155)
                                  : const Color(0xFFE2E8F0),
                            ),
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                LucideIcons.calendar,
                                size: 20,
                                color: Colors.grey,
                              ),
                              const SizedBox(width: 12),
                              Text(
                                _dob == null
                                    ? 'Select Date of Birth'
                                    : 'DOB: ${DateFormat('MMM dd, yyyy').format(_dob!)}',
                                style: TextStyle(
                                  fontSize: 16,
                                  color: _dob == null
                                      ? Colors.grey
                                      : theme.textTheme.bodyLarge?.color,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 20),

                      TextFormField(
                        controller: _nationalIdCtrl,
                        decoration: const InputDecoration(
                          labelText: 'National ID Number',
                          prefixIcon: Icon(LucideIcons.fingerprint, size: 20),
                        ),
                        validator: (val) => val == null || val.isEmpty
                            ? 'Enter National ID'
                            : null,
                      ),
                      const SizedBox(height: 20),

                      // Gender Dropdown
                      DropdownButtonFormField<Gender>(
                        key: const Key('register-patient-sex'),
                        initialValue: _gender,
                        decoration: const InputDecoration(
                          labelText: 'Sex *',
                          prefixIcon: Icon(LucideIcons.info, size: 20),
                        ),
                        items: Gender.values.map((g) {
                          return DropdownMenuItem<Gender>(
                            value: g,
                            child: Text(g.displayName),
                          );
                        }).toList(),
                        validator: (g) => g == null ? 'Required' : null,
                        onChanged: (val) => setState(() => _gender = val),
                      ),
                      const SizedBox(height: 24),

                      // Dynamic Contact Numbers
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Contact Numbers',
                            style: theme.textTheme.titleLarge,
                          ),
                          TextButton.icon(
                            onPressed: _addPhone,
                            icon: const Icon(LucideIcons.plus, size: 16),
                            label: const Text('Add Phone'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      ListView.separated(
                        shrinkWrap: true,
                        padding: const EdgeInsets.only(top: 0),
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: _phoneCtrls.length,
                        separatorBuilder: (context, index) =>
                            const SizedBox(height: 12),
                        itemBuilder: (context, index) {
                          return Row(
                            children: [
                              Expanded(
                                child: TextFormField(
                                  controller: _phoneCtrls[index],
                                  keyboardType: TextInputType.phone,
                                  decoration: InputDecoration(
                                    labelText: 'Phone Number #${index + 1}',
                                    prefixIcon: const Icon(
                                      LucideIcons.phone,
                                      size: 20,
                                    ),
                                  ),
                                  validator: (val) => val == null || val.isEmpty
                                      ? 'Enter phone number'
                                      : null,
                                ),
                              ),
                              if (_phoneCtrls.length > 1) ...[
                                const SizedBox(width: 8),
                                IconButton(
                                  icon: const Icon(
                                    LucideIcons.trash2,
                                    color: Colors.red,
                                  ),
                                  onPressed: () => _removePhone(index),
                                ),
                              ],
                            ],
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),

              const SizedBox(height: 24),

              Obx(
                () => ElevatedButton(
                  onPressed: widget.patientCtrl.isLoading.value
                      ? null
                      : _submit,
                  child: widget.patientCtrl.isLoading.value
                      ? const SizedBox(
                          height: 20,
                          width: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            valueColor: AlwaysStoppedAnimation(Colors.white),
                          ),
                        )
                      : const Text('Save Patient File'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
