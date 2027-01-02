export type PotholeStatus =
  | 'pending'
  | 'confirmed'
  | 'reported'
  | 'in_repair'
  | 'awaiting_verification'
  | 'repaired'
  | 'reopened';

export type RoadClass =
  | 'national_highway'
  | 'state_highway'
  | 'city_road'
  | 'urban_road'
  | 'suburban_road'
  | 'village_road'
  | 'unknown';

export type Severity = 'low' | 'medium' | 'high' | 'critical';
export type UserRole = 'rider' | 'driver' | 'officer' | 'admin';

export interface RoadClassMeta {
  key: RoadClass;
  label: string;
  short_label: string;
  color: string;
  bg_light: string;
  bg_dark: string;
  department_id: string | null;
  department_code: string;
  department_name: string;
  owner_type: string;
  sla_target: string;
}

export interface RoadClassifyResult {
  road_class: RoadClass;
  road_name: string | null;
  road_color: string;
  road_label: string;
  department_id: string | null;
  department_name: string;
  needs_manual_owner_review: boolean;
  classification_source: string;
  classification_confidence: number;
  live_lookup?: boolean;
  display_name?: string | null;
  osm_type?: string | null;
  fallback_reason?: string;
}

export interface UserInfo {
  id: string;
  email: string;
  full_name: string;
  role: UserRole;
  is_sample: boolean;
}

export interface Pothole {
  id: string;
  lat: number;
  lon: number;
  plus_code?: string;
  status: PotholeStatus;
  severity: Severity;
  road_class: RoadClass;
  road_name: string | null;
  road_color: string;
  classification_source: string;
  classification_confidence: number;
  road_owner_id: string | null;
  road_owner_name: string | null;
  needs_manual_owner_review: boolean;
  distinct_device_count: number;
  report_count: number;
  latest_confidence: number;
  depth_estimate_cm: number | null;
  avg_heading_deg?: number | null;
  image_url?: string | null;
  simulated_complaint_ref: string | null;
  contractor_name: string | null;
  warranty_end_date: string | null;
  is_sample: boolean;
  created_at?: string;
  updated_at: string;
}

export interface ReportRow {
  report_id: string;
  pothole_id: string;
  device_id: string;
  device_label?: string | null;
  captured_at: string;
  lat?: number;
  lon?: number;
  gps_accuracy_m: number;
  speed_kmph: number | null;
  confidence: number;
  depth_estimate_cm: number | null;
  source: 'camera' | 'jolt' | 'manual' | 'both';
  blur_status: string;
  road_class?: RoadClass;
  road_name_hint?: string | null;
  classification_source?: string;
  is_false_report: number | boolean;
  is_sample: number | boolean;
}

export interface StatusHistoryRow {
  id: number;
  from_status: string | null;
  to_status: string;
  changed_by_user_id: string | null;
  changed_by_device_id: string | null;
  reason: string | null;
  created_at: string;
}

export interface RepairEvidenceRow {
  id: string;
  pothole_id: string;
  storage_key: string;
  notes: string | null;
  decision: 'pending' | 'approved' | 'rejected';
  decision_reason: string | null;
  image_url?: string | null;
  created_at: string;
}

export interface PotholeDetail extends Pothole {
  reports: ReportRow[];
  status_history: StatusHistoryRow[];
  repair_evidence: RepairEvidenceRow[];
}

export interface DeviceRow {
  id: string;
  label: string;
  kind: 'phone_prototype' | 'external_pi' | 'simulator';
  firmware_version: string | null;
  model_version: string | null;
  battery_pct: number | null;
  last_temp_c: number | null;
  storage_free_pct: number | null;
  is_active: number | boolean;
  last_seen_at: string | null;
  is_sample: number | boolean;
}

export interface RoadOwner {
  id: string;
  code: string;
  name: string;
  owner_type: string;
  is_simulated: number | boolean;
}

export interface DepartmentMatrixRow {
  department_id: string;
  department_name: string;
  road_class: RoadClass;
  status: PotholeStatus;
  cnt: number;
}

export interface OverviewStats {
  total_potholes: number;
  by_status: Record<string, number>;
  by_road_class?: Record<string, number>;
  by_severity?: Record<string, number>;
  department_matrix?: DepartmentMatrixRow[];
  manual_review_count: number;
  active_devices: number;
  total_reports: number;
  has_sample_data: boolean;
  simulated_authority: boolean;
  storage_mode: string;
}

export interface PlaceSuggestion {
  display_name: string;
  lat: number;
  lon: number;
  type?: string;
  road_name?: string | null;
}

export interface RouteAlternative {
  route_index: number;
  label: string;
  source: string;
  profile: string;
  distance_m: number;
  duration_s: number;
  polyline: [number, number][]; // [lat, lon]
  hazard_count: number;
  hazard_score?: number;
  road_condition: 'clear' | 'moderate' | 'caution';
  steps: { instruction: string; road_name: string; distance_m: number; duration_s: number }[];
}

export interface NavRouteResponse extends RouteAlternative {
  destination_plus_code?: string;
  fallback_reason?: string;
  alternatives?: RouteAlternative[];
}

export const NEXT_STATUSES: Record<PotholeStatus, PotholeStatus[]> = {
  pending: ['confirmed', 'reported'],
  confirmed: ['reported'],
  reported: ['in_repair'],
  in_repair: ['awaiting_verification'],
  awaiting_verification: ['repaired', 'in_repair'],
  repaired: ['reopened'],
  reopened: ['reported', 'in_repair'],
};

export const STATUS_LABELS: Record<PotholeStatus, string> = {
  pending: 'Pending',
  confirmed: 'Confirmed',
  reported: 'Reported',
  in_repair: 'In Repair',
  awaiting_verification: 'Awaiting Verification',
  repaired: 'Repaired',
  reopened: 'Reopened',
};

export const DEFAULT_ROAD_CLASSES: RoadClassMeta[] = [
  {
    key: 'national_highway',
    label: 'National Highway',
    short_label: 'NH',
    color: '#2563EB',
    bg_light: '#DBEAFE',
    bg_dark: '#172554',
    department_id: 'ro-nhai',
    department_code: 'NHAI_SIM',
    department_name: 'NHAI Highway (Simulated)',
    owner_type: 'nhai_sim',
    sla_target: '24–48 h (unverified note)',
  },
  {
    key: 'state_highway',
    label: 'State Highway',
    short_label: 'SH',
    color: '#15803D',
    bg_light: '#DCFCE7',
    bg_dark: '#052E16',
    department_id: 'ro-pwd',
    department_code: 'PWD_SIM',
    department_name: 'State PWD (Simulated)',
    owner_type: 'state_pwd_sim',
    sla_target: '24–48 h (unverified note)',
  },
  {
    key: 'city_road',
    label: 'City Road',
    short_label: 'CITY',
    color: '#0F766E',
    bg_light: '#CCFBF1',
    bg_dark: '#134E4A',
    department_id: 'ro-bmc',
    department_code: 'BMC_SIM',
    department_name: 'BMC Municipal (Simulated)',
    owner_type: 'municipal_sim',
    sla_target: '48–72 h (target)',
  },
  {
    key: 'urban_road',
    label: 'Urban Road',
    short_label: 'URB',
    color: '#7C3AED',
    bg_light: '#EDE9FE',
    bg_dark: '#2E1065',
    department_id: 'ro-urban',
    department_code: 'URBAN_SIM',
    department_name: 'Urban Local Body (Simulated)',
    owner_type: 'municipal_sim',
    sla_target: '3–5 days (target)',
  },
  {
    key: 'suburban_road',
    label: 'Suburban Road',
    short_label: 'SUB',
    color: '#EA580C',
    bg_light: '#FFEDD5',
    bg_dark: '#431407',
    department_id: 'ro-suburban',
    department_code: 'SUB_SIM',
    department_name: 'Suburban Ward / MMRDA (Simulated)',
    owner_type: 'local_body_sim',
    sla_target: '5–7 days (target)',
  },
  {
    key: 'village_road',
    label: 'Village Road',
    short_label: 'VIL',
    color: '#65A30D',
    bg_light: '#ECFCCB',
    bg_dark: '#1A2E05',
    department_id: 'ro-village',
    department_code: 'ZP_SIM',
    department_name: 'Gram Panchayat / ZP (Simulated)',
    owner_type: 'local_body_sim',
    sla_target: '7–15 days (target)',
  },
  {
    key: 'unknown',
    label: 'Unclassified',
    short_label: '?',
    color: '#64748B',
    bg_light: '#F1F5F9',
    bg_dark: '#1E293B',
    department_id: null,
    department_code: 'MANUAL',
    department_name: 'Manual Review Queue',
    owner_type: 'manual_review',
    sla_target: 'Pending routing',
  },
];

export function roadClassMeta(list: RoadClassMeta[], key?: string | null): RoadClassMeta {
  return (
    list.find((r) => r.key === key) ??
    DEFAULT_ROAD_CLASSES.find((r) => r.key === key) ??
    DEFAULT_ROAD_CLASSES[DEFAULT_ROAD_CLASSES.length - 1]
  );
}
