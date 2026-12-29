import 'package:flutter/material.dart';

enum PotholeStatus {
  pending,
  confirmed,
  reported,
  inRepair,
  awaitingVerification,
  repaired,
  reopened;

  static PotholeStatus fromApi(String raw) => switch (raw) {
        'confirmed' => PotholeStatus.confirmed,
        'reported' => PotholeStatus.reported,
        'in_repair' => PotholeStatus.inRepair,
        'awaiting_verification' => PotholeStatus.awaitingVerification,
        'repaired' => PotholeStatus.repaired,
        'reopened' => PotholeStatus.reopened,
        _ => PotholeStatus.pending,
      };

  String get apiValue => switch (this) {
        PotholeStatus.pending => 'pending',
        PotholeStatus.confirmed => 'confirmed',
        PotholeStatus.reported => 'reported',
        PotholeStatus.inRepair => 'in_repair',
        PotholeStatus.awaitingVerification => 'awaiting_verification',
        PotholeStatus.repaired => 'repaired',
        PotholeStatus.reopened => 'reopened',
      };

  String get label => switch (this) {
        PotholeStatus.pending => 'Pending',
        PotholeStatus.confirmed => 'Confirmed',
        PotholeStatus.reported => 'Reported',
        PotholeStatus.inRepair => 'In Repair',
        PotholeStatus.awaitingVerification => 'Awaiting Verification',
        PotholeStatus.repaired => 'Repaired',
        PotholeStatus.reopened => 'Reopened',
      };
}

/// Canonical road-type colors matching web/backend/app/road_classifier.dart.
class RoadClassInfo {
  final String key;
  final String label;
  final String shortLabel;
  final Color color;
  final String department;

  const RoadClassInfo({
    required this.key,
    required this.label,
    required this.shortLabel,
    required this.color,
    required this.department,
  });

  static const List<RoadClassInfo> all = [
    RoadClassInfo(
      key: 'national_highway',
      label: 'National Highway',
      shortLabel: 'NH',
      color: Color(0xFF2563EB),
      department: 'NHAI Highway (Simulated)',
    ),
    RoadClassInfo(
      key: 'state_highway',
      label: 'State Highway',
      shortLabel: 'SH',
      color: Color(0xFF15803D),
      department: 'State PWD (Simulated)',
    ),
    RoadClassInfo(
      key: 'city_road',
      label: 'City Road',
      shortLabel: 'CITY',
      color: Color(0xFF0F766E),
      department: 'BMC Municipal (Simulated)',
    ),
    RoadClassInfo(
      key: 'urban_road',
      label: 'Urban Road',
      shortLabel: 'URB',
      color: Color(0xFF7C3AED),
      department: 'Urban Local Body (Simulated)',
    ),
    RoadClassInfo(
      key: 'suburban_road',
      label: 'Suburban Road',
      shortLabel: 'SUB',
      color: Color(0xFFEA580C),
      department: 'Suburban Ward / MMRDA (Simulated)',
    ),
    RoadClassInfo(
      key: 'village_road',
      label: 'Village Road',
      shortLabel: 'VIL',
      color: Color(0xFF65A30D),
      department: 'Gram Panchayat / ZP (Simulated)',
    ),
    RoadClassInfo(
      key: 'unknown',
      label: 'Unclassified',
      shortLabel: '?',
      color: Color(0xFF64748B),
      department: 'Manual Review Queue',
    ),
  ];

  static RoadClassInfo fromKey(String? key) => all.firstWhere(
        (r) => r.key == key,
        orElse: () => all.last,
      );
}

class PotholeItem {
  final String id;
  final double lat;
  final double lon;
  final PotholeStatus status;
  final String severity;
  final String roadClass;
  final String? roadName;
  final String? roadColorHex;
  final double? avgHeadingDeg;
  final String? imageUrl;
  final int distinctDeviceCount;
  final int reportCount;
  final double latestConfidence;
  final double? depthEstimateCm;
  final bool needsManualOwnerReview;
  final String? roadOwnerName;
  final bool isSample;
  final DateTime updatedAt;

  const PotholeItem({
    required this.id,
    required this.lat,
    required this.lon,
    required this.status,
    required this.severity,
    this.roadClass = 'unknown',
    this.roadName,
    this.roadColorHex,
    this.avgHeadingDeg,
    this.imageUrl,
    required this.distinctDeviceCount,
    required this.reportCount,
    required this.latestConfidence,
    this.depthEstimateCm,
    required this.needsManualOwnerReview,
    this.roadOwnerName,
    required this.isSample,
    required this.updatedAt,
  });

  RoadClassInfo get roadInfo => RoadClassInfo.fromKey(roadClass);

  Color get roadColor => roadInfo.color;

  factory PotholeItem.fromJson(Map<String, dynamic> json) => PotholeItem(
        id: json['id'] as String,
        lat: (json['lat'] as num).toDouble(),
        lon: (json['lon'] as num).toDouble(),
        status: PotholeStatus.fromApi(json['status'] as String? ?? 'pending'),
        severity: json['severity'] as String? ?? 'medium',
        roadClass: json['road_class'] as String? ?? 'unknown',
        roadName: json['road_name'] as String?,
        roadColorHex: json['road_color'] as String?,
        avgHeadingDeg: (json['avg_heading_deg'] as num?)?.toDouble(),
        imageUrl: json['image_url'] as String?,
        distinctDeviceCount: (json['distinct_device_count'] as num?)?.toInt() ?? 1,
        reportCount: (json['report_count'] as num?)?.toInt() ?? 1,
        latestConfidence: (json['latest_confidence'] as num?)?.toDouble() ?? 0.5,
        depthEstimateCm: (json['depth_estimate_cm'] as num?)?.toDouble(),
        needsManualOwnerReview: json['needs_manual_owner_review'] as bool? ?? true,
        roadOwnerName: json['road_owner_name'] as String?,
        isSample: json['is_sample'] as bool? ?? false,
        updatedAt: DateTime.tryParse(json['updated_at'] as String? ?? '') ??
            DateTime.now().toUtc(),
      );
}
