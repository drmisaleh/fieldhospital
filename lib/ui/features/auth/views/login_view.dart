import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../controllers/auth_controller.dart';
import '../controllers/switch_user_controller.dart';
import '../widgets/switch_user_panel.dart';

class LoginView extends StatefulWidget {
  const LoginView({super.key});

  @override
  State<LoginView> createState() => _LoginViewState();
}

class _LoginViewState extends State<LoginView> {
  final AuthController _authCtrl = Get.find<AuthController>();
  
  final _formKey = GlobalKey<FormState>();
  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  
  bool _obscureText = true;

  @override
  void dispose() {
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    if (_formKey.currentState!.validate()) {
      _authCtrl.login(
        _emailCtrl.text.trim(),
        _passwordCtrl.text.trim(),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Scaffold(
      body: LayoutBuilder(
        builder: (context, constraints) {
          final showBrandPanel = constraints.maxWidth > 800;

          return Row(
            children: [
              // Left side: Brand panel (hidden on mobile)
              if (showBrandPanel)
                Expanded(
                  flex: 4,
                  child: Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: isDark 
                            ? [const Color(0xFF0F172A), const Color(0xFF1E293B)]
                            : [const Color(0xFF1E293B), const Color(0xFF0F172A)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                    ),
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.all(48.0),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              padding: const EdgeInsets.all(16),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.08),
                                borderRadius: BorderRadius.circular(24),
                                border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
                              ),
                              child: const Icon(
                                LucideIcons.heartPulse,
                                color: Color(0xFF14B8A6),
                                size: 48,
                              ),
                            ),
                            const SizedBox(height: 32),
                            const Text(
                              'ICRC Field Hospital',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 40,
                                fontWeight: FontWeight.bold,
                                letterSpacing: -1,
                              ),
                            ),
                            const SizedBox(height: 16),
                            Text(
                              'ICRC Field Hospital Patient Management System. Safe, reactive, and compliant.',
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.7),
                                fontSize: 18,
                                height: 1.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                
              // Right side: Login form
              Expanded(
                flex: 5,
                child: Container(
                  color: theme.scaffoldBackgroundColor,
                  child: SafeArea(
                    child: Center(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.symmetric(horizontal: 40.0, vertical: 24.0),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 450),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              // Small Brand logo for mobile
                              if (!showBrandPanel) ...[
                                const Icon(
                                  LucideIcons.heartPulse,
                                  color: Color(0xFF0D9488),
                                  size: 48,
                                ),
                                const SizedBox(height: 16),
                                Text(
                                  'ICRC Field Hospital',
                                  textAlign: TextAlign.center,
                                  style: theme.textTheme.headlineMedium?.copyWith(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                const SizedBox(height: 32),
                              ],
                              
                              Text(
                                'Welcome Back',
                                style: theme.textTheme.headlineMedium,
                              ),
                              const SizedBox(height: 8),
                              Text(
                                'Enter your clinical staff credentials to access patient charts.',
                                style: theme.textTheme.bodyMedium,
                              ),
                              const SizedBox(height: 32),
                              
                              Form(
                                key: _formKey,
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    TextFormField(
                                      controller: _emailCtrl,
                                      keyboardType: TextInputType.emailAddress,
                                      decoration: const InputDecoration(
                                        labelText: 'Email Address',
                                        prefixIcon: Icon(LucideIcons.mail, size: 20),
                                      ),
                                      validator: (val) {
                                        if (val == null || val.isEmpty) {
                                          return 'Please enter your email';
                                        }
                                        if (!GetUtils.isEmail(val)) {
                                          return 'Please enter a valid email';
                                        }
                                        return null;
                                      },
                                    ),
                                    const SizedBox(height: 20),
                                    TextFormField(
                                      controller: _passwordCtrl,
                                      obscureText: _obscureText,
                                      decoration: InputDecoration(
                                        labelText: 'Password',
                                        prefixIcon: const Icon(LucideIcons.lock, size: 20),
                                        suffixIcon: IconButton(
                                          icon: Icon(
                                            _obscureText ? LucideIcons.eyeOff : LucideIcons.eye,
                                            size: 20,
                                          ),
                                          onPressed: () {
                                            setState(() => _obscureText = !_obscureText);
                                          },
                                        ),
                                      ),
                                      validator: (val) {
                                        if (val == null || val.isEmpty) {
                                          return 'Please enter your password';
                                        }
                                        if (val.length < 6) {
                                          return 'Password must be at least 6 characters';
                                        }
                                        return null;
                                      },
                                    ),
                                    const SizedBox(height: 32),
                                    
                                    Obx(() => ElevatedButton(
                                          onPressed: _authCtrl.isLoading.value ? null : _submit,
                                          child: _authCtrl.isLoading.value
                                              ? const SizedBox(
                                                  height: 20,
                                                  width: 20,
                                                  child: CircularProgressIndicator(
                                                    strokeWidth: 2,
                                                    valueColor: AlwaysStoppedAnimation(Colors.white),
                                                  ),
                                                )
                                              : const Text('Access Clinician Workspace'),
                                        )),
                                    const SizedBox(height: 16),
                                    // Shared ward tablets: badge + PIN, no
                                    // email or password to type.
                                    OutlinedButton.icon(
                                      onPressed: () => showSwitchUserSheet(
                                        context,
                                        mode: SwitchMode.signIn,
                                      ),
                                      icon: const Icon(LucideIcons.idCard, size: 18),
                                      label: const Text('Sign in with staff badge'),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
