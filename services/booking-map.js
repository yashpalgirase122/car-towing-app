/**
 * CAR TOWING APP - Interactive Booking Location, Geocoding & Route Map Module
 * ---------------------------------------------------------------------------
 * Uses Leaflet.js + OpenStreetMap tiles, Nominatim geocoding, and OSRM routing.
 * Fails gracefully when offline or if Leaflet fails to load; never fabricates
 * coordinates, distances, or travel durations.
 */
(() => {
  'use strict';

  const NOMINATIM_SEARCH_URL = 'https://nominatim.openstreetmap.org/search';
  const NOMINATIM_REVERSE_URL = 'https://nominatim.openstreetmap.org/reverse';
  const OSRM_ROUTE_URL = 'https://router.project-osrm.org/route/v1/driving';
  const DEFAULT_CENTER = [19.065, 72.92];
  const DEFAULT_ZOOM = 11;
  const SERVICE_AREA_ERROR = 'Sorry! CAR TOWING APP currently provides pickup services only in Mumbai City and Navi Mumbai.';

  // Geographic boundaries derived from OpenStreetMap municipal polygons for Mumbai & Navi Mumbai
  const SERVICE_AREA_ZONES = [
    {
      id: 'mumbai',
      label: 'Mumbai City',
      polygon: [[19.22447,72.77601],[19.21527,72.78164],[19.2064,72.7794],[19.20308,72.78591],[19.20056,72.78239],[19.19366,72.78235],[19.19653,72.79676],[19.17219,72.79406],[19.16651,72.78613],[19.16797,72.78177],[19.16464,72.78073],[19.16124,72.78382],[19.15792,72.78156],[19.1491,72.78899],[19.12949,72.78706],[19.13088,72.7946],[19.13564,72.79667],[19.14094,72.79411],[19.13972,72.79848],[19.14545,72.80426],[19.14052,72.802],[19.12083,72.81918],[19.09648,72.82624],[19.08731,72.82602],[19.08391,72.82385],[19.08567,72.82252],[19.08117,72.82363],[19.08223,72.82163],[19.07928,72.82353],[19.07864,72.81979],[19.06481,72.82284],[19.0644,72.81778],[19.06357,72.82229],[19.05892,72.8205],[19.05497,72.8239],[19.04288,72.81757],[19.04039,72.82253],[19.04915,72.83302],[19.04843,72.83813],[19.0339,72.83782],[19.02251,72.83134],[19.018,72.82052],[19.0267,72.8149],[19.0165,72.81782],[19.00989,72.81221],[19.0008,72.81023],[18.99275,72.81279],[18.98807,72.80958],[18.98702,72.81332],[18.98221,72.81265],[18.98025,72.8098],[18.98307,72.80862],[18.98019,72.80945],[18.97733,72.80421],[18.95905,72.79947],[18.9489,72.79168],[18.93933,72.79408],[18.94724,72.79797],[18.95515,72.80842],[18.95048,72.81767],[18.94146,72.82344],[18.93296,72.82313],[18.92536,72.81796],[18.91958,72.82551],[18.9196,72.82094],[18.91631,72.82197],[18.91782,72.8189],[18.91982,72.82072],[18.91836,72.81674],[18.91314,72.8155],[18.91166,72.81198],[18.91469,72.80855],[18.92134,72.81436],[18.90817,72.804],[18.89216,72.80811],[18.90226,72.81882],[18.90751,72.818],[18.91081,72.82233],[18.90761,72.82528],[18.92313,72.8342],[18.92032,72.83934],[18.9253,72.84445],[18.92131,72.84006],[18.92604,72.84055],[18.92625,72.83798],[18.92767,72.84038],[18.92812,72.83627],[18.9333,72.84096],[18.92906,72.8442],[18.95407,72.84687],[18.95767,72.8507],[18.95797,72.84797],[18.96588,72.85003],[18.9665,72.85362],[18.97293,72.84895],[18.97234,72.85364],[18.97533,72.85587],[18.97997,72.85028],[18.97835,72.85769],[18.9816,72.8612],[18.99278,72.85645],[18.99532,72.862],[19.00211,72.86109],[19.00866,72.88374],[18.99927,72.8857],[19.00143,72.89552],[18.99921,72.89159],[18.99557,72.89178],[18.99771,72.90285],[18.99249,72.90446],[18.99804,72.90487],[18.99784,72.91947],[19.02795,72.95874],[19.04341,72.96386],[19.09645,72.96102],[19.12243,72.97006],[19.13114,72.96635],[19.13453,72.96131],[19.15266,72.97566],[19.17036,72.98175],[19.1742,72.97425],[19.17276,72.96902],[19.17791,72.96803],[19.17893,72.9598],[19.1887,72.94977],[19.18897,72.93985],[19.20186,72.94116],[19.21601,72.92506],[19.21617,72.91721],[19.20826,72.91346],[19.2076,72.91017],[19.21047,72.90745],[19.21687,72.90824],[19.23072,72.91507],[19.23967,72.90553],[19.24732,72.9058],[19.24981,72.88854],[19.26044,72.87611],[19.26114,72.86885],[19.26851,72.86261],[19.26948,72.85005],[19.26651,72.83944],[19.2619,72.83644],[19.25376,72.83966],[19.24497,72.8272],[19.24737,72.81625],[19.26227,72.79972],[19.26144,72.78993],[19.26485,72.78372],[19.2374,72.77867],[19.23083,72.78059],[19.22447,72.77601]],
    },
    {
      id: 'navi-mumbai',
      label: 'Navi Mumbai',
      polygon: [[19.06394,72.97789],[19.05947,72.99159],[19.0476,72.99817],[19.02859,73.00385],[19.01695,73.00046],[19.00083,73.00265],[18.99845,73.01619],[19.00205,73.01989],[19.00254,73.03189],[19.00848,73.04399],[19.01817,73.0479],[19.04353,73.0493],[19.0539,73.04378],[19.05891,73.04631],[19.06795,73.04367],[19.08678,73.04616],[19.08767,73.0487],[19.1015,73.04753],[19.10377,73.04565],[19.10117,73.0414],[19.10701,73.03913],[19.10705,73.03638],[19.13386,73.03602],[19.15293,73.01634],[19.17545,73.01398],[19.18436,73.01027],[19.18753,73.00507],[19.1868,72.99939],[19.18947,72.99795],[19.18273,72.99513],[19.17677,72.98502],[19.16351,72.98199],[19.10563,72.97854],[19.09702,72.98342],[19.07938,72.98687],[19.06394,72.97789]],
    },
  ];

  function pointInPolygon(lat, lng, ring) {
    let inside = false;
    for (let i = 0, j = ring.length - 1; i < ring.length; j = i++) {
      const yi = ring[i][0];
      const xi = ring[i][1];
      const yj = ring[j][0];
      const xj = ring[j][1];
      const intersect = (yi > lat) !== (yj > lat) && lng < ((xj - xi) * (lat - yi)) / ((yj - yi) || 1e-12) + xi;
      if (intersect) inside = !inside;
    }
    return inside;
  }

  function getServiceAreaMatch(rawCoords) {
    const coords = normalizeCoords(rawCoords);
    if (!coords) {
      return { allowed: false, zoneId: null, zoneLabel: null };
    }
    for (const zone of SERVICE_AREA_ZONES) {
      if (pointInPolygon(coords.lat, coords.lng, zone.polygon)) {
        return { allowed: true, zoneId: zone.id, zoneLabel: zone.label };
      }
    }
    return { allowed: false, zoneId: null, zoneLabel: null };
  }

  function isInsideServiceArea(rawCoords) {
    return getServiceAreaMatch(rawCoords).allowed;
  }

  function normalizeCoords(coords) {
    if (!coords || typeof coords !== 'object') return null;
    const lat = Number(coords.lat);
    const lng = Number(coords.lng);
    if (!Number.isFinite(lat) || !Number.isFinite(lng)) return null;
    if (lat < -90 || lat > 90 || lng < -180 || lng > 180) return null;
    return {
      lat: Number(lat.toFixed(6)),
      lng: Number(lng.toFixed(6)),
    };
  }

  function stripCoordsSuffix(text) {
    return String(text || '')
      .trim()
      .replace(/\s*\((-?\d+(?:\.\d+)?),\s*(-?\d+(?:\.\d+)?)\)\s*$/, '')
      .trim();
  }

  function parseLocationWithCoords(raw) {
    const text = String(raw || '').trim();
    const match = text.match(/^(.*?)\s*\((-?\d+(?:\.\d+)?),\s*(-?\d+(?:\.\d+)?)\)\s*$/);
    if (!match) {
      return { address: text, coords: null };
    }
    const coords = normalizeCoords({ lat: Number(match[2]), lng: Number(match[3]) });
    if (!coords) {
      return { address: text, coords: null };
    }
    return {
      address: match[1].trim() || text,
      coords,
    };
  }

  function formatLocationWithCoords(address, coords) {
    const clean = stripCoordsSuffix(address);
    const valid = normalizeCoords(coords);
    if (!clean) {
      return valid ? `${valid.lat.toFixed(5)}, ${valid.lng.toFixed(5)}` : '';
    }
    if (!valid) return clean;
    return `${clean} (${valid.lat.toFixed(5)}, ${valid.lng.toFixed(5)})`;
  }

  function formatRouteMetrics(distanceMeters, durationSeconds) {
    const dist = Number(distanceMeters);
    const dur = Number(durationSeconds);
    if (!Number.isFinite(dist) || dist <= 0 || !Number.isFinite(dur) || dur < 0) {
      return null;
    }
    const km = (dist / 1000).toFixed(1);
    const mins = Math.max(1, Math.round(dur / 60));
    return {
      distanceMeters: dist,
      durationSeconds: dur,
      distanceText: `${km} km`,
      durationText: `~${mins} min`,
      combinedText: `${km} km (~${mins} min)`,
    };
  }

  function escapePopupText(str) {
    return String(str || '')
      .replace(/&/g, '&amp;')
      .replace(/</g, '&lt;')
      .replace(/>/g, '&gt;')
      .replace(/"/g, '&quot;')
      .replace(/'/g, '&#39;');
  }

  function formatNominatimDisplayName(result) {
    if (!result) return '';
    const addr = result.address || {};
    const parts = [
      result.name && result.name !== addr.road ? result.name : null,
      [addr.house_number, addr.road].filter(Boolean).join(' ') || addr.pedestrian || addr.highway,
      addr.suburb || addr.neighbourhood,
      addr.city || addr.town || addr.village || addr.county,
      addr.state,
    ].filter(Boolean);
    if (parts.length > 0) {
      return [...new Set(parts)].slice(0, 3).join(', ');
    }
    const raw = String(result.display_name || '').split(',').map((s) => s.trim()).filter(Boolean);
    return raw.slice(0, 3).join(', ');
  }

  async function geocodeAddress(query, fetchImpl = globalThis.fetch) {
    const clean = stripCoordsSuffix(query);
    if (clean.length < 3) {
      throw new Error('Please enter at least 3 characters to search for a location.');
    }
    if (typeof fetchImpl !== 'function') {
      throw new Error('Location search is unavailable in this environment.');
    }
    const url = `${NOMINATIM_SEARCH_URL}?format=jsonv2&limit=1&addressdetails=1&q=${encodeURIComponent(clean)}`;
    const res = await fetchImpl(url, {
      headers: { Accept: 'application/json' },
    });
    if (!res.ok) {
      throw new Error(`Location lookup service returned HTTP ${res.status}. Please try again or tap the map.`);
    }
    const rows = await res.json();
    if (!Array.isArray(rows) || rows.length === 0) {
      throw new Error('Address not found. Try adding a city or landmark, or tap the map to place the pin.');
    }
    const first = rows[0];
    const coords = normalizeCoords({ lat: first.lat, lng: first.lon });
    if (!coords) {
      throw new Error('Geocoder returned invalid coordinates.');
    }
    return {
      coords,
      label: formatNominatimDisplayName(first) || clean,
    };
  }

  async function reverseGeocodeCoords(coords, fetchImpl = globalThis.fetch) {
    const valid = normalizeCoords(coords);
    if (!valid) return null;
    if (typeof fetchImpl !== 'function') return null;
    const url = `${NOMINATIM_REVERSE_URL}?format=jsonv2&lat=${encodeURIComponent(valid.lat)}&lon=${encodeURIComponent(valid.lng)}`;
    const res = await fetchImpl(url, {
      headers: { Accept: 'application/json' },
    });
    if (!res.ok) return null;
    const data = await res.json();
    return formatNominatimDisplayName(data) || null;
  }

  async function fetchOsrmRoute(pickupCoords, dropCoords, fetchImpl = globalThis.fetch) {
    const p = normalizeCoords(pickupCoords);
    const d = normalizeCoords(dropCoords);
    if (!p || !d) return null;
    if (typeof fetchImpl !== 'function') {
      throw new Error('Routing service is unavailable in this environment.');
    }
    const url = `${OSRM_ROUTE_URL}/${p.lng},${p.lat};${d.lng},${d.lat}?overview=full&geometries=geojson`;
    const res = await fetchImpl(url, {
      headers: { Accept: 'application/json' },
    });
    if (!res.ok) {
      throw new Error(`Routing service returned HTTP ${res.status}.`);
    }
    const data = await res.json();
    const route = Array.isArray(data?.routes) ? data.routes[0] : null;
    if (!route || data?.code !== 'Ok') {
      throw new Error('No drivable route was returned for these two points.');
    }
    const metrics = formatRouteMetrics(route.distance, route.duration);
    if (!metrics) {
      throw new Error('Routing service returned incomplete distance/duration metrics.');
    }
    const rawCoords = Array.isArray(route.geometry?.coordinates) ? route.geometry.coordinates : [];
    const latLngs = rawCoords
      .filter((pt) => Array.isArray(pt) && pt.length >= 2 && Number.isFinite(Number(pt[1])) && Number.isFinite(Number(pt[0])))
      .map((pt) => [Number(pt[1]), Number(pt[0])]);
    if (latLngs.length < 2) {
      throw new Error('Routing service returned no polyline geometry.');
    }
    return {
      ...metrics,
      coordinates: latLngs,
    };
  }

  function createDriverPinIcon(L) {
    return L.divIcon({
      className: 'booking-map-pin-wrap is-driver',
      iconSize: [34, 42],
      iconAnchor: [17, 42],
      popupAnchor: [0, -36],
      html: `<div class="booking-map-pin" style="--pin-color:#ff6b1a" aria-label="Driver marker">
        <svg viewBox="0 0 34 42" width="34" height="42" aria-hidden="true">
          <path d="M17 1C8.7 1 2 7.7 2 16c0 10.6 15 24.5 15 24.5S32 26.6 32 16C32 7.7 25.3 1 17 1Z" fill="#ff6b1a" stroke="#0b162c" stroke-width="2.5"/>
          <circle cx="17" cy="15.5" r="8.5" fill="#ffffff"/>
          <text x="17" y="19" text-anchor="middle" font-family="system-ui,sans-serif" font-size="11" font-weight="800" fill="#0b162c">T</text>
        </svg>
      </div>`,
    });
  }

  function createCurrentGpsIcon(L) {
    return L.divIcon({
      className: 'booking-gps-dot-wrap',
      iconSize: [22, 22],
      iconAnchor: [11, 11],
      popupAnchor: [0, -12],
      html: '<div class="booking-gps-dot" aria-label="Your current GPS location"></div>',
    });
  }

  function formatGeolocationError(geoErr, contextLabel = 'location') {
    if (geoErr && geoErr.code === 1) {
      return `GPS permission denied for ${contextLabel}. Allow location access in your browser or enter location manually.`;
    }
    if (geoErr && geoErr.code === 2) {
      return `GPS signal unavailable for ${contextLabel}. Ensure device location services are turned on.`;
    }
    if (geoErr && geoErr.code === 3) {
      return `GPS request timed out for ${contextLabel}. Please try again or enter location manually.`;
    }
    return `Unable to read GPS ${contextLabel}. Please try again.`;
  }

  function isSecureGeolocationContext() {
    if (typeof window === 'undefined') return true;
    if (typeof window.isSecureContext === 'boolean') return window.isSecureContext;
    const proto = String(window.location?.protocol || '');
    const host = String(window.location?.hostname || '');
    return proto === 'https:' || host === 'localhost' || host === '127.0.0.1';
  }

  function createPinIcon(L, type) {
    const isPickup = type === 'pickup';
    const color = isPickup ? '#16a34a' : '#dc2626';
    const letter = isPickup ? 'P' : 'D';
    return L.divIcon({
      className: `booking-map-pin-wrap is-${type}`,
      iconSize: [34, 42],
      iconAnchor: [17, 42],
      popupAnchor: [0, -36],
      html: `<div class="booking-map-pin" style="--pin-color:${color}" aria-label="${isPickup ? 'Pickup marker' : 'Drop marker'}">
        <svg viewBox="0 0 34 42" width="34" height="42" aria-hidden="true">
          <path d="M17 1C8.7 1 2 7.7 2 16c0 10.6 15 24.5 15 24.5S32 26.6 32 16C32 7.7 25.3 1 17 1Z" fill="${color}" stroke="#ffffff" stroke-width="2.5"/>
          <circle cx="17" cy="15.5" r="8.5" fill="#ffffff"/>
          <text x="17" y="19" text-anchor="middle" font-family="system-ui,sans-serif" font-size="11" font-weight="800" fill="${color}">${letter}</text>
        </svg>
      </div>`,
    });
  }

  function createController() {
    let map = null;
    let routeLayer = null;
    let serviceAreaLayers = [];
    let markers = { pickup: null, drop: null, customerGps: null };
    let activePinTarget = 'pickup';
    let initialized = false;
    let mapAvailable = false;
    let tileErrors = 0;
    let tilesLoaded = 0;
    let routeRequestId = 0;
    let suppressInputSync = false;

    const state = {
      pickup: { address: '', coords: null, inServiceArea: false, zoneLabel: null },
      drop: { address: '', coords: null },
      customerGps: null,
      route: null,
    };

    const el = (id) => (typeof document !== 'undefined' ? document.getElementById(id) : null);

    function setMapStatus(message = '', tone = 'info') {
      const statusEl = el('booking-map-status');
      if (!statusEl) return;
      if (!message) {
        statusEl.hidden = true;
        statusEl.textContent = '';
        statusEl.className = 'booking-map-status';
        return;
      }
      statusEl.textContent = message;
      statusEl.className = `booking-map-status is-${tone}`;
      statusEl.hidden = false;
    }

    function updateCoordPill(type) {
      const pill = el(type === 'pickup' ? 'pickup-coord-pill' : 'drop-coord-pill');
      if (!pill) return;
      const coords = state[type].coords;
      if (type === 'pickup' && coords && !state.pickup.inServiceArea) {
        pill.textContent = `Outside service area (${coords.lat.toFixed(5)}, ${coords.lng.toFixed(5)}) — Mumbai City & Navi Mumbai only`;
        pill.classList.remove('is-pinned');
        pill.classList.add('is-outside');
        return;
      }
      pill.classList.remove('is-outside');
      if (coords) {
        const zoneSuffix = type === 'pickup' && state.pickup.zoneLabel ? ` • ${state.pickup.zoneLabel}` : '';
        pill.textContent = `Pinned: ${coords.lat.toFixed(5)}, ${coords.lng.toFixed(5)}${zoneSuffix}`;
        pill.classList.add('is-pinned');
      } else {
        pill.textContent = type === 'pickup'
          ? 'Not pinned yet — locate an address in Mumbai City or Navi Mumbai'
          : 'Not pinned yet — click Locate or tap map (any destination allowed)';
        pill.classList.remove('is-pinned');
      }
    }

    function setPickupValidationMessage(message = '') {
      const inputEl = el('pickup-input');
      const errEl = el('pickup-error');
      if (message) {
        if (errEl) errEl.textContent = message;
        if (inputEl) {
          inputEl.classList.add('user-invalid-fallback');
          inputEl.setAttribute('aria-invalid', 'true');
        }
      } else {
        if (errEl) errEl.textContent = 'Please enter a pickup location (at least 3 characters).';
        if (inputEl) {
          inputEl.classList.remove('user-invalid-fallback');
          inputEl.setAttribute('aria-invalid', 'false');
        }
      }
    }

    function renderRouteSummary() {
      const summaryEl = el('booking-route-summary');
      const distEl = el('route-distance-value');
      const durEl = el('route-duration-value');
      if (!summaryEl || !distEl || !durEl) return;

      if (state.route) {
        distEl.textContent = state.route.distanceText;
        durEl.textContent = state.route.durationText;
        summaryEl.hidden = false;
      } else {
        distEl.textContent = '-';
        durEl.textContent = '-';
        summaryEl.hidden = true;
      }
    }

    function clearRouteVisuals() {
      state.route = null;
      if (routeLayer && map) {
        map.removeLayer(routeLayer);
        routeLayer = null;
      }
      renderRouteSummary();
    }

    function setActivePinTarget(target) {
      activePinTarget = target === 'drop' ? 'drop' : 'pickup';
      const pickupBtn = el('btn-map-target-pickup');
      const dropBtn = el('btn-map-target-drop');
      if (pickupBtn) {
        const isPickup = activePinTarget === 'pickup';
        pickupBtn.classList.toggle('is-active', isPickup);
        pickupBtn.setAttribute('aria-pressed', String(isPickup));
      }
      if (dropBtn) {
        const isDrop = activePinTarget === 'drop';
        dropBtn.classList.toggle('is-active', isDrop);
        dropBtn.setAttribute('aria-pressed', String(isDrop));
      }
    }

    function fitMapBounds() {
      if (!map || !window.L) return;
      const pts = [];
      if (state.pickup.coords) pts.push([state.pickup.coords.lat, state.pickup.coords.lng]);
      if (state.drop.coords) pts.push([state.drop.coords.lat, state.drop.coords.lng]);

      if (routeLayer && typeof routeLayer.getBounds === 'function') {
        const bounds = routeLayer.getBounds();
        if (bounds.isValid()) {
          map.fitBounds(bounds, { padding: [36, 36], maxZoom: 15 });
          return;
        }
      }
      if (pts.length === 2) {
        map.fitBounds(window.L.latLngBounds(pts), { padding: [42, 42], maxZoom: 15 });
      } else if (pts.length === 1) {
        map.setView(pts[0], 14, { animate: true });
      } else if (serviceAreaLayers.length > 0) {
        const groupBounds = window.L.featureGroup(serviceAreaLayers).getBounds();
        if (groupBounds.isValid()) {
          map.fitBounds(groupBounds, { padding: [20, 20], maxZoom: 12 });
        }
      }
    }

    function syncCustomerGpsMarker() {
      if (!map || !window.L) return;
      const gps = state.customerGps;
      if (!gps) {
        if (markers.customerGps) {
          map.removeLayer(markers.customerGps);
          markers.customerGps = null;
        }
        return;
      }
      const popupHtml = `<div class="booking-popup"><strong>Your GPS Position</strong><small>${gps.lat.toFixed(5)}, ${gps.lng.toFixed(5)}</small></div>`;
      if (!markers.customerGps) {
        markers.customerGps = window.L.marker([gps.lat, gps.lng], {
          icon: createCurrentGpsIcon(window.L),
          interactive: true,
          zIndexOffset: 200,
        }).addTo(map);
        markers.customerGps.bindPopup(popupHtml);
      } else {
        markers.customerGps.setLatLng([gps.lat, gps.lng]);
        markers.customerGps.setPopupContent(popupHtml);
      }
    }

    function syncMarker(type, { openPopup = false } = {}) {
      updateCoordPill(type);
      if (!map || !window.L) return;

      const coords = state[type].coords;
      if (!coords) {
        if (markers[type]) {
          map.removeLayer(markers[type]);
          markers[type] = null;
        }
        return;
      }

      const labelTitle = type === 'pickup' ? 'Pickup Location' : 'Drop Location';
      const displayAddr = stripCoordsSuffix(state[type].address) || `${coords.lat.toFixed(5)}, ${coords.lng.toFixed(5)}`;
      const popupHtml = `<div class="booking-popup"><strong>${labelTitle}</strong><span>${escapePopupText(displayAddr)}</span><small>${coords.lat.toFixed(5)}, ${coords.lng.toFixed(5)}</small></div>`;

      if (!markers[type]) {
        const marker = window.L.marker([coords.lat, coords.lng], {
          icon: createPinIcon(window.L, type),
          draggable: true,
        }).addTo(map);
        marker.bindPopup(popupHtml);
        marker.on('dragend', async () => {
          const pos = marker.getLatLng();
          await applyManualMapCoords(type, { lat: pos.lat, lng: pos.lng }, { keepOpenPopup: true });
        });
        markers[type] = marker;
      } else {
        markers[type].setLatLng([coords.lat, coords.lng]);
        markers[type].setPopupContent(popupHtml);
      }

      if (openPopup) {
        markers[type].openPopup();
      }
    }

    async function refreshRoute({ preserveStatus = false } = {}) {
      const reqId = ++routeRequestId;
      clearRouteVisuals();
      if (!state.pickup.coords || !state.drop.coords) {
        fitMapBounds();
        return;
      }

      if (!preserveStatus) {
        setMapStatus('Calculating driving route...', 'info');
      }
      try {
        const route = await fetchOsrmRoute(state.pickup.coords, state.drop.coords);
        if (reqId !== routeRequestId) return;
        if (!route) return;
        state.route = route;
        if (map && window.L) {
          routeLayer = window.L.polyline(route.coordinates, {
            color: '#2563eb',
            weight: 5,
            opacity: 0.88,
            lineJoin: 'round',
          }).addTo(map);
        }
        renderRouteSummary();
        fitMapBounds();
        if (!preserveStatus) {
          setMapStatus('', 'info');
        }
      } catch {
        if (reqId !== routeRequestId) return;
        clearRouteVisuals();
        fitMapBounds();
        if (!preserveStatus) {
          setMapStatus('Route preview unavailable right now — both pinned locations are still saved.', 'warning');
        }
      }
    }

    async function applyManualMapCoords(type, rawCoords, { keepOpenPopup = false } = {}) {
      const coords = normalizeCoords(rawCoords);
      if (!coords) return;

      const inputEl = el(type === 'pickup' ? 'pickup-input' : 'drop-input');
      state[type].coords = coords;

      if (type === 'pickup') {
        const areaMatch = getServiceAreaMatch(coords);
        state.pickup.inServiceArea = areaMatch.allowed;
        state.pickup.zoneLabel = areaMatch.zoneLabel;
      }

      const existingClean = stripCoordsSuffix(inputEl?.value || '');
      const fallbackText = existingClean || `${coords.lat.toFixed(5)}, ${coords.lng.toFixed(5)}`;
      state[type].address = fallbackText;
      syncMarker(type, { openPopup: keepOpenPopup });

      let outsideErrorActive = false;
      if (type === 'pickup' && !state.pickup.inServiceArea) {
        outsideErrorActive = true;
        setPickupValidationMessage(SERVICE_AREA_ERROR);
        setMapStatus(SERVICE_AREA_ERROR, 'error');
      } else if (type === 'pickup') {
        setPickupValidationMessage('');
        setMapStatus('', 'info');
      }

      if (type === 'pickup' && state.pickup.inServiceArea && !state.drop.coords) {
        setActivePinTarget('drop');
      }

      const routePromise = refreshRoute({ preserveStatus: outsideErrorActive });

      try {
        const resolvedName = await reverseGeocodeCoords(coords);
        const stillSameCoords =
          state[type].coords &&
          state[type].coords.lat === coords.lat &&
          state[type].coords.lng === coords.lng;
        if (stillSameCoords && resolvedName) {
          state[type].address = resolvedName;
          if (inputEl) {
            suppressInputSync = true;
            inputEl.value = resolvedName;
            inputEl.dispatchEvent(new Event('input', { bubbles: true }));
            suppressInputSync = false;
          }
          syncMarker(type, { openPopup: keepOpenPopup });
        } else if (inputEl && !existingClean) {
          suppressInputSync = true;
          inputEl.value = fallbackText;
          inputEl.dispatchEvent(new Event('input', { bubbles: true }));
          suppressInputSync = false;
        }
      } catch {
        // Keep existing text / coordinate label cleanly
      }

      await routePromise;
    }

    async function locateInputAddress(type, triggerBtn = null) {
      const inputEl = el(type === 'pickup' ? 'pickup-input' : 'drop-input');
      if (!inputEl) return false;
      const query = stripCoordsSuffix(inputEl.value);
      if (query.length < 3) {
        inputEl.focus();
        setMapStatus(`Enter at least 3 characters for ${type} location before searching.`, 'error');
        return false;
      }

      const prevText = triggerBtn?.textContent;
      if (triggerBtn) {
        triggerBtn.disabled = true;
        triggerBtn.textContent = 'Locating...';
      }
      setMapStatus(`Searching ${type} location...`, 'info');

      try {
        const found = await geocodeAddress(query);
        state[type].coords = found.coords;
        state[type].address = query;

        if (type === 'pickup') {
          const areaMatch = getServiceAreaMatch(found.coords);
          state.pickup.inServiceArea = areaMatch.allowed;
          state.pickup.zoneLabel = areaMatch.zoneLabel;
          syncMarker(type, { openPopup: true });
          if (!areaMatch.allowed) {
            setPickupValidationMessage(SERVICE_AREA_ERROR);
            setMapStatus(SERVICE_AREA_ERROR, 'error');
            await refreshRoute({ preserveStatus: true });
            return false;
          }
          setPickupValidationMessage('');
          if (!state.drop.coords) {
            setActivePinTarget('drop');
          }
        } else {
          syncMarker(type, { openPopup: true });
        }

        setMapStatus('', 'info');
        await refreshRoute();
        return true;
      } catch (err) {
        state[type].coords = null;
        if (type === 'pickup') {
          state.pickup.inServiceArea = false;
          state.pickup.zoneLabel = null;
        }
        syncMarker(type);
        clearRouteVisuals();
        const errMsg = type === 'pickup'
          ? `${err?.message || 'Could not locate pickup address.'} Please select a valid pickup location in Mumbai City or Navi Mumbai.`
          : (err?.message || `Could not locate ${type} address.`);
        setMapStatus(errMsg, 'error');
        return false;
      } finally {
        if (triggerBtn) {
          triggerBtn.disabled = false;
          triggerBtn.textContent = prevText || (type === 'pickup' ? 'Locate' : 'Locate');
        }
      }
    }

    function useCurrentLocation(triggerBtn = null) {
      if (!isSecureGeolocationContext()) {
        setMapStatus('Browser GPS requires HTTPS or localhost. Enter a Mumbai City or Navi Mumbai address manually.', 'error');
        return;
      }
      if (typeof navigator === 'undefined' || !navigator.geolocation) {
        setMapStatus('Browser geolocation is unavailable. Type an address or tap the map.', 'error');
        return;
      }
      const buttons = [el('btn-use-current-location'), el('btn-map-current-location'), triggerBtn].filter(Boolean);
      const uniqueBtns = [...new Set(buttons)];
      const prevLabels = new Map(uniqueBtns.map((b) => [b, b.textContent]));
      uniqueBtns.forEach((b) => {
        b.disabled = true;
        b.textContent = 'Locating GPS...';
      });
      setMapStatus('Requesting GPS permission for your current location...', 'info');

      navigator.geolocation.getCurrentPosition(
        async (pos) => {
          try {
            const coords = normalizeCoords({ lat: pos.coords.latitude, lng: pos.coords.longitude });
            if (!coords) {
              setMapStatus('GPS returned invalid coordinates. Enter a pickup address manually.', 'error');
              return;
            }
            state.customerGps = coords;
            syncCustomerGpsMarker();
            const inputEl = el('pickup-input');
            if (inputEl && !stripCoordsSuffix(inputEl.value)) {
              suppressInputSync = true;
              inputEl.value = `${coords.lat.toFixed(5)}, ${coords.lng.toFixed(5)}`;
              suppressInputSync = false;
            }
            setActivePinTarget('pickup');
            await applyManualMapCoords('pickup', coords, { keepOpenPopup: true });
          } finally {
            uniqueBtns.forEach((b) => {
              b.disabled = false;
              b.textContent = prevLabels.get(b) || 'Use My Current Location';
            });
          }
        },
        (geoErr) => {
          uniqueBtns.forEach((b) => {
            b.disabled = false;
            b.textContent = prevLabels.get(b) || 'Use My Current Location';
          });
          setMapStatus(formatGeolocationError(geoErr, 'pickup location'), 'error');
        },
        { enableHighAccuracy: true, timeout: 10000, maximumAge: 0 },
      );
    }

    function showMapFallback(reason) {
      mapAvailable = false;
      const mapEl = el('booking-map');
      const fallbackEl = el('booking-map-fallback');
      if (mapEl) mapEl.hidden = true;
      if (fallbackEl) {
        const msgEl = fallbackEl.querySelector('p');
        if (msgEl && reason) msgEl.textContent = reason;
        fallbackEl.hidden = false;
      }
    }

    function initMapInstance() {
      const mapEl = el('booking-map');
      const fallbackEl = el('booking-map-fallback');
      if (!mapEl) return;

      if (!window.L || typeof window.L.map !== 'function') {
        showMapFallback('Interactive map library failed to load. You can still type pickup and drop locations and submit your booking.');
        return;
      }

      try {
        map = window.L.map(mapEl, {
          center: DEFAULT_CENTER,
          zoom: DEFAULT_ZOOM,
          zoomControl: true,
        });

        const tileLayer = window.L.tileLayer('https://tile.openstreetmap.org/{z}/{x}/{y}.png', {
          attribution: '&copy; OpenStreetMap contributors',
          maxZoom: 19,
        });

        tileLayer.on('tileload', () => {
          tilesLoaded += 1;
        });
        tileLayer.on('tileerror', () => {
          tileErrors += 1;
          if (tilesLoaded === 0 && tileErrors >= 3) {
            setMapStatus('Map tiles could not load (offline or blocked). You can still type and locate addresses.', 'warning');
          }
        });
        tileLayer.addTo(map);

        serviceAreaLayers = SERVICE_AREA_ZONES.map((zone) =>
          window.L.polygon(zone.polygon, {
            color: '#15803d',
            weight: 2,
            opacity: 0.85,
            dashArray: '6, 5',
            fillColor: '#16a34a',
            fillOpacity: 0.1,
            interactive: false,
          }).addTo(map),
        );
        fitMapBounds();

        map.on('click', (e) => {
          applyManualMapCoords(activePinTarget, { lat: e.latlng.lat, lng: e.latlng.lng }, { keepOpenPopup: true });
        });

        mapAvailable = true;
        if (fallbackEl) fallbackEl.hidden = true;
        mapEl.hidden = false;
      } catch {
        showMapFallback('Unable to initialize interactive map. Address entry still works.');
      }
    }

    function bindInputReset(type) {
      const inputEl = el(type === 'pickup' ? 'pickup-input' : 'drop-input');
      const locateBtn = el(type === 'pickup' ? 'btn-locate-pickup' : 'btn-locate-drop');
      if (!inputEl) return;

      inputEl.addEventListener('input', () => {
        if (suppressInputSync) return;
        if (type === 'pickup') {
          setPickupValidationMessage('');
          state.pickup.inServiceArea = false;
          state.pickup.zoneLabel = null;
        }
        if (state[type].coords) {
          state[type].coords = null;
          state[type].address = inputEl.value.trim();
          syncMarker(type);
          clearRouteVisuals();
        } else {
          state[type].address = inputEl.value.trim();
        }
      });

      inputEl.addEventListener('keydown', (e) => {
        if (e.key === 'Enter' && !e.isComposing) {
          e.preventDefault();
          locateInputAddress(type, locateBtn);
        }
      });

      locateBtn?.addEventListener('click', () => locateInputAddress(type, locateBtn));
    }

    function init() {
      if (initialized) return;
      initialized = true;

      initMapInstance();
      bindInputReset('pickup');
      bindInputReset('drop');
      setActivePinTarget('pickup');
      updateCoordPill('pickup');
      updateCoordPill('drop');
      renderRouteSummary();

      el('btn-map-target-pickup')?.addEventListener('click', () => setActivePinTarget('pickup'));
      el('btn-map-target-drop')?.addEventListener('click', () => setActivePinTarget('drop'));
      const geoBtn = el('btn-map-current-location');
      geoBtn?.addEventListener('click', () => useCurrentLocation(geoBtn));
      const pickupGeoBtn = el('btn-use-current-location');
      pickupGeoBtn?.addEventListener('click', () => useCurrentLocation(pickupGeoBtn));
    }

    function onShow() {
      if (!initialized) init();
      if (map && mapAvailable) {
        requestAnimationFrame(() => {
          try {
            map.invalidateSize();
            fitMapBounds();
          } catch {
            // ignore resize errors
          }
        });
      }
    }

    function clearLocation(type) {
      if (type !== 'pickup' && type !== 'drop') return;
      state[type].coords = null;
      state[type].address = '';
      if (type === 'pickup') {
        state.pickup.inServiceArea = false;
        state.pickup.zoneLabel = null;
        setPickupValidationMessage('');
      }
      syncMarker(type);
      clearRouteVisuals();
    }

    function reset() {
      routeRequestId += 1;
      state.pickup = { address: '', coords: null, inServiceArea: false, zoneLabel: null };
      state.drop = { address: '', coords: null };
      state.customerGps = null;
      setPickupValidationMessage('');
      syncMarker('pickup');
      syncMarker('drop');
      syncCustomerGpsMarker();
      clearRouteVisuals();
      setActivePinTarget('pickup');
      setMapStatus('', 'info');
      fitMapBounds();
    }

    function getState() {
      return {
        mapAvailable,
        activePinTarget,
        customerGps: state.customerGps ? { ...state.customerGps } : null,
        pickupCoords: state.pickup.coords ? { ...state.pickup.coords } : null,
        pickupInServiceArea: Boolean(state.pickup.coords && state.pickup.inServiceArea),
        pickupZone: state.pickup.zoneLabel || null,
        dropCoords: state.drop.coords ? { ...state.drop.coords } : null,
        route: state.route ? { ...state.route } : null,
        serviceAreaErrorMessage: SERVICE_AREA_ERROR,
      };
    }

    return {
      init,
      onShow,
      reset,
      clearLocation,
      locateInputAddress,
      applyManualMapCoords,
      getState,
    };
  }

  // Shared live tracking map controller (reused by Driver Map and Customer-Driver Status Map)
  function createTrackingMap({ mapElementId, fallbackElementId, showServiceZones = false }) {
    let map = null;
    let routeLayer = null;
    let zoneLayers = [];
    const markers = { pickup: null, drop: null, driver: null };
    let lastRouteKey = '';
    let lastRoute = null;
    let routeReqId = 0;

    function getEls() {
      if (typeof document === 'undefined') return {};
      return {
        mapEl: document.getElementById(mapElementId),
        fallbackEl: document.getElementById(fallbackElementId),
      };
    }

    function ensureInit() {
      if (map) return true;
      const { mapEl, fallbackEl } = getEls();
      if (!mapEl) return false;
      if (!window.L || typeof window.L.map !== 'function') {
        mapEl.hidden = true;
        if (fallbackEl) fallbackEl.hidden = false;
        return false;
      }
      try {
        map = window.L.map(mapEl, {
          center: DEFAULT_CENTER,
          zoom: DEFAULT_ZOOM,
          zoomControl: true,
        });
        window.L.tileLayer('https://tile.openstreetmap.org/{z}/{x}/{y}.png', {
          attribution: '&copy; OpenStreetMap contributors',
          maxZoom: 19,
        }).addTo(map);
        if (showServiceZones) {
          zoneLayers = SERVICE_AREA_ZONES.map((zone) =>
            window.L.polygon(zone.polygon, {
              color: '#15803d',
              weight: 1.8,
              opacity: 0.75,
              dashArray: '6, 5',
              fillColor: '#16a34a',
              fillOpacity: 0.08,
              interactive: false,
            }).addTo(map),
          );
        }
        mapEl.hidden = false;
        if (fallbackEl) fallbackEl.hidden = true;
        return true;
      } catch {
        mapEl.hidden = true;
        if (fallbackEl) fallbackEl.hidden = false;
        return false;
      }
    }

    function setMarker(kind, coords, popupTitle, popupSub = '') {
      if (!map || !window.L) return;
      const valid = normalizeCoords(coords);
      if (!valid) {
        if (markers[kind]) {
          map.removeLayer(markers[kind]);
          markers[kind] = null;
        }
        return;
      }
      const icon = kind === 'driver' ? createDriverPinIcon(window.L) : createPinIcon(window.L, kind);
      const html = `<div class="booking-popup"><strong>${escapePopupText(popupTitle)}</strong>${popupSub ? `<span>${escapePopupText(popupSub)}</span>` : ''}<small>${valid.lat.toFixed(5)}, ${valid.lng.toFixed(5)}</small></div>`;
      if (!markers[kind]) {
        markers[kind] = window.L.marker([valid.lat, valid.lng], { icon }).addTo(map);
        markers[kind].bindPopup(html);
      } else {
        markers[kind].setLatLng([valid.lat, valid.lng]);
        markers[kind].setPopupContent(html);
      }
    }

    function fitVisibleBounds() {
      if (!map || !window.L) return;
      const pts = [];
      ['pickup', 'drop', 'driver'].forEach((k) => {
        if (markers[k]) {
          const ll = markers[k].getLatLng();
          pts.push([ll.lat, ll.lng]);
        }
      });
      if (pts.length >= 2) {
        map.fitBounds(window.L.latLngBounds(pts), { padding: [36, 36], maxZoom: 15 });
      } else if (pts.length === 1) {
        map.setView(pts[0], 14);
      } else if (zoneLayers.length > 0) {
        const b = window.L.featureGroup(zoneLayers).getBounds();
        if (b.isValid()) map.fitBounds(b, { padding: [18, 18], maxZoom: 12 });
      }
    }

    async function updateScene({ pickupCoords, pickupLabel, dropCoords, dropLabel, driverCoords, driverLabel, routeFrom, routeTo }) {
      const ready = ensureInit();
      if (!ready) return { mapAvailable: false, route: null, routeError: null };

      setMarker('pickup', pickupCoords, 'Pickup Location', pickupLabel || '');
      setMarker('drop', dropCoords, 'Drop Location', dropLabel || '');
      setMarker('driver', driverCoords, driverLabel || 'Assigned Driver', 'Live GPS');

      const fromPt = normalizeCoords(routeFrom);
      const toPt = normalizeCoords(routeTo);
      if (!fromPt || !toPt) {
        lastRouteKey = '';
        lastRoute = null;
        if (routeLayer) {
          map.removeLayer(routeLayer);
          routeLayer = null;
        }
        fitVisibleBounds();
        return { mapAvailable: true, route: null, routeError: null };
      }

      const routeKey = `${fromPt.lat.toFixed(4)},${fromPt.lng.toFixed(4)}->${toPt.lat.toFixed(4)},${toPt.lng.toFixed(4)}`;
      if (routeKey === lastRouteKey && lastRoute) {
        fitVisibleBounds();
        return { mapAvailable: true, route: lastRoute, routeError: null };
      }

      const reqId = ++routeReqId;
      try {
        const route = await fetchOsrmRoute(fromPt, toPt);
        if (reqId !== routeReqId) return { mapAvailable: true, route: lastRoute, routeError: null };
        lastRouteKey = routeKey;
        lastRoute = route;
        if (routeLayer) map.removeLayer(routeLayer);
        routeLayer = window.L.polyline(route.coordinates, {
          color: '#2563eb',
          weight: 5,
          opacity: 0.88,
          lineJoin: 'round',
        }).addTo(map);
        fitVisibleBounds();
        return { mapAvailable: true, route, routeError: null };
      } catch (err) {
        if (reqId !== routeReqId) return { mapAvailable: true, route: lastRoute, routeError: null };
        lastRouteKey = '';
        lastRoute = null;
        if (routeLayer) {
          map.removeLayer(routeLayer);
          routeLayer = null;
        }
        fitVisibleBounds();
        return { mapAvailable: true, route: null, routeError: err?.message || 'Route unavailable' };
      }
    }

    function invalidate() {
      if (map) {
        requestAnimationFrame(() => {
          try {
            map.invalidateSize();
            fitVisibleBounds();
          } catch {
            // ignore resize errors
          }
        });
      }
    }

    return { ensureInit, updateScene, invalidate };
  }

  // Shared Driver GPS watcher (only runs when explicitly started by approved, active Online driver)
  function createDriverGpsTracker({ minIntervalMs = 5000, onLocation, onError }) {
    let watchId = null;
    let lastEmitAt = 0;

    function isWatching() {
      return watchId !== null;
    }

    function stop() {
      if (watchId !== null && typeof navigator !== 'undefined' && navigator.geolocation) {
        try {
          navigator.geolocation.clearWatch(watchId);
        } catch {
          // ignore
        }
      }
      watchId = null;
      lastEmitAt = 0;
    }

    function start() {
      stop();
      if (!isSecureGeolocationContext()) {
        onError?.('Driver GPS requires a secure HTTPS or localhost connection.');
        return false;
      }
      if (typeof navigator === 'undefined' || !navigator.geolocation) {
        onError?.('Browser geolocation is unavailable on this device.');
        return false;
      }

      const handleSuccess = (pos) => {
        const coords = normalizeCoords({ lat: pos.coords.latitude, lng: pos.coords.longitude });
        if (!coords) return;
        const now = Date.now();
        if (now - lastEmitAt < minIntervalMs && lastEmitAt !== 0) return;
        lastEmitAt = now;
        onLocation?.({
          ...coords,
          updatedAt: new Date(now).toISOString(),
        });
      };

      const handleErr = (geoErr) => {
        if (geoErr && geoErr.code === 1) {
          stop();
        }
        onError?.(formatGeolocationError(geoErr, 'driver tracking'));
      };

      navigator.geolocation.getCurrentPosition(handleSuccess, handleErr, {
        enableHighAccuracy: true,
        timeout: 10000,
        maximumAge: 0,
      });

      if (typeof navigator.geolocation.watchPosition === 'function') {
        watchId = navigator.geolocation.watchPosition(handleSuccess, handleErr, {
          enableHighAccuracy: true,
          timeout: 12000,
          maximumAge: 0,
        });
      }
      return true;
    }

    return { start, stop, isWatching };
  }

  let singleton = null;
  function getController() {
    if (!singleton) singleton = createController();
    return singleton;
  }

  window.CarTowingBookingMap = Object.freeze({
    init: () => getController().init(),
    onShow: () => getController().onShow(),
    reset: () => getController().reset(),
    clearLocation: (type) => getController().clearLocation(type),
    locateInputAddress: (type, btn) => getController().locateInputAddress(type, btn),
    getState: () => getController().getState(),
    createTrackingMap,
    createDriverGpsTracker,
    helpers: Object.freeze({
      SERVICE_AREA_ERROR,
      SERVICE_AREA_ZONES,
      normalizeCoords,
      stripCoordsSuffix,
      parseLocationWithCoords,
      formatLocationWithCoords,
      formatRouteMetrics,
      formatNominatimDisplayName,
      pointInPolygon,
      getServiceAreaMatch,
      isInsideServiceArea,
      isSecureGeolocationContext,
      formatGeolocationError,
      geocodeAddress,
      reverseGeocodeCoords,
      fetchOsrmRoute,
    }),
  });
})();
