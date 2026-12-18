import 'package:flutter/material.dart';

import '../../../../core/auth/auth_api.dart';
import '../../../../core/auth/auth_session.dart';
import '../../../../core/router/app_routes.dart';
import '../../../../core/store/app_store.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/widgets/app_primary_button.dart';
import '../../../../core/widgets/app_snack_bar.dart';
import '../widgets/auth_fields.dart';
import '../widgets/auth_page_shell.dart';

/// Account creation against `POST /api/v1/auth/register`, followed by an
/// automatic login so the new account lands on the right home screen.
class RegisterPage extends StatefulWidget {
  const RegisterPage({super.key, this.api});

  /// Test seam; production uses the default client.
  final AuthApi? api;

  @override
  State<RegisterPage> createState() => _RegisterPageState();
}

class _RegisterPageState extends State<RegisterPage> {
  late final AuthApi _api = widget.api ?? AuthApi();
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final TextEditingController _firstNameController = TextEditingController();
  final TextEditingController _lastNameController = TextEditingController();
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _phoneController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  final TextEditingController _confirmController = TextEditingController();
  final TextEditingController _businessNameController = TextEditingController();

  bool _isBusiness = false;
  bool _obscurePassword = true;
  bool _submitting = false;
  String? _error;

  @override
  void dispose() {
    if (widget.api == null) {
      _api.close();
    }
    _firstNameController.dispose();
    _lastNameController.dispose();
    _emailController.dispose();
    _phoneController.dispose();
    _passwordController.dispose();
    _confirmController.dispose();
    _businessNameController.dispose();
    super.dispose();
  }

  String? _required(String? value, String label) {
    if ((value ?? '').trim().isEmpty) {
      return 'Enter your $label.';
    }
    return null;
  }

  String? _validateEmail(String? value) {
    final String email = (value ?? '').trim();
    if (email.isEmpty) {
      return 'Enter your email address.';
    }
    if (!email.contains('@') || !email.contains('.')) {
      return 'Enter a valid email address.';
    }
    return null;
  }

  String? _validatePhone(String? value) {
    final String phone = (value ?? '').trim();
    if (phone.isEmpty) {
      return null;
    }
    if (!RegExp(r'^\+?[0-9 ()-]{7,30}$').hasMatch(phone)) {
      return 'Enter a valid phone number.';
    }
    return null;
  }

  String? _validatePassword(String? value) {
    final String password = value ?? '';
    if (password.length < 10) {
      return 'Use at least 10 characters.';
    }
    if (!RegExp('[A-Za-z]').hasMatch(password) ||
        !RegExp('[0-9]').hasMatch(password)) {
      return 'Include at least one letter and one number.';
    }
    if (password.length > 72) {
      return 'Use at most 72 characters.';
    }
    return null;
  }

  String? _validateConfirm(String? value) {
    if ((value ?? '').isEmpty) {
      return 'Confirm your password.';
    }
    if (value != _passwordController.text) {
      return 'Passwords do not match.';
    }
    return null;
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }

    setState(() {
      _submitting = true;
      _error = null;
    });

    final String email = _emailController.text.trim();
    final String password = _passwordController.text;

    try {
      final AuthUser user = await _api.register(
        role: _isBusiness ? 'BUSINESS' : 'CLIENT',
        email: email,
        password: password,
        firstName: _firstNameController.text,
        lastName: _lastNameController.text,
        phone: _phoneController.text,
        businessName: _isBusiness ? _businessNameController.text : null,
      );

      if (!mounted) {
        return;
      }

      try {
        final AuthSession session = await _api.login(
          email: email,
          password: password,
        );
        if (!mounted) {
          return;
        }
        AppStoreScope.read(context).signIn(session);
        final String destination = user.isBusiness || session.user.isBusiness
            ? AppRoutes.businessDashboard
            : AppRoutes.customerHome;
        Navigator.of(
          context,
        ).pushNamedAndRemoveUntil(destination, (Route<dynamic> route) => false);
      } on AuthException {
        if (!mounted) {
          return;
        }
        showAppSnackBar(
          context,
          'Account created. Please log in with your new details.',
        );
        Navigator.of(context).pushNamedAndRemoveUntil(
          AppRoutes.login,
          (Route<dynamic> route) => route.isFirst,
        );
      }
    } on AuthException catch (error) {
      if (!mounted) {
        return;
      }
      setState(() => _error = error.message);
    } finally {
      if (mounted) {
        setState(() => _submitting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AuthPageShell(
      eyebrow: 'JOIN THE MOVEMENT',
      title: 'Create your\nWasteLess account.',
      subtitle:
          'Rescue great food, track your impact and keep every order in one place.',
      children: <Widget>[
        _RolePicker(
          isBusiness: _isBusiness,
          enabled: !_submitting,
          onChanged: (bool value) => setState(() => _isBusiness = value),
        ),
        const SizedBox(height: 20),
        Form(
          key: _formKey,
          child: AutofillGroup(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Expanded(
                      child: AuthField(
                        label: 'First name',
                        controller: _firstNameController,
                        hint: 'Noa',
                        textInputAction: TextInputAction.next,
                        textCapitalization: TextCapitalization.words,
                        autofillHints: const <String>[AutofillHints.givenName],
                        validator: (String? value) =>
                            _required(value, 'first name'),
                        enabled: !_submitting,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: AuthField(
                        label: 'Last name',
                        controller: _lastNameController,
                        hint: 'Martins',
                        textInputAction: TextInputAction.next,
                        textCapitalization: TextCapitalization.words,
                        autofillHints: const <String>[AutofillHints.familyName],
                        validator: (String? value) =>
                            _required(value, 'last name'),
                        enabled: !_submitting,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 13),
                AuthField(
                  label: 'Email',
                  controller: _emailController,
                  hint: 'you@example.com',
                  keyboardType: TextInputType.emailAddress,
                  textInputAction: TextInputAction.next,
                  autofillHints: const <String>[AutofillHints.email],
                  validator: _validateEmail,
                  enabled: !_submitting,
                ),
                const SizedBox(height: 13),
                AuthField(
                  label: 'Phone (optional)',
                  controller: _phoneController,
                  hint: '+40 700 000 000',
                  keyboardType: TextInputType.phone,
                  textInputAction: TextInputAction.next,
                  autofillHints: const <String>[AutofillHints.telephoneNumber],
                  validator: _validatePhone,
                  enabled: !_submitting,
                ),
                if (_isBusiness) ...<Widget>[
                  const SizedBox(height: 13),
                  AuthField(
                    label: 'Business name',
                    controller: _businessNameController,
                    hint: 'e.g. Fresh Bakery',
                    textInputAction: TextInputAction.next,
                    textCapitalization: TextCapitalization.words,
                    validator: (String? value) =>
                        _required(value, 'business name'),
                    enabled: !_submitting,
                  ),
                ],
                const SizedBox(height: 13),
                AuthField(
                  label: 'Password',
                  controller: _passwordController,
                  hint: '10+ characters',
                  textInputAction: TextInputAction.next,
                  autofillHints: const <String>[AutofillHints.newPassword],
                  obscureText: _obscurePassword,
                  validator: _validatePassword,
                  enabled: !_submitting,
                  suffixIcon: IconButton(
                    onPressed: () =>
                        setState(() => _obscurePassword = !_obscurePassword),
                    tooltip: _obscurePassword
                        ? 'Show password'
                        : 'Hide password',
                    icon: Icon(
                      _obscurePassword
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                      size: 18,
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                const AuthHint(
                  'At least 10 characters, including a letter and a number.',
                ),
                const SizedBox(height: 13),
                AuthField(
                  label: 'Confirm password',
                  controller: _confirmController,
                  hint: 'Repeat your password',
                  textInputAction: TextInputAction.done,
                  obscureText: _obscurePassword,
                  validator: _validateConfirm,
                  enabled: !_submitting,
                  onFieldSubmitted: (_) => _submitting ? null : _submit(),
                ),
                if (_error != null) ...<Widget>[
                  const SizedBox(height: 13),
                  AuthErrorBanner(message: _error!),
                ],
                const SizedBox(height: 20),
                AppPrimaryButton(
                  label: 'Create account',
                  isLoading: _submitting,
                  trailingIcon: Icons.arrow_forward_rounded,
                  onPressed: _submitting ? null : _submit,
                ),
                const SizedBox(height: 14),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[
                    Text(
                      'Already have an account?',
                      style: AppTypography.style(
                        size: 13,
                        weight: FontWeight.w500,
                        color: AppColors.muted,
                      ),
                    ),
                    TextButton(
                      onPressed: _submitting
                          ? null
                          : () => Navigator.of(
                              context,
                            ).pushReplacementNamed(AppRoutes.login),
                      style: TextButton.styleFrom(
                        minimumSize: Size.zero,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 4,
                        ),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        foregroundColor: AppColors.forest,
                      ),
                      child: Text(
                        'Log in',
                        style: AppTypography.style(
                          size: 13,
                          weight: FontWeight.w700,
                          color: AppColors.forest,
                          decoration: TextDecoration.underline,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _RolePicker extends StatelessWidget {
  const _RolePicker({
    required this.isBusiness,
    required this.enabled,
    required this.onChanged,
  });

  final bool isBusiness;
  final bool enabled;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Expanded(
          child: _RoleCard(
            label: "I'm hungry",
            icon: Icons.restaurant_rounded,
            selected: !isBusiness,
            enabled: enabled,
            onTap: () => onChanged(false),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _RoleCard(
            label: "I'm a business",
            icon: Icons.storefront_rounded,
            selected: isBusiness,
            enabled: enabled,
            onTap: () => onChanged(true),
          ),
        ),
      ],
    );
  }
}

class _RoleCard extends StatelessWidget {
  const _RoleCard({
    required this.label,
    required this.icon,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? AppColors.forest : AppColors.white,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: enabled ? onTap : null,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: selected ? AppColors.forest : AppColors.divider,
            ),
          ),
          child: Row(
            children: <Widget>[
              Icon(
                icon,
                size: 18,
                color: selected ? AppColors.amberSoft : AppColors.forest,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  label,
                  style: AppTypography.style(
                    size: 12.5,
                    weight: FontWeight.w700,
                    color: selected ? AppColors.white : AppColors.ink,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
