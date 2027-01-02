import type {
  DeviceRow,
  NavRouteResponse,
  OverviewStats,
  PlaceSuggestion,
  Pothole,
  PotholeDetail,
  PotholeStatus,
  ReportRow,
  RoadClass,
  RoadClassMeta,
  RoadClassifyResult,
  RoadOwner,
  UserInfo,
} from './types';

const BASE = (import.meta.env.VITE_API_BASE_URL ?? '').replace(/\/$/, '');

export class ApiError extends Error {
  constructor(public status: number, message: string) {
    super(message);
  }
}

async function request<T>(
  path: string,
  token: string | null,
  init?: RequestInit,
): Promise<T> {
  const res = await fetch(`${BASE}/api/v1${path}`, {
    ...init,
    headers: {
      'Content-Type': 'application/json',
      ...(token ? { Authorization: `Bearer ${token}` } : {}),
      ...(init?.headers ?? {}),
    },
  });

  if (!res.ok) {
    let msg = `Request failed (${res.status})`;
    try {
      const body = await res.json();
      msg = body?.error?.message ?? msg;
    } catch {
      // ignore non-JSON body
    }
    throw new ApiError(res.status, msg);
  }
  return res.json() as Promise<T>;
}

export const api = {
  health: () =>
    request<{
      status: string;
      storage_mode: string;
      simulated_authority: boolean;
      sample_seed_enabled: boolean;
    }>('/health', null),

  roadClasses: () => request<{ items: RoadClassMeta[] }>('/road-classes', null),

  classifyLocation: (
    token: string,
    lat: number,
    lon: number,
    roadName?: string,
    live = false,
  ) => {
    const q = new URLSearchParams({ lat: String(lat), lon: String(lon), live: String(live) });
    if (roadName?.trim()) q.set('road_name', roadName.trim());
    return request<RoadClassifyResult>(`/road-classify/lookup?${q.toString()}`, token);
  },

  snapToRoad: (token: string, lat: number, lon: number) =>
    request<{
      snapped: boolean;
      raw_lat: number;
      raw_lon: number;
      lat: number;
      lon: number;
      distance_m: number;
      road_name: string | null;
      source: string;
      fallback_reason?: string;
    }>(`/road-snap?lat=${lat}&lon=${lon}`, token),

  login: (email: string, password: string) =>
    request<{ access_token: string; user: UserInfo }>('/auth/login', null, {
      method: 'POST',
      body: JSON.stringify({ email, password }),
    }),

  overview: (token: string) => request<OverviewStats>('/analytics/overview', token),

  potholes: (
    token: string,
    params?: { bbox?: string; status?: string; roadClass?: string; departmentId?: string },
  ) => {
    const q = new URLSearchParams();
    if (params?.bbox) q.set('bbox', params.bbox);
    if (params?.status && params.status !== 'all') q.set('status', params.status);
    if (params?.roadClass && params.roadClass !== 'all') q.set('road_class', params.roadClass);
    if (params?.departmentId && params.departmentId !== 'all') {
      q.set('department_id', params.departmentId);
    }
    const suffix = q.toString() ? `?${q.toString()}` : '';
    return request<{ items: Pothole[] }>(`/potholes${suffix}`, token);
  },

  potholeDetail: (token: string, id: string) =>
    request<PotholeDetail>(`/potholes/${id}`, token),

  updateStatus: (
    token: string,
    id: string,
    payload: {
      status: PotholeStatus;
      reason?: string;
      road_owner_id?: string | null;
      contractor_name?: string;
      warranty_end_date?: string;
    },
  ) =>
    request<Pothole>(`/potholes/${id}/status`, token, {
      method: 'PATCH',
      body: JSON.stringify(payload),
    }),

  overrideRoadClass: (
    token: string,
    id: string,
    payload: { road_class: RoadClass; road_name?: string; reason?: string },
  ) =>
    request<Pothole>(`/potholes/${id}/road-class`, token, {
      method: 'PATCH',
      body: JSON.stringify(payload),
    }),

  autoRoutePothole: (token: string, id: string, useLive = true) =>
    request<Pothole>(`/potholes/${id}/auto-route?use_live=${useLive}`, token, {
      method: 'POST',
    }),

  batchAutoRoute: (token: string, useLive = true) =>
    request<{ checked: number; routed: number; still_unclassified: number }>(
      `/potholes/auto-route?use_live=${useLive}`,
      token,
      { method: 'POST' },
    ),

  addRepairEvidence: (token: string, id: string, storageKey: string, notes: string) =>
    request(`/potholes/${id}/repair-evidence`, token, {
      method: 'POST',
      body: JSON.stringify({ storage_key: storageKey, notes }),
    }),

  uploadRepairEvidencePhoto: async (
    token: string,
    id: string,
    file: File,
    notes: string,
  ): Promise<{ id: string; image_url: string; blur_status: string; size_bytes: number }> => {
    const form = new FormData();
    form.append('file', file);
    form.append('notes', notes);
    const res = await fetch(`${BASE}/api/v1/potholes/${id}/repair-evidence/upload`, {
      method: 'POST',
      headers: { Authorization: `Bearer ${token}` },
      body: form,
    });
    if (!res.ok) {
      let msg = `Upload failed (${res.status})`;
      try {
        const body = await res.json();
        msg = body?.error?.message ?? msg;
      } catch {
        // ignore non-JSON body
      }
      throw new ApiError(res.status, msg);
    }
    return res.json();
  },

  roadOwners: (token: string) => request<{ items: RoadOwner[] }>('/road-owners', token),

  devices: (token: string) => request<{ items: DeviceRow[] }>('/devices', token),

  createDevice: (
    token: string,
    payload: { label: string; kind: 'phone_prototype' | 'external_pi' | 'simulator' },
  ) =>
    request<{ id: string; device_token: string; warning: string }>('/devices', token, {
      method: 'POST',
      body: JSON.stringify(payload),
    }),

  revokeDevice: (token: string, id: string) =>
    request(`/devices/${id}/revoke`, token, { method: 'POST' }),

  reports: (token: string) => request<{ items: ReportRow[] }>('/reports', token),

  flagReport: (token: string, reportId: string, isFalse: boolean, reason: string) =>
    request(`/reports/${reportId}/flag`, token, {
      method: 'POST',
      body: JSON.stringify({ is_false_report: isFalse, reason }),
    }),

  geocode: (token: string, query: string, limit = 5) =>
    request<{ items: PlaceSuggestion[]; source: string; offline?: boolean }>(
      `/geocode?q=${encodeURIComponent(query)}&limit=${limit}`,
      token,
    ),

  route: (
    token: string,
    startLat: number,
    startLon: number,
    endLat: number,
    endLon: number,
    profile: 'driving' | 'cycling' = 'driving',
  ) =>
    request<NavRouteResponse>(
      `/route?start_lat=${startLat.toFixed(6)}&start_lon=${startLon.toFixed(6)}&end_lat=${endLat.toFixed(6)}&end_lon=${endLon.toFixed(6)}&profile=${profile}`,
      token,
    ),
};
