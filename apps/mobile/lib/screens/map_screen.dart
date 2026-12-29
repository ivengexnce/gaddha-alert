import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import '../models/navigation.dart';
import '../models/pothole.dart';
import '../services/api_client.dart';
import '../services/navigation_service.dart';
import '../theme/app_theme.dart';
import '../widgets/common_widgets.dart';

enum _MapLayer { street, dark, satellite }

/// Google-Maps-style navigation screen with simultaneous pothole scanning,
/// colour-coded road types, directional heading arrows, and blurred pothole
/// image cards shown ahead along the active route.
class MapScreen extends StatefulWidget {
  final List<PotholeItem> potholes;
  final double currentLat;
  final double currentLon;
  final double currentHeadingDeg;
  final double speedKmph;
  final double gpsAccuracyM;
  final bool isCarProfile;
  final bool isMuted;
  final bool isOffline;
  final bool isLoading;
  final bool scannerActive;
  final bool cameraPermissionGranted;
  final bool isNavigating;
  final bool isSimulatingNav;
  final NavRoute? activeRoute;
  final NavProgress? navProgress;
  final ApiClient api;
  final String? error;
  final VoidCallback onRefresh;
  final VoidCallback onToggleMute;
  final VoidCallback onToggleScanner;
  final VoidCallback onFlagCurrent;
  final ValueChanged<NavRoute> onStartNav;
  final ValueChanged<NavRoute> onStartSimNav;
  final VoidCallback onStopNav;
  final VoidCallback onRequestPermissions;
  final VoidCallback? onLocateMe;

  const MapScreen({
    super.key,
    required this.potholes,
    required this.currentLat,
    required this.currentLon,
    required this.currentHeadingDeg,
    required this.speedKmph,
    required this.gpsAccuracyM,
    required this.isCarProfile,
    required this.isMuted,
    required this.isOffline,
    required this.isLoading,
    required this.scannerActive,
    required this.cameraPermissionGranted,
    required this.isNavigating,
    required this.isSimulatingNav,
    required this.activeRoute,
    required this.navProgress,
    required this.api,
    this.error,
    required this.onRefresh,
    required this.onToggleMute,
    required this.onToggleScanner,
    required this.onFlagCurrent,
    required this.onStartNav,
    required this.onStartSimNav,
    required this.onStopNav,
    required this.onRequestPermissions,
    this.onLocateMe,
  });

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  final _mapCtrl = MapController();
  final _searchCtrl = TextEditingController();

  String _roadFilter = 'all';
  _MapLayer _layer = _MapLayer.street;
  bool _followUser = true;
  bool _searching = false;
  bool _routing = false;
  bool _showSuggestions = false;
  bool _showSteps = false;
  bool _showScannerPip = true;
  List<PlaceSuggestion> _suggestions = kSampleDestinations;
  NavRoute? _previewRoute;

  @override
  void didUpdateWidget(covariant MapScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isNavigating &&
        _followUser &&
        (oldWidget.currentLat != widget.currentLat ||
            oldWidget.currentLon != widget.currentLon)) {
      _mapCtrl.move(LatLng(widget.currentLat, widget.currentLon), 17.2);
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  String _tileUrl() => switch (_layer) {
        _MapLayer.dark =>
          'https://basemaps.cartocdn.com/dark_all/{z}/{x}/{y}{r}.png',
        _MapLayer.satellite =>
          'https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}',
        _MapLayer.street => 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
      };

  Future<void> _onSearchChanged(String raw) async {
    final q = raw.trim();
    if (q.length < 2) {
      setState(() {
        _suggestions = kSampleDestinations;
        _showSuggestions = true;
      });
      return;
    }
    setState(() {
      _searching = true;
      _showSuggestions = true;
    });
    try {
      final hits = await widget.api.geocode(q);
      if (mounted) {
        setState(() {
          _suggestions = hits.isNotEmpty ? hits : kSampleDestinations;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _suggestions = kSampleDestinations);
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  Future<void> _planRouteTo(PlaceSuggestion place) async {
    FocusScope.of(context).unfocus();
    setState(() {
      _showSuggestions = false;
      _searchCtrl.text = place.displayName;
      _routing = true;
    });

    NavRoute route;
    try {
      route = await widget.api.fetchRoute(
        startLat: widget.currentLat,
        startLon: widget.currentLon,
        endLat: place.lat,
        endLon: place.lon,
        destinationLabel: place.roadName ?? place.displayName,
        isCarProfile: widget.isCarProfile,
      );
    } catch (_) {
      route = NavigationEngine.buildLocalFallbackRoute(
        startLat: widget.currentLat,
        startLon: widget.currentLon,
        endLat: place.lat,
        endLon: place.lon,
        destinationLabel: place.roadName ?? place.displayName,
        potholes: widget.potholes,
        isCarProfile: widget.isCarProfile,
      );
    }

    if (!mounted) return;
    setState(() {
      _previewRoute = route;
      _routing = false;
      _showSteps = false;
    });
    if (route.polyline.isNotEmpty) {
      _mapCtrl.fitCamera(
        CameraFit.coordinates(
          coordinates: route.polyline,
          padding: const EdgeInsets.fromLTRB(48, 120, 48, 220),
        ),
      );
    }
  }

  IconData _maneuverIcon(String type, String? modifier) {
    final m = (modifier ?? '').toLowerCase();
    if (type == 'arrive') return Icons.flag_rounded;
    if (type == 'roundabout' || type == 'rotary') return Icons.roundabout_left;
    if (m.contains('uturn')) return Icons.u_turn_left;
    if (m.contains('left')) return Icons.turn_left_rounded;
    if (m.contains('right')) return Icons.turn_right_rounded;
    return Icons.straight_rounded;
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final filtered = widget.potholes.where((p) {
      if (_roadFilter == 'all') return true;
      return p.roadClass == _roadFilter;
    }).toList();
    final routeToShow = widget.isNavigating ? widget.activeRoute : _previewRoute;
    final upcoming = widget.navProgress?.upcomingHazard;

    return SafeArea(
      child: Stack(
        children: [
          // Full-screen interactive map (always visible even when offline/unauthenticated)
          FlutterMap(
            mapController: _mapCtrl,
            options: MapOptions(
              initialCenter: LatLng(widget.currentLat, widget.currentLon),
              initialZoom: 15.8,
              maxZoom: 21,
              onPositionChanged: (_, hasGesture) {
                if (hasGesture && _followUser) {
                  setState(() => _followUser = false);
                }
              },
            ),
            children: [
              TileLayer(
                urlTemplate: _tileUrl(),
                maxNativeZoom: 19,
                maxZoom: 21,
                userAgentPackageName: 'in.gaddhaalert.app',
              ),
              if (routeToShow != null && routeToShow.polyline.length >= 2)
                PolylineLayer(
                  polylines: [
                    Polyline(
                      points: routeToShow.polyline,
                      strokeWidth: 7,
                      color: AppColors.primaryLight.withValues(alpha: 0.9),
                      borderColor: Colors.white,
                      borderStrokeWidth: 2,
                    ),
                  ],
                ),
              MarkerLayer(
                markers: [
                  // Destination pin
                  if (routeToShow != null && routeToShow.polyline.isNotEmpty)
                    Marker(
                      point: routeToShow.polyline.last,
                      width: 44,
                      height: 44,
                      child: const Icon(
                        Icons.location_on,
                        color: AppColors.dangerLight,
                        size: 40,
                      ),
                    ),
                  // Pothole pins with road-type colours + heading arrows
                  ...filtered.map(
                    (p) => Marker(
                      point: LatLng(p.lat, p.lon),
                      width: 56,
                      height: 56,
                      child: GestureDetector(
                        onTap: () => _showPotholeSheet(context, p),
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            if (p.avgHeadingDeg != null)
                              Transform.rotate(
                                angle: p.avgHeadingDeg! * math.pi / 180.0,
                                child: const Align(
                                  alignment: Alignment.topCenter,
                                  child: Icon(
                                    Icons.navigation,
                                    size: 16,
                                    color: Colors.black87,
                                  ),
                                ),
                              ),
                            Container(
                              width: 30,
                              height: 30,
                              decoration: BoxDecoration(
                                color: p.roadColor,
                                shape: BoxShape.circle,
                                border: Border.all(color: Colors.white, width: 2.5),
                                boxShadow: const [
                                  BoxShadow(color: Colors.black26, blurRadius: 4),
                                ],
                              ),
                              child: Icon(
                                _pinIcon(p.status),
                                color: Colors.white,
                                size: 15,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  // Live user / rider heading arrow marker
                  Marker(
                    point: LatLng(widget.currentLat, widget.currentLon),
                    width: 48,
                    height: 48,
                    child: Transform.rotate(
                      angle: widget.currentHeadingDeg * math.pi / 180.0,
                      child: Container(
                        decoration: BoxDecoration(
                          color: const Color(0xFF2563EB),
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 3),
                          boxShadow: const [
                            BoxShadow(color: Colors.black38, blurRadius: 6),
                          ],
                        ),
                        child: const Icon(
                          Icons.navigation_rounded,
                          color: Colors.white,
                          size: 24,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),

          // TOP OVERLAY: Turn-by-turn banner (when navigating) OR Search bar (when exploring)
          Positioned(
            top: 10,
            left: 12,
            right: 12,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                widget.isNavigating && widget.navProgress != null
                    ? _buildTurnBanner(dark, widget.navProgress!)
                    : _buildSearchAndFilters(dark),
                if (widget.error != null && !_showSuggestions) ...[
                  const SizedBox(height: 6),
                  Material(
                    color: dark ? AppColors.warningBgDark : AppColors.warningBgLight,
                    borderRadius: BorderRadius.circular(10),
                    elevation: 2,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      child: Row(
                        children: [
                          Icon(
                            Icons.cloud_off,
                            size: 16,
                            color: dark ? AppColors.warningDark : AppColors.warningLight,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              widget.error!,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: dark ? AppColors.warningDark : AppColors.warningLight,
                              ),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          TextButton(
                            style: TextButton.styleFrom(
                              minimumSize: const Size(0, 32),
                              padding: const EdgeInsets.symmetric(horizontal: 8),
                            ),
                            onPressed: widget.onRefresh,
                            child: const Text('Retry'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),

          // RIGHT-SIDE floating map controls (shift cleanly below error banner when visible)
          Positioned(
            right: 12,
            top: (widget.isNavigating ? 124 : 138) +
                (widget.error != null && !_showSuggestions ? 64 : 0),
            child: Column(
              children: [
                _MapFab(
                  tooltip: 'Switch map layer',
                  icon: _layer == _MapLayer.satellite
                      ? Icons.satellite_alt
                      : (_layer == _MapLayer.dark ? Icons.dark_mode : Icons.layers),
                  onTap: () => setState(() {
                    _layer = _MapLayer.values[(_layer.index + 1) % _MapLayer.values.length];
                  }),
                ),
                const SizedBox(height: 8),
                _MapFab(
                  tooltip: 'Re-center GPS',
                  icon: _followUser ? Icons.my_location : Icons.location_searching,
                  onTap: () {
                    setState(() => _followUser = true);
                    _mapCtrl.move(LatLng(widget.currentLat, widget.currentLon), 16.8);
                    widget.onLocateMe?.call();
                  },
                ),
                const SizedBox(height: 8),
                _MapFab(
                  tooltip: 'Toggle scanner PiP',
                  icon: _showScannerPip ? Icons.videocam : Icons.videocam_outlined,
                  active: widget.scannerActive,
                  onTap: () => setState(() => _showScannerPip = !_showScannerPip),
                ),
              ],
            ),
          ),

          // COMPACT LIVE SCANNER PiP (stays active WHILE navigating!)
          if (_showScannerPip && !(_showSuggestions && !widget.isNavigating))
            Positioned(
              right: 12,
              bottom: widget.isNavigating
                  ? (upcoming != null ? 242 : 112)
                  : (_previewRoute != null ? 228 : 16),
              child: _buildScannerPip(dark),
            ),

          // UPCOMING POTHOLE HAZARD CARD with blurred image during active navigation
          if (widget.isNavigating && upcoming != null && widget.navProgress != null)
            Positioned(
              left: 12,
              right: 12,
              bottom: 108,
              child: _buildHazardPopup(
                context,
                dark,
                upcoming,
                widget.navProgress!.distanceToHazardM ?? 0,
              ),
            ),

          // BOTTOM PANEL: Active Nav ETA Strip OR Route Preview Sheet
          if (widget.isNavigating && widget.navProgress != null && widget.activeRoute != null)
            Positioned(
              left: 12,
              right: 12,
              bottom: 12,
              child: _buildActiveEtaBar(dark, widget.navProgress!, widget.activeRoute!),
            )
          else if (_previewRoute != null)
            Positioned(
              left: 12,
              right: 12,
              bottom: 12,
              child: _buildRoutePreviewCard(dark, _previewRoute!),
            ),
        ],
      ),
    );
  }

  Widget _buildSearchAndFilters(bool dark) {
    final surface = dark ? AppColors.surfaceDark : AppColors.surfaceLight;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Material(
          color: surface,
          elevation: 4,
          borderRadius: BorderRadius.circular(16),
          child: Row(
            children: [
              const SizedBox(width: 12),
              const Icon(Icons.search, color: AppColors.primaryLight),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _searchCtrl,
                  onTap: () => setState(() => _showSuggestions = true),
                  onChanged: _onSearchChanged,
                  decoration: const InputDecoration(
                    hintText: 'Where to? Search road or place',
                    border: InputBorder.none,
                  ),
                ),
              ),
              if (_searching || _routing)
                const Padding(
                  padding: EdgeInsets.all(12),
                  child: SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                )
              else if (_searchCtrl.text.isNotEmpty)
                IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () {
                    _searchCtrl.clear();
                    setState(() {
                      _previewRoute = null;
                      _showSuggestions = false;
                      _suggestions = kSampleDestinations;
                    });
                  },
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ChoiceChip(
                  label: const Text('All'),
                  selected: _roadFilter == 'all',
                  onSelected: (_) => setState(() => _roadFilter = 'all'),
                ),
              ),
              for (final rc in RoadClassInfo.all)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    avatar: CircleAvatar(backgroundColor: rc.color, radius: 6),
                    label: Text(rc.shortLabel),
                    selected: _roadFilter == rc.key,
                    onSelected: (_) => setState(() {
                      _roadFilter = _roadFilter == rc.key ? 'all' : rc.key;
                    }),
                  ),
                ),
            ],
          ),
        ),
        if (_showSuggestions)
          Container(
            margin: const EdgeInsets.only(top: 6),
            constraints: const BoxConstraints(maxHeight: 220),
            decoration: BoxDecoration(
              color: surface,
              borderRadius: BorderRadius.circular(14),
              boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 8)],
            ),
            child: ListView.separated(
              shrinkWrap: true,
              itemCount: _suggestions.length,
              separatorBuilder: (_, __) => const Divider(height: 1),
              itemBuilder: (_, i) {
                final s = _suggestions[i];
                return ListTile(
                  dense: true,
                  leading: Icon(
                    s.isPreset ? Icons.science_outlined : Icons.place_outlined,
                    color: AppColors.primaryLight,
                  ),
                  title: Text(s.displayName, maxLines: 2, overflow: TextOverflow.ellipsis),
                  trailing: s.isPreset ? const Text('SAMPLE', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700)) : null,
                  onTap: () => _planRouteTo(s),
                );
              },
            ),
          ),
      ],
    );
  }

  Widget _buildTurnBanner(bool dark, NavProgress progress) {
    final bg = dark ? const Color(0xFF0F4C4C) : AppColors.primaryLight;
    final step = progress.currentStep;
    return Material(
      color: bg,
      elevation: 6,
      borderRadius: BorderRadius.circular(18),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            Icon(
              _maneuverIcon(step.maneuverType, step.modifier),
              color: Colors.white,
              size: 40,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    progress.arrived
                        ? 'You have arrived'
                        : NavigationEngine.formatDistance(progress.distanceToStepM),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    progress.offRoute
                        ? 'Off route — follow GPS toward destination'
                        : step.instruction,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
            if (widget.isSimulatingNav)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.warningDark,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: const Text(
                  'SIM',
                  style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: Colors.black),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildScannerPip(bool dark) {
    final bg = dark ? AppColors.surfaceDark : AppColors.surfaceLight;
    final active = widget.scannerActive || widget.isSimulatingNav;
    return Material(
      color: bg,
      elevation: 5,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        width: 138,
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: active ? AppColors.primaryLight : Colors.grey.shade400,
            width: active ? 2 : 1,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  widget.cameraPermissionGranted ? Icons.radar : Icons.gps_fixed,
                  size: 16,
                  color: active ? AppColors.primaryLight : Colors.grey,
                ),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    active ? 'SCANNING' : 'SCANNER',
                    style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              widget.cameraPermissionGranted
                  ? 'GPS + IMU live\nBlur before upload'
                  : 'GPS + IMU ready\nGrant camera',
              style: const TextStyle(fontSize: 10, height: 1.25),
            ),
            const SizedBox(height: 6),
            SizedBox(
              height: 34,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  minimumSize: const Size(0, 34),
                  textStyle: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                ),
                onPressed: widget.cameraPermissionGranted
                    ? widget.onFlagCurrent
                    : widget.onRequestPermissions,
                child: Text(widget.cameraPermissionGranted ? 'Flag Now' : 'Enable Cam'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHazardPopup(
    BuildContext context,
    bool dark,
    PotholeItem pothole,
    double distM,
  ) {
    final bg = dark ? AppColors.warningBgDark : AppColors.warningBgLight;
    final fg = dark ? AppColors.warningDark : AppColors.warningLight;
    final imgUrl =
        pothole.imageUrl != null ? widget.api.resolveUrl(pothole.imageUrl!) : null;
    return Material(
      elevation: 6,
      borderRadius: BorderRadius.circular(16),
      color: bg,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => _showPotholeSheet(context, pothole),
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: fg, width: 2),
          ),
          child: Row(
            children: [
              SizedBox(
                width: 96,
                height: 76,
                child: PotholeImageCard(
                  imageUrl: imgUrl,
                  authHeaders: widget.api.authOnlyHeaders,
                  height: 76,
                  width: 96,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.warning_amber_rounded, color: fg, size: 18),
                        const SizedBox(width: 4),
                        Text(
                          '${distM.round()} m AHEAD',
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: fg),
                        ),
                        const SizedBox(width: 6),
                        RoadClassChip(
                          label: pothole.roadInfo.shortLabel,
                          color: pothole.roadColor,
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    const Text(
                      'Pothole zone ahead. Slow down.',
                      style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800),
                    ),
                    Text(
                      '${pothole.roadName ?? pothole.roadInfo.label} · ${pothole.severity}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 11.5),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildActiveEtaBar(bool dark, NavProgress progress, NavRoute route) {
    final surface = dark ? AppColors.surfaceDark : AppColors.surfaceLight;
    final mins = (progress.remainingDurationS / 60).ceil();
    return Material(
      color: surface,
      elevation: 6,
      borderRadius: BorderRadius.circular(20),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '$mins min · ${NavigationEngine.formatDistance(progress.remainingDistanceM)}',
                    style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                  ),
                  Text(
                    'ETA ${NavigationEngine.formatEtaClock(progress.remainingDurationS)} · '
                    '${route.hazards.length} hazard${route.hazards.length == 1 ? '' : 's'} on route · '
                    '${widget.speedKmph.round()} km/h',
                    style: const TextStyle(fontSize: 11.5),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: widget.isMuted ? 'Unmute voice' : 'Mute voice',
              onPressed: widget.onToggleMute,
              icon: Icon(widget.isMuted ? Icons.volume_off : Icons.volume_up),
            ),
            const SizedBox(width: 4),
            SizedBox(
              height: 56,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: dark ? AppColors.dangerDark : AppColors.dangerLight,
                  foregroundColor: dark ? Colors.black : Colors.white,
                ),
                onPressed: widget.onStopNav,
                child: const Text('End'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRoutePreviewCard(bool dark, NavRoute route) {
    final surface = dark ? AppColors.surfaceDark : AppColors.surfaceLight;
    final mins = (route.durationS / 60).ceil();
    return Material(
      color: surface,
      elevation: 6,
      borderRadius: BorderRadius.circular(20),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        route.destinationLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                      ),
                      Text(
                        '$mins min · ${NavigationEngine.formatDistance(route.distanceM)} · '
                        'ETA ${NavigationEngine.formatEtaClock(route.durationS)}',
                        style: const TextStyle(fontSize: 13),
                      ),
                    ],
                  ),
                ),
                StatusBadge(
                  label: '${route.hazards.length} potholes',
                  icon: route.hazards.isEmpty ? Icons.check_circle_outline : Icons.warning_amber_rounded,
                  color: route.hazards.isEmpty ? AppColors.successLight : AppColors.warningLight,
                  background: route.hazards.isEmpty
                      ? const Color(0xFFDCFCE7)
                      : AppColors.warningBgLight,
                ),
              ],
            ),
            if (route.source != 'osrm_live')
              const Padding(
                padding: EdgeInsets.only(top: 4),
                child: Text(
                  'Offline preview route (connect backend for live turn-by-turn)',
                  style: TextStyle(fontSize: 11, color: AppColors.warningLight),
                ),
              ),
            const SizedBox(height: 8),
            if (_showSteps)
              Container(
                constraints: const BoxConstraints(maxHeight: 120),
                margin: const EdgeInsets.only(bottom: 8),
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: route.steps.length,
                  itemBuilder: (_, i) {
                    final s = route.steps[i];
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Text(
                        '${i + 1}. ${s.instruction} (${NavigationEngine.formatDistance(s.distanceM)})',
                        style: const TextStyle(fontSize: 12),
                      ),
                    );
                  },
                ),
              ),
            Row(
              children: [
                Expanded(
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(minimumSize: const Size.fromHeight(56)),
                    onPressed: () {
                      final r = route;
                      setState(() => _previewRoute = null);
                      widget.onStartNav(r);
                    },
                    icon: const Icon(Icons.navigation_rounded),
                    label: const Text('Start Nav'),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(minimumSize: const Size(0, 56)),
                  onPressed: () {
                    final r = route;
                    setState(() => _previewRoute = null);
                    widget.onStartSimNav(r);
                  },
                  icon: const Icon(Icons.route),
                  label: const Text('Sim'),
                ),
                const SizedBox(width: 6),
                IconButton(
                  tooltip: 'Show turn steps',
                  onPressed: () => setState(() => _showSteps = !_showSteps),
                  icon: Icon(_showSteps ? Icons.expand_more : Icons.format_list_numbered),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  IconData _pinIcon(PotholeStatus s) => switch (s) {
        PotholeStatus.repaired => Icons.check,
        PotholeStatus.reopened => Icons.replay,
        PotholeStatus.inRepair => Icons.construction,
        PotholeStatus.confirmed => Icons.warning_amber_rounded,
        _ => Icons.location_on,
      };

  void _showPotholeSheet(BuildContext context, PotholeItem p) {
    final imgUrl = p.imageUrl != null ? widget.api.resolveUrl(p.imageUrl!) : null;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (_) => Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                RoadClassChip(label: p.roadInfo.shortLabel, color: p.roadColor),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    p.roadName ?? p.roadInfo.label,
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                  ),
                ),
                if (p.isSample) StatusBadge.sample(context),
              ],
            ),
            const SizedBox(height: 12),
            PotholeImageCard(
              imageUrl: imgUrl,
              authHeaders: widget.api.authOnlyHeaders,
              height: 150,
            ),
            const SizedBox(height: 12),
            Text('Status: ${p.status.label} · Severity: ${p.severity}'),
            Text('Department: ${p.needsManualOwnerReview ? 'Manual Review Queue' : (p.roadOwnerName ?? p.roadInfo.department)}'),
            Text('GPS: ${p.lat.toStringAsFixed(6)}, ${p.lon.toStringAsFixed(6)}'),
            Text('Reports: ${p.reportCount} (${p.distinctDeviceCount} distinct devices) · Conf: ${(p.latestConfidence * 100).round()}%'),
            Text('Est. depth: ${p.depthEstimateCm != null ? '${p.depthEstimateCm!.toStringAsFixed(1)} cm' : 'Not measured'}'),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: '${p.lat.toFixed(6)}, ${p.lon.toFixed(6)}'));
                      Navigator.pop(context);
                    },
                    icon: const Icon(Icons.copy, size: 16),
                    label: const Text('Copy GPS'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: () {
                      Navigator.pop(context);
                      _planRouteTo(PlaceSuggestion(
                        displayName: p.roadName ?? p.roadInfo.label,
                        roadName: p.roadName,
                        lat: p.lat,
                        lon: p.lon,
                      ));
                    },
                    icon: const Icon(Icons.directions),
                    label: const Text('Navigate Here'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _MapFab extends StatelessWidget {
  final String tooltip;
  final IconData icon;
  final bool active;
  final VoidCallback onTap;

  const _MapFab({
    required this.tooltip,
    required this.icon,
    this.active = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Material(
      color: active
          ? AppColors.primaryLight
          : (dark ? AppColors.surfaceDark : AppColors.surfaceLight),
      elevation: 4,
      shape: const CircleBorder(),
      child: IconButton(
        tooltip: tooltip,
        onPressed: onTap,
        icon: Icon(
          icon,
          color: active ? Colors.white : (dark ? Colors.white : AppColors.primaryLight),
        ),
      ),
    );
  }
}

extension on double {
  String toFixed(int digits) => toStringAsFixed(digits);
}
