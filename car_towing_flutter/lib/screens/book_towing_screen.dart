import 'package:flutter/material.dart';

import '../core/app_theme.dart';
import '../models/app_models.dart';
import '../services/location_service.dart';
import '../services/native_bridge.dart';
import '../services/supabase_service.dart';
import '../widgets/osm_interactive_map.dart';

class BookTowingScreen extends StatefulWidget {
  const BookTowingScreen({
    super.key,
    required this.customerId,
    required this.services,
    required this.pricing,
    required this.settings,
    required this.initialService,
    required this.onBookingCreated,
  });

  final String customerId;
  final List<TowingServiceItem> services;
  final List<ServicePricingItem> pricing;
  final PlatformSettingsConfig settings;
  final String initialService;
  final Future<void> Function() onBookingCreated;

  @override
  State<BookTowingScreen> createState() => _BookTowingScreenState();
}

class _BookTowingScreenState extends State<BookTowingScreen> {
  final _formKey = GlobalKey<FormState>();
  final _pickupCtrl = TextEditingController();
  final _dropCtrl = TextEditingController();
  final _carModelCtrl = TextEditingController();

  late String _selectedService;
  String _vehicleType = 'Car';
  String _activePinMode = 'pickup'; // 'pickup' | 'drop'

  LatLngPoint? _gpsCoords;
  LatLngPoint? _pickupCoords;
  LatLngPoint? _dropCoords;
  RouteSummary? _routeSummary;
  BookingPriceQuote? _activeQuote;
  bool _quoteAccepted = false;

  bool _locatingGps = false;
  bool _searchingAddress = false;
  bool _calculatingQuote = false;
  bool _submitting = false;

  String? _pickupZoneMsg;
  bool _pickupZoneAllowed = false;
  String? _errorMsg;

  @override
  void initState() {
    super.initState();
    _selectedService = widget.initialService;
  }

  @override
  void didUpdateWidget(covariant BookTowingScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialService != widget.initialService) {
      _selectedService = widget.initialService;
      _invalidateQuote();
    }
  }

  @override
  void dispose() {
    _pickupCtrl.dispose();
    _dropCtrl.dispose();
    _carModelCtrl.dispose();
    super.dispose();
  }

  void _invalidateQuote() {
    _activeQuote = null;
    _quoteAccepted = false;
  }

  String _vehicleCategoryCode() {
    if (_vehicleType == 'SUV') return 'suv';
    if (_vehicleType == 'Commercial vehicle') return 'commercial';
    return 'car';
  }

  ServicePricingItem? _matchingRate(String serviceId) {
    final cat = _vehicleCategoryCode();
    return widget.pricing
        .where((p) => p.serviceId == serviceId && p.vehicleCategory == cat)
        .firstOrNull;
  }

  Future<void> _setPickupPoint(LatLngPoint coords, {String? addressLabel}) async {
    final norm = coords.normalized();
    final area = LocationService.matchServiceArea(norm);
    setState(() {
      _pickupCoords = norm;
      _pickupZoneAllowed = area.allowed;
      _pickupZoneMsg = area.allowed
          ? 'Pickup verified inside ${area.zoneLabel} (${norm.lat.toStringAsFixed(4)}, ${norm.lng.toStringAsFixed(4)})'
          : LocationService.serviceAreaError;
      _errorMsg = null;
      _invalidateQuote();
    });

    final label = addressLabel ??
        await LocationService.instance.reverseGeocodeCoords(norm);
    if (!mounted) return;
    if (label != null && label.isNotEmpty) {
      _pickupCtrl.text = label;
    } else if (_pickupCtrl.text.trim().isEmpty) {
      _pickupCtrl.text =
          '${norm.lat.toStringAsFixed(5)}, ${norm.lng.toStringAsFixed(5)}';
    }
    await _tryComputeRoute();
  }

  Future<void> _setDropPoint(LatLngPoint coords, {String? addressLabel}) async {
    final norm = coords.normalized();
    setState(() {
      _dropCoords = norm;
      _errorMsg = null;
      _invalidateQuote();
    });
    final label =
        addressLabel ?? await LocationService.instance.reverseGeocodeCoords(norm);
    if (!mounted) return;
    if (label != null && label.isNotEmpty) {
      _dropCtrl.text = label;
    } else if (_dropCtrl.text.trim().isEmpty) {
      _dropCtrl.text =
          '${norm.lat.toStringAsFixed(5)}, ${norm.lng.toStringAsFixed(5)}';
    }
    await _tryComputeRoute();
  }

  Future<void> _tryComputeRoute() async {
    if (_pickupCoords == null || _dropCoords == null) return;
    try {
      final route = await LocationService.instance
          .fetchOsrmRoute(_pickupCoords!, _dropCoords!);
      if (!mounted) return;
      setState(() => _routeSummary = route);
    } catch (_) {
      if (mounted) setState(() => _routeSummary = null);
    }
  }

  Future<void> _useCurrentGps() async {
    setState(() {
      _locatingGps = true;
      _errorMsg = null;
    });
    try {
      final fix = await NativeBridge.getCurrentLocation();
      if (!mounted) return;
      final pt = LatLngPoint(fix.lat, fix.lng).normalized();
      setState(() => _gpsCoords = pt);
      await _setPickupPoint(pt);
    } catch (err) {
      if (!mounted) return;
      setState(() => _errorMsg = SupabaseService.instance.friendlyError(err));
    } finally {
      if (mounted) setState(() => _locatingGps = false);
    }
  }

  Future<void> _searchAddress({required bool isPickup}) async {
    final query = isPickup ? _pickupCtrl.text : _dropCtrl.text;
    setState(() {
      _searchingAddress = true;
      _errorMsg = null;
    });
    try {
      final res = await LocationService.instance.geocodeAddress(query);
      if (!mounted) return;
      if (isPickup) {
        await _setPickupPoint(res.coords, addressLabel: res.label);
      } else {
        await _setDropPoint(res.coords, addressLabel: res.label);
      }
    } catch (err) {
      if (!mounted) return;
      setState(() => _errorMsg = SupabaseService.instance.friendlyError(err));
    } finally {
      if (mounted) setState(() => _searchingAddress = false);
    }
  }

  Future<void> _calculateQuoteOrSubmit() async {
    setState(() => _errorMsg = null);
    if (!(_formKey.currentState?.validate() ?? false)) return;

    if (_pickupCoords == null) {
      setState(() => _errorMsg =
          'Please verify your pickup location using GPS, address search, or tapping on the map.');
      return;
    }
    if (!_pickupZoneAllowed) {
      setState(() => _errorMsg = LocationService.serviceAreaError);
      return;
    }
    if (_dropCoords == null) {
      setState(() => _errorMsg =
          'Please verify your drop location using search or tapping Drop (D) on the map.');
      return;
    }
    if (!widget.settings.cashEnabled) {
      setState(() => _errorMsg =
          'Cash booking is currently disabled and online payment is not enabled in this build.');
      return;
    }

    final matchedSvc = widget.services
        .where((s) => s.serviceName == _selectedService)
        .firstOrNull;
    if (matchedSvc == null) {
      setState(() => _errorMsg = 'Selected towing service is unavailable.');
      return;
    }

    setState(() => _calculatingQuote = true);
    try {
      final quote = await SupabaseService.instance.calculateBookingQuote(
        serviceId: matchedSvc.id,
        serviceName: matchedSvc.serviceName,
        vehicleCategory: _vehicleCategoryCode(),
        vehicleTypeLabel: _vehicleType,
        carModel: _carModelCtrl.text,
        pickupAddress: _pickupCtrl.text,
        dropAddress: _dropCtrl.text,
        pickupLat: _pickupCoords!.lat,
        pickupLng: _pickupCoords!.lng,
        dropLat: _dropCoords!.lat,
        dropLng: _dropCoords!.lng,
      );
      if (!mounted) return;
      setState(() {
        _activeQuote = quote;
        _quoteAccepted = true;
      });
    } catch (err) {
      if (!mounted) return;
      final friendly = SupabaseService.instance.friendlyError(err);
      // Graceful fallback ONLY when Edge Function is not deployed yet (404),
      // while never bypassing PRICING_NOT_CONFIGURED or service-area rejections.
      if (friendly.contains('(404)') || friendly.toLowerCase().contains('not found')) {
        await _createLegacyPendingBooking(matchedSvc);
      } else {
        setState(() => _errorMsg = friendly);
      }
    } finally {
      if (mounted) setState(() => _calculatingQuote = false);
    }
  }

  Future<void> _confirmQuotedCashBooking() async {
    final q = _activeQuote;
    if (q == null || !_quoteAccepted) return;
    setState(() {
      _submitting = true;
      _errorMsg = null;
    });
    try {
      final created = await SupabaseService.instance.confirmCashBooking(q.id);
      if (!mounted) return;
      _resetAfterSuccess(created);
      await widget.onBookingCreated();
    } catch (err) {
      if (!mounted) return;
      setState(() => _errorMsg = SupabaseService.instance.friendlyError(err));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _createLegacyPendingBooking(TowingServiceItem matchedSvc) async {
    setState(() => _submitting = true);
    try {
      final pickupText = LocationService.formatLocationWithCoords(
        _pickupCtrl.text,
        _pickupCoords,
      );
      final dropText = LocationService.formatLocationWithCoords(
        _dropCtrl.text,
        _dropCoords,
      );
      final created = await SupabaseService.instance.createBooking(
        customerId: widget.customerId,
        serviceId: matchedSvc.id,
        service: matchedSvc.serviceName,
        pickupLocation: pickupText,
        dropLocation: dropText,
        vehicleType: _vehicleType,
        carModel: _carModelCtrl.text,
        estimatedDistance: _routeSummary?.combinedText,
      );
      if (!mounted) return;
      _resetAfterSuccess(created);
      await widget.onBookingCreated();
    } catch (err) {
      if (!mounted) return;
      setState(() => _errorMsg = SupabaseService.instance.friendlyError(err));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  void _resetAfterSuccess(BookingRecord created) {
    _pickupCtrl.clear();
    _dropCtrl.clear();
    _carModelCtrl.clear();
    _pickupCoords = null;
    _dropCoords = null;
    _routeSummary = null;
    _pickupZoneMsg = null;
    _pickupZoneAllowed = false;
    _invalidateQuote();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Booking ${created.displayCode} confirmed')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final serviceOptions = widget.services.isNotEmpty
        ? widget.services.map((s) => s.serviceName).toList()
        : <String>['Car Towing'];
    final currentService = serviceOptions.contains(_selectedService)
        ? _selectedService
        : serviceOptions.first;
    final matchedSvc = widget.services
        .where((s) => s.serviceName == currentService)
        .firstOrNull;
    final liveRate = matchedSvc != null ? _matchingRate(matchedSvc.id) : null;

    return Scaffold(
      backgroundColor: AppColors.surfaceBg,
      appBar: AppBar(title: const Text('Book Towing Service')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          OsmInteractiveMap(
            pickupCoords: _pickupCoords,
            dropCoords: _dropCoords,
            currentGpsCoords: _gpsCoords,
            routePolyline: _routeSummary?.polyline ?? const [],
            activePinMode: _activePinMode,
            height: 235,
            onTapLocation: (pt) {
              if (_activePinMode == 'drop') {
                _setDropPoint(pt);
              } else {
                _setPickupPoint(pt);
              }
            },
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: ChoiceChip(
                  label: const Text('Tap to Set Pickup (P)'),
                  selected: _activePinMode == 'pickup',
                  onSelected: (_) => setState(() => _activePinMode = 'pickup'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ChoiceChip(
                  label: const Text('Tap to Set Drop (D)'),
                  selected: _activePinMode == 'drop',
                  onSelected: (_) => setState(() => _activePinMode = 'drop'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (_pickupZoneMsg != null) ...[
            Container(
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(
                color: _pickupZoneAllowed
                    ? AppColors.successBg
                    : AppColors.dangerBg,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                _pickupZoneMsg!,
                style: TextStyle(
                  color: _pickupZoneAllowed
                      ? AppColors.successText
                      : AppColors.dangerText,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(height: 10),
          ],
          if (_errorMsg != null) ...[
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.dangerBg,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                _errorMsg!,
                style: const TextStyle(
                  color: AppColors.dangerText,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(height: 10),
          ],
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: _pickupCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Pickup (Mumbai / Navi Mumbai) *',
                              hintText: 'e.g. Bandra West, Mumbai',
                            ),
                            validator: (v) => (v == null || v.trim().length < 3)
                                ? 'Enter pickup address'
                                : null,
                          ),
                        ),
                        const SizedBox(width: 8),
                        IconButton.filledTonal(
                          tooltip: 'Search Pickup',
                          onPressed: _searchingAddress
                              ? null
                              : () => _searchAddress(isPickup: true),
                          icon: const Icon(Icons.search),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: _locatingGps ? null : _useCurrentGps,
                      icon: const Icon(Icons.my_location, size: 18),
                      label: Text(
                        _locatingGps
                            ? 'Detecting GPS...'
                            : 'Use My Current Location',
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: _dropCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Drop Location (Any City) *',
                              hintText: 'e.g. Vashi or Pune',
                            ),
                            validator: (v) => (v == null || v.trim().length < 3)
                                ? 'Enter drop address'
                                : null,
                          ),
                        ),
                        const SizedBox(width: 8),
                        IconButton.filledTonal(
                          tooltip: 'Search Drop',
                          onPressed: _searchingAddress
                              ? null
                              : () => _searchAddress(isPickup: false),
                          icon: const Icon(Icons.search),
                        ),
                      ],
                    ),
                    if (_routeSummary != null) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: AppColors.infoBg,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          'Estimated Route: ${_routeSummary!.combinedText}',
                          style: const TextStyle(
                            color: AppColors.infoText,
                            fontWeight: FontWeight.w700,
                            fontSize: 12.5,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: _vehicleType,
                      decoration: const InputDecoration(
                        labelText: 'Vehicle Category *',
                      ),
                      items: const [
                        DropdownMenuItem(value: 'Car', child: Text('Car')),
                        DropdownMenuItem(value: 'SUV', child: Text('SUV')),
                        DropdownMenuItem(
                          value: 'Commercial vehicle',
                          child: Text('Commercial vehicle'),
                        ),
                      ],
                      onChanged: (v) {
                        if (v != null) {
                          setState(() {
                            _vehicleType = v;
                            _invalidateQuote();
                          });
                        }
                      },
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _carModelCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Vehicle Model *',
                        hintText: 'e.g. Honda City 2022',
                      ),
                      validator: (v) => (v == null || v.trim().length < 2)
                          ? 'Enter vehicle model'
                          : null,
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: currentService,
                      decoration: const InputDecoration(
                        labelText: 'Service Type *',
                      ),
                      items: [
                        for (final name in serviceOptions)
                          DropdownMenuItem(value: name, child: Text(name)),
                      ],
                      onChanged: (v) {
                        if (v != null) {
                          setState(() {
                            _selectedService = v;
                            _invalidateQuote();
                          });
                        }
                      },
                    ),
                    if (liveRate != null) ...[
                      const SizedBox(height: 10),
                      Text(
                        'Live Rate: ${ServicePricingItem.formatInr(liveRate.baseFarePaise)} base (incl. ${liveRate.includedDistanceKm} km) + ${ServicePricingItem.formatInr(liveRate.extraPerKmPaise)}/km',
                        style: const TextStyle(
                          color: AppColors.navy900,
                          fontWeight: FontWeight.w700,
                          fontSize: 12.5,
                        ),
                      ),
                    ],
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceBg,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Text(
                        widget.settings.cashEnabled
                            ? 'Payment Method: Cash after service completion (Online Razorpay is disabled in this mobile release).'
                            : 'Cash payment is currently paused by administrator.',
                        style: const TextStyle(
                          color: AppColors.textMuted,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    if (_activeQuote == null)
                      FilledButton(
                        onPressed: (_calculatingQuote || _submitting)
                            ? null
                            : _calculateQuoteOrSubmit,
                        child: Text(
                          _calculatingQuote
                              ? 'Calculating Verified Fare...'
                              : 'Calculate Fare & Continue',
                        ),
                      )
                    else ...[
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: AppColors.orangeSoft,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: AppColors.orange500.withValues(alpha: 0.45),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Verified Quote • ${_activeQuote!.distanceKmLabel}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                color: AppColors.navy900,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'Base (${_activeQuote!.includedDistanceKm} km): ${ServicePricingItem.formatInr(_activeQuote!.baseFarePaise)}',
                            ),
                            if (_activeQuote!.extraDistanceChargePaise > 0)
                              Text(
                                'Extra Distance: ${ServicePricingItem.formatInr(_activeQuote!.extraDistanceChargePaise)}',
                              ),
                            const Divider(height: 16),
                            Text(
                              'Total Payable (Cash): ${ServicePricingItem.formatInr(_activeQuote!.totalAmountPaise)}',
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                                color: AppColors.orange600,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      FilledButton(
                        onPressed: _submitting ? null : _confirmQuotedCashBooking,
                        child: Text(
                          _submitting
                              ? 'Confirming Booking...'
                              : 'Confirm Cash Booking',
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
