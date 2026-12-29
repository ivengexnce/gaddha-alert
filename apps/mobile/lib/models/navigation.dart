import 'package:latlong2/latlong.dart';
import 'pothole.dart';

class PlaceSuggestion {
  final String displayName;
  final String? roadName;
  final double lat;
  final double lon;
  final bool isPreset;

  const PlaceSuggestion({
    required this.displayName,
    this.roadName,
    required this.lat,
    required this.lon,
    this.isPreset = false,
  });

  factory PlaceSuggestion.fromJson(Map<String, dynamic> json) => PlaceSuggestion(
        displayName: json['display_name'] as String? ?? 'Destination',
        roadName: json['road_name'] as String?,
        lat: (json['lat'] as num).toDouble(),
        lon: (json['lon'] as num).toDouble(),
      );
}

class RouteStep {
  final String instruction;
  final String roadName;
  final double distanceM;
  final double durationS;
  final String maneuverType;
  final String? modifier;
  final double lat;
  final double lon;

  const RouteStep({
    required this.instruction,
    required this.roadName,
    required this.distanceM,
    required this.durationS,
    required this.maneuverType,
    this.modifier,
    required this.lat,
    required this.lon,
  });

  factory RouteStep.fromJson(Map<String, dynamic> json) => RouteStep(
        instruction: json['instruction'] as String? ?? 'Continue ahead',
        roadName: json['road_name'] as String? ?? '',
        distanceM: (json['distance_m'] as num?)?.toDouble() ?? 0,
        durationS: (json['duration_s'] as num?)?.toDouble() ?? 0,
        maneuverType: json['maneuver_type'] as String? ?? 'continue',
        modifier: json['modifier'] as String?,
        lat: (json['lat'] as num).toDouble(),
        lon: (json['lon'] as num).toDouble(),
      );
}

class RouteHazard {
  final PotholeItem pothole;
  final double distanceFromStartM;
  final double distanceFromRouteM;

  const RouteHazard({
    required this.pothole,
    required this.distanceFromStartM,
    required this.distanceFromRouteM,
  });

  factory RouteHazard.fromJson(Map<String, dynamic> json) => RouteHazard(
        pothole: PotholeItem.fromJson(json),
        distanceFromStartM: (json['distance_from_start_m'] as num?)?.toDouble() ?? 0,
        distanceFromRouteM: (json['distance_from_route_m'] as num?)?.toDouble() ?? 0,
      );
}

class NavRoute {
  final String source; // osrm_live | offline_fallback | local_preview
  final String profile;
  final double distanceM;
  final double durationS;
  final List<LatLng> polyline;
  final List<RouteStep> steps;
  final List<RouteHazard> hazards;
  final String roadCondition; // clear | moderate | caution
  final String destinationLabel;

  const NavRoute({
    required this.source,
    required this.profile,
    required this.distanceM,
    required this.durationS,
    required this.polyline,
    required this.steps,
    required this.hazards,
    required this.roadCondition,
    required this.destinationLabel,
  });

  factory NavRoute.fromJson(Map<String, dynamic> json, String destinationLabel) {
    final rawLine = json['polyline'] as List<dynamic>? ?? [];
    final rawSteps = json['steps'] as List<dynamic>? ?? [];
    final rawHazards = json['hazards'] as List<dynamic>? ?? [];
    return NavRoute(
      source: json['source'] as String? ?? 'osrm_live',
      profile: json['profile'] as String? ?? 'driving',
      distanceM: (json['distance_m'] as num?)?.toDouble() ?? 0,
      durationS: (json['duration_s'] as num?)?.toDouble() ?? 0,
      polyline: rawLine
          .map((p) => LatLng((p[0] as num).toDouble(), (p[1] as num).toDouble()))
          .toList(),
      steps: rawSteps.map((s) => RouteStep.fromJson(s as Map<String, dynamic>)).toList(),
      hazards: rawHazards
          .map((h) => RouteHazard.fromJson(h as Map<String, dynamic>))
          .toList(),
      roadCondition: json['road_condition'] as String? ?? 'clear',
      destinationLabel: destinationLabel,
    );
  }
}

/// Curated Mumbai prototype destinations (clearly labelled presets for quick testing).
const List<PlaceSuggestion> kSampleDestinations = [
  PlaceSuggestion(
    displayName: 'LBS Marg Municipal Arterial (Sample)',
    roadName: 'Lal Bahadur Shastri Marg',
    lat: 19.078119,
    lon: 72.878972,
    isPreset: true,
  ),
  PlaceSuggestion(
    displayName: 'NH-48 Eastern Express Hwy (Sample)',
    roadName: 'NH-48 Eastern Express Hwy',
    lat: 19.075129,
    lon: 72.876822,
    isPreset: true,
  ),
  PlaceSuggestion(
    displayName: 'Sector 4 Suburban Colony (Sample)',
    roadName: 'Sector 4 Suburban Colony',
    lat: 19.080977,
    lon: 72.877536,
    isPreset: true,
  ),
  PlaceSuggestion(
    displayName: 'Gram Panchayat Approach Rd (Sample)',
    roadName: 'Gram Panchayat Approach Rd',
    lat: 19.072399,
    lon: 72.880766,
    isPreset: true,
  ),
];
