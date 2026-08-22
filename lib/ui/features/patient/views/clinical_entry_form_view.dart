import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../data/models/clinical_entry.dart';
import '../../../../data/models/clinical_service.dart';
import '../../../../data/models/patient.dart';
import '../controllers/patient_controller.dart';
import '../widgets/clinical_entry_form_dialog.dart';

class ClinicalEntryFormView extends StatefulWidget {
  final ClinicalService? encounter;
  final Patient? patient;
  final ClinicalEntryType? entryType;
  final ClinicalEntry? existingEntry;
  final String? patientIdParam;
  final String? encounterIdParam;
  final String? entryTypeParam;

  const ClinicalEntryFormView({
    super.key,
    this.encounter,
    this.patient,
    this.entryType,
    this.existingEntry,
    this.patientIdParam,
    this.encounterIdParam,
    this.entryTypeParam,
  });

  @override
  State<ClinicalEntryFormView> createState() => _ClinicalEntryFormViewState();
}

class _ClinicalEntryFormViewState extends State<ClinicalEntryFormView> {
  ClinicalService? _encounter;
  Patient? _patient;
  ClinicalEntryType _entryType = ClinicalEntryType.initialAssessment;
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _resolveData();
  }

  void _resolveData() {
    if (widget.encounter != null && widget.patient != null && widget.entryType != null) {
      _encounter = widget.encounter;
      _patient = widget.patient;
      _entryType = widget.entryType!;
      _isLoading = false;
      return;
    }

    final patientCtrl = Get.find<PatientController>();
    Map<String, dynamic>? args;

    try {
      final routerExtra = GoRouterState.of(context).extra;
      if (routerExtra is Map<String, dynamic>) {
        args = routerExtra;
      }
    } catch (_) {}

    args ??= Get.arguments as Map<String, dynamic>?;

    if (args != null) {
      _encounter = args['encounter'] as ClinicalService?;
      _patient = args['patient'] as Patient?;
      if (args['entryType'] is ClinicalEntryType) {
        _entryType = args['entryType'] as ClinicalEntryType;
      }
    }

    final pId = widget.patientIdParam ?? _patient?.id;
    if (_patient == null && pId != null && pId.isNotEmpty) {
      _patient = patientCtrl.patients.firstWhereOrNull((p) => p.id == pId);
    }

    final encId = widget.encounterIdParam ?? _encounter?.id;
    if (_encounter == null && encId != null && encId.isNotEmpty) {
      _encounter = patientCtrl.allEncounters.firstWhereOrNull((e) => e.id == encId);
    }

    if (widget.entryTypeParam != null) {
      _entryType = ClinicalEntryType.values.firstWhere(
        (e) => e.name.toLowerCase() == widget.entryTypeParam!.toLowerCase(),
        orElse: () => ClinicalEntryType.initialAssessment,
      );
    }

    setState(() {
      _isLoading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    if (_encounter == null || _patient == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Clinical Entry')),
        body: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(LucideIcons.alertCircle, size: 48, color: Colors.orange),
              const SizedBox(height: 16),
              const Text(
                'Encounter or Patient details not found',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 16),
              ElevatedButton.icon(
                onPressed: () => context.pop(),
                icon: const Icon(LucideIcons.arrowLeft),
                label: const Text('Go Back'),
              ),
            ],
          ),
        ),
      );
    }

    return ClinicalEntryFormDialog(
      encounter: _encounter!,
      patient: _patient!,
      entryType: _entryType,
      existingEntry: widget.existingEntry,
      isDedicatedView: true,
    );
  }
}
