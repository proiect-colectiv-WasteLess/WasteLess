import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

/// Shows a bundled asset or a remote offer image with a consistent fallback.
///
/// The backend stores absolute HTTP(S) URLs, while the demo catalogue uses
/// local asset paths. Both render through this widget so business pages keep
/// working in either mode.
class AppCoverImage extends StatelessWidget {
  const AppCoverImage(
    this.source, {
    super.key,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.cacheWidth,
    this.semanticLabel,
    this.borderRadius,
  });

  final String source;
  final double? width;
  final double? height;
  final BoxFit fit;
  final int? cacheWidth;
  final String? semanticLabel;
  final BorderRadius? borderRadius;

  bool get _isRemote =>
      source.startsWith('http://') || source.startsWith('https://');

  @override
  Widget build(BuildContext context) {
    Widget child;
    if (source.trim().isEmpty) {
      child = _Placeholder(width: width, height: height);
    } else if (_isRemote) {
      child = Image.network(
        source,
        width: width,
        height: height,
        fit: fit,
        cacheWidth: cacheWidth,
        semanticLabel: semanticLabel,
        errorBuilder: (_, _, _) => _Placeholder(width: width, height: height),
        loadingBuilder: (BuildContext context, Widget image, progress) {
          if (progress == null) {
            return image;
          }
          return _Placeholder(width: width, height: height);
        },
      );
    } else {
      child = Image.asset(
        source,
        width: width,
        height: height,
        fit: fit,
        cacheWidth: cacheWidth,
        semanticLabel: semanticLabel,
        errorBuilder: (_, _, _) => _Placeholder(width: width, height: height),
      );
    }

    if (borderRadius == null) {
      return child;
    }
    return ClipRRect(borderRadius: borderRadius!, child: child);
  }
}

class _Placeholder extends StatelessWidget {
  const _Placeholder({this.width, this.height});

  final double? width;
  final double? height;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      alignment: Alignment.center,
      color: AppColors.sageTint,
      child: Icon(
        Icons.restaurant_rounded,
        size: (width ?? 70) * 0.32,
        color: AppColors.forest.withValues(alpha: 0.6),
      ),
    );
  }
}
