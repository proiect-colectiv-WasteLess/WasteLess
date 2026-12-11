import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/store/app_store.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/widgets/app_snack_bar.dart';
import '../../data/business_api.dart';
import '../../domain/models/business_profile.dart';
import '../widgets/business_async_state.dart';
import '../widgets/business_form.dart';

/// Creates or edits one pickup location through the business API.
class BusinessLocationFormPage extends StatefulWidget {
  const BusinessLocationFormPage({super.key, this.location});

  /// When null the page creates a new location.
  final BusinessLocation? location;

  @override
  State<BusinessLocationFormPage> createState() =>
      _BusinessLocationFormPageState();
}

class _BusinessLocationFormPageState extends State<BusinessLocationFormPage> {
  final TextEditingController _label = TextEditingController();
  final TextEditingController _address1 = TextEditingController();
  final TextEditingController _address2 = TextEditingController();
  final TextEditingController _city = TextEditingController();
  final TextEditingController _postalCode = TextEditingController();
  final TextEditingController _country = TextEditingController(text: 'RO');
  final TextEditingController _latitude = TextEditingController();
  final TextEditingController _longitude = TextEditingController();

  bool _saving = false;
  String? _error;

  bool get _isEditing => widget.location != null;

  @override
  void initState() {
    super.initState();
    final BusinessLocation? location = widget.location;
    if (location != null) {
      _label.text = location.label ?? '';
      _address1.text = location.addressLine1;
      _address2.text = location.addressLine2 ?? '';
      _city.text = location.city;
      _postalCode.text = location.postalCode ?? '';
      _country.text = location.countryCode.isEmpty
          ? 'RO'
          : location.countryCode;
      _latitude.text = location.latitude?.toString() ?? '';
      _longitude.text = location.longitude?.toString() ?? '';
    }
  }

  @override
  void dispose() {
    _label.dispose();
    _address1.dispose();
    _address2.dispose();
    _city.dispose();
    _postalCode.dispose();
    _country.dispose();
    _latitude.dispose();
    _longitude.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final AppStore store = AppStoreScope.read(context);
    if (!store.isApiBusiness) {
      return;
    }

    final String address1 = _address1.text.trim();
    final String city = _city.text.trim();
    final String country = _country.text.trim().toUpperCase();
    final double? latitude = double.tryParse(
      _latitude.text.trim().replaceAll(',', '.'),
    );
    final double? longitude = double.tryParse(
      _longitude.text.trim().replaceAll(',', '.'),
    );

    String? error;
    if (address1.isEmpty) {
      error = 'Enter the street and number of the pickup address.';
    } else if (city.isEmpty) {
      error = 'Enter the city of the pickup address.';
    } else if (!RegExp(r'^[A-Za-z]{2}$').hasMatch(country)) {
      error = 'Use a two-letter country code, such as RO.';
    } else if (country == 'ZZ') {
      error = 'Enter the country where customers pick up their orders.';
    } else if (latitude == null || latitude < -90 || latitude > 90) {
      error = 'Enter a latitude between -90 and 90.';
    } else if (longitude == null || longitude < -180 || longitude > 180) {
      error = 'Enter a longitude between -180 and 180.';
    }
    if (error != null) {
      setState(() => _error = error);
      return;
    }

    final String label = _label.text.trim();
    final String address2 = _address2.text.trim();
    final String postalCode = _postalCode.text.trim();
    final Map<String, Object?> payload = <String, Object?>{
      'label': label.isEmpty ? null : label,
      'addressLine1': address1,
      'addressLine2': address2.isEmpty ? null : address2,
      'city': city,
      'postalCode': postalCode.isEmpty ? null : postalCode,
      'countryCode': country,
      'latitude': double.parse(latitude!.toStringAsFixed(6)),
      'longitude': double.parse(longitude!.toStringAsFixed(6)),
    };

    FocusScope.of(context).unfocus();
    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      final BusinessLocation? location = widget.location;
      if (location == null) {
        await store.createLocation(payload);
      } else {
        await store.updateLocation(location.id, payload);
      }
      if (!mounted) {
        return;
      }
      showAppSnackBar(
        context,
        _isEditing ? 'Pickup location updated.' : 'Pickup location added.',
      );
      Navigator.of(context).pop();
    } on BusinessApiException catch (error) {
      if (!mounted) {
        return;
      }
      setState(() => _error = error.message);
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppStore store = AppStoreScope.of(context);
    final bool editable = store.isApiBusiness;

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
                  BusinessPageHeader(
                    title: _isEditing
                        ? 'Edit pickup location'
                        : 'Add pickup location',
                  ),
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
                                'Sign in with a business account to save pickup '
                                'locations.',
                          ),
                          const SizedBox(height: 12),
                        ],
                        BusinessFormSection(
                          title: _isEditing
                              ? 'Location details'
                              : 'New pickup location',
                          subtitle:
                              'Customers collect their orders here. The '
                              'primary location is preselected when you publish '
                              'an offer.',
                          children: <Widget>[
                            BusinessFormField(
                              label: 'Location label (optional)',
                              controller: _label,
                              enabled: editable && !_saving,
                              hint: 'e.g. Main bakery',
                            ),
                            const SizedBox(height: 11),
                            BusinessFormField(
                              label: 'Street and number',
                              controller: _address1,
                              enabled: editable && !_saving,
                              hint: '12 Baker Street',
                            ),
                            const SizedBox(height: 11),
                            BusinessFormField(
                              label: 'Apartment, floor (optional)',
                              controller: _address2,
                              enabled: editable && !_saving,
                            ),
                            const SizedBox(height: 11),
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Expanded(
                                  flex: 3,
                                  child: BusinessFormField(
                                    label: 'City',
                                    controller: _city,
                                    enabled: editable && !_saving,
                                    hint: 'Bucharest',
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  flex: 2,
                                  child: BusinessFormField(
                                    label: 'Postal code',
                                    controller: _postalCode,
                                    enabled: editable && !_saving,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  flex: 2,
                                  child: BusinessFormField(
                                    label: 'Country',
                                    controller: _country,
                                    enabled: editable && !_saving,
                                    textCapitalization:
                                        TextCapitalization.characters,
                                    hint: 'RO',
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 11),
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Expanded(
                                  child: BusinessFormField(
                                    label: 'Latitude',
                                    controller: _latitude,
                                    enabled: editable && !_saving,
                                    keyboardType:
                                        const TextInputType.numberWithOptions(
                                          decimal: true,
                                          signed: true,
                                        ),
                                    hint: '44.4268',
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: BusinessFormField(
                                    label: 'Longitude',
                                    controller: _longitude,
                                    enabled: editable && !_saving,
                                    keyboardType:
                                        const TextInputType.numberWithOptions(
                                          decimal: true,
                                          signed: true,
                                        ),
                                    hint: '26.1025',
                                  ),
                                ),
                              ],
                            ),
                            if (_error != null) ...<Widget>[
                              const SizedBox(height: 10),
                              BusinessFormError(message: _error!),
                            ],
                            const SizedBox(height: 14),
                            BusinessFormSaveButton(
                              label: _isEditing
                                  ? 'Save location'
                                  : 'Add location',
                              enabled: editable && !_saving,
                              saving: _saving,
                              onPressed: _save,
                            ),
                          ],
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
    );
  }
}
