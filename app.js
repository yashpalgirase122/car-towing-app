(() => {
  'use strict';

  const STORAGE_KEYS = {
    bookings: 'carTowingAppUnifiedBookings_v2',
    counter: 'carTowingAppBookingCounter_v2',
    custUsers: 'carTowingAppDemoUsers_v2',
    custCurrent: 'carTowingAppCurrentUser_v2',
    drivers: 'carTowingAppDemoDrivers_v2',
    drvCurrent: 'carTowingAppCurrentDriver_v2',
    drvOnline: 'carTowingAppDriverOnline_v2',
    drvLiveLocations: 'carTowingAppDriverLiveLocations_v2',
    adminServices: 'carTowingAppAdminServices_v2',
    adminEmail: 'carTowingAppAdminEmail_v2',
    loggedIn: 'carTowingAppIsLoggedIn_v2',
    activeRole: 'carTowingAppActiveRole_v2',
  };

  const VALID_STATUSES = ['Pending', 'Accepted', 'Rejected', 'In Progress', 'Completed', 'Cancelled'];

  const SCREEN_MAP = {
    login: { el: document.getElementById('screen-login'), heading: 'login-heading', label: 'Login', role: 'auth', navTab: null },
    register: { el: document.getElementById('screen-register'), heading: 'register-heading', label: 'Customer Registration', role: 'auth', navTab: null },
    'driver-register': { el: document.getElementById('screen-driver-register'), heading: 'driver-reg-heading', label: 'Driver Registration', role: 'auth', navTab: null },
    'admin-login': { el: document.getElementById('screen-admin-login'), heading: 'admin-login-heading', label: 'Admin Login', role: 'auth', navTab: null },

    // Customer Screens
    home: { el: document.getElementById('screen-home'), heading: 'home-heading', label: 'Home', role: 'customer', navTab: 'home' },
    services: { el: document.getElementById('screen-services'), heading: 'services-heading', label: 'Services', role: 'customer', navTab: 'services' },
    booking: { el: document.getElementById('screen-booking'), heading: 'booking-heading', label: 'Booking', role: 'customer', navTab: 'booking' },
    confirmation: { el: document.getElementById('screen-confirmation'), heading: 'confirm-heading', label: 'Booking Confirmation', role: 'customer', navTab: 'booking' },
    status: { el: document.getElementById('screen-status'), heading: 'status-heading', label: 'Booking Status', role: 'customer', navTab: 'status' },
    profile: { el: document.getElementById('screen-profile'), heading: 'profile-heading', label: 'Customer Profile', role: 'customer', navTab: 'profile' },

    // Driver / Towing Partner Screens
    'driver-home': { el: document.getElementById('screen-driver-home'), heading: 'driver-home-heading', label: 'Driver Dashboard', role: 'driver', navTab: 'driver-home' },
    'driver-requests': { el: document.getElementById('screen-driver-requests'), heading: 'driver-requests-heading', label: 'Driver Booking Requests', role: 'driver', navTab: 'driver-requests' },
    'driver-active': { el: document.getElementById('screen-driver-active'), heading: 'driver-active-heading', label: 'Active Booking', role: 'driver', navTab: 'driver-requests' },
    'driver-earnings': { el: document.getElementById('screen-driver-earnings'), heading: 'driver-earnings-heading', label: 'Completed Trips', role: 'driver', navTab: 'driver-earnings' },
    'driver-profile': { el: document.getElementById('screen-driver-profile'), heading: 'driver-profile-heading', label: 'Partner Profile', role: 'driver', navTab: 'driver-profile' },

    // Admin Shell
    'admin-dashboard': { el: document.getElementById('admin-shell'), heading: 'admin-topbar-title', label: 'Admin Dashboard', role: 'admin', navTab: 'admin-dashboard' },
  };

  // Non-sensitive demo-only verification helper (prototype only — NOT production auth/hashing)
  function demoCredentialToken(raw) {
    let hash = 0;
    const str = `demo-cta:${String(raw || '')}`;
    for (let i = 0; i < str.length; i += 1) {
      hash = ((hash << 5) - hash + str.charCodeAt(i)) | 0;
    }
    return `demo_${Math.abs(hash).toString(36)}`;
  }

  function stripDemoAuthToken(record) {
    if (!record || typeof record !== 'object') return record;
    const { demoToken: _ignored, password: _legacy, ...safeProfile } = record;
    return safeProfile;
  }

  // Sample prototype credentials for quick testing (never stored as real passwords)
  const DEMO_SAMPLE_CREDS = {
    customer: { mobile: '5552348910', pass: 'demo1234' },
    driver: { mobile: '5558891200', pass: 'driver123' },
    admin: { email: 'admin@cartowing.demo', pass: 'admin1234' },
  };

  const DEFAULT_ADMIN = {
    email: DEMO_SAMPLE_CREDS.admin.email,
    demoToken: demoCredentialToken(DEMO_SAMPLE_CREDS.admin.pass),
  };

  const DEFAULT_CUSTOMERS = [
    {
      fullName: 'Alex Morgan',
      mobile: '5552348910',
      displayMobile: '+1 (555) 234-8910',
      email: 'alex.morgan@example.com',
      demoToken: demoCredentialToken('demo1234'),
      accountStatus: 'Active (Demo)',
    },
    {
      fullName: 'Jordan Lee',
      mobile: '5550194420',
      displayMobile: '+1 (555) 019-4420',
      email: 'jordan.lee@example.com',
      demoToken: demoCredentialToken('demo1234'),
      accountStatus: 'Active (Demo)',
    },
  ];

  const DEFAULT_DRIVERS = [
    {
      fullName: 'Marcus Reed',
      mobile: '5558891200',
      displayMobile: '+1 (555) 889-1200',
      email: 'marcus.partner@example.com',
      city: 'Austin, TX',
      vehicleType: 'Flatbed Tow Truck',
      vehiclePlate: 'TX-TOW-4092',
      vehicleCapacity: 'Up to 4.5 Tons (SUV / Pickup)',
      photoLabel: 'sample-partner.jpg (Demo)',
      demoToken: demoCredentialToken('driver123'),
      approvalStatus: 'Approved (Demo)',
      availability: 'Online (Demo)',
    },
    {
      fullName: 'Elena Vance',
      mobile: '5556129940',
      displayMobile: '+1 (555) 612-9940',
      email: 'elena.vance@example.com',
      city: 'Round Rock, TX',
      vehicleType: 'Heavy Winch Recovery',
      vehiclePlate: 'TX-WIN-7712',
      vehicleCapacity: 'Up to 8.0 Tons (Heavy Recovery)',
      photoLabel: 'sample-partner-2.jpg (Demo)',
      demoToken: demoCredentialToken('driver123'),
      approvalStatus: 'Pending Review',
      availability: 'Offline (Demo)',
    },
  ];

  const DEFAULT_SERVICES = [
    { id: 'svc-1', name: 'Car Towing', description: 'Safe flatbed and wheel-lift towing for sedans, SUVs, and luxury cars.', eta: '15–20 min', price: 85, highlight: 'Zero-scratch loading', shortTag: 'Flatbed & Hook', active: true },
    { id: 'svc-2', name: 'Accident Recovery', description: 'Specialized heavy-winch extraction and collision scene vehicle transport.', eta: 'Priority', price: 120, highlight: 'Collision certified', shortTag: 'Safe Winch Care', active: true },
    { id: 'svc-3', name: 'Breakdown Assistance', description: 'On-spot roadside diagnostics, mechanical fixes, or tow to your nearest workshop.', eta: '20–25 min', price: 70, highlight: 'Certified mechanics', shortTag: 'Roadside Support', active: true },
    { id: 'svc-4', name: 'Battery Jump Start', description: 'Surge-protected jump start service for dead batteries at home or roadside.', eta: '15 min', price: 45, highlight: '12V & Hybrid safe', shortTag: '12V / 24V Boost', active: true },
    { id: 'svc-5', name: 'Flat Tyre Assistance', description: 'Quick spare tyre swap, lug-nut removal, or mobile puncture inflation.', eta: '15–20 min', price: 55, highlight: 'Tools included', shortTag: 'Spare & Air Fill', active: true },
  ];

  // Single unified demo booking data structure shared across Customer, Driver, and Admin
  const DEFAULT_BOOKINGS = [
    {
      id: '#DEMO-4829',
      customerMobile: '5552348910',
      customerName: 'Alex Morgan',
      customerPhone: '+1 (555) 234-8910',
      driverMobile: '5558891200',
      driverName: 'Marcus Reed',
      driverVehicle: 'Flatbed Tow Truck • TX-TOW-4092',
      pickup: 'Oakridge Hwy, Exit 14',
      drop: 'Metro Auto Care Center',
      vehicleType: 'Sedan',
      carModel: 'Toyota Camry 2022',
      service: 'Car Towing',
      status: 'In Progress',
      distance: '~5.1 km (demo est.)',
      demoAmount: 85,
      eta: 'Sample ETA ~12 mins',
      time: 'Today, 12:18 PM',
    },
    {
      id: '#DEMO-4812',
      customerMobile: '5550194420',
      customerName: 'Jordan Lee',
      customerPhone: '+1 (555) 019-4420',
      driverMobile: null,
      driverName: null,
      driverVehicle: null,
      pickup: '750 Harbor Blvd, Pier 4',
      drop: 'Apex Collision Workshop',
      vehicleType: 'SUV / Crossover',
      carModel: 'Ford Explorer 2023',
      service: 'Accident Recovery',
      status: 'Pending',
      distance: '~6.8 km (demo est.)',
      demoAmount: 120,
      eta: 'Awaiting partner match',
      time: 'Today, 11:05 AM',
    },
    {
      id: '#DEMO-4810',
      customerMobile: '5550194420',
      customerName: 'Jordan Lee',
      customerPhone: '+1 (555) 019-4420',
      driverMobile: null,
      driverName: null,
      driverVehicle: null,
      pickup: '310 Congress Ave Parking',
      drop: 'On-site Assistance',
      vehicleType: 'Sedan',
      carModel: 'Honda Accord 2020',
      service: 'Battery Jump Start',
      status: 'Pending',
      distance: '~2.1 km (demo est.)',
      demoAmount: 45,
      eta: 'Awaiting partner match',
      time: 'Today, 10:30 AM',
    },
    {
      id: '#DEMO-4791',
      customerMobile: '5552348910',
      customerName: 'Alex Morgan',
      customerPhone: '+1 (555) 234-8910',
      driverMobile: '5558891200',
      driverName: 'Marcus Reed',
      driverVehicle: 'Flatbed Tow Truck • TX-TOW-4092',
      pickup: '420 Market St, Downtown',
      drop: 'On-site Assistance',
      vehicleType: 'Sedan',
      carModel: 'Honda Civic 2021',
      service: 'Battery Jump Start',
      status: 'Completed',
      distance: '~3.0 km (demo est.)',
      demoAmount: 45,
      eta: 'Demo Finished',
      time: 'Today, 09:40 AM',
    },
    {
      id: '#DEMO-4760',
      customerMobile: '5550194420',
      customerName: 'Jordan Lee',
      customerPhone: '+1 (555) 019-4420',
      driverMobile: '5556129940',
      driverName: 'Elena Vance',
      driverVehicle: 'Heavy Winch Recovery • TX-WIN-7712',
      pickup: 'South Congress Bridge',
      drop: 'Precision Auto Garage',
      vehicleType: 'SUV / Crossover',
      carModel: 'Mazda CX-5 2022',
      service: 'Breakdown Assistance',
      status: 'Cancelled',
      distance: '~4.4 km (demo est.)',
      demoAmount: 70,
      eta: 'Cancelled',
      time: 'Nov 21, 03:20 PM',
    },
    {
      id: '#DEMO-4715',
      customerMobile: '5552348910',
      customerName: 'Alex Morgan',
      customerPhone: '+1 (555) 234-8910',
      driverMobile: '5558891200',
      driverName: 'Marcus Reed',
      driverVehicle: 'Flatbed Tow Truck • TX-TOW-4092',
      pickup: 'Westbay Mall Parking B2',
      drop: 'On-site Assistance',
      vehicleType: 'Sedan',
      carModel: 'Toyota Camry 2022',
      service: 'Flat Tyre Assistance',
      status: 'Completed',
      distance: '~3.4 km (demo est.)',
      demoAmount: 55,
      eta: 'Demo Finished',
      time: 'Nov 14, 06:15 PM',
    },
  ];

  const phoneFrame = document.getElementById('phone-frame');
  const adminShell = document.getElementById('admin-shell');
  const viewport = document.getElementById('app-viewport');
  const announcer = document.getElementById('sr-announcer');
  const toastEl = document.getElementById('app-toast');
  let toastTimer = null;
  const customerBottomNav = document.getElementById('bottom-nav');
  const driverBottomNav = document.getElementById('driver-bottom-nav');
  const customerNavItems = document.querySelectorAll('#bottom-nav [data-nav]');
  const driverNavItems = document.querySelectorAll('#driver-bottom-nav [data-nav]');
  const protoPills = document.querySelectorAll('.prototype-pills [data-goto]');
  const selectedServiceNameEl = document.getElementById('booking-selected-name');

  function readSessionJson(key, fallback) {
    try {
      const raw = sessionStorage.getItem(key);
      if (!raw) return fallback;
      return JSON.parse(raw);
    } catch {
      return fallback;
    }
  }

  function writeSessionJson(key, value) {
    try {
      sessionStorage.setItem(key, JSON.stringify(value));
    } catch {
      // Safe fallback
    }
  }

  function readSessionString(key, fallback) {
    try {
      const val = sessionStorage.getItem(key);
      return val !== null ? val : fallback;
    } catch {
      return fallback;
    }
  }

  function writeSessionString(key, value) {
    try {
      sessionStorage.setItem(key, String(value));
    } catch {
      // Safe fallback
    }
  }

  // Shared Demo State
  const demoBookings = (() => {
    const parsed = readSessionJson(STORAGE_KEYS.bookings, null);
    return Array.isArray(parsed) && parsed.length > 0 ? parsed : DEFAULT_BOOKINGS.map((b) => ({ ...b }));
  })();
  let bookingCounter = (() => {
    const n = Number(readSessionString(STORAGE_KEYS.counter, '4830'));
    return Number.isFinite(n) && n >= 4830 ? n : 4830;
  })();
  const demoUsers = (() => {
    const parsed = readSessionJson(STORAGE_KEYS.custUsers, null);
    return Array.isArray(parsed) && parsed.length > 0 ? parsed : DEFAULT_CUSTOMERS.map((u) => ({ ...u }));
  })();
  let currentUser = stripDemoAuthToken(readSessionJson(STORAGE_KEYS.custCurrent, null) || demoUsers[0]);

  const demoDrivers = (() => {
    const parsed = readSessionJson(STORAGE_KEYS.drivers, null);
    return Array.isArray(parsed) && parsed.length > 0 ? parsed : DEFAULT_DRIVERS.map((d) => ({ ...d }));
  })();
  let currentDriver = stripDemoAuthToken(readSessionJson(STORAGE_KEYS.drvCurrent, null) || demoDrivers[0]);
  let driverOnline = readSessionString(STORAGE_KEYS.drvOnline, 'true') !== 'false';

  let adminServices = (() => {
    const parsed = readSessionJson(STORAGE_KEYS.adminServices, null);
    return Array.isArray(parsed) && parsed.length > 0 ? parsed : DEFAULT_SERVICES.map((s) => ({ ...s }));
  })();
  let currentAdminEmail = readSessionString(STORAGE_KEYS.adminEmail, DEFAULT_ADMIN.email);
  let activeAdminView = 'overview';

  let activeCustomerBookingId = demoBookings[0]?.id || null;
  let activeDriverBookingId = null;
  let selectedBookingService = 'Car Towing';

  let isLoggedIn = readSessionString(STORAGE_KEYS.loggedIn, 'false') === 'true';
  const storedRole = readSessionString(STORAGE_KEYS.activeRole, 'customer');
  let activeRole = ['customer', 'driver', 'admin'].includes(storedRole) ? storedRole : 'customer';
  let selectedLoginRole = activeRole;

  // Live Supabase Backend State (strictly separated from sessionStorage Demo State)
  const liveApi = typeof window !== 'undefined' ? window.CarTowingLiveBackend || null : null;
  const bookingMapApi = typeof window !== 'undefined' ? window.CarTowingBookingMap || null : null;
  const driverTrackingMap = bookingMapApi?.createTrackingMap?.({
    mapElementId: 'driver-map',
    fallbackElementId: 'driver-map-fallback',
    showServiceZones: true,
  }) || null;
  const statusTrackingMap = bookingMapApi?.createTrackingMap?.({
    mapElementId: 'status-live-map',
    fallbackElementId: 'status-live-map-fallback',
    showServiceZones: true,
  }) || null;

  let demoDriverLiveLocations = readSessionJson(STORAGE_KEYS.drvLiveLocations, {});
  if (!demoDriverLiveLocations || typeof demoDriverLiveLocations !== 'object') {
    demoDriverLiveLocations = {};
  }
  let liveDriverSelfCoords = null;
  let statusLivePollTimer = null;
  let statusTrackedBookingId = null;

  function saveDemoDriverLiveLocations() {
    if (isLiveMode()) return;
    writeSessionJson(STORAGE_KEYS.drvLiveLocations, demoDriverLiveLocations);
  }

  function isDriverApprovedAndActive() {
    if (isLiveMode()) {
      return Boolean(
        liveProfile &&
        liveProfile.role === 'driver' &&
        liveProfile.account_status === 'active' &&
        liveDriverRow &&
        liveDriverRow.verification_status === 'approved',
      );
    }
    return Boolean(
      currentDriver &&
      String(currentDriver.approvalStatus || '').startsWith('Approved') &&
      !String(currentDriver.accountStatus || '').startsWith('Suspended'),
    );
  }

  function setDriverGpsIndicators(badgeText, tone, statusText, coordsText = null) {
    const badgeEl = document.getElementById('driver-gps-badge');
    const statusEl = document.getElementById('driver-gps-status');
    const coordsEl = document.getElementById('driver-gps-coords');
    if (badgeEl) {
      badgeEl.textContent = badgeText;
      badgeEl.className = `gps-status-pill is-${tone}`;
    }
    if (statusEl && statusText) {
      statusEl.textContent = statusText;
      statusEl.className = `booking-map-status is-${tone === 'error' ? 'error' : tone === 'warning' ? 'warning' : 'info'}`;
      statusEl.hidden = false;
    }
    if (coordsEl && coordsText !== null) {
      coordsEl.textContent = coordsText;
      coordsEl.classList.toggle('is-pinned', Boolean(coordsText && coordsText.includes(',')));
    }
  }

  function clearCurrentDriverSharedLocation() {
    liveDriverSelfCoords = null;
    if (!isLiveMode() && currentDriver?.mobile) {
      delete demoDriverLiveLocations[normalizeMobile(currentDriver.mobile)];
      saveDemoDriverLiveLocations();
    }
  }

  const driverGpsTracker = bookingMapApi?.createDriverGpsTracker?.({
    minIntervalMs: 5000,
    async onLocation(fix) {
      if (!driverOnline || !isDriverApprovedAndActive()) {
        stopDriverGpsTracking();
        return;
      }
      const coords = { lat: fix.lat, lng: fix.lng, updatedAt: fix.updatedAt };
      if (isLiveMode()) {
        liveDriverSelfCoords = coords;
        try {
          const res = await liveApi.updateDriverLiveLocation({
            driverId: liveDriverRow?.id,
            verificationStatus: liveDriverRow?.verification_status,
            accountStatus: liveProfile?.account_status,
            availabilityStatus: driverOnline ? 'online' : 'offline',
            lat: coords.lat,
            lng: coords.lng,
          });
          setDriverGpsIndicators(
            res.persisted ? 'GPS Active' : 'GPS Active',
            'active',
            res.persisted
              ? 'Sharing live GPS location while Online.'
              : 'GPS location detected on your device.',
            `Current GPS: ${coords.lat.toFixed(5)}, ${coords.lng.toFixed(5)}`,
          );
        } catch (err) {
          setDriverGpsIndicators('GPS Blocked', 'error', formatLiveError(err, 'Unable to update driver location.'));
        }
      } else {
        const key = normalizeMobile(currentDriver.mobile);
        demoDriverLiveLocations[key] = coords;
        saveDemoDriverLiveLocations();
        setDriverGpsIndicators(
          'GPS Active',
          'active',
          'Sharing live GPS location while Online.',
          `Current GPS: ${coords.lat.toFixed(5)}, ${coords.lng.toFixed(5)}`,
        );
      }
      renderDriverLiveMap();
    },
    onError(errMsg) {
      setDriverGpsIndicators('GPS Unavailable', 'error', errMsg);
    },
  }) || null;

  function stopDriverGpsTracking() {
    driverGpsTracker?.stop?.();
    clearCurrentDriverSharedLocation();
    if (!isDriverApprovedAndActive()) {
      setDriverGpsIndicators('Approval Required', 'warning', 'Only approved active drivers can go online or share GPS location.', 'Location sharing disabled');
    } else {
      setDriverGpsIndicators('GPS Off', 'off', 'Go Online to enable live GPS tracking (approved active drivers only).', 'No active GPS fix');
    }
    renderDriverLiveMap();
  }

  function startDriverGpsTracking() {
    if (!driverOnline || !isDriverApprovedAndActive()) {
      stopDriverGpsTracking();
      return false;
    }
    setDriverGpsIndicators('Requesting GPS...', 'info', 'Requesting browser GPS permission for driver tracking...');
    const started = driverGpsTracker?.start?.();
    if (!started) return false;
    return true;
  }

  function renderDriverLiveMap() {
    if (!driverTrackingMap) return;
    const activeJob = getDriverActiveJob();
    const parseCoords = bookingMapApi?.helpers?.parseLocationWithCoords;
    const jobPickupCoords = activeJob ? (activeJob.pickupCoords || parseCoords?.(activeJob.pickup)?.coords || null) : null;
    const jobDropCoords = activeJob ? (activeJob.dropCoords || parseCoords?.(activeJob.drop)?.coords || null) : null;
    const drvCoords = isLiveMode()
      ? liveDriverSelfCoords
      : (driverOnline && isDriverApprovedAndActive() ? demoDriverLiveLocations[normalizeMobile(currentDriver.mobile)] || null : null);

    driverTrackingMap.updateScene({
      pickupCoords: jobPickupCoords,
      pickupLabel: activeJob?.pickup || '',
      dropCoords: jobDropCoords,
      dropLabel: activeJob?.drop || '',
      driverCoords: drvCoords,
      driverLabel: `${currentDriver.fullName} (You)`,
      routeFrom: drvCoords && jobPickupCoords ? drvCoords : jobPickupCoords,
      routeTo: drvCoords && jobPickupCoords ? (activeJob?.status === 'In Progress' && jobDropCoords ? jobDropCoords : jobPickupCoords) : jobDropCoords,
    });
  }

  function stopCustomerLiveTracking() {
    if (statusLivePollTimer && typeof clearInterval === 'function') {
      clearInterval(statusLivePollTimer);
    }
    statusLivePollTimer = null;
    statusTrackedBookingId = null;
  }

  async function syncStatusLiveMap(booking) {
    const pillEl = document.getElementById('status-live-tracking-pill');
    const statusEl = document.getElementById('status-live-map-status');
    const summaryEl = document.getElementById('status-live-route-summary');
    const distEl = document.getElementById('status-live-distance');
    const etaEl = document.getElementById('status-live-eta');
    const setStatusUi = (pillText, tone, msg) => {
      if (pillEl) {
        pillEl.textContent = pillText;
        pillEl.className = `gps-status-pill is-${tone}`;
      }
      if (statusEl) {
        if (msg) {
          statusEl.textContent = msg;
          statusEl.className = `booking-map-status is-${tone === 'error' ? 'error' : tone === 'warning' ? 'warning' : 'info'}`;
          statusEl.hidden = false;
        } else {
          statusEl.hidden = true;
        }
      }
    };

    if (!booking) {
      stopCustomerLiveTracking();
      if (summaryEl) summaryEl.hidden = true;
      setStatusUi('No Booking', 'off', 'Select or create a booking to view trip map.');
      return;
    }

    const parseCoords = bookingMapApi?.helpers?.parseLocationWithCoords;
    const pickupCoords = booking.pickupCoords || parseCoords?.(booking.pickup)?.coords || null;
    const dropCoords = booking.dropCoords || parseCoords?.(booking.drop)?.coords || null;
    const isActiveTrack = ['Accepted', 'In Progress'].includes(booking.status);

    if (!isActiveTrack) {
      stopCustomerLiveTracking();
      if (booking.status === 'Completed' || booking.status === 'Cancelled' || booking.status === 'Rejected') {
        setStatusUi('Tracking Ended', 'off', 'Live driver location sharing stopped because this booking is no longer active.');
      } else {
        setStatusUi('Awaiting Driver', 'info', 'Driver live location appears once an approved driver accepts your booking.');
      }
      const res = await statusTrackingMap?.updateScene({
        pickupCoords,
        pickupLabel: booking.pickup,
        dropCoords,
        dropLabel: booking.drop,
        driverCoords: null,
        routeFrom: pickupCoords,
        routeTo: dropCoords,
      });
      if (summaryEl && distEl && etaEl) {
        if (res?.route) {
          distEl.textContent = res.route.distanceText;
          etaEl.textContent = res.route.durationText;
          summaryEl.hidden = false;
        } else {
          summaryEl.hidden = true;
        }
      }
      return;
    }

    // Active booking (Accepted or In Progress): check authorized driver live location
    let driverCoords = null;
    if (isLiveMode()) {
      if (!isBackendReady()) {
        setStatusUi('Live Map Ready', 'info', 'Route preview active.');
      } else {
        const liveLocRes = await liveApi.fetchDriverLiveLocationForBooking(booking);
        if (!liveLocRes.supported) {
          setStatusUi('Live Map Ready', 'info', 'Route preview active. Live driver location tracking is currently unavailable.');
        } else if (liveLocRes.location) {
          driverCoords = liveLocRes.location;
          setStatusUi('Live Tracking', 'active', 'Receiving live driver GPS location.');
        } else {
          setStatusUi('Waiting GPS', 'info', 'Assigned driver has not shared GPS coordinates yet.');
        }
      }
    } else {
      const latestDemoLocs = readSessionJson(STORAGE_KEYS.drvLiveLocations, demoDriverLiveLocations) || demoDriverLiveLocations;
      const drvKey = normalizeMobile(booking.driverMobile);
      const demoDriverObj = demoDrivers.find((d) => normalizeMobile(d.mobile) === drvKey);
      const drvEligible = Boolean(
        demoDriverObj &&
        String(demoDriverObj.approvalStatus || '').startsWith('Approved') &&
        !String(demoDriverObj.accountStatus || '').startsWith('Suspended') &&
        !String(demoDriverObj.availability || '').startsWith('Offline'),
      );
      if (drvEligible && latestDemoLocs[drvKey]) {
        driverCoords = latestDemoLocs[drvKey];
        setStatusUi('Live Tracking', 'active', 'Updating driver route and ETA from active Online driver GPS.');
      } else {
        setStatusUi('Waiting Driver GPS', 'info', 'Driver GPS will appear here while the assigned approved driver is Online.');
      }
    }

    const routeTarget = booking.status === 'In Progress' ? (dropCoords || pickupCoords) : (pickupCoords || dropCoords);
    const sceneRes = await statusTrackingMap?.updateScene({
      pickupCoords,
      pickupLabel: booking.pickup,
      dropCoords,
      dropLabel: booking.drop,
      driverCoords,
      driverLabel: booking.driverName || 'Assigned Driver',
      routeFrom: driverCoords || pickupCoords,
      routeTo: driverCoords ? routeTarget : dropCoords,
    });

    if (summaryEl && distEl && etaEl) {
      if (sceneRes?.route) {
        distEl.textContent = sceneRes.route.distanceText;
        etaEl.textContent = sceneRes.route.durationText;
        summaryEl.hidden = false;
      } else {
        summaryEl.hidden = true;
      }
    }

    if ((statusTrackedBookingId !== booking.id || !statusLivePollTimer) && typeof setInterval === 'function') {
      stopCustomerLiveTracking();
      statusTrackedBookingId = booking.id;
      statusLivePollTimer = setInterval(() => {
        if (SCREEN_MAP.status?.el?.hidden) {
          stopCustomerLiveTracking();
          return;
        }
        const latest = getCustomerBookings().find((b) => b.id === statusTrackedBookingId);
        if (latest) syncStatusLiveMap(latest);
      }, 5000);
    }
  }

  async function setDriverAvailability(nextOnline, triggerGps = true) {
    if (!isDriverApprovedAndActive()) {
      driverOnline = false;
      stopDriverGpsTracking();
      renderAllModules();
      showToast('Only approved active drivers can go online or share location.');
      return;
    }

    if (isLiveMode()) {
      if (!isBackendReady()) {
        showToast(SERVICE_UNAVAILABLE_MSG);
        return;
      }
      if (!liveDriverRow?.id) {
        showToast('Complete driver registration first.');
        return;
      }
      try {
        liveDriverRow = await liveApi.toggleDriverOnline(liveDriverRow.id, nextOnline);
        driverOnline = liveDriverRow.availability_status === 'online';
        if (driverOnline && triggerGps) startDriverGpsTracking();
        else stopDriverGpsTracking();
        await refreshDriverLiveData();
        showToast(`Status updated to ${driverOnline ? 'Online' : 'Offline'}`);
      } catch (err) {
        stopDriverGpsTracking();
        showToast(formatLiveError(err, 'Only approved active drivers can go online.'));
      }
      return;
    }

    driverOnline = Boolean(nextOnline);
    const drvEntry = demoDrivers.find((d) => normalizeMobile(d.mobile) === normalizeMobile(currentDriver.mobile));
    if (drvEntry) drvEntry.availability = driverOnline ? 'Online' : 'Offline';
    currentDriver.availability = driverOnline ? 'Online' : 'Offline';
    saveAuthState();
    if (driverOnline && triggerGps) startDriverGpsTracking();
    else stopDriverGpsTracking();
    renderAllModules();
    announce(`Driver status changed to ${driverOnline ? 'Online' : 'Offline'}.`);
  }
  const SERVICE_UNAVAILABLE_MSG = 'Service temporarily unavailable. Please try again later.';
  const isProductionMode = () =>
    typeof window !== 'undefined' && window.CAR_TOWING_CONFIG?.mode === 'supabase';
  const isBackendReady = () => Boolean(liveApi && liveApi.isLiveEnabled());
  const isLiveMode = () => isProductionMode();
  const formatLiveError = (err, fallback = SERVICE_UNAVAILABLE_MSG) =>
    liveApi && typeof liveApi.formatSupabaseError === 'function'
      ? liveApi.formatSupabaseError(err, fallback)
      : fallback;
  let liveProfile = null;
  let liveDriverRow = null;
  let liveLoadingCount = 0;
  let liveBootstrapped = false;
  let liveAuthSub = null;
  const liveState = {
    bookings: [],
    customers: [],
    drivers: [],
    services: [],
    rejections: [],
  };

  const getActiveBookings = () => (isLiveMode() ? liveState.bookings : demoBookings);
  const getActiveCustomers = () => (isLiveMode() ? liveState.customers : demoUsers);
  const getActiveDrivers = () => (isLiveMode() ? liveState.drivers : demoDrivers);
  const getActiveServices = () => (isLiveMode() ? liveState.services : adminServices);

  function clearLiveMemoryState() {
    liveProfile = null;
    liveDriverRow = null;
    liveState.bookings = [];
    liveState.customers = [];
    liveState.drivers = [];
    liveState.services = [];
    liveState.rejections = [];
    activeCustomerBookingId = null;
    activeDriverBookingId = null;
    if (isLiveMode()) {
      currentUser = { fullName: '', mobile: '', displayMobile: '', email: '', accountStatus: 'Active' };
      currentDriver = {
        fullName: '',
        mobile: '',
        displayMobile: '',
        email: '',
        city: '-',
        vehicleType: '',
        vehiclePlate: '',
        vehicleCapacity: '',
        availability: 'Offline',
        accountStatus: 'Active',
        approvalStatus: 'Pending Review',
      };
      driverOnline = false;
      currentAdminEmail = '';
    }
  }

  function formatDisplayTime(rawTime) {
    if (!rawTime) return '-';
    const str = String(rawTime);
    if (/^\d{4}-\d{2}-\d{2}T/.test(str)) {
      const dt = new Date(str);
      if (!Number.isNaN(dt.getTime())) {
        return dt.toLocaleString([], { month: 'short', day: 'numeric', hour: 'numeric', minute: '2-digit' });
      }
    }
    return str;
  }

  function isSameToday(rawTime) {
    if (!rawTime) return false;
    const str = String(rawTime);
    if (str.startsWith('Today')) return true;
    const dt = new Date(str);
    if (Number.isNaN(dt.getTime())) return false;
    const now = new Date();
    return dt.getFullYear() === now.getFullYear() && dt.getMonth() === now.getMonth() && dt.getDate() === now.getDate();
  }

  async function withBusyButton(btn, busyLabel, task) {
    if (!btn) return task();
    const labelEl = btn.querySelector('span');
    const prevText = labelEl ? labelEl.textContent : btn.textContent;
    btn.disabled = true;
    if (busyLabel) {
      if (labelEl) labelEl.textContent = busyLabel;
      else btn.textContent = busyLabel;
    }
    try {
      return await task();
    } finally {
      btn.disabled = false;
      if (labelEl) labelEl.textContent = prevText;
      else btn.textContent = prevText;
    }
  }

  function syncBackendModeUI() {
    const live = isLiveMode();
    const ready = isBackendReady();

    const quickNavBar = document.getElementById('quick-nav-bar');
    const mobileGroup = document.getElementById('login-mobile-group');
    const emailGroup = document.getElementById('login-email-group');
    const loginMobileEl = document.getElementById('login-mobile');
    const loginEmailEl = document.getElementById('login-email');
    const fillDemoBtn = document.getElementById('btn-fill-demo-login');
    const fillDemoAdminBtn = document.getElementById('btn-fill-demo-admin');
    const adminDemoUtility = document.getElementById('admin-demo-utility');
    const samplePhotoBtn = document.getElementById('btn-sample-driver-photo');
    const adminResetBtn = document.getElementById('btn-admin-reset-demo');
    const applyCredsBtn = document.getElementById('btn-apply-demo-creds');
    const forgotSampleBox = document.getElementById('forgot-sample-box');
    const adminRefreshBtn = document.getElementById('btn-admin-refresh');
    const drvToolbar = document.getElementById('drv-live-toolbar');
    const svcPriceGroup = document.getElementById('admin-svc-price-group');
    const svcPriceInput = document.getElementById('admin-svc-price');
    const editEmailEl = document.getElementById('edit-email');
    const editDrvEmailEl = document.getElementById('edit-drv-email');
    const drvRegPassGroup = document.getElementById('drv-reg-password-group');
    const drvRegPassInput = document.getElementById('drv-reg-password');

    if (quickNavBar) quickNavBar.hidden = live;
    if (mobileGroup) mobileGroup.hidden = live;
    if (emailGroup) emailGroup.hidden = !live;
    if (loginMobileEl) loginMobileEl.required = !live;
    if (loginEmailEl) loginEmailEl.required = live;
    if (fillDemoBtn) fillDemoBtn.hidden = live;
    if (fillDemoAdminBtn) fillDemoAdminBtn.hidden = live;
    if (adminDemoUtility) adminDemoUtility.hidden = live;
    if (samplePhotoBtn) samplePhotoBtn.hidden = live;
    if (adminResetBtn) adminResetBtn.hidden = live;
    if (applyCredsBtn) applyCredsBtn.hidden = live;
    if (forgotSampleBox) forgotSampleBox.hidden = live;
    if (adminRefreshBtn) adminRefreshBtn.hidden = !live;
    if (drvToolbar) drvToolbar.hidden = !live;
    if (svcPriceGroup) svcPriceGroup.hidden = live;
    if (svcPriceInput) svcPriceInput.required = !live;
    if (editEmailEl) editEmailEl.readOnly = live;
    if (editDrvEmailEl) editDrvEmailEl.readOnly = live;

    const completingDriver = live && liveProfile?.role === 'driver' && !liveDriverRow;
    if (drvRegPassGroup) drvRegPassGroup.hidden = completingDriver;
    if (drvRegPassInput) drvRegPassInput.required = !completingDriver;

    const custProfileBadge = document.getElementById('cust-profile-badge');
    const drvHomeBadge = document.getElementById('drv-home-badge');
    const drvActiveBannerBadge = document.getElementById('drv-active-banner-badge');
    const adminBadge = document.getElementById('admin-mode-badge');
    const adminSub = document.getElementById('admin-topbar-sub');
    const regSubtitle = document.getElementById('register-subtitle');
    const regSwitchPrompt = document.getElementById('register-switch-prompt');

    if (!live) {
      const resendPanelEl = document.getElementById('login-resend-panel');
      if (resendPanelEl) resendPanelEl.hidden = true;
    }

    if (custProfileBadge) custProfileBadge.textContent = 'Customer';
    if (drvHomeBadge) drvHomeBadge.textContent = 'DRIVER';
    if (drvActiveBannerBadge) drvActiveBannerBadge.textContent = 'ACTIVE JOB';
    if (adminBadge) adminBadge.hidden = true;
    if (adminSub) adminSub.textContent = 'Operations & Dispatch Console';
    if (regSubtitle) regSubtitle.textContent = 'Create your customer account';
    if (regSwitchPrompt) regSwitchPrompt.textContent = 'Already have an account?';

    if (live && !ready) {
      ['login-form-error', 'admin-login-form-error', 'register-form-error', 'driver-reg-form-error'].forEach((id) => {
        const el = document.getElementById(id);
        if (el) {
          el.textContent = SERVICE_UNAVAILABLE_MSG;
          el.hidden = false;
        }
      });
    }
  }

  function getLandingScreen() {
    if (isLiveMode()) {
      if (!liveProfile) return 'login';
      if (liveProfile.role === 'admin') return 'admin-dashboard';
      return liveProfile.role === 'driver' ? (liveDriverRow ? 'driver-home' : 'driver-register') : 'home';
    }
    if (!isLoggedIn) return 'login';
    if (activeRole === 'admin') return 'admin-dashboard';
    return activeRole === 'driver' ? 'driver-home' : 'home';
  }

  let navigationHistory = [getLandingScreen()];

  function saveBookingsState() {
    if (isLiveMode()) return;
    writeSessionJson(STORAGE_KEYS.bookings, demoBookings);
    writeSessionString(STORAGE_KEYS.counter, bookingCounter);
  }

  function saveAuthState() {
    if (isLiveMode()) return;
    writeSessionJson(STORAGE_KEYS.custUsers, demoUsers);
    writeSessionJson(STORAGE_KEYS.custCurrent, stripDemoAuthToken(currentUser));
    writeSessionJson(STORAGE_KEYS.drivers, demoDrivers);
    writeSessionJson(STORAGE_KEYS.drvCurrent, stripDemoAuthToken(currentDriver));
    writeSessionString(STORAGE_KEYS.drvOnline, driverOnline);
    writeSessionString(STORAGE_KEYS.loggedIn, isLoggedIn);
    writeSessionString(STORAGE_KEYS.activeRole, activeRole);
  }

  function saveAdminState() {
    if (isLiveMode()) return;
    writeSessionJson(STORAGE_KEYS.adminServices, adminServices);
    writeSessionString(STORAGE_KEYS.adminEmail, currentAdminEmail);
  }

  function normalizeMobile(raw) {
    const digits = String(raw || '').replace(/\D/g, '');
    return digits.length > 10 && digits.startsWith('1') ? digits.slice(1) : digits;
  }

  function getInitials(fullName) {
    const parts = String(fullName || '').trim().split(/\s+/).filter(Boolean);
    if (parts.length === 0) return 'CT';
    if (parts.length === 1) return parts[0].slice(0, 2).toUpperCase();
    return (parts[0][0] + parts[parts.length - 1][0]).toUpperCase();
  }

  function announce(message) {
    if (!announcer) return;
    announcer.textContent = '';
    setTimeout(() => {
      announcer.textContent = message;
    }, 40);
  }

  function showToast(message) {
    if (!toastEl || !message) return;
    toastEl.textContent = message;
    toastEl.hidden = false;
    clearTimeout(toastTimer);
    toastTimer = setTimeout(() => {
      toastEl.hidden = true;
    }, 2800);
  }

  function escapeHtml(text) {
    const div = document.createElement('div');
    div.textContent = text == null ? '' : String(text);
    return div.innerHTML;
  }

  function getStatusPillClass(status) {
    if (['Completed', 'Approved', 'Approved (Demo)', 'Active', 'Active (Demo)', 'Online', 'Online (Demo)'].includes(status)) {
      return 'is-completed-status';
    }
    if (['Cancelled', 'Rejected', 'Rejected (Demo)', 'Suspended', 'Suspended (Demo)'].includes(status)) {
      return 'is-cancelled-status';
    }
    if (status === 'Pending' || status === 'Pending Review') return 'is-pending-status';
    return 'is-active-status';
  }

  function getServiceSvg(serviceName, size = 22) {
    const lower = String(serviceName || '').toLowerCase();
    if (lower.includes('accident') || lower.includes('recovery')) {
      return `<svg viewBox="0 0 24 24" width="${size}" height="${size}" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><path d="M12 3l8 4v5c0 4.5-3.4 8.4-8 9.5C7.4 20.4 4 16.5 4 12V7l8-4Z"/><path d="M12 8v4M12 15.5h.01"/></svg>`;
    }
    if (lower.includes('battery') || lower.includes('jump')) {
      return `<svg viewBox="0 0 24 24" width="${size}" height="${size}" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><rect x="3" y="7" width="18" height="13" rx="2.5"/><path d="M7 7V5M17 7V5M13 10l-3 4h4l-3 4"/></svg>`;
    }
    if (lower.includes('tyre') || lower.includes('tire') || lower.includes('flat')) {
      return `<svg viewBox="0 0 24 24" width="${size}" height="${size}" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="8.5"/><circle cx="12" cy="12" r="3.2"/><path d="M12 3.5v5.3M12 15.2v5.3M3.5 12h5.3M15.2 12h5.3"/></svg>`;
    }
    if (lower.includes('breakdown') || lower.includes('assist')) {
      return `<svg viewBox="0 0 24 24" width="${size}" height="${size}" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><path d="M14.7 6.3a1 1 0 0 0 0 1.4l1.6 1.6a1 1 0 0 0 1.4 0l3.77-3.77a6 6 0 0 1-7.94 7.94l-6.91 6.91a2.12 2.12 0 0 1-3-3l6.91-6.91a6 6 0 0 1 7.94-7.94l-3.76 3.76Z"/></svg>`;
    }
    return `<svg viewBox="0 0 24 24" width="${size}" height="${size}" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><path d="M2 16h16l2-4h-4V7H8L5 11H2v5Z"/><path d="M14 7l5-3-1.5 5"/><circle cx="6.5" cy="17.5" r="2"/><circle cx="15.5" cy="17.5" r="2"/></svg>`;
  }

  function renderAllModules() {
    renderUserProfile();
    renderCustomerServices();
    renderCustomerBookingLists();
    renderCustomerStatusScreen();
    renderAllDriverViews();
    renderAllAdminViews();
  }

  function navigateTo(screenKey, options = {}) {
    let targetKey = screenKey;
    let target = SCREEN_MAP[targetKey];
    if (!target) return;

    if (isLiveMode()) {
      if (target.role !== 'auth') {
        if (!liveProfile) {
          targetKey = target.role === 'admin' ? 'admin-login' : 'login';
          target = SCREEN_MAP[targetKey];
        } else if (liveProfile.role !== target.role) {
          showToast(`Signed in as ${liveProfile.role}. Sign out to switch roles.`);
          return;
        }
      }
      if (targetKey === 'driver-register') {
        syncDriverRegistrationFormForLive();
      }
    }

    if (!options.isBack) {
      const currentTop = navigationHistory[navigationHistory.length - 1];
      if (currentTop !== targetKey) {
        navigationHistory.push(targetKey);
      }
    }

    const isAdminScreen = target.role === 'admin';

    if (phoneFrame) {
      phoneFrame.hidden = isAdminScreen;
      phoneFrame.inert = isAdminScreen;
      phoneFrame.classList.toggle('is-booking-wide', !isAdminScreen && targetKey === 'booking');
    }

    if (adminShell) {
      adminShell.hidden = !isAdminScreen;
      adminShell.inert = !isAdminScreen;
    }

    // Refresh views on navigation so cross-module updates are always visible immediately
    if (!options.skipRefresh) {
      renderAllModules();
    }

    Object.entries(SCREEN_MAP).forEach(([key, screen]) => {
      if (key === 'admin-dashboard') return;
      const isTarget = !isAdminScreen && key === targetKey;
      screen.el.hidden = !isTarget;
      screen.el.inert = !isTarget;
      screen.el.classList.toggle('is-active', isTarget);
    });

    const showCustNav = target.role === 'customer';
    const showDrvNav = target.role === 'driver';

    if (customerBottomNav) {
      customerBottomNav.hidden = !showCustNav;
      customerBottomNav.inert = !showCustNav;
    }

    if (driverBottomNav) {
      driverBottomNav.hidden = !showDrvNav;
      driverBottomNav.inert = !showDrvNav;
    }

    customerNavItems.forEach((btn) => {
      const active = showCustNav && btn.dataset.nav === target.navTab;
      btn.classList.toggle('is-active', active);
      if (active) btn.setAttribute('aria-current', 'page');
      else btn.removeAttribute('aria-current');
    });

    driverNavItems.forEach((btn) => {
      const active = showDrvNav && btn.dataset.nav === target.navTab;
      btn.classList.toggle('is-active', active);
      if (active) btn.setAttribute('aria-current', 'page');
      else btn.removeAttribute('aria-current');
    });

    protoPills.forEach((pill) => {
      const matchKey = target.navTab || targetKey;
      pill.classList.toggle('is-active', pill.dataset.goto === matchKey || pill.dataset.goto === targetKey);
    });

    viewport.scrollTop = 0;

    if (targetKey !== 'status') {
      stopCustomerLiveTracking();
    }

    if (targetKey === 'booking') {
      const bfErr = document.getElementById('booking-form-error');
      if (bfErr) {
        bfErr.hidden = true;
        bfErr.textContent = '';
      }
      bookingMapApi?.onShow?.();
    } else if (targetKey === 'status') {
      statusTrackingMap?.invalidate?.();
    } else if (targetKey === 'driver-home') {
      driverTrackingMap?.invalidate?.();
    }

    if (!options.skipFocus) {
      const heading = document.getElementById(target.heading);
      heading?.focus({ preventScroll: true });
    }

    if (!options.silent) {
      announce(`Navigated to ${target.label} screen`);
    }
  }

  function goBack() {
    if (navigationHistory.length > 1) {
      navigationHistory.pop();
      const previous = navigationHistory[navigationHistory.length - 1] || getLandingScreen();
      navigateTo(previous, { isBack: true });
    } else {
      navigateTo(getLandingScreen(), { isBack: true });
    }
  }

  // =========================================================
  // CUSTOMER SERVICES & BOOKING HELPERS (SYNCED WITH ADMIN)
  // =========================================================
  function updateSelectedServiceLabel(serviceName) {
    selectedBookingService = serviceName;
    if (selectedServiceNameEl) {
      selectedServiceNameEl.textContent = serviceName;
    }
  }

  function selectServiceOption(serviceName) {
    const activeServices = getActiveServices().filter((s) => s.active);
    const exists = activeServices.some((s) => s.name === serviceName);
    const chosen = exists ? serviceName : (activeServices[0]?.name || serviceName);
    selectedBookingService = chosen;
    const radio = document.querySelector(`input[name="selectedService"][value="${CSS.escape(chosen)}"]`);
    if (radio) radio.checked = true;
    updateSelectedServiceLabel(chosen);
  }

  function renderCustomerServices() {
    const activeServices = getActiveServices().filter((s) => s.active);
    const homeGrid = document.getElementById('home-services-grid');
    const servicesList = document.getElementById('services-card-list');
    const radioList = document.getElementById('booking-service-radio-list');

    if (homeGrid) {
      homeGrid.replaceChildren();
      activeServices.slice(0, 4).forEach((svc) => {
        const btn = document.createElement('button');
        btn.type = 'button';
        btn.className = 'mini-service-card';
        btn.dataset.bookService = svc.name;
        btn.innerHTML = `
          <span class="service-icon-box" aria-hidden="true">${getServiceSvg(svc.name, 22)}</span>
          <span class="mini-service-title">${escapeHtml(svc.name)}</span>
          <span class="mini-service-meta">${escapeHtml(svc.shortTag || svc.eta)}</span>
        `;
        btn.addEventListener('click', () => {
          selectServiceOption(svc.name);
          navigateTo('booking');
        });
        homeGrid.appendChild(btn);
      });
    }

    if (servicesList) {
      servicesList.replaceChildren();
      if (activeServices.length === 0) {
        const li = document.createElement('li');
        li.innerHTML = isLiveMode()
          ? '<div class="detail-card empty-state-card"><h2>No Active Services</h2><p>Services are currently being updated. Please check back shortly.</p></div>'
          : '<div class="detail-card empty-state-card"><h2>No Active Services</h2><p>Enable a service in the Admin Dashboard to view it here.</p></div>';
        servicesList.appendChild(li);
      } else {
        activeServices.forEach((svc) => {
          const isAlert = svc.name.toLowerCase().includes('accident');
          const li = document.createElement('li');
          li.innerHTML = `
            <article class="service-card">
              <div class="service-card-icon ${isAlert ? 'is-alert' : ''}" aria-hidden="true">${getServiceSvg(svc.name, 26)}</div>
              <div class="service-card-content">
                <div class="service-card-top">
                  <h2>${escapeHtml(svc.name)}</h2>
                  <span class="eta-chip">${escapeHtml(svc.eta)}</span>
                </div>
                <p>${escapeHtml(svc.description)}</p>
                <div class="service-card-footer">
                  <span class="service-highlight">${escapeHtml(svc.highlight || (isLiveMode() ? (svc.eta || 'Available') : `$${Number(svc.price || 0).toFixed(0)} est.`))}</span>
                  <button type="button" class="btn-card-book" data-book-service="${escapeHtml(svc.name)}">Book Now</button>
                </div>
              </div>
            </article>
          `;
          const card = li.querySelector('.service-card');
          const bookBtn = li.querySelector('.btn-card-book');
          bookBtn?.addEventListener('click', (e) => {
            e.stopPropagation();
            selectServiceOption(svc.name);
            navigateTo('booking');
          });
          card?.addEventListener('click', () => {
            selectServiceOption(svc.name);
            navigateTo('booking');
          });
          servicesList.appendChild(li);
        });
      }
    }

    if (radioList) {
      radioList.replaceChildren();
      const chosenExists = activeServices.some((s) => s.name === selectedBookingService);
      if (!chosenExists && activeServices.length > 0) {
        selectedBookingService = activeServices[0].name;
      }

      activeServices.forEach((svc) => {
        const label = document.createElement('label');
        label.className = 'service-radio-option';
        const isChecked = svc.name === selectedBookingService;
        label.innerHTML = `
          <input type="radio" name="selectedService" value="${escapeHtml(svc.name)}" ${isChecked ? 'checked' : ''}>
          <span class="radio-card-body">
            <span class="radio-icon" aria-hidden="true">${getServiceSvg(svc.name, 18)}</span>
            <span class="radio-text">
              <strong>${escapeHtml(svc.name)}</strong>
              <small>${escapeHtml(svc.eta)}${isLiveMode() ? '' : ` &bull; $${Number(svc.price || 0).toFixed(0)} est.`}</small>
            </span>
            <span class="radio-check" aria-hidden="true"></span>
          </span>
        `;
        const radioInput = label.querySelector('input');
        radioInput?.addEventListener('change', () => {
          if (radioInput.checked) {
            updateSelectedServiceLabel(svc.name);
          }
        });
        radioList.appendChild(label);
      });
      updateSelectedServiceLabel(selectedBookingService);
    }
  }

  // =========================================================
  // CUSTOMER RENDERING
  // =========================================================
  function getCustomerBookings() {
    const sourceBookings = getActiveBookings();
    if (isLiveMode() && liveProfile?.id) {
      return sourceBookings.filter((b) => b.customerId === liveProfile.id);
    }
    const normMob = normalizeMobile(currentUser.mobile);
    return sourceBookings.filter((b) => normalizeMobile(b.customerMobile) === normMob);
  }

  function renderUserProfile() {
    const initials = getInitials(currentUser.fullName);
    const firstName = String(currentUser.fullName || 'Customer').trim().split(/\s+/)[0];

    const homeInitialsEl = document.getElementById('home-avatar-initials');
    const homeWelcomeEl = document.getElementById('home-welcome-name');
    const profileInitialsEl = document.getElementById('profile-avatar-initials');
    const profileNameEl = document.getElementById('profile-customer-name');
    const profilePhoneEl = document.getElementById('profile-customer-phone');
    const profileEmailEl = document.getElementById('profile-customer-email');

    if (homeInitialsEl) homeInitialsEl.textContent = initials;
    if (homeWelcomeEl) homeWelcomeEl.textContent = `Welcome back, ${firstName}`;
    if (profileInitialsEl) profileInitialsEl.textContent = initials;
    if (profileNameEl) profileNameEl.textContent = currentUser.fullName;
    if (profilePhoneEl) profilePhoneEl.textContent = currentUser.displayMobile || currentUser.mobile;
    if (profileEmailEl) profileEmailEl.textContent = currentUser.email;
  }

  function createBookingSummaryButton(booking) {
    const btn = document.createElement('button');
    btn.type = 'button';
    btn.className = 'booking-summary-card';
    btn.dataset.bookingId = booking.id;

    btn.innerHTML = `
      <div class="booking-card-top">
        <strong>${escapeHtml(booking.service)}</strong>
        <span class="status-pill ${getStatusPillClass(booking.status)}">${escapeHtml(booking.status)}</span>
      </div>
      <div class="booking-route-mini">${escapeHtml(booking.pickup)} &rarr; ${escapeHtml(booking.drop)}</div>
      <div class="booking-meta-mini">
        <span>${escapeHtml(booking.id)} &bull; ${escapeHtml(booking.vehicleType || '')} ${escapeHtml(booking.carModel)}</span>
        <span>${escapeHtml(formatDisplayTime(booking.time))}</span>
      </div>
    `;

    btn.addEventListener('click', () => {
      activeCustomerBookingId = booking.id;
      renderCustomerStatusScreen();
      navigateTo('status');
    });

    return btn;
  }

  function renderCustomerBookingLists() {
    const customerTrips = getCustomerBookings();
    const homeRecentList = document.getElementById('home-recent-list');
    const profileHistoryList = document.getElementById('profile-history-list');
    const historyCount = document.getElementById('history-count');

    if (homeRecentList) {
      homeRecentList.replaceChildren();
      if (customerTrips.length === 0) {
        const empty = document.createElement('div');
        empty.className = 'detail-card empty-state-card';
        empty.innerHTML = isLiveMode()
          ? (liveLoadingCount > 0
            ? '<h2>Loading Bookings...</h2><p>Fetching your roadside assistance bookings.</p>'
            : '<h2>No Bookings Yet</h2><p>Book a towing or roadside service above to track it here.</p>')
          : '<h2>No Bookings Yet</h2><p>Book a service above to start your trip history.</p>';
        homeRecentList.appendChild(empty);
      } else {
        customerTrips.slice(0, 2).forEach((item) => {
          homeRecentList.appendChild(createBookingSummaryButton(item));
        });
      }
    }

    if (profileHistoryList) {
      profileHistoryList.replaceChildren();
      if (customerTrips.length === 0) {
        const empty = document.createElement('div');
        empty.className = 'detail-card empty-state-card';
        empty.innerHTML = '<h2>No Booking History</h2><p>Your completed and active bookings will appear here.</p>';
        profileHistoryList.appendChild(empty);
      } else {
        customerTrips.forEach((item) => {
          profileHistoryList.appendChild(createBookingSummaryButton(item));
        });
      }
    }

    if (historyCount) {
      const unit = customerTrips.length === 1 ? 'trip' : 'trips';
      historyCount.textContent = `${customerTrips.length} ${unit}`;
    }
  }

  function renderBookingConfirmation(booking) {
    if (!booking) return;
    document.getElementById('confirm-booking-id').textContent = booking.id;
    document.getElementById('confirm-detail-id').textContent = booking.id;
    document.getElementById('confirm-detail-service').textContent = booking.service;
    document.getElementById('confirm-detail-pickup').textContent = booking.pickup;
    document.getElementById('confirm-detail-drop').textContent = booking.drop;
    document.getElementById('confirm-detail-vehicle-type').textContent = booking.vehicleType || 'Sedan';
    document.getElementById('confirm-detail-car').textContent = booking.carModel;
    const confirmDistRow = document.getElementById('confirm-distance-row');
    const confirmDistVal = document.getElementById('confirm-detail-distance');
    if (confirmDistRow && confirmDistVal) {
      confirmDistVal.textContent = booking.distance || '-';
      confirmDistRow.hidden = !booking.distance;
    }
    document.getElementById('confirm-detail-status').textContent = booking.status;
  }

  function renderCustomerStatusScreen() {
    const customerTrips = getCustomerBookings();
    const current = customerTrips.find((b) => b.id === activeCustomerBookingId) || customerTrips[0] || (isLiveMode() ? null : demoBookings[0]);
    if (!current) {
      document.getElementById('status-booking-id').textContent = 'No booking selected';
      const badgeEl = document.getElementById('status-badge');
      if (badgeEl) badgeEl.textContent = 'No Bookings';
      const histCard = document.getElementById('status-history-card');
      if (histCard) histCard.hidden = true;
      return;
    }

    activeCustomerBookingId = current.id;

    document.getElementById('status-booking-id').textContent = `Booking ${current.id}`;
    const badge = document.getElementById('status-badge');
    badge.textContent = current.status;
    badge.classList.remove('is-completed', 'is-pending', 'is-cancelled');
    if (current.status === 'Completed') badge.classList.add('is-completed');
    else if (current.status === 'Pending') badge.classList.add('is-pending');
    else if (current.status === 'Cancelled' || current.status === 'Rejected') badge.classList.add('is-cancelled');

    const etaLabel = current.status === 'Pending'
      ? 'Awaiting driver acceptance'
      : current.status === 'Accepted'
        ? 'Partner accepted'
        : current.status === 'In Progress'
          ? 'Assistance in progress'
          : current.status;

    document.getElementById('status-eta').textContent = etaLabel;
    document.getElementById('status-service').textContent = current.service;
    document.getElementById('status-car').textContent = `${current.vehicleType || 'Sedan'} • ${current.carModel}`;
    document.getElementById('status-pickup').textContent = current.pickup;
    document.getElementById('status-drop').textContent = current.drop;

    document.getElementById('detail-id').textContent = current.id;
    document.getElementById('detail-service').textContent = current.service;
    document.getElementById('detail-vehicle-type').textContent = current.vehicleType || 'Sedan';
    document.getElementById('detail-car').textContent = current.carModel;
    document.getElementById('detail-unit').textContent = current.driverName
      ? `${current.driverName} (${current.driverVehicle || 'Verified Driver'})`
      : 'Awaiting Assigned Driver';
    const detailDistRow = document.getElementById('detail-distance-row');
    const detailDistVal = document.getElementById('detail-distance');
    if (detailDistRow && detailDistVal) {
      detailDistVal.textContent = current.distance || '-';
      detailDistRow.hidden = !current.distance;
    }
    document.getElementById('detail-time').textContent = formatDisplayTime(current.time);

    const histCard = document.getElementById('status-history-card');
    const histList = document.getElementById('status-history-list');
    if (histCard && histList) {
      const historyItems = Array.isArray(current.history) ? current.history : [];
      histList.replaceChildren();
      if (historyItems.length === 0) {
        histCard.hidden = true;
      } else {
        histCard.hidden = false;
        historyItems.forEach((h) => {
          const li = document.createElement('li');
          li.className = 'status-history-item';
          li.innerHTML = `
            <div>
              <strong>${escapeHtml(h.newStatus)}</strong>
              <span>${escapeHtml(h.note || '')}</span>
            </div>
            <span>${escapeHtml(formatDisplayTime(h.changedAt))}</span>
          `;
          histList.appendChild(li);
        });
      }
    }

    const stepIndexMap = { Pending: 0, Accepted: 1, 'In Progress': 2, Completed: 3, Rejected: 0, Cancelled: 0 };
    const stepIdx = stepIndexMap[current.status] ?? 0;
    const isTerminalBad = current.status === 'Cancelled' || current.status === 'Rejected';

    const steps = document.querySelectorAll('#status-stepper .step');
    steps.forEach((stepEl, index) => {
      stepEl.classList.remove('is-done', 'is-current');
      stepEl.removeAttribute('aria-current');

      if (isTerminalBad) return;
      if (index < stepIdx || (stepIdx === 3 && index === 3)) {
        stepEl.classList.add('is-done');
      }
      if (index === stepIdx && stepIdx < 3) {
        stepEl.classList.add('is-current');
        stepEl.setAttribute('aria-current', 'step');
      } else if (stepIdx === 3 && index === 3) {
        stepEl.setAttribute('aria-current', 'step');
      }
    });

    const cancelBtn = document.getElementById('btn-customer-cancel-booking');
    if (cancelBtn) {
      cancelBtn.hidden = current.status !== 'Pending';
    }
    syncStatusLiveMap(current);
  }

  // =========================================================
  // LIVE SUPABASE DATA SYNCHRONIZATION HELPERS
  // =========================================================
  function syncDriverRegistrationFormForLive() {
    const completing = isLiveMode() && liveProfile?.role === 'driver' && !liveDriverRow;
    const passGroup = document.getElementById('drv-reg-password-group');
    const passEl = document.getElementById('drv-reg-password');
    const nameEl = document.getElementById('drv-reg-name');
    const mobEl = document.getElementById('drv-reg-mobile');
    const emailEl = document.getElementById('drv-reg-email');
    if (passGroup) passGroup.hidden = completing;
    if (passEl) passEl.required = !completing;
    if (completing && liveProfile) {
      if (nameEl && !nameEl.value) nameEl.value = liveProfile.full_name || '';
      if (mobEl && !mobEl.value) mobEl.value = liveProfile.phone || '';
      if (emailEl && !emailEl.value) emailEl.value = liveProfile.email || '';
    }
  }

  async function refreshCustomerLiveData() {
    if (!isLiveMode() || !isBackendReady() || !liveProfile?.id) return;
    liveLoadingCount += 1;
    renderCustomerBookingLists();
    try {
      const { services, bookings } = await liveApi.fetchCustomerData(liveProfile.id);
      if (Array.isArray(services)) liveState.services = services;
      liveState.bookings = bookings || [];
      if (!activeCustomerBookingId || !liveState.bookings.some((b) => b.id === activeCustomerBookingId)) {
        activeCustomerBookingId = liveState.bookings[0]?.id || null;
      }
    } catch (err) {
      showToast(formatLiveError(err, SERVICE_UNAVAILABLE_MSG));
    } finally {
      liveLoadingCount = Math.max(0, liveLoadingCount - 1);
      renderAllModules();
    }
  }

  async function refreshDriverLiveData() {
    if (!isLiveMode() || !isBackendReady() || !liveProfile?.id) return;
    liveLoadingCount += 1;
    const statusTextEl = document.getElementById('drv-live-status-text');
    if (statusTextEl) statusTextEl.textContent = 'Refreshing requests...';
    try {
      const { bookings, rejections } = await liveApi.fetchDriverData(liveDriverRow);
      liveState.bookings = bookings || [];
      liveState.rejections = rejections || [];
      if (liveDriverRow) {
        driverOnline = liveDriverRow.availability_status === 'online';
      }
      if (statusTextEl) statusTextEl.textContent = `Updated at ${new Date().toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' })}`;
    } catch (err) {
      const msg = formatLiveError(err, SERVICE_UNAVAILABLE_MSG);
      if (statusTextEl) statusTextEl.textContent = msg;
      showToast(msg);
    } finally {
      liveLoadingCount = Math.max(0, liveLoadingCount - 1);
      renderAllModules();
    }
  }

  async function refreshAdminLiveData() {
    if (!isLiveMode() || !isBackendReady() || !liveProfile || liveProfile.role !== 'admin') return;
    liveLoadingCount += 1;
    const adminAlert = document.getElementById('admin-live-alert');
    if (adminAlert) adminAlert.hidden = true;
    try {
      const { customers, drivers, services, bookings } = await liveApi.fetchAdminData();
      liveState.customers = customers || [];
      liveState.drivers = drivers || [];
      liveState.services = services || [];
      liveState.bookings = bookings || [];
    } catch (err) {
      const msg = formatLiveError(err, SERVICE_UNAVAILABLE_MSG);
      if (adminAlert) {
        adminAlert.textContent = msg;
        adminAlert.hidden = false;
      }
      showToast(msg);
    } finally {
      liveLoadingCount = Math.max(0, liveLoadingCount - 1);
      renderAllModules();
    }
  }

  function applyLiveSessionContext(ctx) {
    if (!ctx || !ctx.user || !ctx.profile) {
      clearLiveMemoryState();
      isLoggedIn = false;
      return;
    }

    liveProfile = ctx.profile;
    liveDriverRow = ctx.driver || null;
    isLoggedIn = true;
    activeRole = ctx.profile.role;

    const adapter = typeof window !== 'undefined' ? window.CarTowingSupabaseAdapter?.mapping : null;
    if (ctx.profile.role === 'customer' && adapter) {
      currentUser = adapter.profiles.fromRow(ctx.profile);
    } else if (ctx.profile.role === 'driver' && adapter) {
      if (ctx.driver) {
        currentDriver = adapter.drivers.fromRow(ctx.driver, ctx.profile);
        driverOnline = ctx.driver.availability_status === 'online';
      } else {
        currentDriver = {
          id: null,
          userId: ctx.profile.id,
          fullName: ctx.profile.full_name,
          mobile: ctx.profile.phone || '',
          displayMobile: ctx.profile.phone || '',
          email: ctx.profile.email || '',
          city: '-',
          vehicleType: 'Pending Setup',
          vehiclePlate: '-',
          vehicleCapacity: '-',
          availability: 'Offline',
          accountStatus: ctx.profile.account_status === 'suspended' ? 'Suspended' : 'Active',
          approvalStatus: 'Pending Setup',
        };
        driverOnline = false;
      }
    } else if (ctx.profile.role === 'admin') {
      currentAdminEmail = ctx.profile.email || ctx.user.email || '';
    }
    syncBackendModeUI();
  }

  // =========================================================
  // DRIVER / TOWING PARTNER RENDERING (SHARED BOOKINGS)
  // =========================================================
  function getDriverPendingRequests() {
    const sourceBookings = getActiveBookings();
    if (isLiveMode()) {
      const rejectedIds = new Set(liveState.rejections.map((r) => r.bookingId));
      return sourceBookings.filter((b) => b.status === 'Pending' && !b.driverId && !rejectedIds.has(b.uuid));
    }
    return sourceBookings.filter((b) => b.status === 'Pending');
  }

  function getDriverActiveJob() {
    const sourceBookings = getActiveBookings();
    if (isLiveMode() && liveDriverRow?.id) {
      return sourceBookings.find(
        (b) => (b.status === 'Accepted' || b.status === 'In Progress') && b.driverId === liveDriverRow.id,
      ) || null;
    }
    const normDrv = normalizeMobile(currentDriver.mobile);
    if (activeDriverBookingId) {
      const explicit = sourceBookings.find(
        (b) => b.id === activeDriverBookingId && (b.status === 'Accepted' || b.status === 'In Progress'),
      );
      if (explicit) return explicit;
    }
    return sourceBookings.find(
      (b) => (b.status === 'Accepted' || b.status === 'In Progress') && normalizeMobile(b.driverMobile) === normDrv,
    ) || null;
  }

  function getDriverHistoryBookings() {
    const sourceBookings = getActiveBookings();
    if (isLiveMode() && liveDriverRow?.id) {
      const completed = sourceBookings.filter((b) => b.driverId === liveDriverRow.id && b.status === 'Completed');
      const rejected = liveState.rejections.map((rej) => ({
        uuid: rej.bookingId,
        id: rej.bookingId ? `#${rej.bookingId.slice(0, 8)}` : 'Rejected',
        service: 'Rejected Request',
        customerName: rej.rejectionReason || 'Rejected by you',
        pickup: 'Excluded from your queue',
        drop: 'Still available to other approved drivers',
        status: 'Rejected',
        time: rej.rejectedAt,
        carModel: '',
      }));
      return [...completed, ...rejected];
    }
    const normDrv = normalizeMobile(currentDriver.mobile);
    return sourceBookings.filter(
      (b) => normalizeMobile(b.driverMobile) === normDrv && (b.status === 'Completed' || b.status === 'Rejected'),
    );
  }

  function renderDriverProfile() {
    const initials = getInitials(currentDriver.fullName);

    const drvHomeAvatar = document.getElementById('drv-home-avatar');
    const drvHomeName = document.getElementById('driver-home-heading');
    const drvHomeVehicle = document.getElementById('drv-home-vehicle');

    if (drvHomeAvatar) drvHomeAvatar.textContent = initials;
    if (drvHomeName) drvHomeName.textContent = currentDriver.fullName;
    if (drvHomeVehicle) drvHomeVehicle.textContent = `${currentDriver.vehicleType} • ${currentDriver.vehiclePlate}`;

    const drvProfileAvatar = document.getElementById('drv-profile-avatar');
    const drvProfileName = document.getElementById('drv-profile-name');
    const drvProfilePhone = document.getElementById('drv-profile-phone');
    const drvProfileEmail = document.getElementById('drv-profile-email');

    if (drvProfileAvatar) drvProfileAvatar.textContent = initials;
    if (drvProfileName) drvProfileName.textContent = currentDriver.fullName;
    if (drvProfilePhone) drvProfilePhone.textContent = currentDriver.displayMobile || currentDriver.mobile;
    if (drvProfileEmail) drvProfileEmail.textContent = `${currentDriver.email} • ${currentDriver.city}`;

    const typeEl = document.getElementById('drv-vehicle-type');
    const plateEl = document.getElementById('drv-vehicle-plate');
    const capEl = document.getElementById('drv-vehicle-capacity');
    const cityEl = document.getElementById('drv-vehicle-city');

    if (typeEl) typeEl.textContent = currentDriver.vehicleType;
    if (plateEl) plateEl.textContent = currentDriver.vehiclePlate;
    if (capEl) capEl.textContent = currentDriver.vehicleCapacity;
    if (cityEl) cityEl.textContent = currentDriver.city;
  }

  function renderDriverOnlineState() {
    const toggleBtn = document.getElementById('btn-driver-online-toggle');
    const dot = document.getElementById('drv-online-dot');
    const title = document.getElementById('drv-online-title');
    const sub = document.getElementById('drv-online-sub');
    const approvalAlert = document.getElementById('drv-approval-alert');

    const live = isLiveMode();
    const isApprovedLive = !live || (liveDriverRow && liveDriverRow.verification_status === 'approved');

    if (approvalAlert) {
      if (!live) {
        approvalAlert.hidden = true;
      } else if (!liveDriverRow) {
        approvalAlert.hidden = false;
        approvalAlert.innerHTML = '<span class="demo-notice-badge">PARTNER SETUP REQUIRED</span><p>Your partner account is authenticated, but your vehicle record is not saved yet. Complete Driver Registration to submit for admin approval.</p>';
      } else if (liveDriverRow.verification_status === 'pending') {
        approvalAlert.hidden = false;
        approvalAlert.innerHTML = '<span class="demo-notice-badge">PENDING ADMIN APPROVAL</span><p>Your partner registration is under admin review. Only approved drivers can go online or accept live bookings.</p>';
      } else if (liveDriverRow.verification_status === 'rejected') {
        approvalAlert.hidden = false;
        approvalAlert.innerHTML = '<span class="demo-notice-badge">PARTNER APPLICATION REJECTED</span><p>Your partner account was rejected by an administrator. Contact support for details.</p>';
      } else {
        approvalAlert.hidden = true;
      }
    }

    if (toggleBtn) {
      toggleBtn.classList.toggle('is-on', driverOnline);
      toggleBtn.setAttribute('aria-checked', String(driverOnline));
      toggleBtn.disabled = live && !isApprovedLive;
    }
    if (dot) dot.classList.toggle('is-offline', !driverOnline);
    if (title) {
      title.textContent = driverOnline ? 'Online' : 'Offline';
    }
    if (sub) {
      if (live && !isApprovedLive) {
        sub.textContent = 'Disabled until administrator approves your partner profile';
      } else {
        sub.textContent = driverOnline
          ? 'Ready to accept booking requests'
          : 'Paused — toggle Online to receive booking requests';
      }
    }
  }

  function renderDriverStatsAndActiveBanner() {
    const historyJobs = getDriverHistoryBookings();
    const completedJobs = historyJobs.filter((item) => item.status === 'Completed');
    const activeJob = getDriverActiveJob();
    const todayCount = completedJobs.filter((item) => isSameToday(item.time)).length + (activeJob ? 1 : 0);
    const totalEarnings = completedJobs.reduce((sum, item) => sum + (Number(item.demoAmount) || 0), 0);

    const statToday = document.getElementById('drv-stat-today');
    const statCompleted = document.getElementById('drv-stat-completed');
    const statEarnings = document.getElementById('drv-stat-earnings');
    const earningsTotal = document.getElementById('drv-earnings-total');
    const earningsCount = document.getElementById('drv-earnings-trips-count');

    if (statToday) statToday.textContent = String(todayCount);
    if (statCompleted) statCompleted.textContent = String(completedJobs.length);
    if (statEarnings) {
      statEarnings.textContent = isLiveMode()
        ? `${completedJobs.length} ${completedJobs.length === 1 ? 'Trip' : 'Trips'}`
        : `$${totalEarnings.toFixed(2)}`;
    }
    if (earningsTotal) {
      earningsTotal.textContent = isLiveMode()
        ? `${completedJobs.length} ${completedJobs.length === 1 ? 'Trip' : 'Trips'}`
        : `$${totalEarnings.toFixed(2)}`;
    }
    if (earningsCount) {
      earningsCount.textContent = `${completedJobs.length} ${completedJobs.length === 1 ? 'completed trip' : 'completed trips'}`;
    }

    const activeBanner = document.getElementById('drv-active-banner');
    if (activeBanner) {
      activeBanner.hidden = !activeJob;
      if (activeJob) {
        document.getElementById('drv-active-banner-title').textContent = `${activeJob.service} • ${activeJob.id} (${activeJob.status})`;
        document.getElementById('drv-active-banner-route').textContent = `${activeJob.pickup} → ${activeJob.drop}`;
      }
    }
  }

  function createDriverRequestCard(req) {
    const card = document.createElement('article');
    card.className = 'request-card';
    card.dataset.requestId = req.id;

    const live = isLiveMode();
    const custLabel = live ? `Booking ${req.id}` : (req.customerName || 'Customer');
    const distLabel = req.distance || (live ? formatDisplayTime(req.time) : '~4.5 km');

    card.innerHTML = `
      <div class="request-card-head">
        <strong>${escapeHtml(req.service)}</strong>
        <span class="eta-chip">${live ? 'Pending' : 'Request'} &bull; ${escapeHtml(req.id)}</span>
      </div>
      <div class="request-customer-row">
        <span>${live ? 'Request' : 'Customer'}: <strong>${escapeHtml(custLabel)}</strong></span>
        <span>${escapeHtml(distLabel)}</span>
      </div>
      <div class="request-route-box">
        <div class="request-route-line">
          <span class="request-dot is-pickup" aria-hidden="true"></span>
          <span>Pickup: ${escapeHtml(req.pickup)}</span>
        </div>
        <div class="request-route-line">
          <span class="request-dot is-drop" aria-hidden="true"></span>
          <span>Drop: ${escapeHtml(req.drop)}</span>
        </div>
      </div>
      <div class="request-meta-grid">
        <div><span>Car Type</span><strong>${escapeHtml(req.vehicleType || 'Sedan')} &bull; ${escapeHtml(req.carModel)}</strong></div>
        <div><span>${live ? 'Requested' : 'Est. Distance'}</span><strong>${escapeHtml(live ? formatDisplayTime(req.time) : (req.distance || '~4.5 km'))}</strong></div>
      </div>
      <div class="request-actions-row">
        <button type="button" class="btn-reject-req" data-reject-id="${escapeHtml(req.id)}">Reject</button>
        <button type="button" class="btn-accept-req" data-accept-id="${escapeHtml(req.id)}">Accept</button>
      </div>
    `;

    card.querySelector('[data-accept-id]')?.addEventListener('click', (e) => acceptDriverRequest(req.id, e.currentTarget));
    card.querySelector('[data-reject-id]')?.addEventListener('click', (e) => rejectDriverRequest(req.id, e.currentTarget));

    return card;
  }

  function createEmptyRequestsCard(message, buttonLabel, onClick) {
    const card = document.createElement('div');
    card.className = 'detail-card empty-state-card';
    const title = document.createElement('h2');
    title.textContent = driverOnline ? 'No Pending Requests' : 'You Are Offline';
    const text = document.createElement('p');
    text.textContent = message;
    const btn = document.createElement('button');
    btn.type = 'button';
    btn.className = 'btn-outline-orange';
    btn.textContent = buttonLabel;
    btn.addEventListener('click', onClick);
    card.append(title, text, btn);
    return card;
  }

  function renderDriverRequests() {
    const pending = getDriverPendingRequests();
    const homeList = document.getElementById('drv-home-requests-list');
    const fullList = document.getElementById('drv-requests-list');
    const subtitle = document.getElementById('drv-requests-subtitle');
    const live = isLiveMode();
    const isApprovedLive = !live || (liveDriverRow && liveDriverRow.verification_status === 'approved');

    if (subtitle) {
      if (live && !isApprovedLive) {
        subtitle.textContent = 'Awaiting admin approval';
      } else {
        subtitle.textContent = driverOnline
          ? `${pending.length} pending ${pending.length === 1 ? 'request' : 'requests'}`
          : 'Currently Offline';
      }
    }

    const goOnlineAction = async () => {
      await setDriverAvailability(true, true);
    };

    const addSampleRequestAction = () => {
      if (live) {
        refreshDriverLiveData();
        return;
      }
      const id = `#CTA-${bookingCounter++}`;
      demoBookings.unshift({
        id,
        customerMobile: '5550194420',
        customerName: 'Jordan Lee',
        customerPhone: '+1 (555) 019-4420',
        driverMobile: null,
        driverName: null,
        driverVehicle: null,
        pickup: '500 Barton Springs Rd',
        drop: 'Metro Auto Care Center',
        vehicleType: 'Sedan',
        carModel: 'Hyundai Elantra 2022',
        service: 'Car Towing',
        status: 'Pending',
        distance: '~4.8 km',
        demoAmount: 85,
        eta: 'Awaiting partner match',
        time: 'Just now',
      });
      saveBookingsState();
      renderAllModules();
      announce(`Added request ${id}.`);
    };

    const renderListInto = (container, limit) => {
      if (!container) return;
      container.replaceChildren();
      if (live && !isApprovedLive) {
        container.appendChild(createEmptyRequestsCard('Only approved active drivers can view and accept booking requests.', 'Refresh Status', refreshDriverLiveData));
      } else if (!driverOnline) {
        container.appendChild(createEmptyRequestsCard('You are currently Offline. Go Online to receive booking requests.', 'Go Online', goOnlineAction));
      } else if (pending.length === 0) {
        container.appendChild(
          createEmptyRequestsCard(
            live ? 'No eligible pending bookings right now.' : 'No pending requests right now.',
            live ? 'Refresh Requests' : 'Add Dispatch Request',
            addSampleRequestAction,
          ),
        );
      } else {
        const items = typeof limit === 'number' ? pending.slice(0, limit) : pending;
        items.forEach((req) => container.appendChild(createDriverRequestCard(req)));
      }
    };

    renderListInto(homeList, 2);
    renderListInto(fullList, null);
  }

  function renderDriverActiveJob() {
    const emptyEl = document.getElementById('drv-active-empty');
    const contentEl = document.getElementById('drv-active-content');
    const headerIdEl = document.getElementById('drv-active-id');
    const job = getDriverActiveJob();

    if (!job) {
      if (emptyEl) emptyEl.hidden = false;
      if (contentEl) contentEl.hidden = true;
      if (headerIdEl) headerIdEl.textContent = 'No active booking';
      return;
    }

    const live = isLiveMode();
    activeDriverBookingId = job.id;
    if (emptyEl) emptyEl.hidden = true;
    if (contentEl) contentEl.hidden = false;
    if (headerIdEl) headerIdEl.textContent = `Booking ${job.id}`;

    document.getElementById('drv-active-status-badge').textContent = job.status;
    document.getElementById('drv-active-distance').textContent = job.distance || formatDisplayTime(job.time);
    document.getElementById('drv-active-service').textContent = job.service;
    document.getElementById('drv-active-car').textContent = `${job.vehicleType || 'Sedan'} • ${job.carModel}`;
    document.getElementById('drv-active-customer').textContent = live ? `Customer (${job.id})` : (job.customerName || 'Customer');
    document.getElementById('drv-active-contact').textContent = live
      ? 'Customer contact protected'
      : `${job.customerPhone || 'Customer contact protected'}`;
    document.getElementById('drv-active-pickup').textContent = job.pickup;
    document.getElementById('drv-active-drop').textContent = job.drop;
    document.getElementById('drv-detail-id').textContent = job.id;
    document.getElementById('drv-detail-service').textContent = job.service;
    document.getElementById('drv-detail-car').textContent = `${job.vehicleType || 'Sedan'} • ${job.carModel}`;
    document.getElementById('drv-detail-distance').textContent = job.distance || 'Pending route';
    document.getElementById('drv-detail-payout').textContent = live ? 'Settled via dispatch' : `$${Number(job.demoAmount || 0).toFixed(2)}`;

    const activeIdx = job.status === 'In Progress' ? 1 : 0;
    const steps = document.querySelectorAll('#drv-active-stepper .step');
    steps.forEach((stepEl, index) => {
      stepEl.classList.remove('is-done', 'is-current');
      stepEl.removeAttribute('aria-current');
      if (index < activeIdx) stepEl.classList.add('is-done');
      if (index === activeIdx) {
        stepEl.classList.add('is-current');
        stepEl.setAttribute('aria-current', 'step');
      }
    });

    const startBtn = document.getElementById('btn-driver-start-job');
    if (startBtn) {
      startBtn.hidden = job.status !== 'Accepted';
    }
  }

  function renderDriverHistoryAndEarnings() {
    const earningsList = document.getElementById('drv-earnings-list');
    const historyList = document.getElementById('drv-history-list');
    const historyCount = document.getElementById('drv-history-count');

    const historyJobs = getDriverHistoryBookings();
    const completedOnly = historyJobs.filter((item) => item.status === 'Completed');
    const live = isLiveMode();

    if (earningsList) {
      earningsList.replaceChildren();
      if (completedOnly.length === 0) {
        const empty = document.createElement('div');
        empty.className = 'detail-card empty-state-card';
        empty.innerHTML = '<h2>No Completed Jobs Yet</h2><p>Completed towing and roadside assistance jobs will appear here.</p>';
        earningsList.appendChild(empty);
      } else {
        completedOnly.forEach((job) => {
          const card = document.createElement('div');
          card.className = 'booking-summary-card';
          card.innerHTML = `
            <div class="booking-card-top">
              <strong>${escapeHtml(job.service)} &bull; ${escapeHtml(job.id)}</strong>
              <span class="status-pill is-completed-status">${live ? 'Completed' : `+$${Number(job.demoAmount || 0).toFixed(2)}`}</span>
            </div>
            <div class="booking-route-mini">${escapeHtml(job.pickup)} &rarr; ${escapeHtml(job.drop)}</div>
            <div class="booking-meta-mini">
              <span>${escapeHtml(live ? job.carModel : `${job.customerName} • ${job.carModel}`)}</span>
              <span>${escapeHtml(formatDisplayTime(job.time))}</span>
            </div>
          `;
          earningsList.appendChild(card);
        });
      }
    }

    if (historyList) {
      historyList.replaceChildren();
      if (historyJobs.length === 0) {
        const empty = document.createElement('div');
        empty.className = 'detail-card empty-state-card';
        empty.innerHTML = '<h2>No Partner History Yet</h2><p>Completed or rejected requests will appear here.</p>';
        historyList.appendChild(empty);
      } else {
        historyJobs.forEach((job) => {
          const card = document.createElement('div');
          card.className = 'booking-summary-card';
          card.innerHTML = `
            <div class="booking-card-top">
              <strong>${escapeHtml(job.service)}</strong>
              <span class="status-pill ${getStatusPillClass(job.status)}">${escapeHtml(job.status)}</span>
            </div>
            <div class="booking-route-mini">${escapeHtml(job.pickup)} &rarr; ${escapeHtml(job.drop)}</div>
            <div class="booking-meta-mini">
              <span>${escapeHtml(job.id)} &bull; ${escapeHtml(job.customerName || job.carModel || '')}</span>
              <span>${escapeHtml(formatDisplayTime(job.time))}</span>
            </div>
          `;
          historyList.appendChild(card);
        });
      }
    }

    if (historyCount) {
      historyCount.textContent = `${historyJobs.length} ${historyJobs.length === 1 ? 'job' : 'jobs'}`;
    }
  }

  function renderAllDriverViews() {
    renderDriverProfile();
    renderDriverOnlineState();
    renderDriverStatsAndActiveBanner();
    renderDriverRequests();
    renderDriverActiveJob();
    renderDriverHistoryAndEarnings();
    renderDriverLiveMap();
  }

  async function acceptDriverRequest(requestId, triggerBtn = null) {
    const req = getActiveBookings().find((b) => b.id === requestId && b.status === 'Pending');
    if (!req) return;

    if (isLiveMode()) {
      await withBusyButton(triggerBtn, 'Accepting...', async () => {
        try {
          const accepted = await liveApi.acceptBooking(req.uuid);
          activeDriverBookingId = accepted.id;
          await refreshDriverLiveData();
          navigateTo('driver-active');
          showToast(`Accepted booking ${accepted.id}`);
          announce(`Accepted booking ${accepted.id}.`);
        } catch (err) {
          showToast(formatLiveError(err, 'Booking could not be accepted (it may already be claimed).'));
          await refreshDriverLiveData();
        }
      });
      return;
    }

    req.status = 'Accepted';
    req.driverMobile = currentDriver.mobile;
    req.driverName = currentDriver.fullName;
    req.driverVehicle = `${currentDriver.vehicleType} • ${currentDriver.vehiclePlate}`;
    req.eta = 'Partner accepted';
    activeDriverBookingId = req.id;

    saveBookingsState();
    renderAllModules();
    navigateTo('driver-active');
    showToast(`Accepted request ${req.id}`);
    announce(`Accepted request ${req.id} for ${req.customerName}.`);
  }

  const drvRejectDialog = document.getElementById('driver-reject-dialog');
  const drvRejectForm = document.getElementById('driver-reject-form');
  const drvRejectBookingUuid = document.getElementById('drv-reject-booking-uuid');
  const drvRejectReasonInput = document.getElementById('drv-reject-reason');
  const drvRejectConfirmBtn = document.getElementById('btn-confirm-driver-reject');

  document.getElementById('btn-close-driver-reject')?.addEventListener('click', () => drvRejectDialog?.close());
  document.getElementById('btn-cancel-driver-reject')?.addEventListener('click', () => drvRejectDialog?.close());
  drvRejectDialog?.addEventListener('click', (e) => {
    if (e.target === drvRejectDialog) drvRejectDialog.close();
  });

  drvRejectForm?.addEventListener('submit', async (e) => {
    e.preventDefault();
    const uuid = drvRejectBookingUuid?.value;
    if (!uuid || !isLiveMode()) {
      drvRejectDialog?.close();
      return;
    }
    const reason = (drvRejectReasonInput?.value || '').trim() || null;
    await withBusyButton(drvRejectConfirmBtn, 'Rejecting...', async () => {
      try {
        await liveApi.rejectBooking(uuid, reason);
        drvRejectDialog?.close();
        drvRejectForm.reset();
        await refreshDriverLiveData();
        showToast('Booking rejected (still available to other drivers)');
        announce('Booking rejected and removed from your pending queue.');
      } catch (err) {
        showToast(formatLiveError(err, 'Unable to reject booking.'));
        drvRejectDialog?.close();
        await refreshDriverLiveData();
      }
    });
  });

  document.getElementById('btn-drv-refresh')?.addEventListener('click', () => {
    refreshDriverLiveData();
  });

  function rejectDriverRequest(requestId) {
    const req = getActiveBookings().find((b) => b.id === requestId && b.status === 'Pending');
    if (!req) return;

    if (isLiveMode()) {
      if (drvRejectDialog && drvRejectBookingUuid) {
        drvRejectBookingUuid.value = req.uuid;
        if (drvRejectReasonInput) drvRejectReasonInput.value = '';
        drvRejectDialog.showModal();
      }
      return;
    }

    req.status = 'Rejected';
    req.driverMobile = currentDriver.mobile;
    req.driverName = currentDriver.fullName;
    req.driverVehicle = `${currentDriver.vehicleType} • ${currentDriver.vehiclePlate}`;
    req.eta = 'Rejected';

    saveBookingsState();
    renderAllModules();
    showToast(`Rejected request ${req.id}`);
    announce(`Rejected request ${req.id}.`);
  }

  // =========================================================
  // VALIDATION HELPERS
  // =========================================================
  function setFieldValidityState(input, isValid) {
    if (!input) return;
    input.classList.toggle('user-invalid-fallback', !isValid);
    input.setAttribute('aria-invalid', isValid ? 'false' : 'true');
  }

  function validateInputField(input) {
    if (!input) return true;
    const val = input.value.trim();
    if (input.tagName === 'SELECT') {
      return val.length > 0;
    }
    if (input.type === 'tel') {
      return normalizeMobile(val).length >= 7;
    }
    if (input.type === 'email') {
      return /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(val);
    }
    const minLen = Number(input.getAttribute('minlength')) || 1;
    return val.length >= minLen;
  }

  function attachBlurAndInputValidation(formEl, customValidator) {
    if (!formEl) return;
    const controls = formEl.querySelectorAll('input:not([type="radio"]):not([type="file"]), select');
    controls.forEach((control) => {
      control.setAttribute('aria-invalid', 'false');

      control.addEventListener('blur', () => {
        const valid = customValidator ? customValidator(control) : validateInputField(control);
        setFieldValidityState(control, valid);
      });

      const evtName = control.tagName === 'SELECT' ? 'change' : 'input';
      control.addEventListener(evtName, () => {
        const valid = customValidator ? customValidator(control) : validateInputField(control);
        if (valid) setFieldValidityState(control, true);
      });
    });
  }

  // Show/Hide Password Toggles
  document.querySelectorAll('[data-toggle-password]').forEach((toggleBtn) => {
    toggleBtn.addEventListener('click', () => {
      const input = document.getElementById(toggleBtn.dataset.togglePassword);
      if (!input) return;

      const showing = input.type === 'text';
      input.type = showing ? 'password' : 'text';
      toggleBtn.setAttribute('aria-pressed', String(!showing));
      toggleBtn.setAttribute('aria-label', showing ? 'Show password' : 'Hide password');

      const eyeIcon = toggleBtn.querySelector('.icon-eye');
      const eyeOffIcon = toggleBtn.querySelector('.icon-eye-off');
      if (eyeIcon) eyeIcon.hidden = !showing;
      if (eyeOffIcon) eyeOffIcon.hidden = showing;
    });
  });

  // Bind navigation triggers
  document.querySelectorAll('[data-nav]').forEach((el) => {
    el.addEventListener('click', () => {
      navigateTo(el.dataset.nav);
    });
  });

  document.querySelectorAll('[data-back="true"]').forEach((btn) => {
    btn.addEventListener('click', goBack);
  });

  protoPills.forEach((pill) => {
    pill.addEventListener('click', () => {
      navigateTo(pill.dataset.goto);
    });
  });

  // =========================================================
  // LOGIN ROLE SWITCHER & LOGIN FLOWS
  // =========================================================
  const roleTabBtns = document.querySelectorAll('[data-login-role]');
  const loginSwitchPrompt = document.getElementById('login-switch-prompt');
  const goRegisterBtn = document.getElementById('btn-go-register');
  const forgotSampleCreds = document.getElementById('forgot-sample-creds');
  const loginForm = document.getElementById('login-form');
  const loginMobileInput = document.getElementById('login-mobile');
  const loginEmailInput = document.getElementById('login-email');
  const loginPasswordInput = document.getElementById('login-password');
  const loginFormError = document.getElementById('login-form-error');
  const loginResendPanel = document.getElementById('login-resend-panel');
  const loginResendDesc = document.getElementById('login-resend-desc');
  const loginResendStatus = document.getElementById('login-resend-status');
  const resendConfirmBtn = document.getElementById('btn-resend-confirmation');
  const RESEND_COOLDOWN_SECONDS = 60;
  let resendInFlight = false;
  let resendCooldownUntil = 0;
  let resendCooldownTimer = null;

  function setResendStatus(message = '', isError = false) {
    if (!loginResendStatus) return;
    if (!message) {
      loginResendStatus.hidden = true;
      loginResendStatus.textContent = '';
      loginResendStatus.className = 'form-alert-success';
      return;
    }
    loginResendStatus.className = isError ? 'form-alert-error' : 'form-alert-success';
    loginResendStatus.textContent = message;
    loginResendStatus.hidden = false;
  }

  function updateResendButtonState() {
    if (!resendConfirmBtn) return;
    const remaining = Math.max(0, Math.ceil((resendCooldownUntil - Date.now()) / 1000));
    if (resendInFlight) {
      resendConfirmBtn.disabled = true;
      resendConfirmBtn.textContent = 'Sending...';
      return;
    }
    if (remaining > 0) {
      resendConfirmBtn.disabled = true;
      resendConfirmBtn.textContent = `Resend Confirmation Email (${remaining}s)`;
      return;
    }
    resendConfirmBtn.disabled = false;
    resendConfirmBtn.textContent = 'Resend Confirmation Email';
    if (resendCooldownTimer) {
      clearInterval(resendCooldownTimer);
      resendCooldownTimer = null;
    }
  }

  function startResendCooldown(seconds = RESEND_COOLDOWN_SECONDS) {
    const safeSecs = Math.max(1, Number(seconds) || RESEND_COOLDOWN_SECONDS);
    resendCooldownUntil = Date.now() + safeSecs * 1000;
    if (resendCooldownTimer) {
      clearInterval(resendCooldownTimer);
    }
    updateResendButtonState();
    resendCooldownTimer = setInterval(updateResendButtonState, 1000);
  }

  function showResendConfirmationPanel(prefillEmail = '') {
    if (!isLiveMode() || !loginResendPanel) return;
    if (prefillEmail && loginEmailInput) {
      loginEmailInput.value = prefillEmail;
      setFieldValidityState(loginEmailInput, true);
    }
    if (loginResendDesc) {
      loginResendDesc.textContent = 'Check your inbox for a confirmation link before signing in. Didn\u2019t receive it?';
    }
    setResendStatus('');
    loginResendPanel.hidden = false;
    updateResendButtonState();
  }

  function hideResendConfirmationPanel() {
    if (loginResendPanel) loginResendPanel.hidden = true;
    setResendStatus('');
  }

  resendConfirmBtn?.addEventListener('click', async () => {
    if (!isLiveMode() || resendInFlight) return;
    if (!isBackendReady()) {
      setResendStatus(SERVICE_UNAVAILABLE_MSG, true);
      announce(SERVICE_UNAVAILABLE_MSG);
      return;
    }
    const remaining = Math.max(0, Math.ceil((resendCooldownUntil - Date.now()) / 1000));
    if (remaining > 0) {
      updateResendButtonState();
      return;
    }

    const emailValid = validateInputField(loginEmailInput);
    setFieldValidityState(loginEmailInput, emailValid);
    const email = (loginEmailInput?.value || '').trim();
    if (!email || !emailValid) {
      setResendStatus('Enter a valid email address above before requesting a confirmation email.', true);
      loginEmailInput?.focus();
      announce('Please enter a valid email address.');
      return;
    }

    resendInFlight = true;
    setResendStatus('');
    updateResendButtonState();
    try {
      await liveApi.resendConfirmationEmail(email);
      const genericMsg = 'If an unconfirmed account exists for this email address, a confirmation link has been sent. Please check your inbox and spam folder.';
      setResendStatus(genericMsg, false);
      showToast('If an unconfirmed account exists for that email, a confirmation link has been sent.');
      announce(genericMsg);
      startResendCooldown(RESEND_COOLDOWN_SECONDS);
    } catch (err) {
      if (typeof liveApi.isRateLimitError === 'function' && liveApi.isRateLimitError(err)) {
        const waitSecs = typeof liveApi.extractRateLimitCooldownSeconds === 'function'
          ? liveApi.extractRateLimitCooldownSeconds(err)
          : RESEND_COOLDOWN_SECONDS;
        startResendCooldown(waitSecs);
        const rateMsg = `Too many email requests. Please wait ${waitSecs} seconds before trying again.`;
        setResendStatus(rateMsg, true);
        announce(rateMsg);
      } else {
        const msg = formatLiveError(err, 'Unable to resend confirmation email right now. Please try again shortly.');
        setResendStatus(msg, true);
        announce(msg);
      }
    } finally {
      resendInFlight = false;
      updateResendButtonState();
    }
  });

  function updateLoginRoleUI(role) {
    selectedLoginRole = ['driver', 'admin'].includes(role) ? role : 'customer';

    roleTabBtns.forEach((btn) => {
      const active = btn.dataset.loginRole === selectedLoginRole;
      btn.classList.toggle('is-active', active);
      btn.setAttribute('aria-pressed', String(active));
    });

    if (loginSwitchPrompt && goRegisterBtn) {
      if (selectedLoginRole === 'driver') {
        loginSwitchPrompt.textContent = 'Want to drive with CAR TOWING APP?';
        goRegisterBtn.textContent = 'Register as Towing Partner';
        goRegisterBtn.dataset.nav = 'driver-register';
      } else {
        loginSwitchPrompt.textContent = 'New to CAR TOWING APP?';
        goRegisterBtn.textContent = 'Create New Account';
        goRegisterBtn.dataset.nav = 'register';
      }
    }

    if (forgotSampleCreds) {
      const sample = selectedLoginRole === 'driver' ? DEMO_SAMPLE_CREDS.driver : DEMO_SAMPLE_CREDS.customer;
      forgotSampleCreds.innerHTML = `Mobile: <code>${escapeHtml(sample.mobile)}</code> &bull; Password: <code>${escapeHtml(sample.pass)}</code>`;
    }

    if (loginFormError) {
      loginFormError.hidden = true;
      loginFormError.textContent = '';
    }
  }

  roleTabBtns.forEach((btn) => {
    btn.addEventListener('click', () => {
      const role = btn.dataset.loginRole;
      updateLoginRoleUI(role);
      if (role === 'admin') {
        navigateTo('admin-login');
      } else if (!SCREEN_MAP['admin-login'].el.hidden) {
        navigateTo('login');
      }
    });
  });

  attachBlurAndInputValidation(loginForm);

  function fillDemoLoginCredentials() {
    const sample = selectedLoginRole === 'driver' ? DEMO_SAMPLE_CREDS.driver : DEMO_SAMPLE_CREDS.customer;

    if (loginMobileInput) {
      loginMobileInput.value = sample.mobile;
      setFieldValidityState(loginMobileInput, true);
    }
    if (loginPasswordInput) {
      loginPasswordInput.value = sample.pass;
      setFieldValidityState(loginPasswordInput, true);
    }
    if (loginFormError) {
      loginFormError.hidden = true;
      loginFormError.textContent = '';
    }
  }

  document.getElementById('btn-fill-demo-login')?.addEventListener('click', fillDemoLoginCredentials);

  loginForm?.addEventListener('submit', async (event) => {
    event.preventDefault();
    if (loginFormError) {
      loginFormError.hidden = true;
      loginFormError.textContent = '';
    }

    if (isLiveMode()) {
      if (!isBackendReady()) {
        if (loginFormError) {
          loginFormError.textContent = SERVICE_UNAVAILABLE_MSG;
          loginFormError.hidden = false;
        }
        announce(SERVICE_UNAVAILABLE_MSG);
        return;
      }
      const emailValid = validateInputField(loginEmailInput);
      const passValid = validateInputField(loginPasswordInput);
      setFieldValidityState(loginEmailInput, emailValid);
      setFieldValidityState(loginPasswordInput, passValid);

      if (!emailValid) {
        loginEmailInput?.focus();
        announce('Please enter a valid email address.');
        return;
      }
      if (!passValid) {
        loginPasswordInput.focus();
        announce('Password must be at least 6 characters.');
        return;
      }

      const submitBtn = loginForm.querySelector('button[type="submit"]');
      await withBusyButton(submitBtn, 'Signing in...', async () => {
        try {
          const targetRole = selectedLoginRole === 'driver' ? 'driver' : 'customer';
          const ctx = await liveApi.signInWithRole({
            email: loginEmailInput.value.trim(),
            password: loginPasswordInput.value,
            expectedRole: targetRole,
          });
          applyLiveSessionContext(ctx);
          hideResendConfirmationPanel();
          loginForm.reset();

          if (targetRole === 'driver') {
            await refreshDriverLiveData();
            if (!liveDriverRow) {
              navigationHistory = ['driver-register'];
              navigateTo('driver-register');
              showToast('Complete your towing partner vehicle details to finish setup.');
            } else {
              navigationHistory = ['driver-home'];
              navigateTo('driver-home');
              showToast(`Signed in as Partner ${currentDriver.fullName}`);
            }
          } else {
            await refreshCustomerLiveData();
            navigationHistory = ['home'];
            navigateTo('home');
            showToast(`Welcome back, ${currentUser.fullName}`);
          }
        } catch (err) {
          const rawMsg = String(err?.message || '').toLowerCase();
          const rawCode = String(err?.code || '').toLowerCase();
          if (rawCode === 'email_not_confirmed' || rawMsg.includes('email not confirmed')) {
            showResendConfirmationPanel(loginEmailInput?.value.trim());
          }
          const msg = formatLiveError(err, 'Sign in failed. Verify your email and password.');
          if (loginFormError) {
            loginFormError.textContent = msg;
            loginFormError.hidden = false;
          }
          announce(msg);
        }
      });
      return;
    }

    const mobileValid = validateInputField(loginMobileInput);
    const passValid = validateInputField(loginPasswordInput);
    setFieldValidityState(loginMobileInput, mobileValid);
    setFieldValidityState(loginPasswordInput, passValid);

    if (!mobileValid) {
      loginMobileInput.focus();
      announce('Please enter a valid mobile number.');
      return;
    }
    if (!passValid) {
      loginPasswordInput.focus();
      announce('Password must be at least 6 characters.');
      return;
    }

    const normalizedInputMobile = normalizeMobile(loginMobileInput.value);
    const enteredDigest = demoCredentialToken(loginPasswordInput.value);

    if (selectedLoginRole === 'driver') {
      const matchedDriver = demoDrivers.find(
        (drv) => normalizeMobile(drv.mobile) === normalizedInputMobile && drv.demoToken === enteredDigest,
      );

      if (!matchedDriver) {
        if (loginFormError) {
          loginFormError.textContent = 'Invalid partner credentials.';
          loginFormError.hidden = false;
        }
        announce('Invalid partner credentials.');
        return;
      }

      isLoggedIn = true;
      activeRole = 'driver';
      currentDriver = stripDemoAuthToken(matchedDriver);
      activeDriverBookingId = null;
      saveAuthState();
      renderAllModules();
      loginForm.reset();
      navigationHistory = ['driver-home'];
      navigateTo('driver-home');
      showToast(`Signed in as Partner ${currentDriver.fullName}`);
      announce(`Welcome back, Partner ${currentDriver.fullName}`);
      return;
    }

    const matchedUser = demoUsers.find(
      (user) => normalizeMobile(user.mobile) === normalizedInputMobile && user.demoToken === enteredDigest,
    );

    if (!matchedUser) {
      if (loginFormError) {
        loginFormError.textContent = 'Invalid mobile number or password.';
        loginFormError.hidden = false;
      }
      announce('Invalid credentials.');
      return;
    }

    if (matchedUser.accountStatus === 'Suspended' || matchedUser.accountStatus === 'Suspended (Demo)') {
      if (loginFormError) {
        loginFormError.textContent = 'This account has been suspended by an administrator.';
        loginFormError.hidden = false;
      }
      return;
    }

    isLoggedIn = true;
    activeRole = 'customer';
    currentUser = stripDemoAuthToken(matchedUser);
    activeCustomerBookingId = getCustomerBookings()[0]?.id || null;
    saveAuthState();
    renderAllModules();
    loginForm.reset();
    navigationHistory = ['home'];
    navigateTo('home');
    showToast(`Welcome back, ${currentUser.fullName}`);
    announce(`Welcome back, ${currentUser.fullName}`);
  });

  // Forgot Password Dialog
  const forgotDialog = document.getElementById('forgot-dialog');
  document.getElementById('btn-forgot-password')?.addEventListener('click', async () => {
    if (isLiveMode()) {
      if (!isBackendReady()) {
        if (loginFormError) {
          loginFormError.textContent = SERVICE_UNAVAILABLE_MSG;
          loginFormError.hidden = false;
        }
        return;
      }
      const email = (loginEmailInput?.value || '').trim();
      if (!email || !validateInputField(loginEmailInput)) {
        if (loginFormError) {
          loginFormError.textContent = 'Enter your registered email above first, then click Forgot Password to send a reset email.';
          loginFormError.hidden = false;
        }
        loginEmailInput?.focus();
        return;
      }
      try {
        await liveApi.sendPasswordReset(email);
        showToast(`Password reset email sent to ${email}`);
      } catch (err) {
        if (loginFormError) {
          loginFormError.textContent = formatLiveError(err, 'Unable to send password reset email.');
          loginFormError.hidden = false;
        }
      }
      return;
    }
    updateLoginRoleUI(selectedLoginRole);
    forgotDialog?.showModal();
  });
  document.getElementById('btn-close-forgot')?.addEventListener('click', () => forgotDialog?.close());
  document.getElementById('btn-apply-demo-creds')?.addEventListener('click', () => {
    fillDemoLoginCredentials();
    forgotDialog?.close();
    loginMobileInput?.focus();
  });
  forgotDialog?.addEventListener('click', (event) => {
    if (event.target === forgotDialog) forgotDialog.close();
  });

  // =========================================================
  // CUSTOMER REGISTRATION FLOW
  // =========================================================
  const registerForm = document.getElementById('register-form');
  const regNameInput = document.getElementById('reg-name');
  const regMobileInput = document.getElementById('reg-mobile');
  const regEmailInput = document.getElementById('reg-email');
  const regPasswordInput = document.getElementById('reg-password');
  const regConfirmInput = document.getElementById('reg-confirm-password');
  const regFormError = document.getElementById('register-form-error');

  function validateRegisterField(input) {
    if (input === regConfirmInput) {
      return validateInputField(input) && regConfirmInput.value === regPasswordInput.value;
    }
    return validateInputField(input);
  }

  attachBlurAndInputValidation(registerForm, validateRegisterField);

  regPasswordInput?.addEventListener('input', () => {
    if (regConfirmInput && regConfirmInput.value.length > 0) {
      setFieldValidityState(regConfirmInput, validateRegisterField(regConfirmInput));
    }
  });

  registerForm?.addEventListener('submit', async (event) => {
    event.preventDefault();
    if (regFormError) {
      regFormError.hidden = true;
      regFormError.textContent = '';
    }

    const fields = [regNameInput, regMobileInput, regEmailInput, regPasswordInput, regConfirmInput];
    let firstInvalid = null;

    fields.forEach((field) => {
      const valid = validateRegisterField(field);
      setFieldValidityState(field, valid);
      if (!valid && !firstInvalid) firstInvalid = field;
    });

    if (firstInvalid) {
      firstInvalid.focus();
      announce('Please check the highlighted registration fields.');
      return;
    }

    const fullNameVal = regNameInput.value.trim();
    const rawMobile = regMobileInput.value.trim();
    const emailVal = regEmailInput.value.trim();
    const passVal = regPasswordInput.value;

    if (isLiveMode()) {
      if (!isBackendReady()) {
        if (regFormError) {
          regFormError.textContent = SERVICE_UNAVAILABLE_MSG;
          regFormError.hidden = false;
        }
        announce(SERVICE_UNAVAILABLE_MSG);
        return;
      }
      const btn = document.getElementById('btn-register-submit');
      await withBusyButton(btn, 'Registering...', async () => {
        try {
          const result = await liveApi.registerCustomer({
            fullName: fullNameVal,
            mobile: normalizeMobile(rawMobile),
            email: emailVal,
            password: passVal,
          });
          registerForm.reset();
          if (result.needsEmailConfirmation) {
            updateLoginRoleUI('customer');
            navigateTo('login');
            showResendConfirmationPanel(emailVal);
            showToast('Check your email inbox for a confirmation link before signing in.');
            return;
          }
          hideResendConfirmationPanel();
          applyLiveSessionContext({ user: result.user, profile: result.profile, driver: null });
          await refreshCustomerLiveData();
          navigationHistory = ['home'];
          navigateTo('home');
          showToast(`Welcome, ${currentUser.fullName}`);
          announce(`Welcome, ${currentUser.fullName}`);
        } catch (err) {
          const msg = formatLiveError(err, SERVICE_UNAVAILABLE_MSG);
          if (regFormError) {
            regFormError.textContent = msg;
            regFormError.hidden = false;
          }
          announce(msg);
        }
      });
      return;
    }

    const normalizedMobile = normalizeMobile(rawMobile);
    const newUser = {
      fullName: fullNameVal,
      mobile: normalizedMobile,
      displayMobile: rawMobile,
      email: emailVal,
      demoToken: demoCredentialToken(passVal),
      accountStatus: 'Active',
    };

    const existingIdx = demoUsers.findIndex((u) => normalizeMobile(u.mobile) === normalizedMobile);
    if (existingIdx >= 0) demoUsers[existingIdx] = newUser;
    else demoUsers.unshift(newUser);

    isLoggedIn = true;
    activeRole = 'customer';
    currentUser = stripDemoAuthToken(newUser);
    activeCustomerBookingId = getCustomerBookings()[0]?.id || null;
    saveAuthState();
    renderAllModules();
    registerForm.reset();

    navigationHistory = ['home'];
    navigateTo('home');
    showToast(`Account created for ${currentUser.fullName}`);
    announce(`Customer account created for ${currentUser.fullName}`);
  });

  // =========================================================
  // DRIVER REGISTRATION FLOW
  // =========================================================
  const driverRegForm = document.getElementById('driver-register-form');
  const drvPhotoInput = document.getElementById('drv-reg-photo');
  const drvPhotoPreview = document.getElementById('drv-photo-preview');
  const drvPhotoFilename = document.getElementById('drv-photo-filename');
  let selectedDriverPhotoLabel = 'No photo selected';

  function updateDriverPhotoPreview(label, initialsText) {
    selectedDriverPhotoLabel = label;
    if (drvPhotoFilename) drvPhotoFilename.textContent = label;
    if (drvPhotoPreview) {
      drvPhotoPreview.classList.add('has-sample');
      drvPhotoPreview.textContent = initialsText || 'DP';
    }
  }

  drvPhotoInput?.addEventListener('change', () => {
    const file = drvPhotoInput.files?.[0];
    if (!file) return;
    const nameVal = document.getElementById('drv-reg-name')?.value || 'Partner';
    updateDriverPhotoPreview(file.name, getInitials(nameVal));
  });

  document.getElementById('btn-sample-driver-photo')?.addEventListener('click', () => {
    const nameVal = document.getElementById('drv-reg-name')?.value || 'Partner';
    updateDriverPhotoPreview('partner-avatar.jpg', getInitials(nameVal));
  });

  attachBlurAndInputValidation(driverRegForm);

  const driverRegFormError = document.getElementById('driver-reg-form-error');

  driverRegForm?.addEventListener('submit', async (event) => {
    event.preventDefault();
    if (driverRegFormError) {
      driverRegFormError.hidden = true;
      driverRegFormError.textContent = '';
    }

    const drvName = document.getElementById('drv-reg-name');
    const drvMobile = document.getElementById('drv-reg-mobile');
    const drvEmail = document.getElementById('drv-reg-email');
    const drvCity = document.getElementById('drv-reg-city');
    const drvVehicleType = document.getElementById('drv-reg-vehicle-type');
    const drvPlate = document.getElementById('drv-reg-plate');
    const drvCapacity = document.getElementById('drv-reg-capacity');
    const drvPassword = document.getElementById('drv-reg-password');

    const completingExistingDriver = isLiveMode() && liveProfile?.role === 'driver' && !liveDriverRow;
    const fields = completingExistingDriver
      ? [drvName, drvMobile, drvEmail, drvCity, drvVehicleType, drvPlate, drvCapacity]
      : [drvName, drvMobile, drvEmail, drvCity, drvVehicleType, drvPlate, drvCapacity, drvPassword];
    let firstInvalid = null;

    fields.forEach((field) => {
      const valid = validateInputField(field);
      setFieldValidityState(field, valid);
      if (!valid && !firstInvalid) firstInvalid = field;
    });

    if (firstInvalid) {
      firstInvalid.focus();
      announce('Please complete all required partner registration fields.');
      return;
    }

    const rawMobile = drvMobile.value.trim();
    const payload = {
      fullName: drvName.value.trim(),
      mobile: normalizeMobile(rawMobile),
      email: drvEmail.value.trim(),
      city: drvCity.value.trim(),
      vehicleType: drvVehicleType.value,
      vehiclePlate: drvPlate.value.trim().toUpperCase(),
      vehicleCapacity: drvCapacity.value,
      photoLabel: selectedDriverPhotoLabel,
      password: drvPassword.value,
    };

    if (isLiveMode()) {
      if (!isBackendReady()) {
        if (driverRegFormError) {
          driverRegFormError.textContent = SERVICE_UNAVAILABLE_MSG;
          driverRegFormError.hidden = false;
        }
        announce(SERVICE_UNAVAILABLE_MSG);
        return;
      }
      const btn = document.getElementById('btn-driver-reg-submit');
      await withBusyButton(btn, 'Submitting...', async () => {
        try {
          if (completingExistingDriver) {
            liveDriverRow = await liveApi.completeDriverProfile(liveProfile.id, payload);
            applyLiveSessionContext({ user: { id: liveProfile.id, email: liveProfile.email }, profile: liveProfile, driver: liveDriverRow });
            driverRegForm.reset();
            await refreshDriverLiveData();
            navigationHistory = ['driver-home'];
            navigateTo('driver-home');
            showToast('Partner vehicle profile submitted for admin approval');
            return;
          }

          const res = await liveApi.registerDriver(payload);
          driverRegForm.reset();
          if (res.needsEmailConfirmation) {
            updateLoginRoleUI('driver');
            navigateTo('login');
            showToast(`Verify email sent to ${payload.email}, then sign in as Driver.`);
            return;
          }
          applyLiveSessionContext({ user: res.user, profile: res.profile, driver: res.driver });
          await refreshDriverLiveData();
          navigationHistory = ['driver-home'];
          navigateTo('driver-home');
          showToast('Partner profile submitted (Pending Admin Approval)');
        } catch (err) {
          const msg = formatLiveError(err, 'Unable to register driver account.');
          if (driverRegFormError) {
            driverRegFormError.textContent = msg;
            driverRegFormError.hidden = false;
          }
          announce(msg);
        }
      });
      return;
    }

    const normalizedMobile = payload.mobile;
    const newDriver = {
      fullName: payload.fullName,
      mobile: normalizedMobile,
      displayMobile: rawMobile,
      email: payload.email,
      city: payload.city,
      vehicleType: payload.vehicleType,
      vehiclePlate: payload.vehiclePlate,
      vehicleCapacity: payload.vehicleCapacity,
      photoLabel: selectedDriverPhotoLabel,
      demoToken: demoCredentialToken(drvPassword.value),
      approvalStatus: 'Pending Review',
      availability: 'Online',
    };

    const existingIdx = demoDrivers.findIndex((d) => normalizeMobile(d.mobile) === normalizedMobile);
    if (existingIdx >= 0) demoDrivers[existingIdx] = newDriver;
    else demoDrivers.unshift(newDriver);

    isLoggedIn = true;
    activeRole = 'driver';
    currentDriver = stripDemoAuthToken(newDriver);
    activeDriverBookingId = null;
    saveAuthState();
    renderAllModules();
    driverRegForm.reset();

    navigationHistory = ['driver-home'];
    navigateTo('driver-home');
    showToast(`Partner profile registered for ${currentDriver.fullName}`);
    announce(`Partner registered for ${currentDriver.fullName}`);
  });

  // =========================================================
  // DRIVER CONTROLS (ONLINE, IN PROGRESS, COMPLETE, EDIT, LOGOUT)
  // =========================================================
  document.getElementById('btn-driver-online-toggle')?.addEventListener('click', async () => {
    await setDriverAvailability(!driverOnline, true);
  });

  document.getElementById('btn-driver-start-job')?.addEventListener('click', async (e) => {
    const job = getDriverActiveJob();
    if (!job || job.status !== 'Accepted') return;

    if (isLiveMode()) {
      await withBusyButton(e.currentTarget, 'Updating...', async () => {
        try {
          await liveApi.updateDriverBookingStatus(job.uuid, 'In Progress');
          await refreshDriverLiveData();
          showToast(`Booking ${job.id} is now In Progress`);
        } catch (err) {
          showToast(formatLiveError(err, 'Unable to update booking status.'));
        }
      });
      return;
    }

    job.status = 'In Progress';
    job.eta = 'Assistance in progress';
    saveBookingsState();
    renderAllModules();
    showToast(`Booking ${job.id} is now In Progress`);
    announce(`Booking ${job.id} updated to In Progress.`);
  });

  document.getElementById('btn-driver-complete-job')?.addEventListener('click', async (e) => {
    const job = getDriverActiveJob();
    if (!job) return;

    if (isLiveMode()) {
      await withBusyButton(e.currentTarget, 'Completing...', async () => {
        try {
          await liveApi.updateDriverBookingStatus(job.uuid, 'Completed');
          activeDriverBookingId = null;
          await refreshDriverLiveData();
          navigateTo('driver-home');
          showToast(`Booking ${job.id} marked Completed`);
        } catch (err) {
          showToast(formatLiveError(err, 'Unable to complete booking.'));
        }
      });
      return;
    }

    const now = new Date();
    const formattedTime = now.toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' });
    job.status = 'Completed';
    job.eta = 'Completed';
    job.time = `Today, ${formattedTime}`;
    activeDriverBookingId = null;

    saveBookingsState();
    renderAllModules();
    navigateTo('driver-home');
    showToast(`Booking ${job.id} marked Completed`);
    announce(`Booking ${job.id} marked as Completed.`);
  });

  // Driver Edit Profile Dialog
  const editDriverDialog = document.getElementById('edit-driver-profile-dialog');
  const editDriverForm = document.getElementById('edit-driver-profile-form');
  const editDrvName = document.getElementById('edit-drv-name');
  const editDrvMobile = document.getElementById('edit-drv-mobile');
  const editDrvEmail = document.getElementById('edit-drv-email');
  const editDrvCity = document.getElementById('edit-drv-city');
  const editDrvVehicleType = document.getElementById('edit-drv-vehicle-type');
  const editDrvPlate = document.getElementById('edit-drv-plate');
  const editDrvCapacity = document.getElementById('edit-drv-capacity');

  attachBlurAndInputValidation(editDriverForm);

  document.getElementById('btn-edit-driver-profile')?.addEventListener('click', () => {
    const pairs = [
      [editDrvName, currentDriver.fullName],
      [editDrvMobile, currentDriver.displayMobile || currentDriver.mobile],
      [editDrvEmail, currentDriver.email],
      [editDrvCity, currentDriver.city],
      [editDrvVehicleType, currentDriver.vehicleType],
      [editDrvPlate, currentDriver.vehiclePlate],
      [editDrvCapacity, currentDriver.vehicleCapacity],
    ];
    pairs.forEach(([el, val]) => {
      if (el) {
        el.value = val;
        setFieldValidityState(el, true);
      }
    });
    editDriverDialog?.showModal();
  });

  document.getElementById('btn-close-edit-driver-profile')?.addEventListener('click', () => editDriverDialog?.close());
  editDriverDialog?.addEventListener('click', (event) => {
    if (event.target === editDriverDialog) editDriverDialog.close();
  });

  editDriverForm?.addEventListener('submit', async (event) => {
    event.preventDefault();
    const fields = [editDrvName, editDrvMobile, editDrvEmail, editDrvCity, editDrvVehicleType, editDrvPlate, editDrvCapacity];
    let firstInvalid = null;

    fields.forEach((field) => {
      const valid = validateInputField(field);
      setFieldValidityState(field, valid);
      if (!valid && !firstInvalid) firstInvalid = field;
    });

    if (firstInvalid) {
      firstInvalid.focus();
      return;
    }

    const rawMob = editDrvMobile.value.trim();
    const updatedPayload = {
      fullName: editDrvName.value.trim(),
      mobile: normalizeMobile(rawMob),
      email: editDrvEmail.value.trim(),
      city: editDrvCity.value.trim(),
      vehicleType: editDrvVehicleType.value,
      vehiclePlate: editDrvPlate.value.trim().toUpperCase(),
      vehicleCapacity: editDrvCapacity.value,
    };

    if (isLiveMode() && liveProfile?.id && liveDriverRow?.id) {
      const btn = editDriverForm.querySelector('button[type="submit"]');
      await withBusyButton(btn, 'Saving...', async () => {
        try {
          const updated = await liveApi.updateDriverProfile(liveProfile.id, liveDriverRow.id, updatedPayload);
          applyLiveSessionContext({ user: { id: liveProfile.id, email: liveProfile.email }, profile: updated.profile, driver: updated.driver });
          await refreshDriverLiveData();
          editDriverDialog?.close();
          showToast('Partner profile saved');
        } catch (err) {
          showToast(formatLiveError(err, 'Unable to save partner profile.'));
        }
      });
      return;
    }

    const oldNormalized = normalizeMobile(currentDriver.mobile);
    currentDriver = {
      ...currentDriver,
      fullName: updatedPayload.fullName,
      mobile: updatedPayload.mobile,
      displayMobile: rawMob,
      email: updatedPayload.email,
      city: updatedPayload.city,
      vehicleType: updatedPayload.vehicleType,
      vehiclePlate: updatedPayload.vehiclePlate,
      vehicleCapacity: updatedPayload.vehicleCapacity,
    };

    const drvIdx = demoDrivers.findIndex((d) => normalizeMobile(d.mobile) === oldNormalized);
    if (drvIdx >= 0) {
      demoDrivers[drvIdx] = { ...demoDrivers[drvIdx], ...currentDriver };
    } else {
      demoDrivers.unshift({ ...currentDriver, demoToken: demoCredentialToken(DEMO_SAMPLE_CREDS.driver.pass) });
    }

    // Keep connected bookings in sync with updated driver details
    demoBookings.forEach((b) => {
      if (normalizeMobile(b.driverMobile) === oldNormalized) {
        b.driverMobile = currentDriver.mobile;
        b.driverName = currentDriver.fullName;
        b.driverVehicle = `${currentDriver.vehicleType} • ${currentDriver.vehiclePlate}`;
      }
    });

    saveBookingsState();
    saveAuthState();
    renderAllModules();
    editDriverDialog?.close();
    showToast('Partner profile updated');
    announce('Partner profile updated.');
  });

  document.getElementById('btn-driver-logout')?.addEventListener('click', async () => {
    stopDriverGpsTracking();
    if (isLiveMode()) {
      try { await liveApi.signOut(); } catch { /* ignore */ }
      clearLiveMemoryState();
    }
    isLoggedIn = false;
    saveAuthState();
    updateLoginRoleUI('driver');
    navigationHistory = ['login'];
    navigateTo('login');
    showToast('Logged out of partner session');
    announce('Logged out of partner session.');
  });

  // =========================================================
  // CUSTOMER PROFILE EDIT, LOGOUT, BOOKING & CANCEL FLOWS
  // =========================================================
  const editProfileDialog = document.getElementById('edit-profile-dialog');
  const editProfileForm = document.getElementById('edit-profile-form');
  const editNameInput = document.getElementById('edit-name');
  const editMobileInput = document.getElementById('edit-mobile');
  const editEmailInput = document.getElementById('edit-email');

  attachBlurAndInputValidation(editProfileForm);

  document.getElementById('btn-edit-profile')?.addEventListener('click', () => {
    if (editNameInput) {
      editNameInput.value = currentUser.fullName;
      setFieldValidityState(editNameInput, true);
    }
    if (editMobileInput) {
      editMobileInput.value = currentUser.displayMobile || currentUser.mobile;
      setFieldValidityState(editMobileInput, true);
    }
    if (editEmailInput) {
      editEmailInput.value = currentUser.email;
      setFieldValidityState(editEmailInput, true);
    }
    editProfileDialog?.showModal();
  });

  document.getElementById('btn-close-edit-profile')?.addEventListener('click', () => editProfileDialog?.close());
  editProfileDialog?.addEventListener('click', (event) => {
    if (event.target === editProfileDialog) editProfileDialog.close();
  });

  editProfileForm?.addEventListener('submit', async (event) => {
    event.preventDefault();
    const fields = [editNameInput, editMobileInput, editEmailInput];
    let firstInvalid = null;

    fields.forEach((field) => {
      const valid = validateInputField(field);
      setFieldValidityState(field, valid);
      if (!valid && !firstInvalid) firstInvalid = field;
    });

    if (firstInvalid) {
      firstInvalid.focus();
      return;
    }

    const newRawMobile = editMobileInput.value.trim();
    const nextProfile = {
      fullName: editNameInput.value.trim(),
      mobile: normalizeMobile(newRawMobile),
      email: editEmailInput.value.trim(),
    };

    if (isLiveMode() && liveProfile?.id) {
      const btn = editProfileForm.querySelector('button[type="submit"]');
      await withBusyButton(btn, 'Saving...', async () => {
        try {
          const updatedProfile = await liveApi.updateCustomerProfile(liveProfile.id, nextProfile);
          applyLiveSessionContext({ user: { id: liveProfile.id, email: liveProfile.email }, profile: updatedProfile, driver: null });
          renderAllModules();
          editProfileDialog?.close();
          showToast('Customer profile updated');
        } catch (err) {
          showToast(formatLiveError(err, 'Unable to update profile.'));
        }
      });
      return;
    }

    const oldNormalized = normalizeMobile(currentUser.mobile);
    currentUser = {
      ...currentUser,
      fullName: nextProfile.fullName,
      mobile: nextProfile.mobile,
      displayMobile: newRawMobile,
      email: nextProfile.email,
    };

    const userIdx = demoUsers.findIndex((u) => normalizeMobile(u.mobile) === oldNormalized);
    if (userIdx >= 0) {
      demoUsers[userIdx] = { ...demoUsers[userIdx], ...currentUser };
    } else {
      demoUsers.unshift({ ...currentUser, demoToken: demoCredentialToken(DEMO_SAMPLE_CREDS.customer.pass) });
    }

    // Keep connected bookings in sync with updated customer details
    demoBookings.forEach((b) => {
      if (normalizeMobile(b.customerMobile) === oldNormalized) {
        b.customerMobile = currentUser.mobile;
        b.customerName = currentUser.fullName;
        b.customerPhone = currentUser.displayMobile || currentUser.mobile;
      }
    });

    saveBookingsState();
    saveAuthState();
    renderAllModules();
    editProfileDialog?.close();
    showToast('Customer profile updated');
    announce('Demo profile updated.');
  });

  document.getElementById('btn-logout')?.addEventListener('click', async () => {
    stopCustomerLiveTracking();
    if (isLiveMode()) {
      try { await liveApi.signOut(); } catch { /* ignore */ }
      clearLiveMemoryState();
    }
    isLoggedIn = false;
    saveAuthState();
    updateLoginRoleUI('customer');
    navigationHistory = ['login'];
    navigateTo('login');
    showToast('Logged out of customer session');
    announce('Logged out of session.');
  });

  document.getElementById('btn-emergency-tow')?.addEventListener('click', () => {
    selectServiceOption('Car Towing');
    navigateTo('booking', { skipFocus: true });
    document.getElementById('pickup-input')?.focus();
  });

  document.querySelectorAll('[data-fill-target]').forEach((chip) => {
    chip.addEventListener('click', () => {
      const targetId = chip.dataset.fillTarget;
      const input = document.getElementById(targetId);
      if (!input) return;
      input.value = chip.dataset.fillValue;
      setFieldValidityState(input, true);
      if (targetId === 'pickup-input') bookingMapApi?.clearLocation?.('pickup');
      if (targetId === 'drop-input') bookingMapApi?.clearLocation?.('drop');
    });
  });

  const bookingForm = document.getElementById('booking-form');
  const bookingFormError = document.getElementById('booking-form-error');
  attachBlurAndInputValidation(bookingForm, (field) => {
    if (field.id === 'pickup-input' && bookingMapApi) {
      const st = bookingMapApi.getState();
      if (st.pickupCoords && !st.pickupInServiceArea) {
        return false;
      }
    }
    return validateInputField(field);
  });

  bookingForm?.addEventListener('input', () => {
    if (bookingFormError && !bookingFormError.hidden) {
      bookingFormError.hidden = true;
      bookingFormError.textContent = '';
    }
  });

  bookingForm?.addEventListener('submit', async (event) => {
    event.preventDefault();
    if (bookingFormError) {
      bookingFormError.hidden = true;
      bookingFormError.textContent = '';
    }

    const activeServices = getActiveServices().filter((s) => s.active);
    if (activeServices.length === 0) {
      if (bookingFormError) {
        bookingFormError.textContent = isLiveMode()
          ? 'No active services are available right now.'
          : 'No active services are available right now. Activate a service in Admin Dashboard.';
        bookingFormError.hidden = false;
      }
      announce('No active services are available.');
      return;
    }

    const pickupInput = document.getElementById('pickup-input');
    const dropInput = document.getElementById('drop-input');
    const vehicleTypeInput = document.getElementById('vehicle-type-input');
    const carInput = document.getElementById('car-model-input');
    const selectedService = bookingForm.querySelector('input[name="selectedService"]:checked')?.value || selectedBookingService || activeServices[0].name;

    let firstInvalid = null;
    [pickupInput, dropInput, vehicleTypeInput, carInput].forEach((field) => {
      const valid = validateInputField(field);
      setFieldValidityState(field, valid);
      if (!valid && !firstInvalid) firstInvalid = field;
    });

    if (firstInvalid) {
      firstInvalid.focus();
      announce('Please complete all required booking fields before submitting.');
      return;
    }

    const pickupVal = pickupInput.value.trim();
    const dropVal = dropInput.value.trim();
    const carVal = carInput.value.trim();
    const svcMatch = getActiveServices().find((s) => s.name === selectedService);
    const mapHelpers = bookingMapApi?.helpers;
    let mapState = bookingMapApi?.getState?.() || {};

    if (bookingMapApi) {
      if (!mapState.pickupCoords) {
        const submitBtn = bookingForm.querySelector('button[type="submit"]');
        const locateBtn = document.getElementById('btn-locate-pickup');
        await withBusyButton(submitBtn, 'Verifying pickup...', async () => {
          await bookingMapApi.locateInputAddress('pickup', locateBtn);
        });
        mapState = bookingMapApi.getState();
      }

      if (!mapState.pickupCoords) {
        const msg = 'Could not locate pickup address. Please select a valid pickup location in Mumbai City or Navi Mumbai.';
        setFieldValidityState(pickupInput, false);
        const pErr = document.getElementById('pickup-error');
        if (pErr) pErr.textContent = msg;
        if (bookingFormError) {
          bookingFormError.textContent = msg;
          bookingFormError.hidden = false;
        }
        pickupInput.focus();
        announce(msg);
        return;
      }

      if (!mapState.pickupInServiceArea) {
        const areaMsg = mapState.serviceAreaErrorMessage || 'Sorry! CAR TOWING APP currently provides pickup services only in Mumbai City and Navi Mumbai.';
        setFieldValidityState(pickupInput, false);
        const pErr = document.getElementById('pickup-error');
        if (pErr) pErr.textContent = areaMsg;
        if (bookingFormError) {
          bookingFormError.textContent = areaMsg;
          bookingFormError.hidden = false;
        }
        pickupInput.focus();
        announce(areaMsg);
        return;
      }
    }

    const pickupCoords = mapState.pickupCoords || null;
    const dropCoords = mapState.dropCoords || null;
    const finalPickup = mapHelpers ? mapHelpers.formatLocationWithCoords(pickupVal, pickupCoords) : pickupVal;
    const finalDrop = mapHelpers ? mapHelpers.formatLocationWithCoords(dropVal, dropCoords) : dropVal;
    const routeDistance = mapState.route?.combinedText || null;
    const normLoc = (v) => (mapHelpers ? mapHelpers.stripCoordsSuffix(v) : String(v || '').trim()).toLowerCase();

    if (isLiveMode()) {
      if (!isBackendReady()) {
        if (bookingFormError) {
          bookingFormError.textContent = SERVICE_UNAVAILABLE_MSG;
          bookingFormError.hidden = false;
        }
        announce(SERVICE_UNAVAILABLE_MSG);
        return;
      }
      if (!liveProfile?.id) {
        if (bookingFormError) {
          bookingFormError.textContent = 'Please sign in as a customer to submit a booking.';
          bookingFormError.hidden = false;
        }
        return;
      }

      const duplicateLive = liveState.bookings.find((b) =>
        b.customerId === liveProfile.id &&
        ['Pending', 'Accepted', 'In Progress'].includes(b.status) &&
        b.service === selectedService &&
        normLoc(b.pickup) === normLoc(pickupVal) &&
        normLoc(b.drop) === normLoc(dropVal) &&
        b.carModel.trim().toLowerCase() === carVal.toLowerCase(),
      );
      if (duplicateLive) {
        if (bookingFormError) {
          bookingFormError.textContent = `An active booking with these exact details already exists (${duplicateLive.id}).`;
          bookingFormError.hidden = false;
        }
        return;
      }

      const submitBtn = bookingForm.querySelector('button[type="submit"]');
      await withBusyButton(submitBtn, 'Submitting...', async () => {
        try {
          const created = await liveApi.createBooking({
            customerId: liveProfile.id,
            serviceId: svcMatch?.id || null,
            service: selectedService,
            pickup: finalPickup,
            drop: finalDrop,
            pickupCoords,
            dropCoords,
            vehicleType: vehicleTypeInput.value,
            carModel: carVal,
            distance: routeDistance,
          });
          activeCustomerBookingId = created.id;
          await refreshCustomerLiveData();
          renderBookingConfirmation(created);
          bookingForm.reset();
          bookingMapApi?.reset?.();
          selectServiceOption('Car Towing');
          navigateTo('confirmation');
          showToast(`Booking ${created.id} created`);
        } catch (err) {
          const msg = formatLiveError(err, SERVICE_UNAVAILABLE_MSG);
          if (bookingFormError) {
            bookingFormError.textContent = msg;
            bookingFormError.hidden = false;
          }
          announce(msg);
        }
      });
      return;
    }

    const normCustMobile = normalizeMobile(currentUser.mobile);

    const duplicateBooking = demoBookings.find((b) =>
      normalizeMobile(b.customerMobile) === normCustMobile &&
      ['Pending', 'Accepted', 'In Progress'].includes(b.status) &&
      b.service === selectedService &&
      normLoc(b.pickup) === normLoc(pickupVal) &&
      normLoc(b.drop) === normLoc(dropVal) &&
      b.carModel.trim().toLowerCase() === carVal.toLowerCase(),
    );

    if (duplicateBooking) {
      if (bookingFormError) {
        bookingFormError.textContent = `An active booking with these exact details already exists (${duplicateBooking.id}). View its status or cancel it first.`;
        bookingFormError.hidden = false;
      }
      announce(`Duplicate booking prevented for ${duplicateBooking.id}.`);
      return;
    }

    const now = new Date();
    const formattedTime = now.toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' });
    const newId = `#CTA-${bookingCounter++}`;

    const newBooking = {
      id: newId,
      customerMobile: currentUser.mobile,
      customerName: currentUser.fullName,
      customerPhone: currentUser.displayMobile || currentUser.mobile,
      driverMobile: null,
      driverName: null,
      driverVehicle: null,
      pickup: finalPickup,
      drop: finalDrop,
      pickupCoords,
      dropCoords,
      vehicleType: vehicleTypeInput.value,
      carModel: carVal,
      service: selectedService,
      status: 'Pending',
      distance: routeDistance,
      demoAmount: svcMatch ? Number(svcMatch.price) : 85,
      eta: 'Awaiting partner match',
      time: `Today, ${formattedTime}`,
    };

    demoBookings.unshift(newBooking);
    activeCustomerBookingId = newId;
    saveBookingsState();

    renderAllModules();
    renderBookingConfirmation(newBooking);

    bookingForm.reset();
    bookingMapApi?.reset?.();
    selectServiceOption('Car Towing');

    navigateTo('confirmation');
    showToast(`Booking ${newId} created`);
    announce(`Booking ${newId} created with Pending status.`);
  });

  document.getElementById('btn-confirm-view-status')?.addEventListener('click', () => {
    renderCustomerStatusScreen();
    navigateTo('status');
  });

  document.getElementById('btn-customer-cancel-booking')?.addEventListener('click', async (e) => {
    const current = getActiveBookings().find((b) => b.id === activeCustomerBookingId);
    if (!current || current.status !== 'Pending') return;

    if (isLiveMode()) {
      await withBusyButton(e.currentTarget, 'Cancelling...', async () => {
        try {
          await liveApi.cancelBooking(current.uuid);
          await refreshCustomerLiveData();
          showToast(`Booking ${current.id} cancelled`);
        } catch (err) {
          showToast(formatLiveError(err, 'Unable to cancel booking.'));
        }
      });
      return;
    }

    current.status = 'Cancelled';
    current.eta = 'Cancelled';
    saveBookingsState();
    renderAllModules();
    showToast(`Booking ${current.id} cancelled`);
    announce(`Booking ${current.id} cancelled.`);
  });

  // Customer Help & Support modal dialog
  const supportDialog = document.getElementById('support-dialog');
  document.getElementById('btn-open-support')?.addEventListener('click', () => supportDialog?.showModal());
  document.getElementById('btn-close-support')?.addEventListener('click', () => supportDialog?.close());
  supportDialog?.addEventListener('click', (event) => {
    if (event.target === supportDialog) supportDialog.close();
  });

  // =========================================================
  // ADMIN LOGIN & ADMIN DASHBOARD MODULE
  // =========================================================
  const adminLoginForm = document.getElementById('admin-login-form');
  const adminEmailInput = document.getElementById('admin-login-email');
  const adminPassInput = document.getElementById('admin-login-password');
  const adminLoginError = document.getElementById('admin-login-form-error');

  attachBlurAndInputValidation(adminLoginForm);

  document.getElementById('btn-fill-demo-admin')?.addEventListener('click', () => {
    if (adminEmailInput) {
      adminEmailInput.value = DEMO_SAMPLE_CREDS.admin.email;
      setFieldValidityState(adminEmailInput, true);
    }
    if (adminPassInput) {
      adminPassInput.value = DEMO_SAMPLE_CREDS.admin.pass;
      setFieldValidityState(adminPassInput, true);
    }
    if (adminLoginError) {
      adminLoginError.hidden = true;
      adminLoginError.textContent = '';
    }
  });

  adminLoginForm?.addEventListener('submit', async (event) => {
    event.preventDefault();
    if (adminLoginError) {
      adminLoginError.hidden = true;
      adminLoginError.textContent = '';
    }

    const emailValid = validateInputField(adminEmailInput);
    const passValid = validateInputField(adminPassInput);
    setFieldValidityState(adminEmailInput, emailValid);
    setFieldValidityState(adminPassInput, passValid);

    if (!emailValid) {
      adminEmailInput.focus();
      return;
    }
    if (!passValid) {
      adminPassInput.focus();
      return;
    }

    const email = adminEmailInput.value.trim().toLowerCase();

    if (isLiveMode()) {
      if (!isBackendReady()) {
        if (adminLoginError) {
          adminLoginError.textContent = SERVICE_UNAVAILABLE_MSG;
          adminLoginError.hidden = false;
        }
        return;
      }
      const btn = adminLoginForm.querySelector('button[type="submit"]');
      await withBusyButton(btn, 'Signing in...', async () => {
        try {
          const ctx = await liveApi.signInWithRole({
            email,
            password: adminPassInput.value,
            expectedRole: 'admin',
          });
          applyLiveSessionContext(ctx);
          adminLoginForm.reset();
          await refreshAdminLiveData();
          switchAdminView('overview');
          navigateTo('admin-dashboard');
          showToast('Signed in to Admin Dashboard');
        } catch (err) {
          if (adminLoginError) {
            adminLoginError.textContent = formatLiveError(err, 'Admin sign in failed.');
            adminLoginError.hidden = false;
          }
        }
      });
      return;
    }

    const passDigest = demoCredentialToken(adminPassInput.value);
    if (email !== DEFAULT_ADMIN.email || passDigest !== DEFAULT_ADMIN.demoToken) {
      if (adminLoginError) {
        adminLoginError.textContent = 'Invalid admin credentials.';
        adminLoginError.hidden = false;
      }
      return;
    }

    isLoggedIn = true;
    activeRole = 'admin';
    currentAdminEmail = DEFAULT_ADMIN.email;
    saveAuthState();
    saveAdminState();
    adminLoginForm.reset();
    renderAllModules();
    switchAdminView('overview');
    navigateTo('admin-dashboard');
    showToast('Signed in to Admin Dashboard');
    announce('Signed in to Admin Dashboard.');
  });

  // Admin Sidebar & Responsive Drawer
  const adminSidebar = document.getElementById('admin-sidebar');
  const adminBackdrop = document.getElementById('admin-sidebar-backdrop');
  const adminNavBtns = document.querySelectorAll('[data-admin-view]');
  const adminTopbarTitle = document.getElementById('admin-topbar-title');

  const ADMIN_VIEW_TITLES = {
    overview: 'Dashboard Overview',
    customers: 'Customer Management',
    drivers: 'Driver Management',
    bookings: 'Booking Management',
    services: 'Service Management',
    reports: 'Reports & Analytics',
    settings: 'Admin Settings',
  };

  function closeAdminDrawer() {
    adminSidebar?.classList.remove('is-open');
    if (adminBackdrop) adminBackdrop.hidden = true;
  }

  document.getElementById('btn-admin-open-sidebar')?.addEventListener('click', () => {
    adminSidebar?.classList.add('is-open');
    if (adminBackdrop) adminBackdrop.hidden = false;
  });
  document.getElementById('btn-admin-close-sidebar')?.addEventListener('click', closeAdminDrawer);
  adminBackdrop?.addEventListener('click', closeAdminDrawer);

  function switchAdminView(viewKey) {
    if (!ADMIN_VIEW_TITLES[viewKey]) return;
    activeAdminView = viewKey;

    Object.keys(ADMIN_VIEW_TITLES).forEach((key) => {
      const section = document.getElementById(`admin-view-${key}`);
      if (!section) return;
      const active = key === viewKey;
      section.hidden = !active;
      section.inert = !active;
    });

    adminNavBtns.forEach((btn) => {
      const active = btn.dataset.adminView === viewKey;
      btn.classList.toggle('is-active', active);
      if (active) btn.setAttribute('aria-current', 'page');
      else btn.removeAttribute('aria-current');
    });

    if (adminTopbarTitle) {
      adminTopbarTitle.textContent = ADMIN_VIEW_TITLES[viewKey];
    }

    closeAdminDrawer();
  }

  adminNavBtns.forEach((btn) => {
    btn.addEventListener('click', () => switchAdminView(btn.dataset.adminView));
  });

  document.querySelectorAll('[data-admin-jump]').forEach((btn) => {
    btn.addEventListener('click', () => switchAdminView(btn.dataset.adminJump));
  });

  function renderAdminOverview() {
    const activeCustomers = getActiveCustomers();
    const activeDrivers = getActiveDrivers();
    const activeBookings = getActiveBookings();
    const activeServicesList = getActiveServices();
    const totalCustomers = activeCustomers.length;
    const totalDrivers = activeDrivers.length;
    const totalBookings = activeBookings.length;
    const pendingCount = activeBookings.filter((b) => b.status === 'Pending').length;
    const completedList = activeBookings.filter((b) => b.status === 'Completed');
    const cancelledCount = activeBookings.filter((b) => b.status === 'Cancelled').length;
    const demoRevenue = completedList.reduce((sum, b) => sum + (Number(b.demoAmount) || 0), 0);
    const completionRate = totalBookings ? Math.round((completedList.length / totalBookings) * 100) : 0;

    document.getElementById('kpi-customers').textContent = String(totalCustomers);
    document.getElementById('kpi-drivers').textContent = String(totalDrivers);
    document.getElementById('kpi-bookings').textContent = String(totalBookings);
    document.getElementById('kpi-pending').textContent = String(pendingCount);
    document.getElementById('kpi-completed').textContent = String(completedList.length);
    document.getElementById('kpi-cancelled').textContent = String(cancelledCount);
    document.getElementById('kpi-revenue').textContent = isLiveMode() ? `${completionRate}%` : `$${demoRevenue.toFixed(2)}`;

    const statusChart = document.getElementById('admin-status-chart');
    if (statusChart) {
      const activeCount = activeBookings.filter((b) => b.status === 'Accepted' || b.status === 'In Progress').length;
      const badCount = activeBookings.filter((b) => b.status === 'Cancelled' || b.status === 'Rejected').length;
      const rows = [
        { label: 'Completed', count: completedList.length, cls: 'is-green' },
        { label: 'Accepted / In Progress', count: activeCount, cls: '' },
        { label: 'Pending', count: pendingCount, cls: 'is-orange' },
        { label: 'Cancelled / Rejected', count: badCount, cls: 'is-red' },
      ];
      const maxCount = Math.max(1, totalBookings);
      statusChart.replaceChildren();
      rows.forEach((row) => {
        const pct = Math.round((row.count / maxCount) * 100);
        const div = document.createElement('div');
        div.className = 'bar-row';
        div.innerHTML = `
          <div class="bar-row-meta"><span>${escapeHtml(row.label)}</span><span>${row.count} (${pct}%)</span></div>
          <div class="bar-track"><div class="bar-fill ${row.cls}" style="width: ${pct}%"></div></div>
        `;
        statusChart.appendChild(div);
      });
    }

    const serviceChart = document.getElementById('admin-service-chart');
    if (serviceChart) {
      const serviceTotals = activeServicesList.map((svc) => {
        const matches = activeBookings.filter((b) => b.service === svc.name);
        const rev = matches.reduce((s, b) => s + (Number(b.demoAmount) || 0), 0);
        return { name: svc.name, count: matches.length, rev };
      });
      const maxSvc = Math.max(1, ...serviceTotals.map((s) => s.count));
      serviceChart.replaceChildren();
      serviceTotals.forEach((item) => {
        const pct = Math.round((item.count / maxSvc) * 100);
        const div = document.createElement('div');
        div.className = 'bar-row';
        div.innerHTML = `
          <div class="bar-row-meta"><span>${escapeHtml(item.name)}</span><span>${item.count} trips${isLiveMode() ? '' : ` &bull; $${item.rev}`}</span></div>
          <div class="bar-track"><div class="bar-fill is-orange" style="width: ${pct}%"></div></div>
        `;
        serviceChart.appendChild(div);
      });
    }

    const recentTbody = document.getElementById('admin-overview-bookings-tbody');
    if (recentTbody) {
      recentTbody.replaceChildren();
      if (activeBookings.length === 0) {
        const tr = document.createElement('tr');
        tr.innerHTML = '<td colspan="5">No bookings recorded yet.</td>';
        recentTbody.appendChild(tr);
      } else {
        activeBookings.slice(0, 4).forEach((b) => {
          const tr = document.createElement('tr');
          tr.innerHTML = `
            <td><strong>${escapeHtml(b.id)}</strong></td>
            <td>${escapeHtml(b.customerName)}</td>
            <td>${escapeHtml(b.service)}</td>
            <td>${escapeHtml(b.driverName || 'Unassigned')}</td>
            <td><span class="status-pill ${getStatusPillClass(b.status)}">${escapeHtml(b.status)}</span></td>
          `;
          recentTbody.appendChild(tr);
        });
      }
    }
  }

  function openAdminDialog(id) {
    document.getElementById(id)?.showModal();
  }
  function closeAdminDialog(id) {
    document.getElementById(id)?.close();
  }

  document.querySelectorAll('[data-close-dialog]').forEach((btn) => {
    btn.addEventListener('click', () => closeAdminDialog(btn.dataset.closeDialog));
  });
  ['admin-customer-dialog', 'admin-driver-dialog', 'admin-booking-dialog', 'admin-service-dialog'].forEach((dlgId) => {
    const dlg = document.getElementById(dlgId);
    dlg?.addEventListener('click', (e) => {
      if (e.target === dlg) dlg.close();
    });
  });

  // Customer Management
  const custSearchInput = document.getElementById('admin-cust-search');
  function openCustomerDetailsModal(customerKey) {
    const cust = getActiveCustomers().find((u) =>
      isLiveMode() ? u.id === customerKey : normalizeMobile(u.mobile) === normalizeMobile(customerKey),
    );
    if (!cust) return;
    const status = cust.accountStatus || 'Active';
    const isCurrentlyActive = status === 'Active' || status === 'Active (Demo)';
    const custBookings = getActiveBookings().filter((b) =>
      isLiveMode() ? b.customerId === cust.id : normalizeMobile(b.customerMobile) === normalizeMobile(cust.mobile),
    );

    const body = document.getElementById('admin-cust-dialog-body');
    if (!body) return;
    body.innerHTML = `
      <dl class="details-grid">
        <div class="detail-row"><dt>Full Name</dt><dd>${escapeHtml(cust.fullName)}</dd></div>
        <div class="detail-row"><dt>Mobile</dt><dd>${escapeHtml(cust.displayMobile || cust.mobile || '-')}</dd></div>
        <div class="detail-row"><dt>Email</dt><dd>${escapeHtml(cust.email || '-')}</dd></div>
        <div class="detail-row"><dt>Account Status</dt><dd><span class="status-pill ${getStatusPillClass(status)}">${escapeHtml(status)}</span></dd></div>
      </dl>
      <div class="dialog-info-box">
        <strong>Customer Booking History (${custBookings.length})</strong>
        <span>${custBookings.length ? custBookings.map((b) => `${escapeHtml(b.id)} • ${escapeHtml(b.service)} (${escapeHtml(b.status)})`).join('<br>') : 'No bookings yet.'}</span>
      </div>
      <button type="button" class="btn-outline-orange" id="btn-toggle-cust-status">${isCurrentlyActive ? 'Suspend Account' : 'Activate Account'}</button>
    `;

    body.querySelector('#btn-toggle-cust-status')?.addEventListener('click', async (e) => {
      if (isLiveMode() && cust.id) {
        const nextDbStatus = isCurrentlyActive ? 'suspended' : 'active';
        await withBusyButton(e.currentTarget, 'Saving...', async () => {
          try {
            await liveApi.adminSetAccountStatus(cust.id, nextDbStatus);
            await refreshAdminLiveData();
            openCustomerDetailsModal(cust.id);
            showToast(`Customer account marked ${nextDbStatus}`);
          } catch (err) {
            showToast(formatLiveError(err, 'Unable to update customer status.'));
          }
        });
        return;
      }

      cust.accountStatus = isCurrentlyActive ? 'Suspended' : 'Active';
      saveAuthState();
      renderAllModules();
      openCustomerDetailsModal(cust.mobile);
    });

    openAdminDialog('admin-customer-dialog');
  }

  function renderAdminCustomers() {
    const tbody = document.getElementById('admin-customers-tbody');
    const countEl = document.getElementById('admin-cust-count');
    const query = (custSearchInput?.value || '').trim().toLowerCase();
    const activeBookings = getActiveBookings();

    const filtered = getActiveCustomers().filter((u) =>
      !query ||
      String(u.fullName || '').toLowerCase().includes(query) ||
      String(u.mobile || '').includes(query) ||
      String(u.email || '').toLowerCase().includes(query),
    );

    if (countEl) countEl.textContent = `${filtered.length} ${filtered.length === 1 ? 'customer' : 'customers'}`;
    if (!tbody) return;

    tbody.replaceChildren();
    if (filtered.length === 0) {
      const tr = document.createElement('tr');
      tr.innerHTML = '<td colspan="6">No matching customers found.</td>';
      tbody.appendChild(tr);
      return;
    }

    filtered.forEach((cust) => {
      const trips = activeBookings.filter((b) =>
        isLiveMode() ? b.customerId === cust.id : normalizeMobile(b.customerMobile) === normalizeMobile(cust.mobile),
      ).length;
      const status = cust.accountStatus || 'Active';
      const rowKey = isLiveMode() ? cust.id : cust.mobile;
      const tr = document.createElement('tr');
      tr.innerHTML = `
        <td><strong>${escapeHtml(cust.fullName)}</strong></td>
        <td>${escapeHtml(cust.displayMobile || cust.mobile || '-')}</td>
        <td>${escapeHtml(cust.email || '-')}</td>
        <td>${trips}</td>
        <td><span class="status-pill ${getStatusPillClass(status)}">${escapeHtml(status)}</span></td>
        <td><button type="button" class="btn-tbl" data-view-cust="${escapeHtml(rowKey)}">View Details</button></td>
      `;
      tr.querySelector('[data-view-cust]')?.addEventListener('click', () => openCustomerDetailsModal(rowKey));
      tbody.appendChild(tr);
    });
  }

  custSearchInput?.addEventListener('input', renderAdminCustomers);

  // Driver Management
  const drvSearchInput = document.getElementById('admin-drv-search');
  async function updateDriverApproval(driverKey, newStatus, triggerBtn = null) {
    if (isLiveMode()) {
      const nextDbVerification = newStatus.includes('Approved') ? 'approved' : 'rejected';
      await withBusyButton(triggerBtn, 'Saving...', async () => {
        try {
          await liveApi.adminSetDriverVerification(driverKey, nextDbVerification);
          await refreshAdminLiveData();
          showToast(`Driver verification set to ${nextDbVerification}`);
        } catch (err) {
          showToast(formatLiveError(err, 'Unable to update driver approval.'));
        }
      });
      return;
    }
    const drv = demoDrivers.find((d) => normalizeMobile(d.mobile) === normalizeMobile(driverKey));
    if (!drv) return;
    drv.approvalStatus = newStatus;
    if (normalizeMobile(currentDriver.mobile) === normalizeMobile(driverKey)) {
      currentDriver.approvalStatus = newStatus;
    }
    saveAuthState();
    renderAllModules();
  }

  function openDriverDetailsModal(driverKey) {
    const drv = getActiveDrivers().find((d) =>
      isLiveMode() ? d.id === driverKey : normalizeMobile(d.mobile) === normalizeMobile(driverKey),
    );
    if (!drv) return;
    const approval = drv.approvalStatus || 'Pending Review';
    const avail = drv.availability || 'Offline';
    const acctStatus = drv.accountStatus || 'Active';
    const liveKey = isLiveMode() ? drv.id : drv.mobile;

    const body = document.getElementById('admin-drv-dialog-body');
    if (!body) return;
    body.innerHTML = `
      <dl class="details-grid">
        <div class="detail-row"><dt>Partner Name</dt><dd>${escapeHtml(drv.fullName)}</dd></div>
        <div class="detail-row"><dt>Mobile</dt><dd>${escapeHtml(drv.displayMobile || drv.mobile || '-')}</dd></div>
        <div class="detail-row"><dt>Email</dt><dd>${escapeHtml(drv.email || '-')}</dd></div>
        <div class="detail-row"><dt>City</dt><dd>${escapeHtml(drv.city)}</dd></div>
        <div class="detail-row"><dt>Vehicle Type</dt><dd>${escapeHtml(drv.vehicleType)}</dd></div>
        <div class="detail-row"><dt>Registration No.</dt><dd>${escapeHtml(drv.vehiclePlate)}</dd></div>
        <div class="detail-row"><dt>Capacity</dt><dd>${escapeHtml(drv.vehicleCapacity)}</dd></div>
        <div class="detail-row"><dt>Availability</dt><dd>${escapeHtml(avail)}</dd></div>
        <div class="detail-row"><dt>Verification</dt><dd><span class="status-pill ${getStatusPillClass(approval)}">${escapeHtml(approval)}</span></dd></div>
        ${isLiveMode() ? `<div class="detail-row"><dt>Account Status</dt><dd><span class="status-pill ${getStatusPillClass(acctStatus)}">${escapeHtml(acctStatus)}</span></dd></div>` : ''}
      </dl>
      <div class="status-actions-row">
        <button type="button" class="btn-outline-navy" id="btn-modal-reject-drv">Reject Driver</button>
        <button type="button" class="btn-primary-cta" id="btn-modal-approve-drv">Approve Driver</button>
      </div>
      ${isLiveMode() && drv.userId ? `<button type="button" class="btn-outline-orange" id="btn-modal-suspend-drv">${acctStatus === 'Active' ? 'Suspend Driver Account' : 'Activate Driver Account'}</button>` : ''}
    `;

    body.querySelector('#btn-modal-approve-drv')?.addEventListener('click', async (e) => {
      await updateDriverApproval(liveKey, 'Approved', e.currentTarget);
      closeAdminDialog('admin-driver-dialog');
    });
    body.querySelector('#btn-modal-reject-drv')?.addEventListener('click', async (e) => {
      await updateDriverApproval(liveKey, 'Rejected', e.currentTarget);
      closeAdminDialog('admin-driver-dialog');
    });
    body.querySelector('#btn-modal-suspend-drv')?.addEventListener('click', async (e) => {
      const nextStatus = acctStatus === 'Active' ? 'suspended' : 'active';
      await withBusyButton(e.currentTarget, 'Saving...', async () => {
        try {
          await liveApi.adminSetAccountStatus(drv.userId, nextStatus);
          await refreshAdminLiveData();
          openDriverDetailsModal(liveKey);
          showToast(`Driver account marked ${nextStatus}`);
        } catch (err) {
          showToast(formatLiveError(err, 'Unable to update driver account status.'));
        }
      });
    });

    openAdminDialog('admin-driver-dialog');
  }

  function renderAdminDrivers() {
    const tbody = document.getElementById('admin-drivers-tbody');
    const countEl = document.getElementById('admin-drv-count');
    const query = (drvSearchInput?.value || '').trim().toLowerCase();

    const filtered = getActiveDrivers().filter((d) =>
      !query ||
      String(d.fullName || '').toLowerCase().includes(query) ||
      String(d.city || '').toLowerCase().includes(query) ||
      String(d.vehicleType || '').toLowerCase().includes(query) ||
      String(d.vehiclePlate || '').toLowerCase().includes(query),
    );

    if (countEl) countEl.textContent = `${filtered.length} ${filtered.length === 1 ? 'driver' : 'drivers'}`;
    if (!tbody) return;

    tbody.replaceChildren();
    if (filtered.length === 0) {
      const tr = document.createElement('tr');
      tr.innerHTML = '<td colspan="5">No matching drivers found.</td>';
      tbody.appendChild(tr);
      return;
    }

    filtered.forEach((drv) => {
      const approval = drv.approvalStatus || 'Pending Review';
      const avail = drv.availability || 'Offline';
      const rowKey = isLiveMode() ? drv.id : drv.mobile;
      const tr = document.createElement('tr');
      tr.innerHTML = `
        <td><strong>${escapeHtml(drv.fullName)}</strong><span class="table-sub">${escapeHtml(drv.city)} &bull; ${escapeHtml(drv.displayMobile || drv.mobile || '-')}</span></td>
        <td><strong>${escapeHtml(drv.vehicleType)}</strong><span class="table-sub">${escapeHtml(drv.vehiclePlate)} &bull; ${escapeHtml(drv.vehicleCapacity)}</span></td>
        <td>${escapeHtml(avail)}</td>
        <td><span class="status-pill ${getStatusPillClass(approval)}">${escapeHtml(approval)}</span></td>
        <td>
          <div class="table-actions">
            <button type="button" class="btn-tbl is-approve" data-approve-drv="${escapeHtml(rowKey)}">Approve</button>
            <button type="button" class="btn-tbl is-reject" data-reject-drv="${escapeHtml(rowKey)}">Reject</button>
            <button type="button" class="btn-tbl" data-view-drv="${escapeHtml(rowKey)}">Details</button>
          </div>
        </td>
      `;
      tr.querySelector('[data-approve-drv]')?.addEventListener('click', (e) => updateDriverApproval(rowKey, 'Approved', e.currentTarget));
      tr.querySelector('[data-reject-drv]')?.addEventListener('click', (e) => updateDriverApproval(rowKey, 'Rejected', e.currentTarget));
      tr.querySelector('[data-view-drv]')?.addEventListener('click', () => openDriverDetailsModal(rowKey));
      tbody.appendChild(tr);
    });
  }

  drvSearchInput?.addEventListener('input', renderAdminDrivers);

  // Booking Management
  function openBookingDetailsModal(bookingId) {
    const b = getActiveBookings().find((item) => item.id === bookingId);
    if (!b) return;
    const body = document.getElementById('admin-book-dialog-body');
    if (!body) return;

    const approvedDrivers = getActiveDrivers().filter((d) => d.approvalStatus === 'Approved');
    const historyHtml = Array.isArray(b.history) && b.history.length
      ? b.history.map((h) => `${escapeHtml(h.newStatus)} — ${escapeHtml(h.note || '')} (${escapeHtml(formatDisplayTime(h.changedAt))})`).join('<br>')
      : 'No status audit entries yet.';
    const rejectionsHtml = Array.isArray(b.rejections) && b.rejections.length
      ? b.rejections.map((r) => `${escapeHtml(r.driverName)}: ${escapeHtml(r.rejectionReason || 'No reason')} (${escapeHtml(formatDisplayTime(r.rejectedAt))})`).join('<br>')
      : 'None';

    body.innerHTML = `
      <dl class="details-grid">
        <div class="detail-row"><dt>Booking ID</dt><dd>${escapeHtml(b.id)}</dd></div>
        <div class="detail-row"><dt>Customer</dt><dd>${escapeHtml(b.customerName || '-')} (${escapeHtml(b.customerPhone || '-')})</dd></div>
        <div class="detail-row"><dt>Driver</dt><dd>${escapeHtml(b.driverName || 'Unassigned')}</dd></div>
        <div class="detail-row"><dt>Vehicle</dt><dd>${escapeHtml(b.vehicleType || 'Sedan')} &bull; ${escapeHtml(b.carModel)}</dd></div>
        <div class="detail-row"><dt>Service Type</dt><dd>${escapeHtml(b.service)}</dd></div>
        <div class="detail-row"><dt>Pickup</dt><dd>${escapeHtml(b.pickup)}</dd></div>
        <div class="detail-row"><dt>Drop</dt><dd>${escapeHtml(b.drop)}</dd></div>
      </dl>
      ${isLiveMode() ? `<div class="dialog-info-box"><strong>Status Audit History</strong><span>${historyHtml}</span></div>` : ''}
      ${isLiveMode() ? `<div class="dialog-info-box"><strong>Driver Rejections</strong><span>${rejectionsHtml}</span></div>` : ''}
      ${isLiveMode() ? `
        <div class="form-group">
          <label for="admin-modal-booking-driver">Assigned Approved Driver</label>
          <div class="input-with-icon is-compact">
            <select id="admin-modal-booking-driver">
              <option value="">Unassigned</option>
              ${approvedDrivers.map((d) => `<option value="${escapeHtml(d.id)}" ${b.driverId === d.id ? 'selected' : ''}>${escapeHtml(d.fullName)} (${escapeHtml(d.vehiclePlate)})</option>`).join('')}
            </select>
          </div>
        </div>` : ''}
      <div class="form-group">
        <label for="admin-modal-booking-status">Update Booking Status</label>
        <div class="input-with-icon is-compact">
          <select id="admin-modal-booking-status">
            ${VALID_STATUSES.map((st) => `<option value="${st}" ${b.status === st ? 'selected' : ''}>${st}</option>`).join('')}
          </select>
        </div>
      </div>
      <button type="button" class="btn-primary-cta" id="btn-save-admin-booking-status">Save Status</button>
    `;

    body.querySelector('#btn-save-admin-booking-status')?.addEventListener('click', async (e) => {
      const nextStatus = body.querySelector('#admin-modal-booking-status')?.value;
      if (!nextStatus || !VALID_STATUSES.includes(nextStatus)) return;

      if (isLiveMode() && b.uuid) {
        const selectedDrvId = body.querySelector('#admin-modal-booking-driver')?.value || null;
        const driverPatch = nextStatus === 'Pending' || nextStatus === 'Cancelled' ? null : selectedDrvId;
        await withBusyButton(e.currentTarget, 'Saving...', async () => {
          try {
            await liveApi.adminUpdateBooking(b.uuid, { status: nextStatus, driver_id: driverPatch });
            await refreshAdminLiveData();
            closeAdminDialog('admin-booking-dialog');
            showToast(`Booking ${b.id} updated to ${nextStatus}`);
          } catch (err) {
            showToast(formatLiveError(err, 'Unable to update booking status.'));
          }
        });
        return;
      }

      b.status = nextStatus;
      if (nextStatus === 'Pending') {
        b.driverMobile = null;
        b.driverName = null;
        b.driverVehicle = null;
      } else if (!b.driverName && ['Accepted', 'In Progress', 'Completed'].includes(nextStatus)) {
        const fallbackDrv = demoDrivers[0];
        if (fallbackDrv) {
          b.driverMobile = fallbackDrv.mobile;
          b.driverName = fallbackDrv.fullName;
          b.driverVehicle = `${fallbackDrv.vehicleType} • ${fallbackDrv.vehiclePlate}`;
        }
      }
      saveBookingsState();
      renderAllModules();
      closeAdminDialog('admin-booking-dialog');
      showToast(`Booking ${b.id} updated to ${nextStatus}`);
      announce(`Booking ${b.id} updated to ${nextStatus}.`);
    });

    openAdminDialog('admin-booking-dialog');
  }

  function renderAdminBookings() {
    const tbody = document.getElementById('admin-bookings-tbody');
    const countEl = document.getElementById('admin-bookings-count');
    const activeBookings = getActiveBookings();
    if (countEl) countEl.textContent = `${activeBookings.length} ${activeBookings.length === 1 ? 'booking' : 'bookings'}`;
    if (!tbody) return;

    tbody.replaceChildren();
    if (activeBookings.length === 0) {
      const tr = document.createElement('tr');
      tr.innerHTML = '<td colspan="7">No bookings available.</td>';
      tbody.appendChild(tr);
      return;
    }

    activeBookings.forEach((b) => {
      const tr = document.createElement('tr');
      tr.innerHTML = `
        <td><strong>${escapeHtml(b.id)}</strong><span class="table-sub">${escapeHtml(formatDisplayTime(b.time))}</span></td>
        <td><strong>${escapeHtml(b.customerName || '-')}</strong><span class="table-sub">${escapeHtml(b.customerPhone || '-')}</span></td>
        <td><strong>${escapeHtml(b.driverName || 'Unassigned')}</strong><span class="table-sub">${escapeHtml(b.driverVehicle || 'Pending partner')}</span></td>
        <td><span>${escapeHtml(b.pickup)}</span><span class="table-sub">&rarr; ${escapeHtml(b.drop)}</span></td>
        <td>${escapeHtml(b.service)}<span class="table-sub">${escapeHtml(b.vehicleType || 'Sedan')}</span></td>
        <td><span class="status-pill ${getStatusPillClass(b.status)}">${escapeHtml(b.status)}</span></td>
        <td><button type="button" class="btn-tbl is-primary" data-manage-booking="${escapeHtml(b.id)}">Manage</button></td>
      `;
      tr.querySelector('[data-manage-booking]')?.addEventListener('click', () => openBookingDetailsModal(b.id));
      tbody.appendChild(tr);
    });
  }

  // Service Management
  const adminSvcForm = document.getElementById('admin-service-form');
  const adminSvcId = document.getElementById('admin-svc-id');
  const adminSvcName = document.getElementById('admin-svc-name');
  const adminSvcDesc = document.getElementById('admin-svc-desc');
  const adminSvcEta = document.getElementById('admin-svc-eta');
  const adminSvcPrice = document.getElementById('admin-svc-price');
  const adminSvcActive = document.getElementById('admin-svc-active');

  attachBlurAndInputValidation(adminSvcForm);

  function openServiceModal(serviceObj = null) {
    const titleEl = document.getElementById('admin-svc-dialog-title');
    if (serviceObj) {
      if (titleEl) titleEl.textContent = 'Edit Service';
      adminSvcId.value = serviceObj.id;
      adminSvcName.value = serviceObj.name;
      adminSvcDesc.value = serviceObj.description;
      adminSvcEta.value = serviceObj.eta;
      adminSvcPrice.value = String(serviceObj.price || '');
      adminSvcActive.checked = Boolean(serviceObj.active);
    } else {
      if (titleEl) titleEl.textContent = 'Add Service';
      adminSvcForm.reset();
      adminSvcId.value = '';
      adminSvcActive.checked = true;
    }
    [adminSvcName, adminSvcDesc, adminSvcEta, adminSvcPrice].forEach((el) => setFieldValidityState(el, true));
    openAdminDialog('admin-service-dialog');
  }

  document.getElementById('btn-admin-add-service')?.addEventListener('click', () => openServiceModal(null));

  adminSvcForm?.addEventListener('submit', async (event) => {
    event.preventDefault();
    const fields = isLiveMode()
      ? [adminSvcName, adminSvcDesc, adminSvcEta]
      : [adminSvcName, adminSvcDesc, adminSvcEta, adminSvcPrice];
    let firstInvalid = null;

    fields.forEach((f) => {
      let valid = validateInputField(f);
      if (f === adminSvcPrice && !isLiveMode()) {
        const num = Number(f.value.trim());
        valid = Number.isFinite(num) && num > 0;
      }
      setFieldValidityState(f, valid);
      if (!valid && !firstInvalid) firstInvalid = f;
    });

    if (firstInvalid) {
      firstInvalid.focus();
      return;
    }

    const existingObj = getActiveServices().find((s) => s.id === adminSvcId.value);
    const payload = {
      id: adminSvcId.value || `svc-${Date.now()}`,
      name: adminSvcName.value.trim(),
      description: adminSvcDesc.value.trim(),
      eta: adminSvcEta.value.trim(),
      price: Number(adminSvcPrice.value.trim()) || 0,
      highlight: existingObj?.highlight || adminSvcEta.value.trim(),
      shortTag: existingObj?.shortTag || adminSvcEta.value.trim(),
      active: Boolean(adminSvcActive.checked),
    };

    if (isLiveMode()) {
      const saveBtn = document.getElementById('btn-admin-save-service');
      await withBusyButton(saveBtn, 'Saving...', async () => {
        try {
          await liveApi.adminSaveService(payload, adminSvcId.value || null);
          await refreshAdminLiveData();
          closeAdminDialog('admin-service-dialog');
          showToast(`Service "${payload.name}" saved`);
        } catch (err) {
          showToast(formatLiveError(err, 'Unable to save service.'));
        }
      });
      return;
    }

    const existingIdx = adminServices.findIndex((s) => s.id === payload.id);
    if (existingIdx >= 0) adminServices[existingIdx] = payload;
    else adminServices.push(payload);

    saveAdminState();
    renderAllModules();
    closeAdminDialog('admin-service-dialog');
    showToast(`Service "${payload.name}" saved`);
    announce(`Service ${payload.name} saved.`);
  });

  function renderAdminServices() {
    const grid = document.getElementById('admin-services-grid');
    const countEl = document.getElementById('admin-services-count');
    const activeServicesList = getActiveServices();
    if (countEl) countEl.textContent = `${activeServicesList.length} ${activeServicesList.length === 1 ? 'service' : 'services'}`;
    if (!grid) return;

    grid.replaceChildren();
    if (activeServicesList.length === 0) {
      const empty = document.createElement('div');
      empty.className = 'detail-card empty-state-card';
      empty.innerHTML = '<h2>No Services</h2><p>Click "+ Add Service" to add a towing or roadside service.</p>';
      grid.appendChild(empty);
      return;
    }

    activeServicesList.forEach((svc) => {
      const card = document.createElement('article');
      card.className = 'admin-service-card';
      card.innerHTML = `
        <div class="request-card-head">
          <strong>${escapeHtml(svc.name)}</strong>
          <span class="status-pill ${svc.active ? 'is-completed-status' : 'is-cancelled-status'}">${svc.active ? 'Active' : 'Inactive'}</span>
        </div>
        <p>${escapeHtml(svc.description)}</p>
        <div class="booking-meta-mini">
          <span>ETA: ${escapeHtml(svc.eta)}</span>
          <strong>${isLiveMode() ? 'Active catalog item' : `$${Number(svc.price || 0).toFixed(2)}`}</strong>
        </div>
        <div class="table-actions">
          <button type="button" class="btn-tbl" data-edit-svc="${escapeHtml(svc.id)}">Edit</button>
          <button type="button" class="btn-tbl" data-toggle-svc="${escapeHtml(svc.id)}">${svc.active ? 'Deactivate' : 'Activate'}</button>
          <button type="button" class="btn-tbl is-reject" data-del-svc="${escapeHtml(svc.id)}">Delete</button>
        </div>
      `;

      card.querySelector('[data-edit-svc]')?.addEventListener('click', () => openServiceModal(svc));
      card.querySelector('[data-toggle-svc]')?.addEventListener('click', async (e) => {
        if (isLiveMode()) {
          await withBusyButton(e.currentTarget, 'Saving...', async () => {
            try {
              await liveApi.adminSaveService({ ...svc, active: !svc.active }, svc.id);
              await refreshAdminLiveData();
            } catch (err) {
              showToast(formatLiveError(err, 'Unable to update service.'));
            }
          });
          return;
        }
        svc.active = !svc.active;
        saveAdminState();
        renderAllModules();
      });
      card.querySelector('[data-del-svc]')?.addEventListener('click', async (e) => {
        if (isLiveMode()) {
          await withBusyButton(e.currentTarget, 'Deleting...', async () => {
            try {
              await liveApi.adminDeleteService(svc.id);
              await refreshAdminLiveData();
              showToast(`Service "${svc.name}" deleted`);
            } catch (err) {
              showToast(formatLiveError(err, 'Unable to delete service.'));
            }
          });
          return;
        }
        adminServices = adminServices.filter((item) => item.id !== svc.id);
        saveAdminState();
        renderAllModules();
      });

      grid.appendChild(card);
    });
  }

  // Reports
  function renderAdminReports() {
    const activeBookings = getActiveBookings();
    const activeDrivers = getActiveDrivers();
    const total = activeBookings.length;
    const completed = activeBookings.filter((b) => b.status === 'Completed');
    const cancelled = activeBookings.filter((b) => b.status === 'Cancelled').length;
    const demoRev = completed.reduce((s, b) => s + (Number(b.demoAmount) || 0), 0);
    const completionRate = total ? Math.round((completed.length / total) * 100) : 0;

    document.getElementById('rep-total').textContent = String(total);
    document.getElementById('rep-completed').textContent = String(completed.length);
    document.getElementById('rep-cancelled').textContent = String(cancelled);
    document.getElementById('rep-revenue').textContent = isLiveMode() ? `${completionRate}%` : `$${demoRev.toFixed(2)}`;

    const tbody = document.getElementById('admin-reports-drivers-tbody');
    if (!tbody) return;
    tbody.replaceChildren();

    if (activeDrivers.length === 0) {
      const tr = document.createElement('tr');
      tr.innerHTML = '<td colspan="5">No drivers available.</td>';
      tbody.appendChild(tr);
      return;
    }

    activeDrivers.forEach((drv) => {
      const drvCompleted = completed.filter((b) =>
        isLiveMode() ? b.driverId === drv.id : normalizeMobile(b.driverMobile) === normalizeMobile(drv.mobile),
      );
      const drvRev = drvCompleted.reduce((s, b) => s + (Number(b.demoAmount) || 0), 0);
      const tr = document.createElement('tr');
      tr.innerHTML = `
        <td><strong>${escapeHtml(drv.fullName)}</strong></td>
        <td>${escapeHtml(drv.vehicleType)} (${escapeHtml(drv.vehiclePlate)})</td>
        <td>${escapeHtml(drv.city)}</td>
        <td>${drvCompleted.length}</td>
        <td>${isLiveMode() ? escapeHtml(drv.approvalStatus || 'Active') : `$${drvRev.toFixed(2)}`}</td>
      `;
      tbody.appendChild(tr);
    });
  }

  function renderAdminSettings() {
    const sideEmail = document.getElementById('admin-sidebar-email');
    const setEmail = document.getElementById('settings-admin-email');
    if (sideEmail) sideEmail.textContent = currentAdminEmail;
    if (setEmail) setEmail.textContent = currentAdminEmail;
  }

  function renderAllAdminViews() {
    renderAdminOverview();
    renderAdminCustomers();
    renderAdminDrivers();
    renderAdminBookings();
    renderAdminServices();
    renderAdminReports();
    renderAdminSettings();
  }

  document.getElementById('btn-admin-reset-demo')?.addEventListener('click', async () => {
    if (isLiveMode()) {
      await refreshAdminLiveData();
      showToast('Dashboard data refreshed');
      return;
    }
    demoBookings.splice(0, demoBookings.length, ...DEFAULT_BOOKINGS.map((b) => ({ ...b })));
    bookingCounter = 4830;
    adminServices = DEFAULT_SERVICES.map((s) => ({ ...s }));
    demoUsers.splice(0, demoUsers.length, ...DEFAULT_CUSTOMERS.map((u) => ({ ...u })));
    demoDrivers.splice(0, demoDrivers.length, ...DEFAULT_DRIVERS.map((d) => ({ ...d })));
    currentUser = stripDemoAuthToken(demoUsers[0]);
    currentDriver = stripDemoAuthToken(demoDrivers[0]);
    activeCustomerBookingId = demoBookings[0].id;
    activeDriverBookingId = null;
    demoDriverLiveLocations = {};
    stopCustomerLiveTracking();
    stopDriverGpsTracking();
    saveDemoDriverLiveLocations();
    saveBookingsState();
    saveAuthState();
    saveAdminState();
    renderAllModules();
    showToast('Session data reset to defaults');
    announce('Session data reset to default values.');
  });

  document.getElementById('btn-admin-refresh')?.addEventListener('click', () => {
    refreshAdminLiveData();
  });

  document.getElementById('btn-admin-switch-login')?.addEventListener('click', async () => {
    if (isLiveMode()) {
      try { await liveApi.signOut(); } catch { /* ignore */ }
      clearLiveMemoryState();
    }
    isLoggedIn = false;
    saveAuthState();
    updateLoginRoleUI('customer');
    navigationHistory = ['login'];
    navigateTo('login');
  });

  document.getElementById('btn-admin-logout')?.addEventListener('click', async () => {
    if (isLiveMode()) {
      try { await liveApi.signOut(); } catch { /* ignore */ }
      clearLiveMemoryState();
    }
    isLoggedIn = false;
    saveAuthState();
    updateLoginRoleUI('admin');
    navigationHistory = ['admin-login'];
    navigateTo('admin-login');
    showToast('Logged out of Admin portal');
    announce('Logged out of Admin portal.');
  });

  async function bootstrapLiveSession() {
    if (!isLiveMode()) return;
    if (!isBackendReady()) {
      clearLiveMemoryState();
      isLoggedIn = false;
      renderAllModules();
      navigationHistory = ['login'];
      navigateTo('login', { isBack: true, skipFocus: true, silent: true });
      const errEl = document.getElementById('login-form-error');
      if (errEl) {
        errEl.textContent = SERVICE_UNAVAILABLE_MSG;
        errEl.hidden = false;
      }
      showToast(SERVICE_UNAVAILABLE_MSG);
      liveBootstrapped = true;
      return;
    }
    if (!liveAuthSub && typeof liveApi.subscribeAuthChanges === 'function') {
      liveAuthSub = liveApi.subscribeAuthChanges((event) => {
        if (event === 'SIGNED_OUT' && liveBootstrapped) {
          clearLiveMemoryState();
          isLoggedIn = false;
          renderAllModules();
          navigationHistory = ['login'];
          navigateTo('login', { isBack: true, skipFocus: true, silent: true });
          showToast('Session ended. Please sign in again.');
        }
      });
    }
    try {
      const services = await liveApi.fetchServices();
      if (Array.isArray(services) && services.length > 0) {
        liveState.services = services;
      }
      const ctx = await liveApi.getSessionContext();
      if (ctx?.suspended) {
        clearLiveMemoryState();
        showToast('Your account is suspended.');
        isLoggedIn = false;
        navigateTo('login', { isBack: true, skipFocus: true, silent: true });
        return;
      }
      if (ctx?.user && ctx?.profile) {
        applyLiveSessionContext(ctx);
        if (ctx.profile.role === 'admin') {
          await refreshAdminLiveData();
          switchAdminView(activeAdminView);
          navigateTo('admin-dashboard', { isBack: true, skipFocus: true, silent: true });
        } else if (ctx.profile.role === 'driver') {
          await refreshDriverLiveData();
          navigateTo(liveDriverRow ? 'driver-home' : 'driver-register', { isBack: true, skipFocus: true, silent: true });
        } else {
          await refreshCustomerLiveData();
          navigateTo('home', { isBack: true, skipFocus: true, silent: true });
        }
      } else {
        clearLiveMemoryState();
        isLoggedIn = false;
        renderAllModules();
        navigateTo('login', { isBack: true, skipFocus: true, silent: true });
      }
    } catch (err) {
      clearLiveMemoryState();
      isLoggedIn = false;
      renderAllModules();
      navigationHistory = ['login'];
      navigateTo('login', { isBack: true, skipFocus: true, silent: true });
      const errEl = document.getElementById('login-form-error');
      if (errEl) {
        errEl.textContent = SERVICE_UNAVAILABLE_MSG;
        errEl.hidden = false;
      }
      showToast(formatLiveError(err, SERVICE_UNAVAILABLE_MSG));
    } finally {
      liveBootstrapped = true;
    }
  }

  // Initial render (Production Mode starts cleanly without demo data)
  if (isLiveMode()) {
    clearLiveMemoryState();
    isLoggedIn = false;
  }
  syncBackendModeUI();
  updateLoginRoleUI(selectedLoginRole);
  renderAllModules();
  renderBookingConfirmation(isLiveMode() ? null : demoBookings[0]);
  switchAdminView(activeAdminView);
  navigateTo(getLandingScreen(), { isBack: true, skipFocus: true, silent: true });
  bootstrapLiveSession();
})();
