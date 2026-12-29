enum ReportSource { camera, jolt, manual, both }

enum SyncState { queued, syncing, synced, failed }

/// Matches POST /api/v1/reports payload exactly (including road_name_hint & blur metadata).
class QueuedReport {
  final String reportId;
  final String deviceId;
  final DateTime capturedAt;
  final double lat;
  final double lon;
  final double gpsAccuracyM;
  final double? headingDeg;
  final double? speedKmph;
  final double confidence;
  final double? depthEstimateCm;
  final ReportSource source;
  final String? roadNameHint;
  final String blurStatus;
  final String? localImagePath;
  final SyncState syncState;
  final String? lastError;
  final String? serverPotholeId;
  final String? serverStatus;
  final String? serverRoadClass;
  final bool isSample;

  const QueuedReport({
    required this.reportId,
    required this.deviceId,
    required this.capturedAt,
    required this.lat,
    required this.lon,
    required this.gpsAccuracyM,
    this.headingDeg,
    this.speedKmph,
    required this.confidence,
    this.depthEstimateCm,
    required this.source,
    this.roadNameHint,
    this.blurStatus = 'no_image',
    this.localImagePath,
    this.syncState = SyncState.queued,
    this.lastError,
    this.serverPotholeId,
    this.serverStatus,
    this.serverRoadClass,
    this.isSample = false,
  });

  QueuedReport copyWith({
    SyncState? syncState,
    String? lastError,
    String? serverPotholeId,
    String? serverStatus,
    String? serverRoadClass,
  }) =>
      QueuedReport(
        reportId: reportId,
        deviceId: deviceId,
        capturedAt: capturedAt,
        lat: lat,
        lon: lon,
        gpsAccuracyM: gpsAccuracyM,
        headingDeg: headingDeg,
        speedKmph: speedKmph,
        confidence: confidence,
        depthEstimateCm: depthEstimateCm,
        source: source,
        roadNameHint: roadNameHint,
        blurStatus: blurStatus,
        localImagePath: localImagePath,
        syncState: syncState ?? this.syncState,
        lastError: lastError,
        serverPotholeId: serverPotholeId ?? this.serverPotholeId,
        serverStatus: serverStatus ?? this.serverStatus,
        serverRoadClass: serverRoadClass ?? this.serverRoadClass,
        isSample: isSample,
      );

  Map<String, dynamic> toApiJson() => {
        'report_id': reportId,
        'device_id': deviceId,
        'captured_at': capturedAt.toUtc().toIso8601String(),
        'lat': lat,
        'lon': lon,
        'gps_accuracy_m': gpsAccuracyM,
        'heading_deg': headingDeg,
        'speed_kmph': speedKmph,
        'confidence': confidence,
        'depth_estimate_cm': depthEstimateCm,
        'source': source.name,
        'blur_status': blurStatus,
        if (roadNameHint != null && roadNameHint!.trim().isNotEmpty)
          'road_name_hint': roadNameHint!.trim(),
        'is_sample': isSample,
      };

  Map<String, Object?> toDbRow() => {
        'report_id': reportId,
        'device_id': deviceId,
        'captured_at': capturedAt.toUtc().toIso8601String(),
        'lat': lat,
        'lon': lon,
        'gps_accuracy_m': gpsAccuracyM,
        'heading_deg': headingDeg,
        'speed_kmph': speedKmph,
        'confidence': confidence,
        'depth_estimate_cm': depthEstimateCm,
        'source': source.name,
        'road_name_hint': roadNameHint,
        'blur_status': blurStatus,
        'local_image_path': localImagePath,
        'sync_state': syncState.name,
        'last_error': lastError,
        'server_pothole_id': serverPotholeId,
        'server_status': serverStatus,
        'server_road_class': serverRoadClass,
        'is_sample': isSample ? 1 : 0,
      };

  factory QueuedReport.fromDbRow(Map<String, Object?> row) => QueuedReport(
        reportId: row['report_id'] as String,
        deviceId: row['device_id'] as String,
        capturedAt: DateTime.parse(row['captured_at'] as String),
        lat: (row['lat'] as num).toDouble(),
        lon: (row['lon'] as num).toDouble(),
        gpsAccuracyM: (row['gps_accuracy_m'] as num).toDouble(),
        headingDeg: (row['heading_deg'] as num?)?.toDouble(),
        speedKmph: (row['speed_kmph'] as num?)?.toDouble(),
        confidence: (row['confidence'] as num).toDouble(),
        depthEstimateCm: (row['depth_estimate_cm'] as num?)?.toDouble(),
        source: ReportSource.values.firstWhere(
          (s) => s.name == row['source'],
          orElse: () => ReportSource.manual,
        ),
        roadNameHint: row['road_name_hint'] as String?,
        blurStatus: row['blur_status'] as String? ?? 'no_image',
        localImagePath: row['local_image_path'] as String?,
        syncState: SyncState.values.firstWhere(
          (s) => s.name == row['sync_state'],
          orElse: () => SyncState.queued,
        ),
        lastError: row['last_error'] as String?,
        serverPotholeId: row['server_pothole_id'] as String?,
        serverStatus: row['server_status'] as String?,
        serverRoadClass: row['server_road_class'] as String?,
        isSample: (row['is_sample'] as int? ?? 0) == 1,
      );
}
