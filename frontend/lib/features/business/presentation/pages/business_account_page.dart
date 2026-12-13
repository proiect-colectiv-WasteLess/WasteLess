import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/auth/auth_session.dart';
import '../../../../core/router/app_routes.dart';
import '../../../../core/store/app_store.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/widgets/app_snack_bar.dart';
import '../../data/business_api.dart';
import '../widgets/business_async_state.dart';
import '../widgets/business_form.dart';

/// Personal account details, password and session controls.
///
/// These map onto `PATCH /api/v1/users/me`, `POST /api/v1/users/me/password`
/// and `POST /api/v1/auth/logout-all`.
class BusinessAccountPage extends StatefulWidget {
  const BusinessAccountPage({super.key});

  @override
  State<BusinessAccountPage> createState() => _BusinessAccountPageState();
}

class _BusinessAccountPageState extends State<BusinessAccountPage> {
  final TextEditingController _firstName = TextEditingController();
  final TextEditingController _lastName = TextEditingController();
  final TextEditingController _phone = TextEditingController();
  final TextEditingController _avatarUrl = TextEditingController();
  final TextEditingController _email = TextEditingController();

  final TextEditingController _currentPassword = TextEditingController();
  final TextEditingController _newPassword = TextEditingController();
  final TextEditingController _confirmPassword = TextEditingController();

  bool _savingProfile = false;
  bool _savingPassword = false;
  bool _signingOut = false;
  bool _obscureCurrent = true;
  bool _obscureNew = true;
  bool _obscureConfirm = true;
  String? _profileError;
  String? _passwordError;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      final AuthUser? user = AppStoreScope.read(context).currentUser;
      if (user == null) {
        return;
      }
      setState(() {
        _firstName.text = user.firstName;
        _lastName.text = user.lastName;
        _phone.text = user.phone ?? '';
        _avatarUrl.text = user.avatarUrl ?? '';
        _email.text = user.email;
      });
    });
  }

  @override
  void dispose() {
    _firstName.dispose();
    _lastName.dispose();
    _phone.dispose();
    _avatarUrl.dispose();
    _email.dispose();
    _currentPassword.dispose();
    _newPassword.dispose();
    _confirmPassword.dispose();
    super.dispose();
  }

  bool _isHttpUrl(String value) {
    final Uri? uri = Uri.tryParse(value);
    return uri != null &&
        (uri.scheme == 'http' || uri.scheme == 'https') &&
        uri.host.isNotEmpty;
  }

  Future<void> _saveProfile() async {
    final AppStore store = AppStoreScope.read(context);
    if (!store.isApiBusiness) {
      return;
    }

    final String firstName = _firstName.text.trim();
    final String lastName = _lastName.text.trim();
    final String phone = _phone.text.trim();
    final String avatarUrl = _avatarUrl.text.trim();

    String? error;
    if (firstName.isEmpty) {
      error = 'Enter your first name.';
    } else if (lastName.isEmpty) {
      error = 'Enter your last name.';
    } else if (phone.isNotEmpty &&
        !RegExp(r'^\+?[0-9 ()-]{7,30}$').hasMatch(phone)) {
      error = 'Enter a valid phone number, or leave it empty.';
    } else if (avatarUrl.isNotEmpty && !_isHttpUrl(avatarUrl)) {
      error = 'Enter a valid image URL starting with http:// or https://.';
    }
    if (error != null) {
      setState(() => _profileError = error);
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() {
      _savingProfile = true;
      _profileError = null;
    });

    try {
      await store.updateAccount(<String, Object?>{
        'firstName': firstName,
        'lastName': lastName,
        'phone': phone.isEmpty ? null : phone,
        'avatarUrl': avatarUrl.isEmpty ? null : avatarUrl,
      });
      if (!mounted) {
        return;
      }
      showAppSnackBar(context, 'Account details saved.');
    } on BusinessApiException catch (error) {
      if (!mounted) {
        return;
      }
      setState(() => _profileError = error.message);
    } finally {
      if (mounted) {
        setState(() => _savingProfile = false);
      }
    }
  }

  Future<void> _savePassword() async {
    final AppStore store = AppStoreScope.read(context);
    if (!store.isApiBusiness) {
      return;
    }

    final String current = _currentPassword.text;
    final String password = _newPassword.text;
    final String confirmation = _confirmPassword.text;

    String? error;
    if (current.isEmpty) {
      error = 'Enter your current password.';
    } else if (password.length < 10 ||
        !password.contains(RegExp(r'[A-Za-z]')) ||
        !password.contains(RegExp(r'[0-9]'))) {
      error =
          'Use at least 10 characters with at least one letter and one number.';
    } else if (password != confirmation) {
      error = 'The new passwords do not match.';
    }
    if (error != null) {
      setState(() => _passwordError = error);
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() {
      _savingPassword = true;
      _passwordError = null;
    });

    try {
      await store.changePassword(
        currentPassword: current,
        newPassword: password,
      );
      if (!mounted) {
        return;
      }
      _currentPassword.clear();
      _newPassword.clear();
      _confirmPassword.clear();
      showAppSnackBar(
        context,
        'Password updated. Other devices were signed out.',
      );
    } on BusinessApiException catch (error) {
      if (!mounted) {
        return;
      }
      setState(() => _passwordError = error.message);
    } finally {
      if (mounted) {
        setState(() => _savingPassword = false);
      }
    }
  }

  Future<void> _signOutEverywhere() async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      barrierColor: AppColors.forestDeep.withValues(alpha: 0.45),
      builder: (BuildContext context) => AlertDialog(
        backgroundColor: AppColors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        title: Text(
          'Sign out everywhere?',
          style: AppTypography.style(
            size: 18,
            weight: FontWeight.w800,
            letterSpacing: -0.4,
          ),
        ),
        content: Text(
          'Every device signed in to this account will need to log in again. '
          'You will be returned to the welcome screen.',
          style: AppTypography.style(
            size: 13.5,
            height: 1.5,
            color: AppColors.muted,
          ),
        ),
        actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(
              'Cancel',
              style: AppTypography.style(
                size: 13.5,
                weight: FontWeight.w700,
                color: AppColors.muted,
              ),
            ),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.danger,
              foregroundColor: AppColors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
            ),
            child: Text(
              'Sign out all',
              style: AppTypography.style(
                size: 13,
                weight: FontWeight.w700,
                color: AppColors.white,
              ),
            ),
          ),
        ],
      ),
    );

    if (!mounted || confirmed != true) {
      return;
    }

    final AppStore store = AppStoreScope.read(context);
    final NavigatorState navigator = Navigator.of(context);
    setState(() => _signingOut = true);
    try {
      await store.signOutEverywhere();
      if (!mounted) {
        return;
      }
      navigator.pushNamedAndRemoveUntil(
        AppRoutes.welcome,
        (Route<dynamic> route) => false,
      );
    } on BusinessApiException catch (error) {
      if (!mounted) {
        return;
      }
      setState(() => _signingOut = false);
      showAppSnackBar(context, error.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppStore store = AppStoreScope.of(context);
    final bool editable = store.isApiBusiness;
    final AuthUser? user = store.currentUser;
    final bool emailVerified = user?.emailVerified ?? false;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark.copyWith(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: AppColors.cream,
        systemNavigationBarIconBrightness: Brightness.dark,
      ),
      child: Scaffold(
        backgroundColor: AppColors.cream,
        body: SafeArea(
          bottom: false,
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: AppSpacing.contentMaxWidth,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  const BusinessPageHeader(title: 'Account & security'),
                  Expanded(
                    child: ListView(
                      physics: const ClampingScrollPhysics(),
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
                      children: <Widget>[
                        if (!editable) ...<Widget>[
                          const BusinessInlineError(
                            message:
                                'Sign in with a business account to edit your '
                                'personal details and password.',
                          ),
                        ] else ...<Widget>[
                          BusinessFormSection(
                            title: 'Personal details',
                            subtitle:
                                'Used for receipts and account notifications. '
                                'Your business profile stays separate.',
                            children: <Widget>[
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Expanded(
                                    child: BusinessFormField(
                                      label: 'First name',
                                      controller: _firstName,
                                      enabled: !_savingProfile,
                                      textInputAction: TextInputAction.next,
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: BusinessFormField(
                                      label: 'Last name',
                                      controller: _lastName,
                                      enabled: !_savingProfile,
                                      textInputAction: TextInputAction.next,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 11),
                              BusinessFormField(
                                label: 'Phone (optional)',
                                controller: _phone,
                                enabled: !_savingProfile,
                                keyboardType: TextInputType.phone,
                                textInputAction: TextInputAction.next,
                              ),
                              const SizedBox(height: 11),
                              BusinessFormField(
                                label: 'Email address',
                                controller: _email,
                                enabled: false,
                                keyboardType: TextInputType.emailAddress,
                              ),
                              const SizedBox(height: 7),
                              _VerificationNote(verified: emailVerified),
                              const SizedBox(height: 11),
                              BusinessFormField(
                                label: 'Profile photo URL (optional)',
                                controller: _avatarUrl,
                                enabled: !_savingProfile,
                                keyboardType: TextInputType.url,
                                hint: 'https://example.com/photo.jpg',
                              ),
                              if (_profileError != null) ...<Widget>[
                                const SizedBox(height: 10),
                                BusinessFormError(message: _profileError!),
                              ],
                              const SizedBox(height: 14),
                              BusinessFormSaveButton(
                                label: 'Save account details',
                                enabled: !_savingProfile,
                                saving: _savingProfile,
                                onPressed: _saveProfile,
                              ),
                            ],
                          ),
                          const SizedBox(height: 16),
                          BusinessFormSection(
                            title: 'Password',
                            subtitle:
                                'Changing your password signs out every other '
                                'device.',
                            children: <Widget>[
                              BusinessFormField(
                                label: 'Current password',
                                controller: _currentPassword,
                                enabled: !_savingPassword,
                                obscureText: _obscureCurrent,
                                textInputAction: TextInputAction.next,
                                suffixIcon: _PasswordToggle(
                                  obscured: _obscureCurrent,
                                  onPressed: () => setState(
                                    () => _obscureCurrent = !_obscureCurrent,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 11),
                              BusinessFormField(
                                label: 'New password',
                                controller: _newPassword,
                                enabled: !_savingPassword,
                                obscureText: _obscureNew,
                                textInputAction: TextInputAction.next,
                                helper:
                                    'At least 10 characters with one letter and '
                                    'one number.',
                                suffixIcon: _PasswordToggle(
                                  obscured: _obscureNew,
                                  onPressed: () => setState(
                                    () => _obscureNew = !_obscureNew,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 11),
                              BusinessFormField(
                                label: 'Confirm new password',
                                controller: _confirmPassword,
                                enabled: !_savingPassword,
                                obscureText: _obscureConfirm,
                                textInputAction: TextInputAction.done,
                                suffixIcon: _PasswordToggle(
                                  obscured: _obscureConfirm,
                                  onPressed: () => setState(
                                    () => _obscureConfirm = !_obscureConfirm,
                                  ),
                                ),
                              ),
                              if (_passwordError != null) ...<Widget>[
                                const SizedBox(height: 10),
                                BusinessFormError(message: _passwordError!),
                              ],
                              const SizedBox(height: 14),
                              BusinessFormSaveButton(
                                label: 'Update password',
                                enabled: !_savingPassword,
                                saving: _savingPassword,
                                onPressed: _savePassword,
                              ),
                            ],
                          ),
                          const SizedBox(height: 16),
                          _SignOutEverywhereTile(
                            busy: _signingOut,
                            onTap: _signingOut ? null : _signOutEverywhere,
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _VerificationNote extends StatelessWidget {
  const _VerificationNote({required this.verified});

  final bool verified;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Icon(
          verified ? Icons.verified_rounded : Icons.info_outline_rounded,
          size: 14,
          color: verified ? AppColors.success : AppColors.amberInk,
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            verified
                ? 'Your email address is verified.'
                : 'Your email address is not verified yet.',
            style: AppTypography.style(
              size: 10.5,
              weight: FontWeight.w500,
              color: AppColors.muted,
            ),
          ),
        ),
      ],
    );
  }
}

class _PasswordToggle extends StatelessWidget {
  const _PasswordToggle({required this.obscured, required this.onPressed});

  final bool obscured;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      onPressed: onPressed,
      tooltip: obscured ? 'Show password' : 'Hide password',
      icon: Icon(
        obscured ? Icons.visibility_outlined : Icons.visibility_off_outlined,
        size: 18,
        color: AppColors.muted,
      ),
    );
  }
}

class _SignOutEverywhereTile extends StatelessWidget {
  const _SignOutEverywhereTile({required this.busy, required this.onTap});

  final bool busy;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.white,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.divider),
          ),
          child: Row(
            children: <Widget>[
              Container(
                width: 33,
                height: 33,
                decoration: BoxDecoration(
                  color: AppColors.danger.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  Icons.devices_rounded,
                  size: 17,
                  color: AppColors.danger,
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'Sign out everywhere',
                      style: AppTypography.style(
                        size: 12.5,
                        weight: FontWeight.w700,
                        color: AppColors.danger,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Revoke access on every device using this account.',
                      style: AppTypography.style(
                        size: 10,
                        height: 1.35,
                        color: AppColors.muted,
                      ),
                    ),
                  ],
                ),
              ),
              if (busy)
                const SizedBox(
                  width: 17,
                  height: 17,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: AppColors.danger,
                  ),
                )
              else
                const Icon(
                  Icons.chevron_right_rounded,
                  size: 19,
                  color: AppColors.muted,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
