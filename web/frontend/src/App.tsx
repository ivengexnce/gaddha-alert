import { lazy, Suspense, useCallback, useEffect, useMemo, useRef, useState } from 'react';
import {
  AlertTriangle,
  Check,
  CheckCircle2,
  Copy,
  Cpu,
  Download,
  ExternalLink,
  Eye,
  EyeOff,
  FileWarning,
  Flag,
  LayoutDashboard,
  LogOut,
  Map as MapIcon,
  Menu,
  Moon,
  RefreshCw,
  Search,
  ShieldCheck,
  Sparkles,
  Sun,
  Wrench,
  X,
} from 'lucide-react';
import { api, ApiError } from './api';
import { PotholeDrawer } from './components/PotholeDrawer';
import { LOCALES, type Locale } from './locales';
import {
  DEFAULT_ROAD_CLASSES,
  roadClassMeta,
  STATUS_LABELS,
  type DeviceRow,
  type OverviewStats,
  type Pothole,
  type PotholeDetail,
  type PotholeStatus,
  type ReportRow,
  type RoadClassMeta,
  type RoadClassifyResult,
  type RoadOwner,
  type UserInfo,
} from './types';

const LiveMap3D = lazy(() =>
  import('./components/LiveMap3D').then((m) => ({ default: m.LiveMap3D })),
);

type Tab = 'overview' | 'map' | 'potholes' | 'repairs' | 'devices' | 'reports';
type ToastTone = 'info' | 'success' | 'warning' | 'danger';
interface ToastItem {
  id: number;
  msg: string;
  tone: ToastTone;
}

export function App() {
  const [theme, setTheme] = useState<'light' | 'dark'>('light');
  const [locale, setLocale] = useState<Locale>('en');
  const [tab, setTab] = useState<Tab>('overview');
  const [mobileMenuOpen, setMobileMenuOpen] = useState(false);
  const searchRef = useRef<HTMLInputElement | null>(null);

  const [token, setToken] = useState<string | null>(() => sessionStorage.getItem('ga_token'));
  const [user, setUser] = useState<UserInfo | null>(() => {
    const raw = sessionStorage.getItem('ga_user');
    return raw ? (JSON.parse(raw) as UserInfo) : null;
  });

  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [showPassword, setShowPassword] = useState(false);
  const [authError, setAuthError] = useState<string | null>(null);
  const [authBusy, setAuthBusy] = useState(false);

  const [offline, setOffline] = useState(false);
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const [overview, setOverview] = useState<OverviewStats | null>(null);
  const [potholes, setPotholes] = useState<Pothole[]>([]);
  const [devices, setDevices] = useState<DeviceRow[]>([]);
  const [reports, setReports] = useState<ReportRow[]>([]);
  const [roadOwners, setRoadOwners] = useState<RoadOwner[]>([]);
  const [roadClasses, setRoadClasses] = useState<RoadClassMeta[]>(DEFAULT_ROAD_CLASSES);

  const [searchQuery, setSearchQuery] = useState('');
  const [roadClassFilter, setRoadClassFilter] = useState<string>('all');
  const [statusFilter, setStatusFilter] = useState<string>('all');
  const [severityFilter, setSeverityFilter] = useState<string>('all');
  const [manualOnly, setManualOnly] = useState(false);

  const [selectedId, setSelectedId] = useState<string | null>(null);
  const [focusPothole, setFocusPothole] = useState<Pothole | null>(null);
  const [detail, setDetail] = useState<PotholeDetail | null>(null);
  const [detailLoading, setDetailLoading] = useState(false);
  const [detailError, setDetailError] = useState<string | null>(null);

  const [newDeviceLabel, setNewDeviceLabel] = useState('');
  const [newDeviceKind, setNewDeviceKind] = useState<'phone_prototype' | 'external_pi' | 'simulator'>('phone_prototype');
  const [createdToken, setCreatedToken] = useState<string | null>(null);

  // Road classifier tester in Reports tab
  const [testLat, setTestLat] = useState('19.07520');
  const [testLon, setTestLon] = useState('72.87680');
  const [testRoadName, setTestRoadName] = useState('NH-48 Eastern Express Hwy');
  const [testLive, setTestLive] = useState(false);
  const [testResult, setTestResult] = useState<RoadClassifyResult | null>(null);
  const [testBusy, setTestBusy] = useState(false);

  const [toasts, setToasts] = useState<ToastItem[]>([]);
  const [copiedId, setCopiedId] = useState<string | null>(null);

  const t = LOCALES[locale];

  const pushToast = useCallback((msg: string, tone: ToastTone = 'info') => {
    const id = Date.now() + Math.floor(Math.random() * 1000);
    setToasts((prev) => [...prev.slice(-3), { id, msg, tone }]);
    setTimeout(() => setToasts((prev) => prev.filter((item) => item.id !== id)), 3200);
  }, []);

  useEffect(() => {
    document.documentElement.setAttribute('data-theme', theme);
  }, [theme]);

  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === 'k') {
        e.preventDefault();
        searchRef.current?.focus();
      }
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, []);

  useEffect(() => {
    api
      .health()
      .then(() => {
        setOffline(false);
      })
      .catch(() => setOffline(true));
    api
      .roadClasses()
      .then((rc) => {
        if (rc.items?.length) setRoadClasses(rc.items);
      })
      .catch(() => {
        // Keep DEFAULT_ROAD_CLASSES fallback
      });
  }, []);

  const loadAll = useCallback(async () => {
    if (!token) return;
    setLoading(true);
    setError(null);
    try {
      const [ov, ph, ro, dv, rp] = await Promise.all([
        api.overview(token).catch(() => null),
        api.potholes(token),
        api.roadOwners(token),
        api.devices(token),
        user?.role === 'officer' || user?.role === 'admin'
          ? api.reports(token)
          : Promise.resolve({ items: [] }),
      ]);
      setOverview(ov);
      setPotholes(ph.items);
      setRoadOwners(ro.items);
      setDevices(dv.items);
      setReports(rp.items);
      setOffline(false);
    } catch (e) {
      if (e instanceof ApiError && e.status === 401) {
        setToken(null);
        setUser(null);
        sessionStorage.clear();
        return;
      }
      setOffline(true);
      setError(e instanceof Error ? e.message : 'Unable to reach backend API.');
    } finally {
      setLoading(false);
    }
  }, [token, user?.role]);

  useEffect(() => {
    loadAll();
  }, [loadAll]);

  const openDetail = async (id: string) => {
    if (!token) return;
    setSelectedId(id);
    setDetail(null);
    setDetailError(null);
    setDetailLoading(true);
    try {
      const d = await api.potholeDetail(token, id);
      setDetail(d);
    } catch (e) {
      setDetailError(e instanceof Error ? e.message : 'Failed to load pothole.');
    } finally {
      setDetailLoading(false);
    }
  };

  const handleLogin = async (e: React.FormEvent) => {
    e.preventDefault();
    setAuthBusy(true);
    setAuthError(null);
    try {
      const res = await api.login(email, password);
      setToken(res.access_token);
      setUser(res.user);
      sessionStorage.setItem('ga_token', res.access_token);
      sessionStorage.setItem('ga_user', JSON.stringify(res.user));
      pushToast(`Signed in as ${res.user.full_name}`, 'success');
    } catch (err) {
      setAuthError(err instanceof Error ? err.message : 'Sign in failed.');
    } finally {
      setAuthBusy(false);
    }
  };

  const handleLogout = () => {
    setToken(null);
    setUser(null);
    sessionStorage.clear();
  };

  const copyGps = async (p: Pothole) => {
    const val = `${p.lat.toFixed(6)}, ${p.lon.toFixed(6)}`;
    try {
      await navigator.clipboard.writeText(val);
      setCopiedId(p.id);
      pushToast(`Copied GPS ${val}`, 'success');
      setTimeout(() => setCopiedId(null), 1500);
    } catch {
      pushToast('Clipboard blocked.', 'warning');
    }
  };

  const filteredPotholes = useMemo(() => {
    const q = searchQuery.trim().toLowerCase();
    return potholes.filter((p) => {
      if (roadClassFilter !== 'all' && p.road_class !== roadClassFilter) return false;
      if (statusFilter !== 'all' && p.status !== statusFilter) return false;
      if (severityFilter !== 'all' && p.severity !== severityFilter) return false;
      if (manualOnly && !p.needs_manual_owner_review) return false;
      if (q) {
        const hay = [
          p.id,
          p.road_name ?? '',
          p.road_class,
          p.road_owner_name ?? '',
          p.contractor_name ?? '',
          p.simulated_complaint_ref ?? '',
          p.status,
        ]
          .join(' ')
          .toLowerCase();
        if (!hay.includes(q)) return false;
      }
      return true;
    });
  }, [potholes, roadClassFilter, statusFilter, severityFilter, manualOnly, searchQuery]);

  const urgentCount = useMemo(
    () => potholes.filter((p) => p.status === 'reopened' || p.severity === 'critical').length,
    [potholes],
  );

  const deptSummary = useMemo(() => {
    const map = new Map<
      string,
      { name: string; color: string; total: number; pending: number; confirmed: number; inRepair: number; repaired: number; reopened: number }
    >();
    for (const p of potholes) {
      const meta = roadClassMeta(roadClasses, p.road_class);
      const key = p.needs_manual_owner_review ? 'manual_review' : p.road_class;
      const entry = map.get(key) ?? {
        name: meta.department_name,
        color: meta.color,
        total: 0,
        pending: 0,
        confirmed: 0,
        inRepair: 0,
        repaired: 0,
        reopened: 0,
      };
      entry.total++;
      if (p.status === 'pending') entry.pending++;
      if (p.status === 'confirmed' || p.status === 'reported') entry.confirmed++;
      if (p.status === 'in_repair' || p.status === 'awaiting_verification') entry.inRepair++;
      if (p.status === 'repaired') entry.repaired++;
      if (p.status === 'reopened') entry.reopened++;
      map.set(key, entry);
    }
    return Array.from(map.entries());
  }, [potholes, roadClasses]);

  const exportReportsCsv = () => {
    const header = 'report_id,pothole_id,road_class,road_name_hint,lat,lon,source,gps_accuracy_m,confidence,blur_status,is_false_report,is_sample\n';
    const body = reports
      .map(
        (r) =>
          `${r.report_id},${r.pothole_id},${r.road_class ?? 'unknown'},"${(r.road_name_hint ?? '').replace(/"/g, '""')}",${r.lat ?? ''},${r.lon ?? ''},${r.source},${r.gps_accuracy_m},${r.confidence},${r.blur_status},${r.is_false_report},${r.is_sample}`,
      )
      .join('\n');
    const blob = new Blob([header + body], { type: 'text/csv;charset=utf-8' });
    const url = URL.createObjectURL(blob);
    const a = document.createElement('a');
    a.href = url;
    a.download = 'gaddha-alert-reports-classified.csv';
    a.click();
    URL.revokeObjectURL(url);
    pushToast('Exported classified CSV report', 'success');
  };

  if (!token || !user) {
    return (
      <div className="login-page">
        <div className="login-shell">
          <div className="login-hero">
            <div>
              <div className="live-pill" style={{ background: 'rgba(255,255,255,0.1)', borderColor: 'rgba(255,255,255,0.22)', color: '#fff' }}>
                <span className="live-pill-dot" /> Road Ops Console
              </div>
              <h2 style={{ margin: '18px 0 8px', fontSize: 28, fontWeight: 800, letterSpacing: '-0.03em', lineHeight: 1.12 }}>
                Every hazard tracked until the repair holds.
              </h2>
              <p style={{ margin: 0, fontSize: 13.5, color: 'rgba(237,247,247,0.78)', lineHeight: 1.5 }}>
                Helps reduce accident risk through verified reporting, duplicate merging, and repair accountability.
              </p>
            </div>
            <div className="hero-loop" aria-hidden="true">
              <div className="hero-step"><span className="hero-step-dot" /> Detect on device</div>
              <div className="hero-step"><span className="hero-step-dot warn" /> Warn rider to slow down</div>
              <div className="hero-step"><span className="hero-step-dot danger" /> Flag critical &amp; reopened hazards</div>
              <div className="hero-step"><span className="hero-step-dot ok" /> Verify photo-backed repairs</div>
            </div>
            <div style={{ fontSize: 11.5, color: 'rgba(237,247,247,0.62)' }}>
              {t.simAuthority} · No hardcoded secrets
            </div>
          </div>

          <form className="login-card" onSubmit={handleLogin}>
            <div className="login-head">
              <div className="brand-mark"><ShieldCheck size={22} /></div>
              <div>
                <div style={{ fontWeight: 800, fontSize: 19, letterSpacing: '-0.02em' }}>{t.brand}</div>
                <div style={{ fontSize: 12, color: 'var(--muted)' }}>Authority &amp; Admin Sign In</div>
              </div>
              <button
                type="button"
                className="btn btn-sm"
                style={{ marginLeft: 'auto' }}
                onClick={() => setTheme((cur) => (cur === 'light' ? 'dark' : 'light'))}
                aria-label="Toggle theme"
                title="Toggle light/dark theme"
              >
                {theme === 'light' ? <Moon size={14} /> : <Sun size={14} />}
              </button>
            </div>

            {offline && (
              <div className="banner banner-warning">
                <AlertTriangle size={15} /> Backend API unreachable. Start FastAPI on port 8000.
              </div>
            )}
            {authError && (
              <div className="banner banner-danger" role="alert">
                <AlertTriangle size={15} /> {authError}
              </div>
            )}

            <label className="field">
              <span className="field-label">Email</span>
              <input
                className="input"
                type="email"
                autoComplete="email"
                placeholder="officer@demo.local"
                value={email}
                onChange={(e) => setEmail(e.target.value)}
                required
              />
            </label>

            <label className="field">
              <span className="field-label">Password</span>
              <div className="pw-wrap">
                <input
                  className="input"
                  type={showPassword ? 'text' : 'password'}
                  autoComplete="current-password"
                  placeholder="Enter password"
                  value={password}
                  onChange={(e) => setPassword(e.target.value)}
                  required
                />
                <button
                  type="button"
                  className="pw-toggle"
                  onClick={() => setShowPassword((v) => !v)}
                  aria-label={showPassword ? 'Hide password' : 'Show password'}
                >
                  {showPassword ? <EyeOff size={15} /> : <Eye size={15} />}
                </button>
              </div>
            </label>

            <button className="btn btn-primary login-submit" type="submit" disabled={authBusy}>
              {authBusy ? <><RefreshCw size={14} className="spin" /> Signing in...</> : t.signIn}
            </button>
          </form>
        </div>
      </div>
    );
  }

  const activeFilterCount =
    (roadClassFilter !== 'all' ? 1 : 0) +
    (statusFilter !== 'all' ? 1 : 0) +
    (severityFilter !== 'all' ? 1 : 0) +
    (manualOnly ? 1 : 0) +
    (searchQuery.trim() ? 1 : 0);

  const resetFilters = () => {
    setRoadClassFilter('all');
    setStatusFilter('all');
    setSeverityFilter('all');
    setManualOnly(false);
    setSearchQuery('');
  };

  const navGroups: { title: string; items: { id: Tab; label: string; icon: React.ReactNode; count?: number }[] }[] = [
    {
      title: 'Monitor',
      items: [
        { id: 'overview', label: t.overview, icon: <LayoutDashboard size={17} /> },
        { id: 'map', label: t.map, icon: <MapIcon size={17} />, count: filteredPotholes.length },
      ],
    },
    {
      title: 'Operations',
      items: [
        { id: 'potholes', label: t.potholes, icon: <AlertTriangle size={17} />, count: potholes.length },
        { id: 'repairs', label: t.repairs, icon: <Wrench size={17} />, count: (overview?.by_status?.in_repair ?? 0) + (overview?.by_status?.reported ?? 0) },
      ],
    },
    {
      title: 'System',
      items: [
        { id: 'devices', label: t.devices, icon: <Cpu size={17} />, count: devices.length },
        { id: 'reports', label: t.reports, icon: <FileWarning size={17} />, count: reports.length },
      ],
    },
  ];

  const pageMeta: Record<Tab, { title: string; sub: string }> = {
    overview: { title: 'Operations Overview', sub: 'Road hazard counts, department routing, and repair progress.' },
    map: { title: '3D Road Map', sub: 'Pitched 3D hazard columns, risk heatmap, route preview, and GPS inspector.' },
    potholes: { title: 'Potholes & Triage', sub: 'Filter by road class, severity, status, or manual owner review.' },
    repairs: { title: 'Repair Verification Board', sub: 'Track simulated complaints from dispatch through photo verification.' },
    devices: { title: 'Fleet & Sensor Devices', sub: 'Provision prototype phones and monitor hardware health.' },
    reports: { title: 'Reports & Auto-Classifier', sub: 'Inspect raw detections, test road-type routing, and export CSV.' },
  };

  const hasSampleData = Boolean(overview?.has_sample_data || potholes.some((p) => p.is_sample));
  const hasSampleDevices = devices.some((d) => Boolean(d.is_sample));

  const lifecycleColors: Record<string, string> = {
    pending: '#64748b',
    confirmed: '#d97706',
    reported: '#ea580c',
    in_repair: '#0f766e',
    awaiting_verification: '#0284c7',
    repaired: '#16a34a',
    reopened: '#dc2626',
  };

  const initials = user.full_name
    .split(/\s+/)
    .map((part) => part[0])
    .join('')
    .slice(0, 2)
    .toUpperCase();

  const roadCounts = roadClasses.map(
    (rc) => overview?.by_road_class?.[rc.key] ?? potholes.filter((p) => p.road_class === rc.key).length,
  );
  const maxClassCount = Math.max(1, ...roadCounts);
  const hasMeaningfulRoadBars =
    maxClassCount > 1 && new Set(roadCounts.filter((c) => c > 0)).size > 1;

  const mobileNavItems: { id: Tab; short: string; label: string; icon: React.ReactNode }[] = [
    { id: 'overview', short: 'Home', label: t.overview, icon: <LayoutDashboard size={18} /> },
    { id: 'map', short: 'Map', label: t.map, icon: <MapIcon size={18} /> },
    { id: 'potholes', short: 'List', label: t.potholes, icon: <AlertTriangle size={18} /> },
    { id: 'repairs', short: 'Repairs', label: t.repairs, icon: <Wrench size={18} /> },
    { id: 'devices', short: 'Fleet', label: t.devices, icon: <Cpu size={18} /> },
    { id: 'reports', short: 'Reports', label: t.reports, icon: <FileWarning size={18} /> },
  ];

  const showDeptStrip = tab === 'overview' || tab === 'map' || tab === 'potholes' || tab === 'repairs';

  return (
    <div className="app-shell">
      <div className="mobile-header">
        <div style={{ display: 'flex', alignItems: 'center', gap: 9 }}>
          <div className="brand-mark" style={{ width: 32, height: 32 }}><ShieldCheck size={17} /></div>
          <strong style={{ fontSize: 15.5 }}>{t.brand}</strong>
        </div>
        <div style={{ display: 'flex', alignItems: 'center', gap: 6 }}>
          <button
            className="btn btn-sm"
            onClick={() => setTheme((cur) => (cur === 'light' ? 'dark' : 'light'))}
            aria-label="Toggle theme"
          >
            {theme === 'light' ? <Moon size={15} /> : <Sun size={15} />}
          </button>
          <button
            className="btn btn-sm"
            onClick={() => setMobileMenuOpen((v) => !v)}
            aria-label="Open menu"
            aria-expanded={mobileMenuOpen}
          >
            {mobileMenuOpen ? <X size={16} /> : <Menu size={16} />}
          </button>
        </div>
      </div>

      {mobileMenuOpen && (
        <div className="mobile-menu-panel card">
          <div className="user-chip">
            <div className="avatar">{initials}</div>
            <div style={{ minWidth: 0 }}>
              <div style={{ fontWeight: 700, fontSize: 13 }}>{user.full_name}</div>
              <div style={{ fontSize: 11, color: 'var(--muted)', textTransform: 'capitalize' }}>{user.role}</div>
            </div>
          </div>
          <div style={{ display: 'flex', gap: 8, flexWrap: 'wrap' }}>
            <select
              className="select"
              style={{ flex: 1 }}
              value={locale}
              onChange={(e) => setLocale(e.target.value as Locale)}
              aria-label="Language"
            >
              <option value="en">English</option>
              <option value="hi">हिन्दी</option>
              <option value="mr">मराठी</option>
            </select>
            <button
              className="btn"
              onClick={() => { loadAll(); setMobileMenuOpen(false); }}
              disabled={loading}
            >
              <RefreshCw size={14} className={loading ? 'spin' : ''} /> Refresh
            </button>
          </div>
          <button className="btn btn-danger" onClick={handleLogout}>
            <LogOut size={14} /> {t.signOut}
          </button>
        </div>
      )}

      <aside className="sidebar">
        <div className="brand">
          <div className="brand-mark"><ShieldCheck size={20} /></div>
          <div>
            <div>{t.brand}</div>
            <span className="brand-sub">Road Safety Ops</span>
          </div>
        </div>
        {navGroups.map((group) => (
          <div key={group.title} style={{ display: 'grid', gap: 3 }}>
            <div className="nav-section">{group.title}</div>
            {group.items.map((item) => (
              <button
                key={item.id}
                className={`nav-item ${tab === item.id ? 'active' : ''}`}
                onClick={() => setTab(item.id)}
              >
                {item.icon} {item.label}
                {item.count !== undefined && <span className="nav-count">{item.count}</span>}
              </button>
            ))}
          </div>
        ))}
        <div style={{ marginTop: 'auto', display: 'grid', gap: 8, paddingTop: 12 }}>
          <div className="user-chip">
            <div className="avatar">{initials}</div>
            <div style={{ minWidth: 0 }}>
              <div style={{ fontWeight: 700, fontSize: 12.5, overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap' }}>
                {user.full_name}
              </div>
              <div style={{ fontSize: 11, color: 'var(--muted)', textTransform: 'capitalize' }}>{user.role}</div>
            </div>
          </div>
          <button className="btn" onClick={handleLogout}>
            <LogOut size={14} /> {t.signOut}
          </button>
        </div>
      </aside>

      <div className="main">
        <header className="topbar">
          {loading && <div className="topbar-progress" aria-hidden="true" />}
          <div className="search-wrap">
            <Search size={14} />
            <input
              ref={searchRef}
              className="input search-input"
              placeholder={t.searchPlaceholder}
              value={searchQuery}
              onChange={(e) => setSearchQuery(e.target.value)}
            />
            {searchQuery ? (
              <button className="search-clear" onClick={() => setSearchQuery('')} aria-label="Clear search">
                <X size={12} />
              </button>
            ) : (
              <span className="kbd-hint">Ctrl K</span>
            )}
          </div>
          <div className="topbar-group">
            <span className="badge badge-warning">{t.simAuthority}</span>
            {(overview?.has_sample_data || potholes.some((p) => p.is_sample)) && (
              <span className="badge badge-warning">{t.sampleBadge}</span>
            )}
            <span className="divider-v" aria-hidden="true" />
            <select
              className="select"
              value={locale}
              onChange={(e) => setLocale(e.target.value as Locale)}
              aria-label="Language"
            >
              <option value="en">English</option>
              <option value="hi">हिन्दी</option>
              <option value="mr">मराठी</option>
            </select>
            <button
              className="btn"
              onClick={() => setTheme((cur) => (cur === 'light' ? 'dark' : 'light'))}
              aria-label="Toggle theme"
              title="Toggle light/dark theme"
            >
              {theme === 'light' ? <Moon size={15} /> : <Sun size={15} />}
            </button>
            <button className="btn" onClick={loadAll} disabled={loading}>
              <RefreshCw size={15} className={loading ? 'spin' : ''} /> Refresh
            </button>
          </div>
        </header>

        {/* Contextual Road-Type & Department Colour Filter Bar */}
        {showDeptStrip && (
          <div className="dept-strip" aria-label="Filter by road type">
            <button
              className={`dept-pill ${roadClassFilter === 'all' ? 'active' : ''}`}
              onClick={() => setRoadClassFilter('all')}
            >
              {t.allDepartments} ({potholes.length})
            </button>
            {roadClasses.map((rc) => {
              const cnt = potholes.filter((p) => p.road_class === rc.key).length;
              const active = roadClassFilter === rc.key;
              return (
                <button
                  key={rc.key}
                  className={`dept-pill ${active ? 'active' : ''}`}
                  style={active ? { background: rc.color, borderColor: rc.color, color: '#fff' } : undefined}
                  onClick={() => setRoadClassFilter(active ? 'all' : rc.key)}
                  title={`${rc.label} — ${rc.department_name}`}
                >
                  <span className="swatch" style={{ background: active ? '#fff' : rc.color }} />
                  {rc.short_label} ({cnt})
                </button>
              );
            })}
            {activeFilterCount > 0 && (
              <button className="btn btn-sm" style={{ marginLeft: 'auto' }} onClick={resetFilters}>
                <X size={12} /> Clear Filters ({activeFilterCount})
              </button>
            )}
          </div>
        )}

        <main className="content">
          <div className="page-header">
            <div>
              <div style={{ display: 'flex', alignItems: 'center', gap: 10, flexWrap: 'wrap' }}>
                <h1 className="page-title">{pageMeta[tab].title}</h1>
                {hasSampleData ? (
                  <span className="badge badge-warning">{t.sampleBadge}</span>
                ) : !offline ? (
                  <span className="badge badge-neutral">Saved DB</span>
                ) : null}
              </div>
              <p className="page-sub">{pageMeta[tab].sub}</p>
            </div>
            <div className="page-actions">
              {tab === 'overview' && (
                <button className="btn btn-primary" onClick={() => setTab('map')}>
                  <MapIcon size={14} /> Open 3D Map
                </button>
              )}
              {tab === 'reports' && reports.length > 0 && (
                <button className="btn btn-primary" onClick={exportReportsCsv}>
                  <Download size={14} /> Export Classified CSV
                </button>
              )}
            </div>
          </div>
          {offline && (
            <div className="banner banner-warning">
              <AlertTriangle size={16} /> {t.offline}
            </div>
          )}
          {error && (
            <div className="banner banner-danger">
              <AlertTriangle size={16} /> {error}
              <button className="btn btn-sm" onClick={loadAll}>{t.retry}</button>
            </div>
          )}

          {tab === 'overview' && (() => {
            const total = overview?.total_potholes ?? potholes.length;
            const repaired = overview?.by_status?.repaired ?? 0;
            const resolvedPct = total > 0 ? Math.round((repaired / total) * 100) : 0;
            const activeDevs = overview?.active_devices ?? devices.length;
            const confirmedCnt = overview?.by_status?.confirmed ?? 0;
            const inRepairCnt = overview?.by_status?.in_repair ?? 0;
            const manualCnt = overview?.manual_review_count ?? 0;

            const roadCue: Record<string, string> = {
              national_highway: 'Highway Blue',
              state_highway: 'SH Green Sign',
              city_road: 'Municipal Teal',
              urban_road: 'Urban Violet',
              suburban_road: 'Outer Orange',
              village_road: 'Rural Leaf',
              unknown: 'Needs Review',
            };

            const priorityItems = [...potholes]
              .filter((p) => p.status !== 'repaired')
              .sort((a, b) => {
                const score = (x: Pothole) =>
                  (x.status === 'reopened' ? 100 : 0) +
                  (x.severity === 'critical' ? 60 : x.severity === 'high' ? 35 : x.severity === 'medium' ? 15 : 0) +
                  (x.needs_manual_owner_review ? 25 : 0);
                return score(b) - score(a);
              })
              .slice(0, 4);

            // Pure SVG Donut Ring geometry
            const ringR = 54;
            const ringC = 2 * Math.PI * ringR;
            const ringOrder: PotholeStatus[] = [
              'reopened',
              'confirmed',
              'reported',
              'in_repair',
              'awaiting_verification',
              'pending',
              'repaired',
            ];
            let accLen = 0;
            const ringSegs = ringOrder.map((st) => {
              const cnt = overview?.by_status?.[st] ?? potholes.filter((p) => p.status === st).length;
              const len = total > 0 ? (cnt / total) * ringC : 0;
              const seg = { st, cnt, len, offset: accLen, color: lifecycleColors[st] };
              accLen += len;
              return seg;
            });

            const slaHoursBySeverity: Record<string, number> = {
              critical: 24,
              high: 72,
              medium: 168,
              low: 336,
            };
            const nowMs = Date.now();
            const deadlineRows = potholes
              .filter((p) => p.status !== 'repaired')
              .map((p) => {
                const targetH = slaHoursBySeverity[p.severity] ?? 168;
                const refIso = p.created_at ?? p.updated_at;
                const refMs = Date.parse(refIso);
                const elapsedH = Number.isFinite(refMs) ? Math.max(0, (nowMs - refMs) / 3_600_000) : 0;
                const remainingH = Math.round(targetH - elapsedH);
                const overdue = remainingH < 0;
                const pct = overdue
                  ? 100
                  : Math.min(100, Math.max(6, Math.round((elapsedH / targetH) * 100)));
                return { p, targetH, remainingH, overdue, pct };
              })
              .sort((a, b) => a.remainingH - b.remainingH)
              .slice(0, 6);

            const potholesByRoadSorted = roadClasses
              .map((rc) => {
                const count =
                  overview?.by_road_class?.[rc.key] ??
                  potholes.filter((p) => p.road_class === rc.key).length;
                const label = rc.key === 'unknown' ? 'Unclassified' : rc.label;
                return { key: rc.key, label, count };
              })
              .sort((a, b) => b.count - a.count);
            const maxPotholesRoad = Math.max(1, ...potholesByRoadSorted.map((x) => x.count));

            const reportsByRoadSorted = roadClasses
              .map((rc) => {
                const count = potholes
                  .filter((p) => p.road_class === rc.key)
                  .reduce((sum, p) => sum + (p.report_count || 0), 0);
                const label = rc.key === 'unknown' ? 'Unclassified' : rc.label;
                return { key: rc.key, label, count };
              })
              .sort((a, b) => b.count - a.count);
            const maxReportsRoad = Math.max(1, ...reportsByRoadSorted.map((x) => x.count));

            const severityRows = (['critical', 'high', 'medium', 'low'] as const).map((sev) => ({
              sev,
              label: sev[0].toUpperCase() + sev.slice(1),
              count:
                overview?.by_severity?.[sev] ??
                potholes.filter((p) => p.severity === sev).length,
            }));
            const maxSevCount = Math.max(1, ...severityRows.map((x) => x.count));

            return (
              <div className="view-enter" style={{ display: 'flex', flexDirection: 'column', gap: 14 }}>
                {/* COMPACT FOCAL SUMMARY */}
                <section className={`card home-hero home-hero-compact ${urgentCount > 0 ? 'hero-urgent' : 'hero-calm'}`}>
                  <div className="home-hero-main">
                    <span className={`badge ${urgentCount > 0 ? 'badge-danger' : 'badge-success'}`}>
                      {urgentCount > 0 ? `${urgentCount} Priority Alert${urgentCount === 1 ? '' : 's'}` : 'Queue Under Control'}
                    </span>
                    <h2 className="home-hero-title">
                      {urgentCount > 0
                        ? `${urgentCount} critical or reopened hazard${urgentCount === 1 ? '' : 's'} need dispatch`
                        : `${total} mapped hazard${total === 1 ? '' : 's'} tracked`}
                    </h2>
                    <p className="home-hero-sub">
                      {resolvedPct}% repaired ·{' '}
                      {hasSampleDevices
                        ? `${activeDevs} seeded sample device${activeDevs === 1 ? '' : 's'}`
                        : `${activeDevs} registered device${activeDevs === 1 ? '' : 's'}`}
                      {' · Helps reduce accident risk.'}
                    </p>
                  </div>
                  <div className="home-hero-actions">
                    {urgentCount > 0 && (
                      <button
                        className="btn btn-danger"
                        onClick={() => {
                          setSeverityFilter('critical');
                          setTab('potholes');
                        }}
                      >
                        <AlertTriangle size={15} /> Inspect Urgent
                      </button>
                    )}
                    <button className="btn btn-primary" onClick={() => setTab('map')}>
                      <MapIcon size={15} /> Open 3D Map
                    </button>
                  </div>
                </section>

                {/* TOP PRIORITY ACTION QUEUE — ABOVE THE FOLD */}
                <div className="card">
                  <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: 10, flexWrap: 'wrap', gap: 8 }}>
                    <h3 style={{ margin: 0, fontSize: 15 }}>Top Priority Queue</h3>
                    <button className="btn btn-sm" onClick={() => setTab('potholes')}>View All ({potholes.length})</button>
                  </div>
                  {priorityItems.length === 0 ? (
                    <div className="empty-state" style={{ padding: '20px 12px' }}>
                      <CheckCircle2 size={24} />
                      <strong>No open hazards</strong>
                      <span style={{ fontSize: 12.5 }}>All reported potholes are verified repaired.</span>
                    </div>
                  ) : (
                    <div className="priority-grid">
                      {priorityItems.map((p) => {
                        const rc = roadClassMeta(roadClasses, p.road_class);
                        const isCrit = p.severity === 'critical' || p.status === 'reopened';
                        return (
                          <button
                            key={p.id}
                            className="priority-card"
                            style={{ borderLeftColor: rc.color }}
                            onClick={() => openDetail(p.id)}
                          >
                            <div style={{ display: 'flex', justifyContent: 'space-between', gap: 6, alignItems: 'center' }}>
                              <span className="road-chip" style={{ background: rc.color }}>{rc.short_label}</span>
                              <span className={`badge ${isCrit ? 'badge-danger' : 'badge-orange'}`}>
                                {p.status === 'reopened' ? 'REOPENED' : p.severity.toUpperCase()}
                              </span>
                            </div>
                            <strong style={{ fontSize: 13, marginTop: 6, display: 'block', textAlign: 'left' }}>
                              {p.road_name ?? rc.label}
                            </strong>
                            <span style={{ fontSize: 11.5, color: 'var(--muted)' }}>
                              {p.report_count} report{p.report_count === 1 ? '' : 's'} · {STATUS_LABELS[p.status]}
                            </span>
                          </button>
                        );
                      })}
                    </div>
                  )}
                </div>

                {/* 4 TIGHT CORE KPIs */}
                <div className="kpi-grid kpi-grid-4">
                  <div className="card kpi-card" onClick={() => setTab('potholes')}>
                    <div className="kpi-top">
                      <div className="kpi-label">Total Hazards</div>
                      <div className="kpi-icon"><MapIcon size={15} /></div>
                    </div>
                    <div className="kpi-value">{total}</div>
                    <div className="kpi-sub">{deptSummary.length} departments</div>
                  </div>
                  <div
                    className={`card kpi-card ${confirmedCnt > 0 ? 'is-warn' : ''}`}
                    style={{ '--kpi-accent': 'var(--orange)' } as React.CSSProperties}
                    onClick={() => { setStatusFilter('confirmed'); setTab('potholes'); }}
                  >
                    <div className="kpi-top">
                      <div className="kpi-label">Confirmed (2+ Dev)</div>
                      <div className="kpi-icon"><CheckCircle2 size={15} /></div>
                    </div>
                    <div className="kpi-value">{confirmedCnt}</div>
                    <div className="kpi-sub">ready to dispatch</div>
                  </div>
                  <div className="card kpi-card" onClick={() => setTab('repairs')}>
                    <div className="kpi-top">
                      <div className="kpi-label">In Repair</div>
                      <div className="kpi-icon"><Wrench size={15} /></div>
                    </div>
                    <div className="kpi-value">{inRepairCnt}</div>
                    <div className="kpi-sub">awaiting photo proof</div>
                  </div>
                  <div
                    className={`card kpi-card ${manualCnt > 0 ? 'is-alert' : ''}`}
                    style={{ '--kpi-accent': 'var(--danger)' } as React.CSSProperties}
                    onClick={() => { setRoadClassFilter('unknown'); setTab('potholes'); }}
                  >
                    <div className="kpi-top">
                      <div className="kpi-label">Manual Review</div>
                      <div className="kpi-icon"><AlertTriangle size={15} /></div>
                    </div>
                    <div className="kpi-value">{manualCnt}</div>
                    <div className="kpi-sub">{manualCnt > 0 ? 'unassigned — route now' : 'all auto-routed'}</div>
                  </div>
                </div>

                {/* REPAIR DEADLINES (SLA TRACKER) */}
                <div className="card deadline-card">
                  <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: 4, gap: 8 }}>
                    <h3 style={{ margin: 0, fontSize: 15 }}>Repair deadlines</h3>
                    <button className="btn btn-sm" onClick={() => setTab('repairs')}>Open Repairs</button>
                  </div>
                  {deadlineRows.length === 0 ? (
                    <div className="empty-state" style={{ padding: '16px 10px' }}>
                      <CheckCircle2 size={22} />
                      <strong>No open deadlines</strong>
                    </div>
                  ) : (
                    <div className="deadline-list">
                      {deadlineRows.map(({ p, remainingH, overdue, pct }) => {
                        const rc = roadClassMeta(roadClasses, p.road_class);
                        return (
                          <button
                            key={p.id}
                            className="deadline-row"
                            onClick={() => openDetail(p.id)}
                          >
                            <span className="deadline-title">
                              <strong>{p.road_name ?? rc.label}</strong>{' '}
                              <span className="deadline-sev">({p.severity})</span>
                            </span>
                            <div className="deadline-track" aria-hidden="true">
                              <div
                                className={`deadline-fill ${overdue ? 'is-overdue' : 'is-ok'}`}
                                style={{ width: `${pct}%` }}
                              />
                            </div>
                            <span className={`deadline-eta ${overdue ? 'is-overdue' : ''}`}>
                              {overdue ? `${Math.abs(remainingH)} h overdue` : `${remainingH} h left`}
                            </span>
                          </button>
                        );
                      })}
                    </div>
                  )}
                  <div className="deadline-caption">
                    Sample targets: critical 24 h, high 3 days, medium 7 days, low 14 days.
                  </div>
                </div>

                {/* 3-COLUMN BREAKDOWN ROW: Potholes by road type | Reports by road type | By severity */}
                <div className="breakdown-3-grid">
                  <div className="card">
                    <h3 className="breakdown-title">Potholes by road type</h3>
                    <div className="metric-bar-list">
                      {potholesByRoadSorted.map((row, idx) => (
                        <button
                          key={row.key}
                          className="metric-bar-row"
                          onClick={() => {
                            setRoadClassFilter(row.key);
                            setTab('map');
                          }}
                        >
                          <span className="metric-bar-label">{row.label}</span>
                          <div className="metric-bar-track" aria-hidden="true">
                            <div
                              className={`metric-bar-fill ${idx === 0 && row.count > 0 ? 'is-red' : ''}`}
                              style={{ width: `${row.count > 0 ? Math.max(6, Math.round((row.count / maxPotholesRoad) * 100)) : 0}%` }}
                            />
                          </div>
                          <strong className="metric-bar-val">{row.count}</strong>
                        </button>
                      ))}
                    </div>
                    {!hasMeaningfulRoadBars && (
                      <div className="deadline-caption" style={{ marginTop: 8 }}>
                        Uniform counts across road types in current sample data.
                      </div>
                    )}
                  </div>

                  <div className="card">
                    <h3 className="breakdown-title">Reports by road type</h3>
                    <div className="metric-bar-list">
                      {reportsByRoadSorted.map((row, idx) => (
                        <button
                          key={row.key}
                          className="metric-bar-row"
                          onClick={() => {
                            setRoadClassFilter(row.key);
                            setTab('potholes');
                          }}
                        >
                          <span className="metric-bar-label">{row.label}</span>
                          <div className="metric-bar-track" aria-hidden="true">
                            <div
                              className={`metric-bar-fill ${idx === 0 && row.count > 0 ? 'is-red' : ''}`}
                              style={{ width: `${row.count > 0 ? Math.max(6, Math.round((row.count / maxReportsRoad) * 100)) : 0}%` }}
                            />
                          </div>
                          <strong className="metric-bar-val">{row.count}</strong>
                        </button>
                      ))}
                    </div>
                  </div>

                  <div className="card">
                    <h3 className="breakdown-title">By severity</h3>
                    <div className="metric-bar-list">
                      {severityRows.map((row) => (
                        <button
                          key={row.sev}
                          className="metric-bar-row"
                          onClick={() => {
                            setSeverityFilter(row.sev);
                            setTab('potholes');
                          }}
                        >
                          <span className="metric-bar-label">{row.label}</span>
                          <div className="metric-bar-track" aria-hidden="true">
                            <div
                              className={`metric-bar-fill ${row.sev === 'critical' && row.count > 0 ? 'is-red' : ''}`}
                              style={{ width: `${row.count > 0 ? Math.max(6, Math.round((row.count / maxSevCount) * 100)) : 0}%` }}
                            />
                          </div>
                          <strong className="metric-bar-val">{row.count}</strong>
                        </button>
                      ))}
                    </div>
                  </div>
                </div>

                {/* BREAKDOWN ROW: Lifecycle Donut + Road Types (List until skewed data exists) */}
                <div className="overview-grid">
                  <div className="card">
                    <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: 14 }}>
                      <h3 style={{ margin: 0, fontSize: 15 }}>Lifecycle Status</h3>
                      <span className="badge badge-neutral">{hasSampleData ? 'Sample DB' : 'Saved DB'}</span>
                    </div>
                    <div className="donut-layout">
                      <svg className="donut-svg" viewBox="0 0 140 140" role="img" aria-label={`Pothole lifecycle donut chart showing ${total} total hazards`}>
                        <circle cx="70" cy="70" r={ringR} fill="none" stroke="var(--surface-alt)" strokeWidth="16" />
                        {ringSegs.map((seg) =>
                          seg.len > 0 ? (
                            <circle
                              key={seg.st}
                              cx="70"
                              cy="70"
                              r={ringR}
                              fill="none"
                              stroke={seg.color}
                              strokeWidth="16"
                              strokeDasharray={`${Math.max(seg.len - 1.5, 1)} ${ringC}`}
                              strokeDashoffset={-seg.offset}
                              transform="rotate(-90 70 70)"
                              style={{ cursor: 'pointer', transition: 'stroke-dasharray 450ms var(--ease)' }}
                              onClick={() => {
                                setStatusFilter(seg.st);
                                setTab('potholes');
                              }}
                            >
                              <title>{`${STATUS_LABELS[seg.st]}: ${seg.cnt}`}</title>
                            </circle>
                          ) : null,
                        )}
                        <text x="70" y="66" textAnchor="middle" className="donut-num">{total}</text>
                        <text x="70" y="84" textAnchor="middle" className="donut-lbl">HAZARDS</text>
                      </svg>
                      <div className="donut-legend">
                        {ringSegs.map((seg) => (
                          <button
                            key={seg.st}
                            className="legend-row"
                            onClick={() => {
                              setStatusFilter(seg.st);
                              setTab('potholes');
                            }}
                          >
                            <span className="swatch" style={{ background: seg.color }} />
                            <span>{STATUS_LABELS[seg.st]}</span>
                            <strong>{seg.cnt}</strong>
                          </button>
                        ))}
                      </div>
                    </div>
                  </div>

                  {/* Mnemonic Road-Class List / Bar Chart */}
                  <div className="card">
                    <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: 10 }}>
                      <h3 style={{ margin: 0, fontSize: 15 }}>Road Types (Colour Key)</h3>
                      <span className="badge badge-neutral">Click → Map</span>
                    </div>
                    {!hasMeaningfulRoadBars ? (
                      <>
                        <div className="road-plain-list">
                          {roadClasses.map((rc, idx) => {
                            const count = roadCounts[idx];
                            return (
                              <button
                                key={rc.key}
                                className="road-plain-row"
                                onClick={() => {
                                  setRoadClassFilter(rc.key);
                                  setTab('map');
                                }}
                                title={`${rc.label} — ${rc.department_name}`}
                              >
                                <span className="swatch" style={{ background: rc.color }} />
                                <span style={{ fontWeight: 700, fontSize: 12.5 }}>
                                  {rc.short_label} · {rc.label.replace(' Highway', ' Hwy').replace(' Road', '')}
                                </span>
                                <span style={{ fontSize: 11, color: 'var(--muted)', marginLeft: 'auto', marginRight: 8 }}>
                                  {roadCue[rc.key] ?? rc.short_label}
                                </span>
                                <span className="badge badge-neutral">{count}</span>
                              </button>
                            );
                          })}
                        </div>
                        <div style={{ fontSize: 11, color: 'var(--muted)', marginTop: 8 }}>
                          Showing plain list until road types have differing hazard counts.
                        </div>
                      </>
                    ) : (
                      <div style={{ display: 'grid', gap: 5 }}>
                        {roadClasses.map((rc, idx) => {
                          const count = roadCounts[idx];
                          const pct = Math.round((count / maxClassCount) * 100);
                          return (
                            <button
                              key={rc.key}
                              className="bar-row"
                              onClick={() => {
                                setRoadClassFilter(rc.key);
                                setTab('map');
                              }}
                              title={`${rc.label} — ${rc.department_name}`}
                            >
                              <span style={{ display: 'flex', flexDirection: 'column', gap: 1 }}>
                                <span style={{ display: 'flex', alignItems: 'center', gap: 7, fontSize: 12.5, fontWeight: 700 }}>
                                  <span className="swatch" style={{ background: rc.color }} />
                                  {rc.short_label} · {rc.label.replace(' Highway', ' Hwy').replace(' Road', '')}
                                </span>
                                <span style={{ fontSize: 10, color: 'var(--muted)', paddingLeft: 16 }}>
                                  {roadCue[rc.key] ?? rc.short_label}
                                </span>
                              </span>
                              <div className="bar-track">
                                <div className="bar-fill" style={{ width: `${pct}%`, background: rc.color }} />
                              </div>
                              <strong style={{ textAlign: 'right', fontSize: 13 }}>{count}</strong>
                            </button>
                          );
                        })}
                      </div>
                    )}
                  </div>
                </div>
              </div>
            );
          })()}

          {tab === 'map' && (
            <div className="view-enter" style={{ display: 'flex', flexDirection: 'column', gap: 10 }}>
              <div style={{ display: 'flex', gap: 8, flexWrap: 'wrap', alignItems: 'center' }}>
                <select className="select" value={statusFilter} onChange={(e) => setStatusFilter(e.target.value)}>
                  <option value="all">All Statuses</option>
                  {Object.entries(STATUS_LABELS).map(([k, l]) => (
                    <option key={k} value={k}>{l}</option>
                  ))}
                </select>
                <select className="select" value={severityFilter} onChange={(e) => setSeverityFilter(e.target.value)}>
                  <option value="all">All Severities</option>
                  <option value="critical">Critical</option>
                  <option value="high">High</option>
                  <option value="medium">Medium</option>
                  <option value="low">Low</option>
                </select>
                <label style={{ fontSize: 13, display: 'flex', alignItems: 'center', gap: 6 }}>
                  <input type="checkbox" checked={manualOnly} onChange={(e) => setManualOnly(e.target.checked)} />
                  Manual Review Only
                </label>
              </div>
              <Suspense fallback={<div className="skeleton" style={{ height: 520 }} />}>
                <LiveMap3D
                  potholes={filteredPotholes}
                  roadClasses={roadClasses}
                  activeRoadClass={roadClassFilter}
                  onRoadClassChange={setRoadClassFilter}
                  focusPothole={focusPothole}
                  theme={theme}
                  token={token}
                  onSelect={(p) => openDetail(p.id)}
                  onToast={pushToast}
                />
              </Suspense>
            </div>
          )}

          {tab === 'potholes' && (
            <div className="card view-enter" style={{ overflowX: 'auto' }}>
              <div style={{ display: 'flex', gap: 8, marginBottom: 12, flexWrap: 'wrap', alignItems: 'center' }}>
                <select className="select" value={statusFilter} onChange={(e) => setStatusFilter(e.target.value)}>
                  <option value="all">All Statuses</option>
                  {Object.entries(STATUS_LABELS).map(([k, l]) => (
                    <option key={k} value={k}>{l}</option>
                  ))}
                </select>
                <select className="select" value={severityFilter} onChange={(e) => setSeverityFilter(e.target.value)}>
                  <option value="all">All Severities</option>
                  <option value="critical">Critical</option>
                  <option value="high">High</option>
                  <option value="medium">Medium</option>
                  <option value="low">Low</option>
                </select>
                <label style={{ fontSize: 13, display: 'flex', alignItems: 'center', gap: 6 }}>
                  <input type="checkbox" checked={manualOnly} onChange={(e) => setManualOnly(e.target.checked)} />
                  Manual Review Queue
                </label>
                {(user.role === 'admin' || user.role === 'officer') && (
                  <button
                    className="btn btn-sm btn-primary"
                    onClick={async () => {
                      if (!token) return;
                      try {
                        const res = await api.batchAutoRoute(token, true);
                        pushToast(
                          `Auto-routed ${res.routed} of ${res.checked} unclassified (${res.still_unclassified} remaining)`,
                          res.routed > 0 ? 'success' : 'info',
                        );
                        loadAll();
                      } catch (e) {
                        pushToast(e instanceof Error ? e.message : 'Auto-route failed.', 'danger');
                      }
                    }}
                  >
                    <Sparkles size={12} /> Auto-Route Unclassified
                  </button>
                )}
                <span style={{ marginLeft: 'auto', fontSize: 12, color: 'var(--muted)' }}>
                  Showing {filteredPotholes.length} of {potholes.length}
                </span>
              </div>
              {filteredPotholes.length === 0 ? (
                <div className="empty-state">
                  <Search size={28} />
                  <strong>No potholes match these filters</strong>
                  <span style={{ fontSize: 13 }}>Try clearing your search or road-type filter.</span>
                  {activeFilterCount > 0 && (
                    <button className="btn btn-sm" onClick={resetFilters}>Clear Filters</button>
                  )}
                </div>
              ) : (
                <>
                  <div className="desktop-table-wrap">
                    <table>
                      <thead>
                        <tr>
                          <th>Road Type &amp; Name</th>
                          <th>Exact GPS</th>
                          <th>Status</th>
                          <th>Severity</th>
                          <th>Reports / Dev</th>
                          <th>Department</th>
                          <th>Action</th>
                        </tr>
                      </thead>
                      <tbody>
                        {filteredPotholes.map((p) => {
                          const rc = roadClassMeta(roadClasses, p.road_class);
                          const isUrgent = p.severity === 'critical' || p.status === 'reopened';
                          const isHigh = p.severity === 'high' || p.status === 'confirmed';
                          return (
                            <tr
                              key={p.id}
                              className={`clickable ${isUrgent ? 'row-urgent' : ''}`}
                              onClick={() => openDetail(p.id)}
                            >
                              <td>
                                <div style={{ display: 'flex', alignItems: 'center', gap: 6, flexWrap: 'wrap' }}>
                                  <span className="road-chip" style={{ background: rc.color }}>{rc.short_label}</span>
                                  <strong>{p.road_name ?? rc.label}</strong>
                                  {p.is_sample && <span className="badge badge-warning" style={{ fontSize: 9.5 }}>SAMPLE</span>}
                                </div>
                              </td>
                              <td onClick={(e) => e.stopPropagation()}>
                                <div style={{ display: 'flex', alignItems: 'center', gap: 5 }}>
                                  <code style={{ fontSize: 11.5 }}>{p.lat.toFixed(5)}, {p.lon.toFixed(5)}</code>
                                  <button className="icon-btn" title="Copy GPS" onClick={() => copyGps(p)}>
                                    {copiedId === p.id ? <Check size={12} /> : <Copy size={12} />}
                                  </button>
                                  <a
                                    className="icon-btn"
                                    title="Open in Google Maps"
                                    href={`https://www.google.com/maps?q=${p.lat},${p.lon}`}
                                    target="_blank"
                                    rel="noreferrer"
                                  >
                                    <ExternalLink size={12} />
                                  </a>
                                </div>
                              </td>
                              <td>
                                <span
                                  className={`badge ${
                                    isUrgent
                                      ? 'badge-danger'
                                      : isHigh
                                        ? 'badge-orange'
                                        : p.status === 'repaired'
                                          ? 'badge-success'
                                          : 'badge-neutral'
                                  }`}
                                >
                                  {STATUS_LABELS[p.status]}
                                </span>
                              </td>
                              <td>
                                <span
                                  className={`badge ${
                                    p.severity === 'critical'
                                      ? 'badge-danger'
                                      : p.severity === 'high'
                                        ? 'badge-orange'
                                        : 'badge-neutral'
                                  }`}
                                >
                                  {p.severity}
                                </span>
                              </td>
                              <td>{p.report_count} / {p.distinct_device_count}</td>
                              <td>{p.needs_manual_owner_review ? 'Manual Review' : p.road_owner_name ?? rc.department_name}</td>
                              <td onClick={(e) => e.stopPropagation()}>
                                <button className="btn btn-sm" onClick={() => openDetail(p.id)}>Review</button>
                              </td>
                            </tr>
                          );
                        })}
                      </tbody>
                    </table>
                  </div>

                  {/* Stacked mobile cards (zero sideways scrolling) */}
                  <div className="mobile-card-list">
                    {filteredPotholes.map((p) => {
                      const rc = roadClassMeta(roadClasses, p.road_class);
                      const isUrgent = p.severity === 'critical' || p.status === 'reopened';
                      const isHigh = p.severity === 'high' || p.status === 'confirmed';
                      return (
                        <div
                          key={p.id}
                          className={`mobile-row-card ${isUrgent ? 'is-urgent' : ''}`}
                          style={{ borderLeftColor: rc.color }}
                        >
                          <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', gap: 6, flexWrap: 'wrap' }}>
                            <div style={{ display: 'flex', alignItems: 'center', gap: 6 }}>
                              <span className="road-chip" style={{ background: rc.color }}>{rc.short_label}</span>
                              {p.is_sample && <span className="badge badge-warning" style={{ fontSize: 9.5 }}>SAMPLE</span>}
                            </div>
                            <span
                              className={`badge ${
                                isUrgent
                                  ? 'badge-danger'
                                  : isHigh
                                    ? 'badge-orange'
                                    : p.status === 'repaired'
                                      ? 'badge-success'
                                      : 'badge-neutral'
                              }`}
                            >
                              {STATUS_LABELS[p.status]}
                            </span>
                          </div>
                          <strong style={{ fontSize: 14 }}>{p.road_name ?? rc.label}</strong>
                          <div style={{ fontSize: 12, color: 'var(--muted)' }}>
                            {p.severity.toUpperCase()} · {p.report_count} reports / {p.distinct_device_count} devices ·{' '}
                            {p.needs_manual_owner_review ? 'Manual Review' : p.road_owner_name ?? rc.department_name}
                          </div>
                          <div style={{ display: 'flex', alignItems: 'center', gap: 6, flexWrap: 'wrap' }}>
                            <code style={{ fontSize: 11 }}>{p.lat.toFixed(5)}, {p.lon.toFixed(5)}</code>
                            <button className="icon-btn" title="Copy GPS" onClick={() => copyGps(p)}>
                              {copiedId === p.id ? <Check size={12} /> : <Copy size={12} />}
                            </button>
                            <a
                              className="icon-btn"
                              title="Open in Google Maps"
                              href={`https://www.google.com/maps?q=${p.lat},${p.lon}`}
                              target="_blank"
                              rel="noreferrer"
                            >
                              <ExternalLink size={12} />
                            </a>
                          </div>
                          <button className="btn btn-primary" style={{ width: '100%' }} onClick={() => openDetail(p.id)}>
                            Review Details
                          </button>
                        </div>
                      );
                    })}
                  </div>
                </>
              )}
            </div>
          )}

          {tab === 'repairs' && (
            <div className="kanban view-enter">
              {(['reported', 'in_repair', 'awaiting_verification', 'repaired', 'reopened'] as PotholeStatus[]).map((col) => {
                const items = filteredPotholes.filter((p) => p.status === col);
                return (
                  <div className="kanban-col" key={col}>
                    <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center' }}>
                      <strong style={{ fontSize: 13 }}>{STATUS_LABELS[col]}</strong>
                      <span className="badge badge-neutral">{items.length}</span>
                    </div>
                    {items.length === 0 && <small style={{ color: 'var(--muted)' }}>Empty</small>}
                    {items.map((p) => {
                      const rc = roadClassMeta(roadClasses, p.road_class);
                      return (
                        <button
                          key={p.id}
                          className="card kanban-card"
                          style={{ borderLeftColor: rc.color }}
                          onClick={() => openDetail(p.id)}
                        >
                          <div style={{ display: 'flex', justifyContent: 'space-between', gap: 6, alignItems: 'center' }}>
                            <strong style={{ fontSize: 12.5 }}>{p.simulated_complaint_ref ?? p.id.slice(0, 8)}</strong>
                            <span className="road-dot-pill" style={{ background: rc.color }}>{rc.short_label}</span>
                          </div>
                          <div style={{ fontSize: 12, marginTop: 4 }}>{p.road_name ?? rc.label}</div>
                          <div style={{ fontSize: 11, color: 'var(--muted)', marginTop: 4 }}>
                            {p.contractor_name ?? 'No contractor'} · {p.severity}
                          </div>
                          {p.warranty_end_date && (
                            <div style={{ fontSize: 10.5, color: 'var(--success)', marginTop: 4, fontWeight: 700 }}>
                              Warranty: {p.warranty_end_date}
                            </div>
                          )}
                        </button>
                      );
                    })}
                  </div>
                );
              })}
            </div>
          )}

          {tab === 'devices' && (
            <div className="view-enter" style={{ display: 'grid', gap: 16 }}>
              {user.role === 'admin' && (
                <div className="card" style={{ display: 'flex', gap: 10, flexWrap: 'wrap', alignItems: 'center' }}>
                  <input
                    className="input"
                    placeholder="Device label (e.g. Scooter Unit #3)"
                    value={newDeviceLabel}
                    onChange={(e) => setNewDeviceLabel(e.target.value)}
                  />
                  <select
                    className="select"
                    value={newDeviceKind}
                    onChange={(e) => setNewDeviceKind(e.target.value as 'phone_prototype' | 'external_pi' | 'simulator')}
                  >
                    <option value="phone_prototype">Phone Prototype</option>
                    <option value="external_pi">External Pi 5</option>
                    <option value="simulator">Simulator</option>
                  </select>
                  <button
                    className="btn btn-primary"
                    disabled={!token || newDeviceLabel.trim().length < 2}
                    onClick={async () => {
                      if (!token) return;
                      const created = await api.createDevice(token, { label: newDeviceLabel.trim(), kind: newDeviceKind });
                      setCreatedToken(created.device_token);
                      setNewDeviceLabel('');
                      pushToast('Device registered. Copy token now.', 'success');
                      loadAll();
                    }}
                  >
                    Register Device
                  </button>
                  {createdToken && (
                    <div className="banner banner-warning" style={{ width: '100%' }}>
                      One-time token (copy now, stored hashed): <code>{createdToken}</code>
                    </div>
                  )}
                </div>
              )}
              <div className="card" style={{ overflowX: 'auto' }}>
                <table>
                  <thead>
                    <tr>
                      <th>Label</th>
                      <th>Kind</th>
                      <th>Status</th>
                      <th>Firmware / Model</th>
                      <th>Health</th>
                      {user.role === 'admin' && <th>Action</th>}
                    </tr>
                  </thead>
                  <tbody>
                    {devices.map((d) => (
                      <tr key={d.id}>
                        <td>{d.label} {Boolean(d.is_sample) && <span className="badge badge-warning">SAMPLE</span>}</td>
                        <td>{d.kind}</td>
                        <td>
                          <span className={`badge ${d.is_active ? 'badge-success' : 'badge-danger'}`}>
                            {d.is_active ? 'Active' : 'Revoked'}
                          </span>
                        </td>
                        <td>{d.firmware_version ?? '—'} / {d.model_version ?? '—'}</td>
                        <td>
                          {d.battery_pct != null ? `${d.battery_pct}% bat` : '—'}
                          {d.last_temp_c != null ? ` · ${d.last_temp_c}°C` : ''}
                        </td>
                        {user.role === 'admin' && (
                          <td>
                            <button
                              className="btn btn-danger btn-sm"
                              disabled={!d.is_active}
                              onClick={async () => {
                                if (!token) return;
                                await api.revokeDevice(token, d.id);
                                pushToast(`Revoked ${d.label}`, 'warning');
                                loadAll();
                              }}
                            >
                              Revoke
                            </button>
                          </td>
                        )}
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
            </div>
          )}

          {tab === 'reports' && (
            <div className="view-enter" style={{ display: 'grid', gap: 16 }}>
              {/* Live App → Web Road Classification Tester */}
              <div className="card" style={{ display: 'grid', gap: 10 }}>
                <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', flexWrap: 'wrap', gap: 8 }}>
                  <strong><Sparkles size={14} style={{ verticalAlign: 'text-bottom' }} /> Test Auto Road Classifier (App → Web Routing)</strong>
                  <label style={{ fontSize: 12, display: 'flex', alignItems: 'center', gap: 6 }}>
                    <input type="checkbox" checked={testLive} onChange={(e) => setTestLive(e.target.checked)} />
                    Use Live OSM Lookup (when road name blank)
                  </label>
                </div>
                <div className="classify-tester">
                  <input className="input" value={testLat} onChange={(e) => setTestLat(e.target.value)} placeholder="Latitude" />
                  <input className="input" value={testLon} onChange={(e) => setTestLon(e.target.value)} placeholder="Longitude" />
                  <input className="input" value={testRoadName} onChange={(e) => setTestRoadName(e.target.value)} placeholder="Road name hint (optional)" />
                  <button
                    className="btn btn-primary"
                    disabled={testBusy}
                    onClick={async () => {
                      setTestBusy(true);
                      try {
                        const res = await api.classifyLocation(token, Number(testLat), Number(testLon), testRoadName, testLive);
                        setTestResult(res);
                      } catch (e) {
                        pushToast(e instanceof Error ? e.message : 'Classifier error.', 'danger');
                      } finally {
                        setTestBusy(false);
                      }
                    }}
                  >
                    {testBusy ? 'Classifying…' : 'Classify & Route'}
                  </button>
                </div>
                {testResult && (
                  <div className="classify-mini" style={{ borderLeftColor: testResult.road_color }}>
                    <div style={{ display: 'flex', gap: 8, alignItems: 'center', flexWrap: 'wrap' }}>
                      <span className="road-chip" style={{ background: testResult.road_color }}>{testResult.road_label}</span>
                      <strong>{testResult.department_name}</strong>
                      <span className="badge badge-neutral">{testResult.classification_source}</span>
                      <span className="badge badge-neutral">{(testResult.classification_confidence * 100).toFixed(0)}%</span>
                    </div>
                    {testResult.road_name && <div style={{ fontSize: 12, marginTop: 4 }}>Road: {testResult.road_name}</div>}
                    {testResult.fallback_reason && <div style={{ fontSize: 11.5, color: 'var(--warning)', marginTop: 4 }}>{testResult.fallback_reason}</div>}
                  </div>
                )}
              </div>

              <div className="card" style={{ overflowX: 'auto' }}>
                <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: 12, flexWrap: 'wrap', gap: 8 }}>
                  <strong>Incoming Report Stream ({reports.length})</strong>
                  <button className="btn" onClick={exportReportsCsv} disabled={reports.length === 0}>
                    <Download size={14} /> Export CSV (Classified)
                  </button>
                </div>
                {reports.length === 0 ? (
                  <p style={{ color: 'var(--muted)' }}>No reports available for your role yet.</p>
                ) : (
                  <table>
                    <thead>
                      <tr>
                        <th>Report ID</th>
                        <th>Road Class</th>
                        <th>GPS / Acc</th>
                        <th>Device</th>
                        <th>Source</th>
                        <th>Blur</th>
                        <th>Flag</th>
                      </tr>
                    </thead>
                    <tbody>
                      {reports.map((r) => {
                        const rc = roadClassMeta(roadClasses, r.road_class);
                        return (
                          <tr key={r.report_id}>
                            <td><code>{r.report_id.slice(0, 8)}</code></td>
                            <td>
                              <span className="road-chip" style={{ background: rc.color }}>{rc.short_label}</span>
                            </td>
                            <td>
                              <span className={r.gps_accuracy_m <= 10 ? 'acc-good' : r.gps_accuracy_m <= 30 ? 'acc-mid' : 'acc-bad'}>
                                ±{r.gps_accuracy_m.toFixed(1)} m
                              </span>
                            </td>
                            <td>{r.device_label ?? r.device_id.slice(0, 8)}</td>
                            <td>{r.source}</td>
                            <td>{r.blur_status}</td>
                            <td>
                              {user.role === 'admin' ? (
                                <button
                                  className="btn btn-sm"
                                  onClick={async () => {
                                    if (!token) return;
                                    await api.flagReport(token, r.report_id, !Boolean(r.is_false_report), 'Admin review');
                                    pushToast(r.is_false_report ? 'Report restored' : 'Flagged as false report', 'warning');
                                    loadAll();
                                  }}
                                >
                                  <Flag size={12} /> {r.is_false_report ? 'Unflag' : 'Flag False'}
                                </button>
                              ) : (
                                <span>{r.is_false_report ? 'Flagged False' : 'Valid'}</span>
                              )}
                            </td>
                          </tr>
                        );
                      })}
                    </tbody>
                  </table>
                )}
              </div>
            </div>
          )}
        </main>
      </div>

      {selectedId && (
        <PotholeDrawer
          detail={detail}
          loading={detailLoading}
          error={detailError}
          role={user.role}
          token={token}
          roadOwners={roadOwners}
          roadClasses={roadClasses}
          onClose={() => setSelectedId(null)}
          onFocusOnMap={(p) => {
            setFocusPothole(p);
            setSelectedId(null);
            setTab('map');
          }}
          onTransition={async (st, reason, ownerId, contractor, warrantyEnd) => {
            if (!token || !selectedId) return;
            try {
              await api.updateStatus(token, selectedId, {
                status: st,
                reason: reason || undefined,
                road_owner_id: ownerId || undefined,
                contractor_name: contractor || undefined,
                warranty_end_date: warrantyEnd || undefined,
              });
              pushToast(`Moved to ${STATUS_LABELS[st]} (saved to database)`, 'success');
              await openDetail(selectedId);
              await loadAll();
            } catch (e) {
              const msg = e instanceof Error ? e.message : 'Status update failed.';
              setDetailError(msg);
              pushToast(msg, 'danger');
            }
          }}
          onOverrideRoadClass={async (roadClass, roadName, reason) => {
            if (!token || !selectedId) return;
            try {
              await api.overrideRoadClass(token, selectedId, {
                road_class: roadClass,
                road_name: roadName || undefined,
                reason,
              });
              pushToast(`Updated road class → ${roadClassMeta(roadClasses, roadClass).label}`, 'success');
              await openDetail(selectedId);
              await loadAll();
            } catch (e) {
              const msg = e instanceof Error ? e.message : 'Road class update failed.';
              setDetailError(msg);
              pushToast(msg, 'danger');
            }
          }}
          onAutoRoute={async () => {
            if (!token || !selectedId) return;
            try {
              const updated = await api.autoRoutePothole(token, selectedId, true);
              pushToast(
                updated.needs_manual_owner_review
                  ? 'Still unclassified — no road rule matched'
                  : `Auto-routed → ${roadClassMeta(roadClasses, updated.road_class).label}`,
                updated.needs_manual_owner_review ? 'warning' : 'success',
              );
              await openDetail(selectedId);
              await loadAll();
            } catch (e) {
              const msg = e instanceof Error ? e.message : 'Auto-route failed.';
              setDetailError(msg);
              pushToast(msg, 'danger');
            }
          }}
          onUploadEvidence={async (file, notes) => {
            if (!token || !selectedId) return;
            try {
              await api.uploadRepairEvidencePhoto(token, selectedId, file, notes);
              pushToast('Repair photo saved to database & disk', 'success');
              await openDetail(selectedId);
            } catch (e) {
              const msg = e instanceof Error ? e.message : 'Repair photo upload failed.';
              setDetailError(msg);
              pushToast(msg, 'danger');
            }
          }}
          onToast={pushToast}
        />
      )}

      {/* Fixed Bottom Navigation Bar (phones/tablets <= 900px) */}
      <nav className="mobile-bottom-nav" aria-label="Primary navigation">
        {mobileNavItems.map((item) => (
          <button
            key={item.id}
            className={`mobile-nav-btn ${tab === item.id ? 'active' : ''}`}
            onClick={() => {
              setTab(item.id);
              setMobileMenuOpen(false);
            }}
            aria-label={item.label}
          >
            {item.icon}
            <span>{item.short}</span>
          </button>
        ))}
      </nav>

      {/* Animated Toast Notifications */}
      <div className="toast-stack" aria-live="polite">
        {toasts.map((item) => (
          <div key={item.id} className={`toast toast-${item.tone}`}>
            {item.msg}
          </div>
        ))}
      </div>
    </div>
  );
}
