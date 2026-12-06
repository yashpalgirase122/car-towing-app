// ============================================================================
// CAR TOWING APP - Pure Pricing, Service-Area & Razorpay Signature Core
// Shared across Supabase Edge Functions (Deno) and verification test suites.
// Uses integer paise (1 INR = 100 paise) and enforces Razorpay Test Mode only.
// ============================================================================

export type VehicleCategory = 'car' | 'suv' | 'commercial';
export type PaymentMethod = 'cash' | 'razorpay';

export interface LatLng {
  lat: number;
  lng: number;
}

export const SERVICE_AREA_ERROR =
  'Sorry! CAR TOWING APP currently provides pickup services only in Mumbai City and Navi Mumbai.';

export const SERVICE_AREA_ZONES: Array<{ id: string; label: string; polygon: Array<[number, number]> }> = [
  {
    id: 'mumbai',
    label: 'Mumbai City',
    polygon: [
      [19.22447, 72.77601], [19.21527, 72.78164], [19.2064, 72.7794], [19.20308, 72.78591],
      [19.20056, 72.78239], [19.19366, 72.78235], [19.19653, 72.79676], [19.17219, 72.79406],
      [19.16651, 72.78613], [19.16797, 72.78177], [19.16464, 72.78073], [19.16124, 72.78382],
      [19.15792, 72.78156], [19.1491, 72.78899], [19.12949, 72.78706], [19.13088, 72.7946],
      [19.13564, 72.79667], [19.14094, 72.79411], [19.13972, 72.79848], [19.14545, 72.80426],
      [19.14052, 72.802], [19.12083, 72.81918], [19.09648, 72.82624], [19.08731, 72.82602],
      [19.08391, 72.82385], [19.08567, 72.82252], [19.08117, 72.82363], [19.08223, 72.82163],
      [19.07928, 72.82353], [19.07864, 72.81979], [19.06481, 72.82284], [19.0644, 72.81778],
      [19.06357, 72.82229], [19.05892, 72.8205], [19.05497, 72.8239], [19.04288, 72.81757],
      [19.04039, 72.82253], [19.04915, 72.83302], [19.04843, 72.83813], [19.0339, 72.83782],
      [19.02251, 72.83134], [19.018, 72.82052], [19.0267, 72.8149], [19.0165, 72.81782],
      [19.00989, 72.81221], [19.0008, 72.81023], [18.99275, 72.81279], [18.98807, 72.80958],
      [18.98702, 72.81332], [18.98221, 72.81265], [18.98025, 72.8098], [18.98307, 72.80862],
      [18.98019, 72.80945], [18.97733, 72.80421], [18.95905, 72.79947], [18.9489, 72.79168],
      [18.93933, 72.79408], [18.94724, 72.79797], [18.95515, 72.80842], [18.95048, 72.81767],
      [18.94146, 72.82344], [18.93296, 72.82313], [18.92536, 72.81796], [18.91958, 72.82551],
      [18.9196, 72.82094], [18.91631, 72.82197], [18.91782, 72.8189], [18.91982, 72.82072],
      [18.91836, 72.81674], [18.91314, 72.8155], [18.91166, 72.81198], [18.91469, 72.80855],
      [18.92134, 72.81436], [18.90817, 72.804], [18.89216, 72.80811], [18.90226, 72.81882],
      [18.90751, 72.818], [18.91081, 72.82233], [18.90761, 72.82528], [18.92313, 72.8342],
      [18.92032, 72.83934], [18.9253, 72.84445], [18.92131, 72.84006], [18.92604, 72.84055],
      [18.92625, 72.83798], [18.92767, 72.84038], [18.92812, 72.83627], [18.9333, 72.84096],
      [18.92906, 72.8442], [18.95407, 72.84687], [18.95767, 72.8507], [18.95797, 72.84797],
      [18.96588, 72.85003], [18.9665, 72.85362], [18.97293, 72.84895], [18.97234, 72.85364],
      [18.97533, 72.85587], [18.97997, 72.85028], [18.97835, 72.85769], [18.9816, 72.8612],
      [18.99278, 72.85645], [18.99532, 72.862], [19.00211, 72.86109], [19.00866, 72.88374],
      [18.99927, 72.8857], [19.00143, 72.89552], [18.99921, 72.89159], [18.99557, 72.89178],
      [18.99771, 72.90285], [18.99249, 72.90446], [18.99804, 72.90487], [18.99784, 72.91947],
      [19.02795, 72.95874], [19.04341, 72.96386], [19.09645, 72.96102], [19.12243, 72.97006],
      [19.13114, 72.96635], [19.13453, 72.96131], [19.15266, 72.97566], [19.17036, 72.98175],
      [19.1742, 72.97425], [19.17276, 72.96902], [19.17791, 72.96803], [19.17893, 72.9598],
      [19.1887, 72.94977], [19.18897, 72.93985], [19.20186, 72.94116], [19.21601, 72.92506],
      [19.21617, 72.91721], [19.20826, 72.91346], [19.2076, 72.91017], [19.21047, 72.90745],
      [19.21687, 72.90824], [19.23072, 72.91507], [19.23967, 72.90553], [19.24732, 72.9058],
      [19.24981, 72.88854], [19.26044, 72.87611], [19.26114, 72.86885], [19.26851, 72.86261],
      [19.26948, 72.85005], [19.26651, 72.83944], [19.2619, 72.83644], [19.25376, 72.83966],
      [19.24497, 72.8272], [19.24737, 72.81625], [19.26227, 72.79972], [19.26144, 72.78993],
      [19.26485, 72.78372], [19.2374, 72.77867], [19.23083, 72.78059], [19.22447, 72.77601],
    ],
  },
  {
    id: 'navi-mumbai',
    label: 'Navi Mumbai',
    polygon: [
      [19.06394, 72.97789], [19.05947, 72.99159], [19.0476, 72.99817], [19.02859, 73.00385],
      [19.01695, 73.00046], [19.00083, 73.00265], [18.99845, 73.01619], [19.00205, 73.01989],
      [19.00254, 73.03189], [19.00848, 73.04399], [19.01817, 73.0479], [19.04353, 73.0493],
      [19.0539, 73.04378], [19.05891, 73.04631], [19.06795, 73.04367], [19.08678, 73.04616],
      [19.08767, 73.0487], [19.1015, 73.04753], [19.10377, 73.04565], [19.10117, 73.0414],
      [19.10701, 73.03913], [19.10705, 73.03638], [19.13386, 73.03602], [19.15293, 73.01634],
      [19.17545, 73.01398], [19.18436, 73.01027], [19.18753, 73.00507], [19.1868, 72.99939],
      [19.18947, 72.99795], [19.18273, 72.99513], [19.17677, 72.98502], [19.16351, 72.98199],
      [19.10563, 72.97854], [19.09702, 72.98342], [19.07938, 72.98687], [19.06394, 72.97789],
    ],
  },
];

export function normalizeCoords(raw: unknown): LatLng | null {
  if (!raw || typeof raw !== 'object') return null;
  const obj = raw as { lat?: unknown; lng?: unknown };
  const lat = Number(obj.lat);
  const lng = Number(obj.lng);
  if (!Number.isFinite(lat) || !Number.isFinite(lng)) return null;
  if (lat < -90 || lat > 90 || lng < -180 || lng > 180) return null;
  return {
    lat: Number(lat.toFixed(6)),
    lng: Number(lng.toFixed(6)),
  };
}

function pointInPolygon(lat: number, lng: number, ring: Array<[number, number]>): boolean {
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

export function getServiceAreaMatch(rawCoords: unknown): {
  allowed: boolean;
  zoneId: string | null;
  zoneLabel: string | null;
} {
  const coords = normalizeCoords(rawCoords);
  if (!coords) return { allowed: false, zoneId: null, zoneLabel: null };
  for (const zone of SERVICE_AREA_ZONES) {
    if (pointInPolygon(coords.lat, coords.lng, zone.polygon)) {
      return { allowed: true, zoneId: zone.id, zoneLabel: zone.label };
    }
  }
  return { allowed: false, zoneId: null, zoneLabel: null };
}

export function normalizeVehicleCategory(raw: unknown): VehicleCategory | null {
  const s = String(raw || '').trim().toLowerCase();
  if (s === 'car' || s === 'sedan' || s === 'hatchback' || s === 'luxury / sports') return 'car';
  if (s === 'suv' || s === 'suv / crossover') return 'suv';
  if (s === 'commercial' || s === 'commercial vehicle' || s === 'pickup / van' || s === 'truck') {
    return 'commercial';
  }
  return null;
}

export function calculateQuoteBreakdown(input: {
  routeDistanceMeters: number;
  baseFarePaise: number;
  includedDistanceKm: number;
  extraPerKmPaise: number;
  minimumFarePaise: number;
  approvedAdditionalChargesPaise?: number;
  commissionPercent: number;
}) {
  const routeDistanceMeters = Math.round(Number(input.routeDistanceMeters));
  const baseFarePaise = Math.round(Number(input.baseFarePaise));
  const includedDistanceKm = Math.round(Number(input.includedDistanceKm));
  const extraPerKmPaise = Math.round(Number(input.extraPerKmPaise));
  const minimumFarePaise = Math.round(Number(input.minimumFarePaise));
  const approvedAdditionalChargesPaise = Math.round(Number(input.approvedAdditionalChargesPaise || 0));
  const commissionPercent = Math.round(Number(input.commissionPercent));

  if (!Number.isFinite(routeDistanceMeters) || routeDistanceMeters <= 0) {
    throw new Error('Route distance must be a positive integer in meters.');
  }
  for (const [label, val] of [
    ['baseFarePaise', baseFarePaise],
    ['includedDistanceKm', includedDistanceKm],
    ['extraPerKmPaise', extraPerKmPaise],
    ['minimumFarePaise', minimumFarePaise],
    ['approvedAdditionalChargesPaise', approvedAdditionalChargesPaise],
  ] as const) {
    if (!Number.isFinite(val) || val < 0) {
      throw new Error(`Invalid integer paise/distance input: ${label}`);
    }
  }
  if (!Number.isFinite(commissionPercent) || commissionPercent < 0 || commissionPercent > 100) {
    throw new Error('Commission percent must be between 0 and 100.');
  }

  const extraDistanceMeters = Math.max(0, routeDistanceMeters - includedDistanceKm * 1000);
  // Half-up rounding in integer paise: round((extra_meters * rate_per_km_paise) / 1000)
  const extraDistanceChargePaise = Math.floor((extraDistanceMeters * extraPerKmPaise + 500) / 1000);
  const subtotalPaise = baseFarePaise + extraDistanceChargePaise;
  const serviceAmountPaise = Math.max(subtotalPaise, minimumFarePaise);
  const totalAmountPaise = serviceAmountPaise + approvedAdditionalChargesPaise;

  // Documented commission rule: floor(total * commission_percent / 100), driver gets remainder
  const platformCommissionPaise = Math.floor((totalAmountPaise * commissionPercent) / 100);
  const driverSharePaise = totalAmountPaise - platformCommissionPaise;

  return {
    routeDistanceMeters,
    includedDistanceKm,
    extraDistanceMeters,
    baseFarePaise,
    extraPerKmPaise,
    minimumFarePaise,
    extraDistanceChargePaise,
    subtotalPaise,
    approvedAdditionalChargesPaise,
    totalAmountPaise,
    commissionPercentSnapshot: commissionPercent,
    platformCommissionPaise,
    driverSharePaise,
    currency: 'INR' as const,
  };
}

export function validateRazorpayTestCredentials(env: {
  keyId?: string | null;
  keySecret?: string | null;
  webhookSecret?: string | null;
  requireWebhook?: boolean;
}) {
  const keyId = String(env.keyId || '').trim();
  const keySecret = String(env.keySecret || '').trim();
  const webhookSecret = String(env.webhookSecret || '').trim();

  if (!keyId || !keySecret) {
    return {
      configured: false as const,
      liveKeyBlocked: false,
      reason: 'Razorpay test credentials are not configured.',
    };
  }
  if (/^rzp_live_/i.test(keyId)) {
    return {
      configured: false as const,
      liveKeyBlocked: true,
      reason: 'Live Razorpay keys are blocked. Only Razorpay Test Mode (rzp_test_) is allowed.',
    };
  }
  if (!/^rzp_test_/i.test(keyId)) {
    return {
      configured: false as const,
      liveKeyBlocked: true,
      reason: 'Invalid Razorpay Key ID format. Test Mode requires a key starting with rzp_test_.',
    };
  }
  if (env.requireWebhook && !webhookSecret) {
    return {
      configured: false as const,
      liveKeyBlocked: false,
      reason: 'Razorpay webhook secret is not configured.',
    };
  }
  return {
    configured: true as const,
    liveKeyBlocked: false,
    keyId,
    keySecret,
    webhookSecret,
  };
}

export async function hmacSha256Hex(secret: string, payload: string): Promise<string> {
  const encoder = new TextEncoder();
  const key = await crypto.subtle.importKey(
    'raw',
    encoder.encode(secret),
    { name: 'HMAC', hash: 'SHA-256' },
    false,
    ['sign'],
  );
  const sigBuf = await crypto.subtle.sign('HMAC', key, encoder.encode(payload));
  return Array.from(new Uint8Array(sigBuf))
    .map((b) => b.toString(16).padStart(2, '0'))
    .join('');
}

export async function sha256Hex(payload: string): Promise<string> {
  const buf = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(payload));
  return Array.from(new Uint8Array(buf))
    .map((b) => b.toString(16).padStart(2, '0'))
    .join('');
}

export function timingSafeEqualHex(a: string, b: string): boolean {
  const cleanA = String(a || '').trim().toLowerCase();
  const cleanB = String(b || '').trim().toLowerCase();
  if (!cleanA || cleanA.length !== cleanB.length) return false;
  let diff = 0;
  for (let i = 0; i < cleanA.length; i += 1) {
    diff |= cleanA.charCodeAt(i) ^ cleanB.charCodeAt(i);
  }
  return diff === 0;
}

export async function verifyRazorpayPaymentSignature(params: {
  orderId: string;
  paymentId: string;
  signature: string;
  keySecret: string;
}): Promise<boolean> {
  const expected = await hmacSha256Hex(params.keySecret, `${params.orderId}|${params.paymentId}`);
  return timingSafeEqualHex(expected, params.signature);
}

export async function verifyRazorpayWebhookSignature(params: {
  rawBody: string;
  signatureHeader: string;
  webhookSecret: string;
}): Promise<boolean> {
  const expected = await hmacSha256Hex(params.webhookSecret, params.rawBody);
  return timingSafeEqualHex(expected, params.signatureHeader);
}
