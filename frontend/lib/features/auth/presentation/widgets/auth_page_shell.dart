import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/widgets/app_back_button.dart';
import '../../../../core/widgets/app_logo.dart';

/// Shared cream/forest shell for the sign-in and sign-up screens.
class AuthPageShell extends StatelessWidget {
  const AuthPageShell({
    super.key,
    required this.eyebrow,
    required this.title,
    required this.subtitle,
    required this.children,
  });

  final String eyebrow;
  final String title;
  final String subtitle;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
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
              child: ListView(
                physics: const ClampingScrollPhysics(),
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      const AppBackButton(),
                      const Spacer(),
                      const AppLogo(onDark: false, markSize: 28),
                    ],
                  ),
                  const SizedBox(height: 30),
                  Text(
                    eyebrow,
                    style: AppTypography.style(
                      size: 10.5,
                      weight: FontWeight.w800,
                      letterSpacing: 1.6,
                      color: AppColors.olive,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    title,
                    style: AppTypography.style(
                      size: 31,
                      weight: FontWeight.w800,
                      height: 1.08,
                      letterSpacing: -0.9,
                      color: AppColors.ink,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    subtitle,
                    style: AppTypography.style(
                      size: 14,
                      height: 1.5,
                      color: AppColors.muted,
                      letterSpacing: -0.05,
                    ),
                  ),
                  const SizedBox(height: 26),
                  ...children,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
