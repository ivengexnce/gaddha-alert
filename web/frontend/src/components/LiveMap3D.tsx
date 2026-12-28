import { useEffect, useMemo, useRef, useState } from 'react';
import maplibregl from 'maplibre-gl';
import 'maplibre-gl/dist/maplibre-gl.css';
import {
  Check,
  Compass,
  Copy,
  Crosshair,
  ExternalLink,
  Flame,
  Layers,
  MapPin,
  Maximize2,
  RotateCcw,
  Sparkles,
  X,
} from 'lucide-react';
import { api } from '../api';
import {
  roadClassMeta,
  STATUS_LABELS,
  type Pothole,
  type RoadClassMeta,
  type RoadClassifyResult,
} from '../types';

interface Props {
  potholes: Pothole[];
  roadClasses: RoadClassMeta[];
  activeRoadClass: string;
  onRoadClassChange: (key: string) => void;
  focusPothole: Pothole | null;
  theme: 'light' | 'dark';
  token: string;
  onSelect: (p: Pothole) => void;
  onToast: (msg: string, tone?: 'info' | 'success' | 'warning' | 'danger') => void;
}

type BasemapMode = 'street' | 'liberty3d' | 'satellite';
type ColorMode = 'road' | 'status';

interface UserFix {
  lat: number;
  lon: number;
  accuracy: number;
  heading: number | null;
}

interface ClickedPoint {
  lat: number;
  lon: number;
  classification: RoadClassifyResult | null;
  loading: boolean;
}

const GOOGLE_KEY_PRESENT = Boolean(import.meta.env.VITE_GOOGLE_MAPS_API_KEY?.trim());

function statusColor(status: string): string {
  switch (status) {
    case 'repaired':
      return '#16a34a';
    case 'reopened':
      return '#dc2626';
    case 'confirmed':
    case 'reported':
      return '#d97706';
    case 'in_repair':
    case 'awaiting_verification':
      return '#0f766e';
    default:
      return '#475569';
  }
}

function severityHeight(p: Pothole): number {
  // Subtle road-scale 3D pin heights (metres) so columns never hide the street or drift off GPS.
  const base =
    p.severity === 'critical' ? 22 : p.severity === 'high' ? 16 : p.severity === 'medium' ? 11 : 7;
  return base + Math.min(p.report_count, 6) * 1.5;
}

function circlePolygon(lat: number, lon: number, radiusM = 2.4, steps = 20): [number, number][] {
  const dLat = radiusM / 111_000;
  const dLon = radiusM / (111_000 * Math.max(Math.cos((lat * Math.PI) / 180), 0.01));
  const pts: [number, number][] = [];
  for (let i = 0; i <= steps; i++) {
    const a = (i / steps) * Math.PI * 2;
    pts.push([lon + Math.cos(a) * dLon, lat + Math.sin(a) * dLat]);
  }
  return pts;
}

/** Projects a coordinate forward/backward along a compass bearing (0° = North, 90° = East). */
function offsetByBearing(lat: number, lon: number, headingDeg: number, distanceM: number): [number, number] {
  const rad = (headingDeg * Math.PI) / 180;
  const dLat = (Math.cos(rad) * distanceM) / 111_000;
  const dLon =
    (Math.sin(rad) * distanceM) / (111_000 * Math.max(Math.cos((lat * Math.PI) / 180), 0.01));
  return [lon + dLon, lat + dLat];
}

/** Crisp flat SDF arrow painted onto road surfaces pointing UP (north = 0°). */
function createRoadArrowImage(): { width: number; height: number; data: Uint8Array } {
  const size = 48;
  const canvas = document.createElement('canvas');
  canvas.width = size;
  canvas.height = size;
  const ctx = canvas.getContext('2d')!;
  ctx.clearRect(0, 0, size, size);
  ctx.fillStyle = '#000000';
  // Sleek shaft + sharp triangular arrowhead (matches classic road lane direction arrow)
  ctx.beginPath();
  ctx.moveTo(24, 5);   // tip
  ctx.lineTo(39, 23);  // right wing
  ctx.lineTo(29.5, 23);
  ctx.lineTo(29.5, 43);
  ctx.lineTo(18.5, 43);
  ctx.lineTo(18.5, 23);
  ctx.lineTo(9, 23);   // left wing
  ctx.closePath();
  ctx.fill();
  const img = ctx.getImageData(0, 0, size, size);
  return { width: size, height: size, data: new Uint8Array(img.data.buffer) };
}

function buildStyle(basemap: BasemapMode, theme: 'light' | 'dark'): string | maplibregl.StyleSpecification {
  if (basemap === 'liberty3d') {
    return 'https://tiles.openfreemap.org/styles/liberty';
  }
  if (basemap === 'satellite') {
    return {
      version: 8,
      sources: {
        esri: {
          type: 'raster',
          tiles: [
            'https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}',
          ],
          tileSize: 256,
          // Esri returns "Map data not yet available" grey tiles past z19 in Mumbai (verified 2521 B placeholder at z20).
          // Setting maxzoom: 19 lets MapLibre smoothly over-zoom the real z19 imagery instead of fetching placeholders.
          maxzoom: 19,
          attribution: 'Tiles © Esri',
        },
        labels: {
          type: 'raster',
          tiles: [
            'https://services.arcgisonline.com/ArcGIS/rest/services/Reference/World_Boundaries_and_Places/MapServer/tile/{z}/{y}/{x}',
          ],
          tileSize: 256,
          maxzoom: 17,
        },
      },
      layers: [
        { id: 'esri-sat', type: 'raster', source: 'esri' },
        { id: 'esri-labels', type: 'raster', source: 'labels', paint: { 'raster-opacity': 0.85 } },
      ],
    };
  }
  return theme === 'dark'
    ? 'https://basemaps.cartocdn.com/gl/dark-matter-gl-style/style.json'
    : 'https://basemaps.cartocdn.com/gl/positron-gl-style/style.json';
}

export function LiveMap3D({
  potholes,
  roadClasses,
  activeRoadClass,
  onRoadClassChange,
  focusPothole,
  theme,
  token,
  onSelect,
  onToast,
}: Props) {
  const containerRef = useRef<HTMLDivElement | null>(null);
  const mapRef = useRef<maplibregl.Map | null>(null);
  const userMarkerRef = useRef<maplibregl.Marker | null>(null);
  const pinMarkerRef = useRef<maplibregl.Marker | null>(null);
  const potholesRef = useRef<Pothole[]>(potholes);
  const onSelectRef = useRef(onSelect);
  potholesRef.current = potholes;
  onSelectRef.current = onSelect;

  const [is3D, setIs3D] = useState(true);
  const [basemap, setBasemap] = useState<BasemapMode>('street');
  const [colorMode, setColorMode] = useState<ColorMode>('road');
  const [showHeatmap, setShowHeatmap] = useState(false);
  const [showHeading, setShowHeading] = useState(false);
  const [locating, setLocating] = useState(false);
  const [userFix, setUserFix] = useState<UserFix | null>(null);
  const [copiedKey, setCopiedKey] = useState<string | null>(null);
  const [hovered, setHovered] = useState<{ p: Pothole; x: number; y: number } | null>(null);
  const [clicked, setClicked] = useState<ClickedPoint | null>(null);

  const featureColor = (p: Pothole): string =>
    colorMode === 'road'
      ? roadClassMeta(roadClasses, p.road_class).color || p.road_color
      : statusColor(p.status);

  const pointGeoJson = useMemo(
    () => ({
      type: 'FeatureCollection' as const,
      features: potholes.map((p) => ({
        type: 'Feature' as const,
        properties: {
          id: p.id,
          color: featureColor(p),
          road_color: p.road_color || roadClassMeta(roadClasses, p.road_class).color,
          status: p.status,
          weight: p.severity === 'critical' ? 1 : p.severity === 'high' ? 0.8 : 0.45,
        },
        geometry: { type: 'Point' as const, coordinates: [p.lon, p.lat] },
      })),
    }),
    [potholes, colorMode, roadClasses],
  );

  const extrusionGeoJson = useMemo(
    () => ({
      type: 'FeatureCollection' as const,
      features: potholes.map((p) => ({
        type: 'Feature' as const,
        properties: {
          id: p.id,
          color: featureColor(p),
          height: severityHeight(p),
        },
        geometry: { type: 'Polygon' as const, coordinates: [circlePolygon(p.lat, p.lon, 2.4, 20)] },
      })),
    }),
    [potholes, colorMode, roadClasses],
  );

  const directionLineGeoJson = useMemo(
    () => ({
      type: 'FeatureCollection' as const,
      features: potholes
        .filter((p) => p.avg_heading_deg != null)
        .map((p) => {
          const h = p.avg_heading_deg!;
          return {
            type: 'Feature' as const,
            properties: { id: p.id, color: featureColor(p) },
            geometry: {
              type: 'LineString' as const,
              coordinates: [
                offsetByBearing(p.lat, p.lon, h, -9),
                offsetByBearing(p.lat, p.lon, h, 9),
              ],
            },
          };
        }),
    }),
    [potholes, colorMode, roadClasses],
  );

  const directionArrowGeoJson = useMemo(
    () => ({
      type: 'FeatureCollection' as const,
      features: potholes
        .filter((p) => p.avg_heading_deg != null)
        .flatMap((p) => {
          const h = p.avg_heading_deg!;
          const c = featureColor(p);
          return [
            {
              type: 'Feature' as const,
              properties: { id: p.id, heading: h, color: c },
              geometry: { type: 'Point' as const, coordinates: offsetByBearing(p.lat, p.lon, h, -7) },
            },
            {
              type: 'Feature' as const,
              properties: { id: p.id, heading: h, color: c },
              geometry: { type: 'Point' as const, coordinates: offsetByBearing(p.lat, p.lon, h, 7) },
            },
          ];
        }),
    }),
    [potholes, colorMode, roadClasses],
  );

  const userAccuracyGeoJson = useMemo(() => {
    if (!userFix) return { type: 'FeatureCollection' as const, features: [] };
    return {
      type: 'FeatureCollection' as const,
      features: [
        {
          type: 'Feature' as const,
          properties: {},
          geometry: {
            type: 'Polygon' as const,
            coordinates: [circlePolygon(userFix.lat, userFix.lon, Math.max(userFix.accuracy, 4), 28)],
          },
        },
      ],
    };
  }, [userFix]);

  useEffect(() => {
    if (!containerRef.current) return;
    const center: [number, number] =
      potholesRef.current.length > 0
        ? [potholesRef.current[0].lon, potholesRef.current[0].lat]
        : [72.8777, 19.076];

    const map = new maplibregl.Map({
      container: containerRef.current,
      style: buildStyle(basemap, theme),
      center,
      zoom: 15.6,
      maxZoom: 21,
      pitch: is3D ? 58 : 0,
      bearing: is3D ? -20 : 0,
      canvasContextAttributes: { antialias: true },
    });
    map.addControl(new maplibregl.NavigationControl({ visualizePitch: true }), 'top-right');
    map.addControl(new maplibregl.ScaleControl({ unit: 'metric' }), 'bottom-right');

    map.on('load', () => {
      if (!map.hasImage('road-dir-arrow')) {
        map.addImage('road-dir-arrow', createRoadArrowImage(), { sdf: true });
      }
      map.addSource('potholes-ext', { type: 'geojson', data: extrusionGeoJson });
      map.addSource('potholes-pts', { type: 'geojson', data: pointGeoJson });
      map.addSource('potholes-dir-lines', { type: 'geojson', data: directionLineGeoJson });
      map.addSource('potholes-dir-arrows', { type: 'geojson', data: directionArrowGeoJson });
      map.addSource('user-acc', { type: 'geojson', data: userAccuracyGeoJson });

      map.addLayer({
        id: 'user-acc-fill',
        type: 'fill',
        source: 'user-acc',
        paint: { 'fill-color': '#2563EB', 'fill-opacity': 0.14 },
      });
      map.addLayer({
        id: 'user-acc-ring',
        type: 'line',
        source: 'user-acc',
        paint: { 'line-color': '#2563EB', 'line-width': 2, 'line-dasharray': [2, 2] },
      });

      map.addLayer({
        id: 'potholes-heat',
        type: 'heatmap',
        source: 'potholes-pts',
        layout: { visibility: showHeatmap ? 'visible' : 'none' },
        paint: {
          'heatmap-weight': ['get', 'weight'],
          'heatmap-intensity': 1.25,
          'heatmap-radius': 38,
          'heatmap-opacity': 0.7,
          'heatmap-color': [
            'interpolate', ['linear'], ['heatmap-density'],
            0, 'rgba(15,92,92,0)',
            0.3, '#0f766e',
            0.65, '#f59e0b',
            1, '#dc2626',
          ],
        },
      });

      // Optional dashed lane guide + flat directional arrows (OFF by default so satellite tiles stay clean)
      map.addLayer({
        id: 'potholes-dir-line',
        type: 'line',
        source: 'potholes-dir-lines',
        layout: { visibility: showHeading ? 'visible' : 'none' },
        paint: {
          'line-color': ['get', 'color'],
          'line-width': ['interpolate', ['linear'], ['zoom'], 12, 1.5, 16, 2.2, 19, 3],
          'line-opacity': 0.55,
          'line-dasharray': [2, 2],
        },
      });

      map.addLayer({
        id: 'potholes-dir-arrow',
        type: 'symbol',
        source: 'potholes-dir-arrows',
        minzoom: 14,
        layout: {
          visibility: showHeading ? 'visible' : 'none',
          'icon-image': 'road-dir-arrow',
          'icon-size': ['interpolate', ['linear'], ['zoom'], 14, 0.25, 16, 0.36, 19, 0.5],
          'icon-rotate': ['get', 'heading'],
          'icon-rotation-alignment': 'map',
          'icon-pitch-alignment': 'map',
          'icon-allow-overlap': true,
          'icon-ignore-placement': true,
        },
        paint: {
          'icon-color': ['get', 'color'],
          'icon-halo-color': theme === 'dark' ? '#0f172a' : '#ffffff',
          'icon-halo-width': 1.5,
          'icon-opacity': 0.88,
        },
      });

      // Soft ground halo pinned accurately on the road coordinate
      map.addLayer({
        id: 'potholes-halo',
        type: 'circle',
        source: 'potholes-pts',
        paint: {
          'circle-radius': ['interpolate', ['linear'], ['zoom'], 11, 8, 15, 13, 18, 18],
          'circle-color': ['get', 'color'],
          'circle-opacity': 0.22,
          'circle-stroke-width': 1.5,
          'circle-stroke-color': ['get', 'color'],
          'circle-stroke-opacity': 0.65,
          'circle-pitch-alignment': 'viewport',
        },
      });

      map.addLayer({
        id: 'potholes-3d-columns',
        type: 'fill-extrusion',
        source: 'potholes-ext',
        minzoom: 16.5,
        layout: { visibility: is3D ? 'visible' : 'none' },
        paint: {
          'fill-extrusion-color': ['get', 'color'],
          'fill-extrusion-height': ['get', 'height'],
          'fill-extrusion-base': 0,
          'fill-extrusion-opacity': 0.78,
          'fill-extrusion-vertical-gradient': true,
        },
      });

      map.addLayer({
        id: 'potholes-circles',
        type: 'circle',
        source: 'potholes-pts',
        paint: {
          'circle-radius': ['interpolate', ['linear'], ['zoom'], 11, 4.5, 15, 6.5, 18, 8],
          'circle-color': ['get', 'color'],
          'circle-stroke-width': 2.5,
          'circle-stroke-color': '#ffffff',
          'circle-pitch-alignment': 'viewport',
        },
      });

      const handleFeatureClick = (e: maplibregl.MapLayerMouseEvent) => {
        const id = e.features?.[0]?.properties?.id as string | undefined;
        const match = potholesRef.current.find((item) => item.id === id);
        if (match) onSelectRef.current(match);
      };

      const handleHover = (e: maplibregl.MapLayerMouseEvent) => {
        const id = e.features?.[0]?.properties?.id as string | undefined;
        const match = potholesRef.current.find((item) => item.id === id);
        if (match) {
          map.getCanvas().style.cursor = 'pointer';
          setHovered({ p: match, x: e.point.x, y: e.point.y });
        }
      };

      map.on('click', 'potholes-3d-columns', handleFeatureClick);
      map.on('click', 'potholes-circles', handleFeatureClick);
      map.on('mousemove', 'potholes-3d-columns', handleHover);
      map.on('mousemove', 'potholes-circles', handleHover);
      map.on('mouseleave', 'potholes-3d-columns', () => {
        map.getCanvas().style.cursor = '';
        setHovered(null);
      });
      map.on('mouseleave', 'potholes-circles', () => {
        map.getCanvas().style.cursor = '';
        setHovered(null);
      });

      // Clicking empty road drops an accurate GPS coordinate inspector pin
      map.on('click', (e) => {
        const feats = map.queryRenderedFeatures(e.point, {
          layers: ['potholes-3d-columns', 'potholes-circles'],
        });
        if (feats.length > 0) return;
        const { lat, lng } = e.lngLat;
        setClicked({ lat, lon: lng, classification: null, loading: false });
        if (pinMarkerRef.current) {
          pinMarkerRef.current.setLngLat([lng, lat]);
        } else {
          const el = document.createElement('div');
          el.className = 'gps-pin-dot';
          pinMarkerRef.current = new maplibregl.Marker({ element: el })
            .setLngLat([lng, lat])
            .addTo(map);
        }
      });
    });

    mapRef.current = map;
    return () => {
      userMarkerRef.current = null;
      pinMarkerRef.current = null;
      map.remove();
      mapRef.current = null;
    };
  }, [theme, basemap]);

  useEffect(() => {
    const map = mapRef.current;
    if (!map) return;
    (map.getSource('potholes-ext') as maplibregl.GeoJSONSource | undefined)?.setData(extrusionGeoJson);
    (map.getSource('potholes-pts') as maplibregl.GeoJSONSource | undefined)?.setData(pointGeoJson);
    (map.getSource('potholes-dir-lines') as maplibregl.GeoJSONSource | undefined)?.setData(directionLineGeoJson);
    (map.getSource('potholes-dir-arrows') as maplibregl.GeoJSONSource | undefined)?.setData(directionArrowGeoJson);
  }, [extrusionGeoJson, pointGeoJson, directionLineGeoJson, directionArrowGeoJson]);

  useEffect(() => {
    const map = mapRef.current;
    if (!map) return;
    (map.getSource('user-acc') as maplibregl.GeoJSONSource | undefined)?.setData(userAccuracyGeoJson);
    if (userFix) {
      if (userMarkerRef.current) {
        userMarkerRef.current.setLngLat([userFix.lon, userFix.lat]);
      } else {
        const el = document.createElement('div');
        el.className = 'user-gps-pulse';
        userMarkerRef.current = new maplibregl.Marker({ element: el })
          .setLngLat([userFix.lon, userFix.lat])
          .addTo(map);
      }
    }
  }, [userFix, userAccuracyGeoJson]);

  useEffect(() => {
    const map = mapRef.current;
    if (!map) return;
    if (map.getLayer('potholes-dir-line')) {
      map.setLayoutProperty('potholes-dir-line', 'visibility', showHeading ? 'visible' : 'none');
    }
    if (map.getLayer('potholes-dir-arrow')) {
      map.setLayoutProperty('potholes-dir-arrow', 'visibility', showHeading ? 'visible' : 'none');
    }
  }, [showHeading]);

  useEffect(() => {
    const map = mapRef.current;
    if (!map) return;
    if (map.getLayer('potholes-3d-columns')) {
      map.setLayoutProperty('potholes-3d-columns', 'visibility', is3D ? 'visible' : 'none');
    }
    map.easeTo({ pitch: is3D ? 55 : 0, bearing: is3D ? -18 : 0, duration: 500 });
  }, [is3D]);

  useEffect(() => {
    const map = mapRef.current;
    if (!map || !map.getLayer('potholes-heat')) return;
    map.setLayoutProperty('potholes-heat', 'visibility', showHeatmap ? 'visible' : 'none');
  }, [showHeatmap]);

  useEffect(() => {
    const map = mapRef.current;
    if (!map || !focusPothole) return;
    map.flyTo({
      center: [focusPothole.lon, focusPothole.lat],
      zoom: 17.5,
      pitch: is3D ? 62 : 0,
      speed: 1.3,
    });
  }, [focusPothole]);

  const locateMe = () => {
    if (!navigator.geolocation) {
      onToast('Browser geolocation is not supported on this device.', 'danger');
      return;
    }
    setLocating(true);
    navigator.geolocation.getCurrentPosition(
      async (pos) => {
        const rawLat = pos.coords.latitude;
        const rawLon = pos.coords.longitude;
        let lat = rawLat;
        let lon = rawLon;
        let snappedNote = '';
        try {
          const snap = await api.snapToRoad(token, rawLat, rawLon);
          if (snap.snapped) {
            lat = snap.lat;
            lon = snap.lon;
            snappedNote = ` · snapped to ${snap.road_name ?? 'road'} (${snap.distance_m.toFixed(1)} m)`;
          }
        } catch {
          // Keep honest raw GPS fix if snapping service unreachable
        }
        const fix: UserFix = {
          lat,
          lon,
          accuracy: pos.coords.accuracy,
          heading: pos.coords.heading,
        };
        setUserFix(fix);
        setLocating(false);
        mapRef.current?.flyTo({ center: [fix.lon, fix.lat], zoom: 17.5, pitch: is3D ? 50 : 0, speed: 1.2 });
        onToast(`GPS locked (±${fix.accuracy.toFixed(0)} m)${snappedNote}`, 'success');
      },
      (err) => {
        setLocating(false);
        onToast(`GPS error: ${err.message}`, 'warning');
      },
      { enableHighAccuracy: true, timeout: 10000, maximumAge: 0 },
    );
  };

  const fitAll = () => {
    const map = mapRef.current;
    if (!map || potholes.length === 0) return;
    const bounds = new maplibregl.LngLatBounds();
    potholes.forEach((p) => bounds.extend([p.lon, p.lat]));
    map.fitBounds(bounds, { padding: 80, pitch: is3D ? 54 : 0, maxZoom: 16.5, duration: 700 });
  };

  const copyCoords = async (lat: number, lon: number, key: string) => {
    const txt = `${lat.toFixed(6)}, ${lon.toFixed(6)}`;
    try {
      await navigator.clipboard.writeText(txt);
      setCopiedKey(key);
      onToast(`Copied ${txt}`, 'success');
      setTimeout(() => setCopiedKey(null), 1500);
    } catch {
      onToast('Clipboard blocked by browser.', 'warning');
    }
  };

  const classifyClicked = async () => {
    if (!clicked) return;
    setClicked((c) => (c ? { ...c, loading: true } : null));
    try {
      const snap = await api.snapToRoad(token, clicked.lat, clicked.lon);
      const targetLat = snap.snapped ? snap.lat : clicked.lat;
      const targetLon = snap.snapped ? snap.lon : clicked.lon;
      if (snap.snapped) {
        pinMarkerRef.current?.setLngLat([targetLon, targetLat]);
      }
      const res = await api.classifyLocation(token, targetLat, targetLon, snap.road_name ?? undefined, true);
      setClicked({
        lat: targetLat,
        lon: targetLon,
        classification: res,
        loading: false,
      });
      if (snap.snapped) {
        onToast(`Snapped to road (${snap.distance_m.toFixed(1)} m shift)`, 'success');
      }
    } catch (e) {
      setClicked((c) => (c ? { ...c, loading: false } : null));
      onToast(e instanceof Error ? e.message : 'Classification failed.', 'danger');
    }
  };

  const hoveredMeta = hovered ? roadClassMeta(roadClasses, hovered.p.road_class) : null;

  return (
    <div className="map-wrap">
      <div ref={containerRef} style={{ width: '100%', height: '100%' }} />

      {/* Top HUD */}
      <div className="map-hud">
        <span className="badge badge-primary">
          <Layers size={12} />
          {GOOGLE_KEY_PRESENT ? 'Google 3D Key Ready' : 'Live 3D Engine'}
        </span>
        <span className="badge badge-neutral">
          {potholes.length} zone{potholes.length === 1 ? '' : 's'}
        </span>

        <div className="segmented">
          <button
            className={`seg-btn ${colorMode === 'road' ? 'active' : ''}`}
            onClick={() => setColorMode('road')}
          >
            Road Type
          </button>
          <button
            className={`seg-btn ${colorMode === 'status' ? 'active' : ''}`}
            onClick={() => setColorMode('status')}
          >
            Status
          </button>
        </div>

        <select
          className="select map-select"
          value={basemap}
          onChange={(e) => setBasemap(e.target.value as BasemapMode)}
          aria-label="Basemap style"
        >
          <option value="street">Clean Street</option>
          <option value="liberty3d">3D City Buildings</option>
          <option value="satellite">Satellite View</option>
        </select>

        <button className="btn map-btn" onClick={() => setIs3D((v) => !v)}>
          <Compass size={14} /> {is3D ? '2D' : '3D'}
        </button>
        <button className={`btn map-btn ${showHeatmap ? 'btn-primary' : ''}`} onClick={() => setShowHeatmap((v) => !v)}>
          <Flame size={14} /> Heatmap
        </button>
        <button
          className={`btn map-btn ${showHeading ? 'btn-primary' : ''}`}
          onClick={() => setShowHeading((v) => !v)}
          title="Show optional recorded heading arrows near markers"
        >
          Heading
        </button>
        <button className="btn map-btn" onClick={locateMe} disabled={locating}>
          <Crosshair size={14} className={locating ? 'spin' : ''} /> {locating ? 'Locating…' : 'My GPS'}
        </button>
      </div>

      {/* Hover Tooltip */}
      {hovered && hoveredMeta && (
        <div
          className="map-tooltip"
          style={{
            left: Math.min(hovered.x + 14, (containerRef.current?.clientWidth ?? 800) - 250),
            top: Math.max(hovered.y - 10, 62),
            borderLeftColor: hoveredMeta.color,
          }}
        >
          <div style={{ display: 'flex', justifyContent: 'space-between', gap: 8, alignItems: 'center' }}>
            <strong style={{ fontSize: 12 }}>{hoveredMeta.label}</strong>
            <span className="road-dot-pill" style={{ background: hoveredMeta.color }}>
              {hoveredMeta.short_label}
            </span>
          </div>
          {hovered.p.road_name && (
            <div style={{ fontSize: 11, fontWeight: 600, marginTop: 2 }}>{hovered.p.road_name}</div>
          )}
          <div style={{ fontSize: 11, color: 'var(--muted)', marginTop: 3 }}>
            {STATUS_LABELS[hovered.p.status]} · {hovered.p.severity} · {hovered.p.report_count} reports
          </div>
          <div className="mono" style={{ fontSize: 10.5, marginTop: 3 }}>
            {hovered.p.lat.toFixed(6)}, {hovered.p.lon.toFixed(6)}
          </div>
        </div>
      )}

      {/* User live GPS readout */}
      {userFix && (
        <div className="gps-readout">
          <span className="live-dot live-blue" />
          <span className="mono">
            {userFix.lat.toFixed(6)}, {userFix.lon.toFixed(6)} (±{userFix.accuracy.toFixed(0)} m)
          </span>
          <button
            className="icon-btn"
            title="Copy GPS"
            onClick={() => copyCoords(userFix.lat, userFix.lon, 'user')}
          >
            {copiedKey === 'user' ? <Check size={12} /> : <Copy size={12} />}
          </button>
        </div>
      )}

      {/* Clicked Coordinate Inspector */}
      {clicked && (
        <div className="pin-inspector card">
          <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', gap: 8 }}>
            <strong style={{ fontSize: 12, display: 'flex', alignItems: 'center', gap: 5 }}>
              <MapPin size={13} color="var(--primary)" /> GPS Inspector
            </strong>
            <button
              className="icon-btn"
              onClick={() => {
                setClicked(null);
                pinMarkerRef.current?.remove();
                pinMarkerRef.current = null;
              }}
              aria-label="Close GPS inspector"
            >
              <X size={13} />
            </button>
          </div>
          <div className="mono" style={{ fontSize: 11.5 }}>
            {clicked.lat.toFixed(6)}, {clicked.lon.toFixed(6)}
          </div>
          <div style={{ display: 'flex', gap: 6, flexWrap: 'wrap' }}>
            <button className="btn btn-sm" onClick={() => copyCoords(clicked.lat, clicked.lon, 'pin')}>
              {copiedKey === 'pin' ? <Check size={12} /> : <Copy size={12} />} Copy
            </button>
            <a
              className="btn btn-sm"
              href={`https://www.google.com/maps?q=${clicked.lat},${clicked.lon}`}
              target="_blank"
              rel="noreferrer"
            >
              <ExternalLink size={12} /> Maps
            </a>
            <button className="btn btn-sm btn-primary" onClick={classifyClicked} disabled={clicked.loading}>
              <Sparkles size={12} /> {clicked.loading ? 'Checking…' : 'Classify Road'}
            </button>
          </div>
          {clicked.classification && (
            <div className="classify-mini" style={{ borderLeftColor: clicked.classification.road_color }}>
              <div style={{ fontWeight: 700, fontSize: 11.5 }}>
                {clicked.classification.road_label}
                {clicked.classification.road_name ? ` — ${clicked.classification.road_name}` : ''}
              </div>
              <div style={{ fontSize: 10.5, color: 'var(--muted)' }}>
                Dept: {clicked.classification.department_name} · Source: {clicked.classification.classification_source}
              </div>
            </div>
          )}
        </div>
      )}

      {/* Interactive Road-Type Colour Legend */}
      <div className="map-legend">
        <button
          className={`legend-chip ${activeRoadClass === 'all' ? 'active' : ''}`}
          onClick={() => onRoadClassChange('all')}
        >
          All
        </button>
        {roadClasses.map((rc) => (
          <button
            key={rc.key}
            className={`legend-chip ${activeRoadClass === rc.key ? 'active' : ''}`}
            onClick={() => onRoadClassChange(activeRoadClass === rc.key ? 'all' : rc.key)}
            title={`${rc.label} — ${rc.department_name}`}
          >
            <span className="swatch" style={{ background: rc.color }} />
            {rc.short_label}
          </button>
        ))}
      </div>

      {/* Bottom-right camera controls */}
      <div className="map-controls">
        <button className="btn map-btn" onClick={fitAll} title="Fit all potholes">
          <Maximize2 size={14} /> Fit
        </button>
        <button
          className="btn map-btn"
          title="Reset north & pitch"
          onClick={() => mapRef.current?.easeTo({ bearing: 0, pitch: is3D ? 58 : 0, duration: 450 })}
        >
          <RotateCcw size={14} /> Reset
        </button>
      </div>
    </div>
  );
}
