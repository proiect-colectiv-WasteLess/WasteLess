import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/constants/app_assets.dart';
import '../../../../core/router/app_routes.dart';
import '../../../../core/store/app_store.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/widgets/app_back_button.dart';
import '../../../../core/widgets/app_cover_image.dart';
import '../../../../core/widgets/app_snack_bar.dart';
import '../../data/business_api.dart';
import '../../domain/models/business_profile.dart';
import '../../domain/models/offer_draft.dart';

/// Form for publishing a new surplus-food offer.
///
/// Opened empty from the dashboard, or prefilled with an AI prediction.
class CreateOfferPage extends StatefulWidget {
  const CreateOfferPage({super.key, this.initialDraft});

  final OfferDraft? initialDraft;

  @override
  State<CreateOfferPage> createState() => _CreateOfferPageState();
}

class _CreateOfferPageState extends State<CreateOfferPage> {
  static const List<String> _categories = <String>[
    'Bakery',
    'Meals',
    'Groceries',
    'Desserts',
    'Fruit and vegetables',
    'Drinks',
    'Other',
  ];

  late final TextEditingController _productNameController;
  late final TextEditingController _descriptionController;
  late final TextEditingController _originalPriceController;
  late final TextEditingController _wasteLessPriceController;
  late final TextEditingController _quantityController;
  late final TextEditingController _pickupWindowController;

  String? _category;
  String? _photoAsset;
  bool _submitting = false;
  String? _formError;

  BusinessLocation? get _pickupLocation =>
      AppStoreScope.read(context).primaryLocation;

  bool get _hasUsableLocation {
    final BusinessLocation? location = _pickupLocation;
    return location != null &&
        !location.isEmptyAddress &&
        location.countryCode.trim().isNotEmpty &&
        location.countryCode.trim().toUpperCase() != 'ZZ' &&
        location.latitude != null &&
        location.longitude != null;
  }

  @override
  void initState() {
    super.initState();
    final OfferDraft? draft = widget.initialDraft;

    _productNameController = TextEditingController(
      text: draft?.productName ?? '',
    );
    _descriptionController = TextEditingController(
      text: draft?.description ?? '',
    );
    _originalPriceController = TextEditingController(
      text: draft?.originalPrice ?? '',
    );
    _wasteLessPriceController = TextEditingController(
      text: draft?.wasteLessPrice ?? '',
    );
    _quantityController = TextEditingController(text: draft?.quantity ?? '');
    _pickupWindowController = TextEditingController(
      text: draft?.pickupWindow ?? '',
    );

    _category = draft?.category;
    _photoAsset = draft?.photoAsset;

    _originalPriceController.addListener(_onPriceChanged);
    _wasteLessPriceController.addListener(_onPriceChanged);
  }

  @override
  void dispose() {
    _originalPriceController.removeListener(_onPriceChanged);
    _wasteLessPriceController.removeListener(_onPriceChanged);
    _productNameController.dispose();
    _descriptionController.dispose();
    _originalPriceController.dispose();
    _wasteLessPriceController.dispose();
    _quantityController.dispose();
    _pickupWindowController.dispose();
    super.dispose();
  }

  void _onPriceChanged() {
    setState(() {});
  }

  double? _parseMoney(TextEditingController controller) {
    final String raw = controller.text.trim().replaceAll(',', '.');
    return double.tryParse(raw);
  }

  double? get _originalPrice => _parseMoney(_originalPriceController);

  double? get _wasteLessPrice => _parseMoney(_wasteLessPriceController);

  double get _customerSavings {
    final double? original = _originalPrice;
    final double? price = _wasteLessPrice;
    if (original == null || price == null || original <= 0) {
      return 0;
    }
    return (original - price).clamp(0.0, original);
  }

  int get _savingsPercent {
    final double? original = _originalPrice;
    if (original == null || original <= 0) {
      return 0;
    }
    return (_customerSavings / original * 100).round();
  }

  double get _commission => (_wasteLessPrice ?? 0) * 0.1;

  double get _netReceive => (_wasteLessPrice ?? 0) - _commission;

  String _money(double value) => '€${value.toStringAsFixed(2)}';

  Future<void> _changePhoto() async {
    final AppStore store = AppStoreScope.read(context);
    if (!store.isApiBusiness) {
      showAppSnackBar(context, 'Photo upload is coming soon.');
      return;
    }

    final TextEditingController controller = TextEditingController(
      text: (_photoAsset?.startsWith('http') ?? false) ? _photoAsset : '',
    );
    final String? url = await showDialog<String>(
      context: context,
      barrierColor: AppColors.forestDeep.withValues(alpha: 0.45),
      builder: (BuildContext context) => AlertDialog(
        backgroundColor: AppColors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        title: Text(
          'Offer photo',
          style: AppTypography.style(
            size: 18,
            weight: FontWeight.w800,
            letterSpacing: -0.4,
          ),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              'Paste a public link to a square or landscape food photo.',
              style: AppTypography.style(
                size: 12.5,
                height: 1.45,
                color: AppColors.muted,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              autofocus: true,
              keyboardType: TextInputType.url,
              decoration: _decoration(hint: 'https://…/photo.jpg'),
              style: _inputStyle,
            ),
          ],
        ),
        actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(
              'Cancel',
              style: AppTypography.style(
                size: 13.5,
                weight: FontWeight.w700,
                color: AppColors.muted,
              ),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(controller.text.trim()),
            child: Text(
              'Use photo',
              style: AppTypography.style(
                size: 13.5,
                weight: FontWeight.w700,
                color: AppColors.forest,
              ),
            ),
          ),
        ],
      ),
    );
    controller.dispose();

    if (!mounted || url == null) {
      return;
    }
    if (url.isEmpty) {
      setState(() => _photoAsset = null);
      return;
    }
    if (!_isHttpUrl(url)) {
      showAppSnackBar(
        context,
        'Enter a link that starts with http:// or https://.',
      );
      return;
    }
    setState(() => _photoAsset = url);
  }

  static bool _isHttpUrl(String value) {
    final Uri? uri = Uri.tryParse(value);
    return uri != null &&
        (uri.scheme == 'http' || uri.scheme == 'https') &&
        uri.host.isNotEmpty;
  }

  /// Turns the typed window, e.g. `16:00 – 19:00`, into today's start and end
  /// instants. Windows that have already started roll over to tomorrow so the
  /// backend always receives a future pickup start.
  ({DateTime start, DateTime end})? _parsePickupWindow(String raw) {
    final List<RegExpMatch> matches = RegExp(
      r'(\d{1,2})[:.](\d{2})',
    ).allMatches(raw).toList(growable: false);
    if (matches.length < 2) {
      return null;
    }

    final DateTime now = DateTime.now();
    DateTime at(RegExpMatch match) => DateTime(
      now.year,
      now.month,
      now.day,
      int.parse(match.group(1)!),
      int.parse(match.group(2)!),
    );

    DateTime start = at(matches[0]);
    DateTime end = at(matches[1]);
    if (!start.isAfter(now)) {
      start = start.add(const Duration(days: 1));
      end = end.add(const Duration(days: 1));
    } else if (!end.isAfter(start)) {
      end = end.add(const Duration(days: 1));
    }

    if (!end.isAfter(start) ||
        end.difference(start) > const Duration(hours: 24)) {
      return null;
    }
    return (start: start, end: end);
  }

  Future<void> _publish() async {
    final String name = _productNameController.text.trim();
    final double? original = _originalPrice;
    final double? price = _wasteLessPrice;
    final int? quantity = int.tryParse(_quantityController.text.trim());
    final String pickupWindow = _pickupWindowController.text.trim();
    final bool valid =
        name.length >= 3 &&
        name.length <= 120 &&
        _category != null &&
        original != null &&
        original > 0 &&
        price != null &&
        price > 0 &&
        price <= original &&
        quantity != null &&
        quantity > 0 &&
        quantity <= 10000 &&
        pickupWindow.isNotEmpty;

    if (!valid) {
      setState(() {
        _formError = 'Complete the offer details before publishing.';
      });
      return;
    }

    final AppStore store = AppStoreScope.read(context);
    final bool isLive = store.isApiBusiness;

    ({DateTime start, DateTime end})? pickup;
    if (isLive) {
      pickup = _parsePickupWindow(pickupWindow);
      if (pickup == null) {
        setState(() {
          _formError = 'Enter a pickup window such as 18:00 – 20:00.';
        });
        return;
      }
      if (!_hasUsableLocation) {
        setState(() {
          _formError =
              'Add a complete pickup address in Pickup locations before '
              'publishing an offer.';
        });
        return;
      }
    }

    final String category = _category!;
    final String? photoAsset = _photoAsset;
    final String imageAsset = isLive
        ? (_isHttpUrl(photoAsset ?? '')
              ? photoAsset!
              : AppAssets.remoteOfferImage)
        : (photoAsset != null && photoAsset.trim().isNotEmpty
              ? photoAsset
              : (category == 'Bakery'
                    ? AppAssets.offerCroissant
                    : AppAssets.dealBowl));

    FocusScope.of(context).unfocus();
    setState(() {
      _submitting = true;
      _formError = null;
    });

    try {
      await store.createOffer(
        title: name,
        category: category,
        description: _descriptionController.text.trim(),
        originalPrice: original,
        price: price,
        quantity: quantity,
        pickupWindow: pickupWindow,
        pickupStartAt: pickup?.start,
        pickupEndAt: pickup?.end,
        imageAsset: imageAsset,
      );
      if (!mounted) {
        return;
      }
      showAppSnackBar(context, '“$name” published.');
      Navigator.of(context).pop();
    } on BusinessApiException catch (error) {
      if (!mounted) {
        return;
      }
      setState(() => _formError = error.message);
    } finally {
      if (mounted) {
        setState(() => _submitting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppStore store = AppStoreScope.of(context);
    final bool needsLocation = store.isApiBusiness && !_hasUsableLocation;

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
                  const _PageHeader(),
                  Expanded(
                    child: ListView(
                      physics: const ClampingScrollPhysics(),
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
                      children: <Widget>[
                        if (needsLocation) ...<Widget>[
                          _LocationPrompt(
                            onTap: () async {
                              await Navigator.of(
                                context,
                              ).pushNamed(AppRoutes.businessLocations);
                              if (mounted) {
                                setState(() {});
                              }
                            },
                          ),
                          const SizedBox(height: 12),
                        ],
                        _PhotoHeader(
                          photoAsset: _photoAsset,
                          onChangePhoto: _changePhoto,
                        ),
                        const SizedBox(height: 14),
                        _FieldLabel('Product name'),
                        TextField(
                          controller: _productNameController,
                          textInputAction: TextInputAction.next,
                          style: _inputStyle,
                          decoration: _decoration(hint: 'e.g. Croissant bag'),
                        ),
                        const SizedBox(height: 12),
                        _FieldLabel('Category'),
                        _CategoryField(
                          value: _category,
                          categories: _categories,
                          onChanged: (String? value) =>
                              setState(() => _category = value),
                        ),
                        const SizedBox(height: 12),
                        _FieldLabel('Description'),
                        TextField(
                          controller: _descriptionController,
                          minLines: 2,
                          maxLines: 3,
                          textInputAction: TextInputAction.newline,
                          style: _inputStyle,
                          decoration: _decoration(
                            hint: 'What is inside this offer?',
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: <Widget>[
                                  _FieldLabel('Original price'),
                                  TextField(
                                    controller: _originalPriceController,
                                    keyboardType:
                                        const TextInputType.numberWithOptions(
                                          decimal: true,
                                        ),
                                    textInputAction: TextInputAction.next,
                                    style: _inputStyle,
                                    decoration: _decoration(
                                      hint: '0.00',
                                      prefixText: '€',
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: <Widget>[
                                  _FieldLabel('WasteLess price'),
                                  TextField(
                                    controller: _wasteLessPriceController,
                                    keyboardType:
                                        const TextInputType.numberWithOptions(
                                          decimal: true,
                                        ),
                                    textInputAction: TextInputAction.next,
                                    style: _inputStyle,
                                    decoration: _decoration(
                                      hint: '0.00',
                                      prefixText: '€',
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        _SavingsBreakdown(
                          customerSavings: _money(_customerSavings),
                          savingsPercent: _savingsPercent,
                          netReceive: _money(_netReceive),
                          commission: _money(_commission),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: <Widget>[
                                  _FieldLabel('Quantity'),
                                  TextField(
                                    controller: _quantityController,
                                    keyboardType: TextInputType.number,
                                    textInputAction: TextInputAction.next,
                                    style: _inputStyle,
                                    decoration: _decoration(hint: '0'),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: <Widget>[
                                  _FieldLabel('Pickup window'),
                                  TextField(
                                    controller: _pickupWindowController,
                                    textInputAction: TextInputAction.done,
                                    style: _inputStyle,
                                    decoration: _decoration(
                                      hint: '16:00 – 19:00',
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          store.isApiBusiness
                              ? 'Uses the next occurrence of these times. '
                                    'Pickups must start in the future and last '
                                    'at most 24 hours.'
                              : 'Today’s collection hours for this offer.',
                          style: AppTypography.style(
                            size: 9.5,
                            height: 1.4,
                            color: AppColors.muted,
                          ),
                        ),
                        if (_formError != null) ...<Widget>[
                          const SizedBox(height: 12),
                          _FormError(message: _formError!),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        bottomNavigationBar: _PublishBar(
          onPressed: _submitting ? null : _publish,
          isLoading: _submitting,
        ),
      ),
    );
  }

  TextStyle get _inputStyle => AppTypography.style(
    size: 13,
    weight: FontWeight.w600,
    color: AppColors.ink,
  );

  InputDecoration _decoration({String? hint, String? prefixText}) {
    return InputDecoration(
      isDense: true,
      filled: true,
      fillColor: AppColors.white,
      hintText: hint,
      hintStyle: AppTypography.style(
        size: 12.5,
        weight: FontWeight.w500,
        color: AppColors.mist,
      ),
      prefixText: prefixText,
      prefixStyle: AppTypography.style(
        size: 13,
        weight: FontWeight.w600,
        color: AppColors.ink,
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      border: _border(AppColors.divider),
      enabledBorder: _border(AppColors.divider),
      focusedBorder: _border(AppColors.forest, width: 1.4),
    );
  }

  OutlineInputBorder _border(Color color, {double width = 1}) {
    return OutlineInputBorder(
      borderRadius: BorderRadius.circular(11),
      borderSide: BorderSide(color: color, width: width),
    );
  }
}

class _LocationPrompt extends StatelessWidget {
  const _LocationPrompt({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.amberTint,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(13, 12, 13, 12),
          child: Row(
            children: <Widget>[
              const Icon(
                Icons.location_off_outlined,
                size: 18,
                color: AppColors.amberInk,
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'Add a pickup address first',
                      style: AppTypography.style(
                        size: 12,
                        weight: FontWeight.w800,
                        color: AppColors.amberInk,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Customers need a complete address before you can '
                      'publish an offer.',
                      style: AppTypography.style(
                        size: 10.5,
                        height: 1.35,
                        color: AppColors.amberInk,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              const Icon(
                Icons.chevron_right_rounded,
                size: 18,
                color: AppColors.amberInk,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FormError extends StatelessWidget {
  const _FormError({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.danger.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const Icon(
            Icons.error_outline_rounded,
            size: 16,
            color: AppColors.danger,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: AppTypography.style(
                size: 11,
                height: 1.4,
                weight: FontWeight.w600,
                color: AppColors.danger,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PageHeader extends StatelessWidget {
  const _PageHeader();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 4, 6, 0),
      child: SizedBox(
        height: 44,
        child: Stack(
          alignment: Alignment.center,
          children: <Widget>[
            const Align(
              alignment: Alignment.centerLeft,
              child: AppBackButton(),
            ),
            Text(
              'Create new offer',
              style: AppTypography.style(
                size: 18,
                weight: FontWeight.w800,
                letterSpacing: -0.5,
                color: AppColors.ink,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PhotoHeader extends StatelessWidget {
  const _PhotoHeader({required this.photoAsset, required this.onChangePhoto});

  final String? photoAsset;
  final VoidCallback onChangePhoto;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 158,
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          if (photoAsset != null)
            ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: AppCoverImage(
                photoAsset!,
                fit: BoxFit.cover,
                cacheWidth: 900,
                semanticLabel: 'Offer photo',
              ),
            )
          else
            const _PhotoPlaceholder(),
          Positioned(
            right: 10,
            bottom: 10,
            child: Material(
              color: AppColors.white,
              shape: const StadiumBorder(),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: onChangePhoto,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 7,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      const Icon(
                        Icons.add_rounded,
                        size: 14,
                        color: AppColors.forest,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        photoAsset == null ? 'Add photo' : 'Change photo',
                        style: AppTypography.style(
                          size: 9.5,
                          weight: FontWeight.w700,
                          letterSpacing: -0.1,
                          color: AppColors.forest,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PhotoPlaceholder extends StatelessWidget {
  const _PhotoPlaceholder();

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.creamDeep.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.divider),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          const Icon(
            Icons.add_photo_alternate_outlined,
            size: 26,
            color: AppColors.muted,
          ),
          const SizedBox(height: 6),
          Text(
            'Add a cover photo',
            style: AppTypography.style(
              size: 10.5,
              weight: FontWeight.w600,
              color: AppColors.muted,
            ),
          ),
        ],
      ),
    );
  }
}

class _FieldLabel extends StatelessWidget {
  const _FieldLabel(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: Text(
        label,
        style: AppTypography.style(
          size: 10,
          weight: FontWeight.w700,
          letterSpacing: -0.05,
          color: AppColors.ink,
        ),
      ),
    );
  }
}

class _CategoryField extends StatelessWidget {
  const _CategoryField({
    required this.value,
    required this.categories,
    required this.onChanged,
  });

  final String? value;
  final List<String> categories;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 42,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: AppColors.divider),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: value,
          isExpanded: true,
          hint: Text(
            'Select a category',
            style: AppTypography.style(
              size: 12.5,
              weight: FontWeight.w500,
              color: AppColors.mist,
            ),
          ),
          icon: const Icon(
            Icons.keyboard_arrow_down_rounded,
            size: 20,
            color: AppColors.muted,
          ),
          style: AppTypography.style(
            size: 13,
            weight: FontWeight.w600,
            color: AppColors.ink,
          ),
          dropdownColor: AppColors.white,
          borderRadius: BorderRadius.circular(12),
          items: <DropdownMenuItem<String>>[
            for (final String category in categories)
              DropdownMenuItem<String>(value: category, child: Text(category)),
          ],
          onChanged: onChanged,
        ),
      ),
    );
  }
}

class _SavingsBreakdown extends StatelessWidget {
  const _SavingsBreakdown({
    required this.customerSavings,
    required this.savingsPercent,
    required this.netReceive,
    required this.commission,
  });

  final String customerSavings;
  final int savingsPercent;
  final String netReceive;
  final String commission;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 11, 12, 10),
      decoration: BoxDecoration(
        color: AppColors.glowTint,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        children: <Widget>[
          _BreakdownRow(
            label: 'Customer saves',
            value: '$customerSavings · $savingsPercent%',
          ),
          const SizedBox(height: 6),
          _BreakdownRow(label: 'You receive after 10%', value: netReceive),
          const SizedBox(height: 7),
          Align(
            alignment: Alignment.centerLeft,
            child: Text(
              'WasteLess commission: $commission per sale',
              style: AppTypography.style(
                size: 7.5,
                weight: FontWeight.w500,
                color: AppColors.olive,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BreakdownRow extends StatelessWidget {
  const _BreakdownRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Text(
          label,
          style: AppTypography.style(
            size: 9.5,
            weight: FontWeight.w600,
            color: AppColors.forest.withValues(alpha: 0.72),
          ),
        ),
        const Spacer(),
        Text(
          value,
          style: AppTypography.style(
            size: 10.5,
            weight: FontWeight.w800,
            color: AppColors.forest,
          ),
        ),
      ],
    );
  }
}

class _PublishBar extends StatelessWidget {
  const _PublishBar({required this.onPressed, this.isLoading = false});

  final VoidCallback? onPressed;
  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: AppColors.cream,
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.only(bottom: 6),
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: AppSpacing.contentMaxWidth,
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: _PublishButton(onPressed: onPressed, isLoading: isLoading),
            ),
          ),
        ),
      ),
    );
  }
}

class _PublishButton extends StatelessWidget {
  const _PublishButton({required this.onPressed, this.isLoading = false});

  final VoidCallback? onPressed;
  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    const BorderRadius radius = BorderRadius.all(Radius.circular(13));
    final bool enabled = onPressed != null;

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: enabled
            ? <BoxShadow>[
                BoxShadow(
                  color: AppColors.forest.withValues(alpha: 0.22),
                  blurRadius: 16,
                  offset: const Offset(0, 7),
                ),
              ]
            : const <BoxShadow>[],
      ),
      child: Material(
        color: enabled
            ? AppColors.forest
            : AppColors.forest.withValues(alpha: 0.45),
        borderRadius: radius,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          splashColor: AppColors.white.withValues(alpha: 0.14),
          child: SizedBox(
            height: 50,
            width: double.infinity,
            child: Center(
              child: isLoading
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.2,
                        color: AppColors.white,
                      ),
                    )
                  : Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: <Widget>[
                        Text(
                          'Publish offer',
                          style: AppTypography.style(
                            size: 13.5,
                            weight: FontWeight.w700,
                            letterSpacing: -0.1,
                            color: AppColors.white,
                          ),
                        ),
                        const SizedBox(width: 7),
                        const Icon(
                          Icons.check_rounded,
                          size: 17,
                          color: AppColors.white,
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
