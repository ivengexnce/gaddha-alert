import { useEffect, useState } from 'react';
import {
  AlertTriangle,
  Check,
  CheckCircle2,
  Clock,
  Copy,
  ExternalLink,
  MapPin,
  ShieldAlert,
  Sparkles,
  X,
} from 'lucide-react';
import { api } from '../api';
import {
  NEXT_STATUSES,
  roadClassMeta,
  STATUS_LABELS,
  type PotholeDetail,
  type PotholeStatus,
  type RoadClass,
  type RoadClassMeta,
  type RoadOwner,
  type UserRole,
} from '../types';

interface Props {
  detail: PotholeDetail | null;
  loading: boolean;
  error: string | null;
  role: UserRole;
  token: string;
  roadOwners: RoadOwner[];
  roadClasses: RoadClassMeta[];
  onClose: () => void;
  onFocusOnMap: (p: PotholeDetail) => void;
  onTransition: (
    status: PotholeStatus,
    reason: string,
    ownerId: string,
    contractor: string,
    warrantyEnd: string,
  ) => Promise<void>;
  onOverrideRoadClass: (roadClass: RoadClass, roadName: string, reason: string) => Promise<void>;
  onAutoRoute: () => Promise<void>;
  onUploadEvidence: (file: File, notes: string) => Promise<void>;
  onToast: (msg: string, tone?: 'info' | 'success' | 'warning' | 'danger') => void;
}

export function PotholeDrawer({
  detail,
  loading,
  error,
  role,
  token,
  roadOwners: _roadOwners,
  roadClasses,
  onClose,
  onFocusOnMap,
  onTransition,
  onOverrideRoadClass,
  onAutoRoute,
  onUploadEvidence,
  onToast,
}: Props) {
  const [reason, setReason] = useState('');
  const [contractor, setContractor] = useState('');
  const [warrantyEnd, setWarrantyEnd] = useState('');
  const [evidenceFile, setEvidenceFile] = useState<File | null>(null);
  const [evidenceNotes, setEvidenceNotes] = useState('');
  const [evidenceBlobs, setEvidenceBlobs] = useState<Record<string, string>>({});
  const [editRoadClass, setEditRoadClass] = useState<RoadClass>('unknown');
  const [editRoadName, setEditRoadName] = useState('');
  const [busy, setBusy] = useState(false);
  const [copied, setCopied] = useState<string | null>(null);
  const [osmChecking, setOsmChecking] = useState(false);
  const [imageBlobUrl, setImageBlobUrl] = useState<string | null>(null);

  useEffect(() => {
    let active = true;
    const createdUrls: string[] = [];
    setEvidenceBlobs({});
    const list = detail?.repair_evidence?.filter((e) => Boolean(e.image_url)) ?? [];
    if (list.length === 0) return;
    const base = (import.meta.env.VITE_API_BASE_URL ?? '').replace(/\/$/, '');
    Promise.all(
      list.map(async (ev) => {
        try {
          const res = await fetch(`${base}${ev.image_url}`, {
            headers: { Authorization: `Bearer ${token}` },
          });
          if (!res.ok) return null;
          const blob = await res.blob();
          const u = URL.createObjectURL(blob);
          createdUrls.push(u);
          return [ev.id, u] as const;
        } catch {
          return null;
        }
      }),
    ).then((pairs) => {
      if (!active) return;
      const next: Record<string, string> = {};
      for (const p of pairs) {
        if (p) next[p[0]] = p[1];
      }
      setEvidenceBlobs(next);
    });
    return () => {
      active = false;
      createdUrls.forEach((u) => URL.revokeObjectURL(u));
    };
  }, [detail?.repair_evidence, token]);

  useEffect(() => {
    let active = true;
    let objUrl: string | null = null;
    setImageBlobUrl(null);
    if (!detail?.image_url) return;
    const base = (import.meta.env.VITE_API_BASE_URL ?? '').replace(/\/$/, '');
    fetch(`${base}${detail.image_url}`, { headers: { Authorization: `Bearer ${token}` } })
      .then((res) => (res.ok ? res.blob() : null))
      .then((blob) => {
        if (active && blob) {
          objUrl = URL.createObjectURL(blob);
          setImageBlobUrl(objUrl);
        }
      })
      .catch(() => {});
    return () => {
      active = false;
      if (objUrl) URL.revokeObjectURL(objUrl);
    };
  }, [detail?.image_url, token]);

  useEffect(() => {
    if (detail) {
      setEditRoadClass(detail.road_class ?? 'unknown');
      setEditRoadName(detail.road_name ?? '');
      setContractor(detail.contractor_name ?? '');
      setWarrantyEnd(detail.warranty_end_date ?? '');
      setReason('');
    }
  }, [detail?.id]);

  const canManage = role === 'officer' || role === 'admin';
  const nextOptions = detail ? NEXT_STATUSES[detail.status] : [];
  const rcMeta = detail ? roadClassMeta(roadClasses, detail.road_class) : null;

  const copyText = async (val: string, label: string) => {
    try {
      await navigator.clipboard.writeText(val);
      setCopied(label);
      onToast(`Copied ${label}: ${val}`, 'success');
      setTimeout(() => setCopied(null), 1500);
    } catch {
      onToast('Clipboard blocked.', 'warning');
    }
  };

  const runLiveLookup = async () => {
    if (!detail) return;
    setOsmChecking(true);
    try {
      const res = await api.classifyLocation(token, detail.lat, detail.lon, undefined, true);
      setEditRoadClass(res.road_class);
      if (res.road_name) setEditRoadName(res.road_name);
      onToast(
        res.live_lookup
          ? `OSM suggested: ${res.road_label}${res.road_name ? ` (${res.road_name})` : ''}`
          : res.fallback_reason ?? 'Used offline classifier rule.',
        res.live_lookup ? 'info' : 'warning',
      );
    } catch (e) {
      onToast(e instanceof Error ? e.message : 'Lookup failed.', 'danger');
    } finally {
      setOsmChecking(false);
    }
  };

  return (
    <div className="drawer-backdrop" onClick={onClose}>
      <aside className="drawer" onClick={(e) => e.stopPropagation()} aria-label="Pothole Details">
        <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center' }}>
          <h3 style={{ margin: 0 }}>Pothole Review</h3>
          <button className="btn btn-sm" onClick={onClose} aria-label="Close"><X size={16} /></button>
        </div>

        {loading && (
          <div className="skeleton-stack">
            <div className="skeleton" style={{ height: 28, width: '60%' }} />
            <div className="skeleton" style={{ height: 110 }} />
            <div className="skeleton" style={{ height: 140 }} />
          </div>
        )}
        {error && (
          <div className="banner banner-danger">
            <AlertTriangle size={16} /> {error}
          </div>
        )}

        {detail && rcMeta && !loading && (
          <>
            <div style={{ display: 'flex', gap: 7, flexWrap: 'wrap' }}>
              <span className="badge badge-primary">{STATUS_LABELS[detail.status]}</span>
              <span
                className="badge"
                style={{
                  color: '#fff',
                  background: rcMeta.color,
                  borderColor: rcMeta.color,
                }}
              >
                {rcMeta.short_label} · {rcMeta.label}
              </span>
              <span className={`badge ${detail.severity === 'critical' ? 'badge-danger' : 'badge-warning'}`}>
                {detail.severity}
              </span>
              {detail.is_sample && <span className="badge badge-warning">SAMPLE DATA</span>}
            </div>

            {imageBlobUrl ? (
              <div className="card" style={{ padding: 6 }}>
                <img
                  src={imageBlobUrl}
                  alt="Blurred pothole evidence"
                  style={{ width: '100%', maxHeight: 190, objectFit: 'cover', borderRadius: 10, display: 'block' }}
                />
                <div style={{ fontSize: 10.5, color: 'var(--muted)', padding: '5px 4px 1px' }}>
                  Blurred privacy-gated evidence image
                </div>
              </div>
            ) : (
              <div className="card" style={{ fontSize: 12, color: 'var(--muted)', textAlign: 'center', padding: 12 }}>
                No blurred pothole image uploaded for this report yet.
              </div>
            )}

            <div className="card gps-card">
              <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', gap: 6, flexWrap: 'wrap' }}>
                <strong style={{ fontSize: 12.5, display: 'flex', alignItems: 'center', gap: 6 }}>
                  <MapPin size={14} color={rcMeta.color} /> Exact GPS Location
                </strong>
                <span className="badge badge-neutral" style={{ fontSize: 10 }}>
                  <Clock size={10} /> {rcMeta.sla_target}
                </span>
              </div>
              <div className="mono" style={{ fontSize: 14, fontWeight: 700 }}>
                {detail.lat.toFixed(6)}, {detail.lon.toFixed(6)}
              </div>
              <div style={{ display: 'flex', gap: 6, flexWrap: 'wrap' }}>
                <button
                  className="btn btn-sm"
                  onClick={() => copyText(`${detail.lat.toFixed(6)}, ${detail.lon.toFixed(6)}`, 'GPS')}
                >
                  {copied === 'GPS' ? <Check size={12} /> : <Copy size={12} />} Copy GPS
                </button>
                <a
                  className="btn btn-sm"
                  href={`https://www.google.com/maps?q=${detail.lat},${detail.lon}`}
                  target="_blank"
                  rel="noreferrer"
                >
                  <ExternalLink size={12} /> Google Maps
                </a>
                <button className="btn btn-sm btn-primary" onClick={() => onFocusOnMap(detail)}>
                  Focus in 3D
                </button>
              </div>
            </div>

            <div className="card" style={{ display: 'grid', gap: 6, fontSize: 13 }}>
              <div><strong>ID:</strong> <code>{detail.id.slice(0, 12)}</code></div>
              <div><strong>Road Name:</strong> {detail.road_name ?? 'Unknown'}</div>
              <div>
                <strong>Classification:</strong> {rcMeta.label} · <code>{detail.classification_source}</code> (
                {(detail.classification_confidence * 100).toFixed(0)}%)
              </div>
              <div>
                <strong>Department:</strong>{' '}
                {detail.needs_manual_owner_review ? 'Manual Review Needed' : detail.road_owner_name ?? rcMeta.department_name}
              </div>
              <div><strong>Reports:</strong> {detail.report_count} ({detail.distinct_device_count} distinct devices)</div>
              <div><strong>Detection Confidence:</strong> {(detail.latest_confidence * 100).toFixed(0)}%</div>
              <div><strong>Est. depth:</strong> {detail.depth_estimate_cm != null ? `${detail.depth_estimate_cm.toFixed(1)} cm` : 'Not measured'}</div>
              <div style={{ display: 'flex', alignItems: 'center', gap: 6 }}>
                <strong>Complaint Ref:</strong>
                <span>{detail.simulated_complaint_ref ?? 'Not filed yet (Simulated)'}</span>
                {detail.simulated_complaint_ref && (
                  <button
                    className="icon-btn"
                    title="Copy reference"
                    onClick={() => copyText(detail.simulated_complaint_ref!, 'Ref')}
                  >
                    {copied === 'Ref' ? <Check size={12} /> : <Copy size={12} />}
                  </button>
                )}
              </div>
              {detail.warranty_end_date && (
                <div><strong>Warranty Until:</strong> {detail.warranty_end_date}</div>
              )}
            </div>

            {canManage ? (
              <>
                <div className="card" style={{ display: 'grid', gap: 8, borderLeft: `4px solid ${rcMeta.color}` }}>
                  <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', gap: 8, flexWrap: 'wrap' }}>
                    <strong style={{ fontSize: 13 }}>Automated System Routing</strong>
                    <span className={`badge ${detail.needs_manual_owner_review ? 'badge-warning' : 'badge-success'}`}>
                      {detail.needs_manual_owner_review ? 'UNCLASSIFIED' : 'AUTO-ROUTED'}
                    </span>
                  </div>
                  <div style={{ fontSize: 12.5, lineHeight: 1.5 }}>
                    <div>
                      <strong>Road Type:</strong>{' '}
                      <span className="road-chip" style={{ background: rcMeta.color, fontSize: 10 }}>
                        {rcMeta.short_label}
                      </span>{' '}
                      {rcMeta.label}
                    </div>
                    <div>
                      <strong>Assigned Dept:</strong>{' '}
                      {detail.needs_manual_owner_review
                        ? 'Manual Review Queue'
                        : detail.road_owner_name ?? rcMeta.department_name}
                    </div>
                    <div style={{ color: 'var(--muted)', fontSize: 11.5 }}>
                      Engine: <code>{detail.classification_source}</code> · Confidence:{' '}
                      {(detail.classification_confidence * 100).toFixed(0)}%
                    </div>
                  </div>
                  <div style={{ display: 'flex', gap: 8, flexWrap: 'wrap' }}>
                    <button
                      className="btn btn-sm btn-primary"
                      disabled={busy || osmChecking}
                      onClick={async () => {
                        setBusy(true);
                        await onAutoRoute();
                        setBusy(false);
                      }}
                    >
                      <Sparkles size={12} /> Re-run Auto-Route
                    </button>
                    <button className="btn btn-sm" onClick={runLiveLookup} disabled={osmChecking}>
                      {osmChecking ? 'Checking OSM…' : 'Preview OSM Tag'}
                    </button>
                  </div>

                  {role === 'admin' && (
                    <details style={{ marginTop: 4, borderTop: '1px solid var(--border)', paddingTop: 8 }}>
                      <summary style={{ fontSize: 11.5, color: 'var(--muted)', cursor: 'pointer', fontWeight: 600 }}>
                        Admin exception override (only if auto-routing is wrong)
                      </summary>
                      <div style={{ display: 'grid', gap: 7, marginTop: 8 }}>
                        <select
                          className="select"
                          value={editRoadClass}
                          onChange={(e) => setEditRoadClass(e.target.value as RoadClass)}
                        >
                          {roadClasses.map((rc) => (
                            <option key={rc.key} value={rc.key}>
                              {rc.short_label} — {rc.label} ({rc.department_name})
                            </option>
                          ))}
                        </select>
                        <input
                          className="input"
                          placeholder="Road name (optional)"
                          value={editRoadName}
                          onChange={(e) => setEditRoadName(e.target.value)}
                        />
                        <button
                          className="btn btn-sm"
                          disabled={busy}
                          onClick={async () => {
                            setBusy(true);
                            await onOverrideRoadClass(editRoadClass, editRoadName, 'Admin exception override');
                            setBusy(false);
                          }}
                        >
                          Apply Manual Override
                        </button>
                      </div>
                    </details>
                  )}
                </div>

                <div className="card" style={{ display: 'flex', flexDirection: 'column', gap: 9 }}>
                  <strong style={{ fontSize: 13 }}>Simulated Authority Actions</strong>
                  <div style={{ fontSize: 11.5, color: 'var(--muted)' }}>
                    Department is assigned automatically by system routing.
                  </div>
                  <input
                    className="input"
                    placeholder="Contractor name (optional)"
                    value={contractor}
                    onChange={(e) => setContractor(e.target.value)}
                  />
                  <input
                    className="input"
                    type="date"
                    aria-label="Warranty end date"
                    value={warrantyEnd}
                    onChange={(e) => setWarrantyEnd(e.target.value)}
                  />
                  <input
                    className="input"
                    placeholder="Reason / dispatch note"
                    value={reason}
                    onChange={(e) => setReason(e.target.value)}
                  />

                  {detail.status === 'in_repair' && (
                    <div style={{ display: 'grid', gap: 6, paddingTop: 6, borderTop: '1px solid var(--border)' }}>
                      <span style={{ fontSize: 12, color: 'var(--muted)' }}>
                        Upload a real repair photo (JPEG, PNG, or WebP, max 5 MB) before moving to verification:
                      </span>
                      <input
                        className="input"
                        type="file"
                        accept="image/jpeg,image/png,image/webp"
                        capture="environment"
                        onChange={(e) => setEvidenceFile(e.target.files?.[0] ?? null)}
                      />
                      <input
                        className="input"
                        placeholder="Verification notes"
                        value={evidenceNotes}
                        onChange={(e) => setEvidenceNotes(e.target.value)}
                      />
                      <button
                        className="btn"
                        disabled={busy || !evidenceFile}
                        onClick={async () => {
                          if (!evidenceFile) return;
                          setBusy(true);
                          await onUploadEvidence(evidenceFile, evidenceNotes);
                          setEvidenceFile(null);
                          setEvidenceNotes('');
                          setBusy(false);
                        }}
                      >
                        Upload Repair Photo
                      </button>
                      <span style={{ fontSize: 10.5, color: 'var(--muted)' }}>
                        Saved to backend disk &amp; database (officer/admin auth-only preview until face/plate blur models are added).
                      </span>
                    </div>
                  )}

                  {detail.repair_evidence.length > 0 && (
                    <div style={{ display: 'grid', gap: 6, paddingTop: 6, borderTop: '1px solid var(--border)' }}>
                      <strong style={{ fontSize: 12 }}>
                        Saved Repair Photos ({detail.repair_evidence.length})
                      </strong>
                      {detail.repair_evidence.map((ev) => (
                        <div key={ev.id} className="card" style={{ padding: 8, background: 'var(--surface-alt)' }}>
                          {evidenceBlobs[ev.id] ? (
                            <img
                              src={evidenceBlobs[ev.id]}
                              alt="Uploaded repair evidence"
                              style={{ width: '100%', maxHeight: 150, objectFit: 'cover', borderRadius: 8, display: 'block' }}
                            />
                          ) : (
                            <div style={{ fontSize: 11.5, color: 'var(--muted)' }}>
                              {ev.image_url ? 'Loading photo…' : `Legacy ref: ${ev.storage_key} (no file stored)`}
                            </div>
                          )}
                          <div style={{ fontSize: 11, color: 'var(--muted)', marginTop: 4 }}>
                            {ev.notes ? `${ev.notes} · ` : ''}
                            {new Date(ev.created_at).toLocaleString()}
                          </div>
                        </div>
                      ))}
                    </div>
                  )}

                  <div style={{ display: 'flex', gap: 8, flexWrap: 'wrap' }}>
                    {nextOptions.map((st) => (
                      <button
                        key={st}
                        className="btn btn-primary"
                        disabled={busy}
                        onClick={async () => {
                          setBusy(true);
                          await onTransition(st, reason, '', contractor, warrantyEnd);
                          setBusy(false);
                        }}
                      >
                        <CheckCircle2 size={14} /> Move to {STATUS_LABELS[st]}
                      </button>
                    ))}
                  </div>
                </div>
              </>
            ) : (
              <div className="banner banner-warning">
                <ShieldAlert size={16} /> Authority role required to update pothole status.
              </div>
            )}

            <div>
              <strong style={{ fontSize: 13 }}>Status &amp; Routing History ({detail.status_history.length})</strong>
              <ul className="timeline">
                {detail.status_history.map((h) => (
                  <li key={h.id}>
                    <strong>{h.from_status ?? 'new'} → {h.to_status}</strong>
                    {h.reason ? ` — ${h.reason}` : ''}
                    <div style={{ color: 'var(--muted)', fontSize: 11 }}>
                      {new Date(h.created_at).toLocaleString()}
                    </div>
                  </li>
                ))}
              </ul>
            </div>

            <div>
              <strong style={{ fontSize: 13 }}>Merged Reports ({detail.reports.length})</strong>
              <ul className="timeline">
                {detail.reports.map((r) => (
                  <li key={r.report_id}>
                    <code>{r.report_id.slice(0, 8)}</code> · {r.source} ·{' '}
                    <span className={r.gps_accuracy_m <= 10 ? 'acc-good' : r.gps_accuracy_m <= 30 ? 'acc-mid' : 'acc-bad'}>
                      ±{r.gps_accuracy_m.toFixed(1)} m
                    </span>{' '}
                    · blur: {r.blur_status}
                    {r.is_false_report ? ' [FALSE]' : ''}
                  </li>
                ))}
              </ul>
            </div>
          </>
        )}
      </aside>
    </div>
  );
}
