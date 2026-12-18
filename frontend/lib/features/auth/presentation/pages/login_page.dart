import 'package:flutter/material.dart';

import '../../../../core/auth/auth_api.dart';
import '../../../../core/auth/auth_session.dart';
import '../../../../core/router/app_routes.dart';
import '../../../../core/store/app_store.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/widgets/app_primary_button.dart';
import '../widgets/auth_fields.dart';
import '../widgets/auth_page_shell.dart';

/// Email/password sign-in against `POST /api/v1/auth/login`.
class LoginPage extends StatefulWidget {
  const LoginPage({super.key, this.api});

  /// Test seam; production uses the default client.
  final AuthApi? api;

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  late final AuthApi _api = widget.api ?? AuthApi();
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();

  bool _obscurePassword = true;
  bool _submitting = false;
  String? _error;

  @override
  void dispose() {
    if (widget.api == null) {
      _api.close();
    }
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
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

  String? _validatePassword(String? value) {
    if ((value ?? '').isEmpty) {
      return 'Enter your password.';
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

    try {
      final AuthSession session = await _api.login(
        email: _emailController.text,
        password: _passwordController.text,
      );
      if (!mounted) {
        return;
      }
      AppStoreScope.read(context).signIn(session);
      final String destination = session.user.isBusiness
          ? AppRoutes.businessDashboard
          : AppRoutes.customerHome;
      Navigator.of(
        context,
      ).pushNamedAndRemoveUntil(destination, (Route<dynamic> route) => false);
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
      eyebrow: 'WELCOME BACK',
      title: 'Good to see\nyou again.',
      subtitle: 'Sign in to keep your rescues, orders and savings in sync.',
      children: <Widget>[
        Form(
          key: _formKey,
          child: AutofillGroup(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                AuthField(
                  label: 'Email',
                  controller: _emailController,
                  hint: 'you@example.com',
                  keyboardType: TextInputType.emailAddress,
                  textInputAction: TextInputAction.next,
                  autofillHints: const <String>[AutofillHints.email],
                  validator: _validateEmail,
                ),
                const SizedBox(height: 13),
                AuthField(
                  label: 'Password',
                  controller: _passwordController,
                  hint: 'Your password',
                  textInputAction: TextInputAction.done,
                  autofillHints: const <String>[AutofillHints.password],
                  obscureText: _obscurePassword,
                  validator: _validatePassword,
                  onFieldSubmitted: (_) => _submitting ? null : _submit(),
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
                if (_error != null) ...<Widget>[
                  const SizedBox(height: 13),
                  AuthErrorBanner(message: _error!),
                ],
                const SizedBox(height: 20),
                AppPrimaryButton(
                  label: 'Log in',
                  isLoading: _submitting,
                  trailingIcon: Icons.arrow_forward_rounded,
                  onPressed: _submitting ? null : _submit,
                ),
                const SizedBox(height: 14),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[
                    Text(
                      'New to WasteLess?',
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
                            ).pushNamed(AppRoutes.register),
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
                        'Create an account',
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
