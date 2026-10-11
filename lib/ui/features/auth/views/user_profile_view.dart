import 'dart:typed_data';
import 'package:fieldhospital/ui/features/common/widgets/app_toast.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:get/get.dart';
import 'package:image_picker/image_picker.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../app/theme/app_theme.dart';
import '../../../../data/services/facility_identity.dart';
import '../../../../data/services/service_provider.dart';
import '../../../../data/services/storage_service.dart';
import '../../../widgets/attachment_section.dart';
import '../controllers/auth_controller.dart';
import '../widgets/badge_sign_in_card.dart';
import '../../patient/widgets/smart_tools/smart_phrase_library.dart';

class UserProfileView extends StatefulWidget {
  const UserProfileView({super.key});

  @override
  State<UserProfileView> createState() => _UserProfileViewState();
}

class _UserProfileViewState extends State<UserProfileView> {
  final _formKey = GlobalKey<FormState>();
  late TextEditingController _nameController;
  String? _selectedPhotoUrl;
  bool _isUploadingPhoto = false;

  @override
  void initState() {
    super.initState();
    final authCtrl = Get.find<AuthController>();
    final currentUser = authCtrl.user.value;
    _nameController = TextEditingController(text: currentUser?.name ?? '');
    _selectedPhotoUrl = currentUser?.photoUrl;
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  StorageService get _storageService {
    try {
      return Get.find<ServiceProvider>().storage;
    } catch (_) {
      return MockStorageService();
    }
  }

  Future<void> _pickPhoto(ImageSource source) async {
    try {
      final ImagePicker picker = ImagePicker();
      final XFile? image = await picker.pickImage(
        source: source,
        imageQuality: 85,
        maxWidth: 1024,
        maxHeight: 1024,
      );

      if (image != null) {
        setState(() {
          _isUploadingPhoto = true;
        });

        final Uint8List bytes = await image.readAsBytes();
        final timestamp = DateTime.now().millisecondsSinceEpoch;
        final destination = 'profiles/user_avatar_$timestamp.jpg';
        final mimeType = image.mimeType ?? 'image/jpeg';

        final uploadedUrl = await _storageService.uploadData(
          destination,
          bytes,
          mimeType,
        );

        setState(() {
          _selectedPhotoUrl = uploadedUrl;
          _isUploadingPhoto = false;
        });
      }
    } catch (e) {
      setState(() {
        _isUploadingPhoto = false;
      });
      AppToast.snackbar(
        'Upload Failed',
        'Could not update profile photo: ${e.toString()}',
        backgroundColor: Colors.red.withValues(alpha: 0.8),
        colorText: Colors.white,
      );
    }
  }

  bool _isSaving = false;

  void _saveProfile() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    if (_isSaving) return;

    setState(() => _isSaving = true);
    try {
      final authCtrl = Get.find<AuthController>();
      final newName = _nameController.text.trim();

      await authCtrl.updateUserProfile(
        name: newName,
        photoUrl: _selectedPhotoUrl,
      );

      if (mounted) {
        Navigator.of(context).pop();
      }
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final authCtrl = Get.find<AuthController>();

    return Scaffold(
      appBar: AppBar(
        title: const Text('User Profile & Account'),
        leading: IconButton(
          icon: const Icon(LucideIcons.arrowLeft),
          onPressed: () {
            if (context.canPop()) {
              context.pop();
            } else {
              context.go('/dashboard');
            }
          },
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: FilledButton.icon(
              onPressed: _isSaving ? null : _saveProfile,
              icon: _isSaving
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    )
                  : const Icon(LucideIcons.check, size: 16),
              label: const Text('Save Changes'),
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF0D9488),
                foregroundColor: Colors.white,
              ),
            ),
          ),
        ],
      ),
      body: Obx(() {
        final user = authCtrl.user.value;
        if (user == null) {
          return const Center(child: Text('No active user logged in'));
        }

        return SingleChildScrollView(
          child: Column(
            children: [
              // Profile Cover Banner & Avatar
              Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.bottomCenter,
                children: [
                  Container(
                    height: 160,
                    width: double.infinity,
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        colors: [Color(0xFF0D9488), Color(0xFF0F766E), Color(0xFF115E59)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                    ),
                    child: Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            LucideIcons.hospital,
                            size: 40,
                            color: Colors.white.withValues(alpha: 0.25),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${FacilityIdentity.currentName} Medical Staff Portal',
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.6),
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                  // Avatar overlapping cover
                  Positioned(
                    bottom: -50,
                    child: Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: theme.scaffoldBackgroundColor,
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.15),
                            blurRadius: 10,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Container(
                        width: 110,
                        height: 110,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: const Color(0xFF0D9488).withValues(alpha: 0.12),
                          border: Border.all(
                            color: const Color(0xFF0D9488),
                            width: 2.5,
                          ),
                        ),
                        child: ClipOval(
                          child: _isUploadingPhoto
                              ? const Center(
                                  child: CircularProgressIndicator(strokeWidth: 2.5),
                                )
                              : (_selectedPhotoUrl != null && _selectedPhotoUrl!.isNotEmpty)
                                  ? AppAttachmentImage(
                                      url: _selectedPhotoUrl!,
                                      width: 110,
                                      height: 110,
                                      fit: BoxFit.cover,
                                    )
                                  : const Icon(
                                      LucideIcons.user,
                                      size: 52,
                                      color: Color(0xFF0D9488),
                                    ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 64),

              // User Header Info Text
              Text(
                user.name,
                style: theme.textTheme.headlineMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                  fontSize: 22,
                ),
              ),
              const SizedBox(height: 4),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFF0D9488).withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Text(
                  authCtrl.getRoleDisplayName(user.role),
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF0D9488),
                  ),
                ),
              ),

              const SizedBox(height: 16),

              // Photo Action Buttons
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  OutlinedButton.icon(
                    onPressed: () => _pickPhoto(ImageSource.camera),
                    icon: const Icon(LucideIcons.camera, size: 15),
                    label: const Text('Capture Photo'),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    ),
                  ),
                  const SizedBox(width: 12),
                  OutlinedButton.icon(
                    onPressed: () => _pickPhoto(ImageSource.gallery),
                    icon: const Icon(LucideIcons.image, size: 15),
                    label: const Text('Choose from Gallery'),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    ),
                  ),
                  if (_selectedPhotoUrl != null && _selectedPhotoUrl!.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    IconButton(
                      icon: const Icon(LucideIcons.trash2, size: 18, color: Colors.redAccent),
                      tooltip: 'Remove photo',
                      onPressed: () {
                        setState(() {
                          _selectedPhotoUrl = null;
                        });
                      },
                    ),
                  ],
                ],
              ),

              const SizedBox(height: 28),

              // Main Form Section
              Center(
                child: Container(
                  constraints: const BoxConstraints(maxWidth: 720),
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Card 1: Personal Details
                        _buildSectionHeader(
                          context,
                          title: 'Personal Information',
                          subtitle: 'Update your display name and profile credentials',
                          icon: LucideIcons.userCheck,
                        ),
                        const SizedBox(height: 12),
                        Card(
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                            side: BorderSide(
                              color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                            ),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(20),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                TextFormField(
                                  controller: _nameController,
                                  decoration: InputDecoration(
                                    labelText: 'Full Name',
                                    hintText: 'Enter your name',
                                    prefixIcon: const Icon(LucideIcons.user, size: 18),
                                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                                  ),
                                  validator: (value) {
                                    if (value == null || value.trim().isEmpty) {
                                      return 'User name cannot be empty';
                                    }
                                    return null;
                                  },
                                ),
                                const SizedBox(height: 16),
                                Container(
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: isDark ? const Color(0xFF1E293B) : Colors.grey.shade100,
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: isDark ? const Color(0xFF334155) : Colors.grey.shade300,
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      const Icon(LucideIcons.mail, size: 18, color: Colors.grey),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            const Text('Email Address', style: TextStyle(fontSize: 11, color: Colors.grey)),
                                            Text(
                                              user.email,
                                              style: const TextStyle(fontWeight: FontWeight.w500, fontSize: 14),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),

                        const SizedBox(height: 24),

                        // Card 2: Medical Role & Security Permissions
                        _buildSectionHeader(
                          context,
                          title: 'Role & System Access',
                          subtitle: 'View assigned medical permissions and system privileges',
                          icon: LucideIcons.shieldCheck,
                        ),
                        const SizedBox(height: 12),
                        Card(
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                            side: BorderSide(
                              color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                            ),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(20),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.all(10),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF0D9488).withValues(alpha: 0.1),
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: const Icon(LucideIcons.stethoscope, color: Color(0xFF0D9488), size: 20),
                                    ),
                                    const SizedBox(width: 14),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          const Text('Medical Staff Role', style: TextStyle(fontSize: 11, color: Colors.grey)),
                                          Text(
                                            authCtrl.getRoleDisplayName(user.role),
                                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                                          ),
                                        ],
                                      ),
                                    ),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF0D9488).withValues(alpha: 0.15),
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: Text(
                                        user.role.toUpperCase(),
                                        style: const TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.bold,
                                          color: Color(0xFF0D9488),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 16),
                                const Divider(),
                                const SizedBox(height: 12),
                                const Text(
                                  'System Permissions:',
                                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.grey),
                                ),
                                const SizedBox(height: 8),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: [
                                    _buildPermissionChip('Patient Records'),
                                    _buildPermissionChip('Clinical Notes'),
                                    _buildPermissionChip('Encounters & Vitals'),
                                    _buildPermissionChip('Surgical Orders'),
                                    _buildPermissionChip('Laboratory & X-Ray'),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),

                        const SizedBox(height: 24),

                        // Card 3: Interface & Theme Preference
                        const BadgeSignInCard(),
                        const SizedBox(height: 28),

                        _buildSectionHeader(
                          context,
                          title: 'My SmartPhrases',
                          subtitle: 'Your .phrases for notes — write, edit, share with colleagues, or copy theirs',
                          icon: LucideIcons.sparkles,
                        ),
                        const SizedBox(height: 12),
                        Card(
                          key: const Key('profile-smart-phrases'),
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                            side: BorderSide(
                              color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                            ),
                          ),
                          child: const Padding(
                            padding: EdgeInsets.all(16),
                            child: SizedBox(
                              height: 520,
                              child: SmartPhraseLibrary(
                                initialFilter: SmartPhraseFilter.mine,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 28),

                        _buildSectionHeader(
                          context,
                          title: 'Appearance Preferences',
                          subtitle: 'Theme mode and text size',
                          icon: LucideIcons.palette,
                        ),
                        const SizedBox(height: AppSpacing.md),
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(AppSpacing.lgPlus),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                _PreferenceRow(
                                  title: 'Theme Mode',
                                  subtitle: 'Select preferred workspace appearance',
                                  control: DropdownButton<String>(
                                    value: user.themeMode ?? 'system',
                                    underline: const SizedBox(),
                                    items: const [
                                      DropdownMenuItem(value: 'system', child: Text('System Default')),
                                      DropdownMenuItem(value: 'light', child: Text('Light Mode')),
                                      DropdownMenuItem(value: 'dark', child: Text('Dark Mode')),
                                    ],
                                    onChanged: (val) {
                                      if (val != null) {
                                        authCtrl.updateThemePreference(val);
                                      }
                                    },
                                  ),
                                ),
                                const Divider(height: AppSpacing.xl),
                                _PreferenceRow(
                                  key: const Key('profile-text-size'),
                                  title: 'Text Size',
                                  subtitle: 'Makes all text larger, on any device you sign in to',
                                  control: DropdownButton<double>(
                                    value: AppTextScale.normalize(user.textScale),
                                    underline: const SizedBox(),
                                    items: [
                                      for (final option in AppTextScale.options)
                                        DropdownMenuItem(
                                          value: option,
                                          child: Text(option == AppTextScale.normal
                                              ? '${AppTextScale.label(option)} (default)'
                                              : AppTextScale.label(option)),
                                        ),
                                    ],
                                    onChanged: (val) {
                                      if (val != null) {
                                        authCtrl.updateTextScalePreference(val);
                                      }
                                    },
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),

                        const SizedBox(height: 40),

                        // Bottom Save Button
                        SizedBox(
                          width: double.infinity,
                          height: 48,
                          child: FilledButton.icon(
                            onPressed: _isSaving ? null : _saveProfile,
                            icon: _isSaving
                                ? const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                  )
                                : const Icon(LucideIcons.check, size: 18),
                            label: const Text('Save Profile Changes', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFF0D9488),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            ),
                          ),
                        ),

                        const SizedBox(height: 40),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      }),
    );
  }

  Widget _buildSectionHeader(
    BuildContext context, {
    required String title,
    required String subtitle,
    required IconData icon,
  }) {
    return Row(
      children: [
        Icon(icon, size: 20, color: const Color(0xFF0D9488)),
        const SizedBox(width: 8),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
            Text(subtitle, style: const TextStyle(fontSize: 12, color: Colors.grey)),
          ],
        ),
      ],
    );
  }

  Widget _buildPermissionChip(String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.grey.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.grey.withValues(alpha: 0.3)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(LucideIcons.checkCircle2, size: 12, color: Color(0xFF0D9488)),
          const SizedBox(width: 4),
          Text(label, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w500)),
        ],
      ),
    );
  }
}

/// A preference: its name and what it does, and the control that sets it.
/// The control drops below the text when the two no longer fit side by side,
/// as happens at large text sizes on a narrow screen.
class _PreferenceRow extends StatelessWidget {
  final String title;
  final String subtitle;
  final Widget control;

  const _PreferenceRow({
    super.key,
    required this.title,
    required this.subtitle,
    required this.control,
  });

  @override
  Widget build(BuildContext context) {
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: AppSpacing.lg,
      runSpacing: AppSpacing.xs,
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(title, style: context.text.cardTitle.copyWith(fontSize: 15)),
              const SizedBox(height: AppSpacing.xxs),
              Text(subtitle, style: context.text.bodySmall.copyWith(color: context.colors.textMuted)),
            ],
          ),
        ),
        control,
      ],
    );
  }
}
