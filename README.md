# CAR TOWING APP

An interactive multi-role UI/UX prototype for a 24/7 roadside assistance and car towing platform, built with a Dark Navy Blue, Orange, and White visual design system. The prototype connects **Customer**, **Driver / Towing Partner**, and **Admin Dashboard** workflows through shared local session state.

> **Demo Disclaimer:** All authentication, bookings, driver matching, earnings, and revenue figures in this repository are **local demonstration data only**. No backend, database, real OTP, live GPS tracking, or payment gateway is connected.

---

## Features

### 1. Customer Module
- **Demo Login & Registration**: Mobile + password demo login (`#screen-login`), Show/Hide password toggle, demo forgot-password help dialog, and local demo registration (`#screen-register`) with form validation.
- **Home Screen**: Brand logo, personalized welcome greeting, **Emergency Car Towing** quick action, **Book Towing** CTA, dynamic **Available Services** cards, and **Recent Bookings**.
- **Services Screen**: Interactive catalog (Car Towing, Accident Recovery, Breakdown Assistance, Battery Jump Start, Flat Tyre Assistance) synced with active Admin services.
- **Booking Screen**: Pickup Location, Drop Location, Vehicle Type, Car Model, Service selection, quick-fill suggestion chips, inline field validation, and duplicate active-booking prevention.
- **Booking Confirmation & Status**: Generates a unique `#DEMO-...` booking ID with a clear demo disclaimer, 4-step status tracker (`Pending` → `Accepted` → `In Progress` → `Completed`), and **Cancel Pending Booking** support.
- **Customer Profile**: Displays customer details, **Edit Profile** modal, clickable **Booking History**, **Help & Support** modal + FAQs, and **Logout**.

### 2. Driver / Towing Partner Module
- **Partner Registration**: Full Name, Mobile Number, Email, City, Vehicle Type, Vehicle Registration Number, Vehicle Capacity, Demo Profile Photo selector, and password.
- **Driver Dashboard**: Partner header, interactive **Online / Offline** toggle, Today's Demo Bookings, Completed Bookings, Demo Earnings (sample figures only), Active Job banner, and Incoming Booking Requests.
- **Incoming Requests & Active Booking**: Displays Customer Name, Pickup/Drop locations, Car Type, Service Type, Estimated Distance (demo only), **Accept** / **Reject** actions, **Start Assistance (In Progress)**, **Customer Contact (Placeholder)**, and **Mark as Completed**.
- **Demo Earnings & Partner Profile**: Completed demo trips summary, **Vehicle Details**, **Booking History**, **Edit Profile** modal, and **Logout**.

### 3. Admin Dashboard
- **Isolated Admin Login**: Separate Admin Email + Password login (`#screen-admin-login`).
- **Responsive Layout**: Desktop Dark Navy sidebar (`#admin-sidebar`) and mobile/tablet slide-out drawer with horizontal-scroll-safe tables.
- **Dashboard Overview**: 7 KPI cards (Total Customers, Total Drivers, Total Bookings, Pending, Completed, Cancelled, Demo Revenue), visual status/service bar charts, and recent demo bookings.
- **Customer & Driver Management**: Live search, customer details + demo account status toggle, and driver approval/rejection (`Pending Review` / `Approved (Demo)` / `Rejected (Demo)`).
- **Booking Management**: Unified booking table across all roles with modal status updates (`Pending`, `Accepted`, `Rejected`, `In Progress`, `Completed`, `Cancelled`).
- **Service Management**: Add, Edit, Activate/Deactivate, and Delete services (changes sync immediately to Customer screens).
- **Reports & Settings**: Demo revenue & driver performance summary table, plus **Reset All Demo Data**.

---

## Current Technology
- **HTML5** (semantic landmarks, accessible forms, native `<dialog>` modals, `<details>` FAQs, inline SVG icons)
- **CSS3** (`@layer` architecture, CSS custom properties, Flexbox/Grid, responsive breakpoints for mobile, tablet, and desktop)
- **Vanilla JavaScript (ES6+)** (`sessionStorage` persistence with in-memory fallback, zero external dependencies or frameworks)

---

## Project Structure

```text
CAR TOWING APP/
├── index.html   # Multi-role screens (Auth, Customer, Driver, Admin) and dialogs
├── styles.css   # Dark Navy Blue, Orange & White design tokens, layouts & responsive rules
├── app.js       # Shared demo state, validation, role isolation & interactive workflows
└── README.md    # Project documentation and future roadmap
```

---

## How to Run the Prototype

1. Open the project folder on your computer.
2. Double-click `index.html` (or open it directly in Chrome, Edge, Firefox, or Safari).
3. No build step, package installation, or local server is required.

> **Tip:** On desktop screens, a top prototype switcher bar lets you jump directly between screens, while the Customer and Driver views render inside a realistic mobile device frame. On mobile viewports (`<= 480px`), the app automatically expands to full screen.

---

## Demo Login Instructions

Use the built-in **Use Demo Credentials** buttons on the Login screens, or enter these sample credentials manually:

| Role | Identifier | Password | Notes |
| :--- | :--- | :--- | :--- |
| **Customer** | `5552348910` (Mobile) | `demo1234` | Or register a new local demo customer |
| **Driver / Partner** | `5558891200` (Mobile) | `driver123` | Or register a new local demo partner |
| **Admin** | `admin@cartowing.demo` (Email) | `admin1234` | Select the **Admin** role tab on Login |

### Quick End-to-End Demo Flow
1. Sign in as **Customer** (`5552348910` / `demo1234`), tap **Emergency Car Towing**, fill Pickup/Drop/Vehicle Type/Car Model, and click **Book Now** (`Pending`).
2. Logout and sign in as **Driver** (`5558891200` / `driver123`), **Accept** the new `#DEMO-...` request (`Accepted`), tap **Start Assistance** (`In Progress`), then **Mark as Completed** (`Completed`).
3. Logout and sign in as **Admin** (`admin@cartowing.demo` / `admin1234`) to inspect the updated booking, KPIs, and demo reports.

---

## Current Limitations
- **No Backend or Database**: Data is held in browser `sessionStorage` and resets when the browser tab/session closes (or via **Admin → Settings → Reset All Demo Data**).
- **Demo Authentication Only**: Client-side credential checks and `demoCredentialToken` are strictly for prototype demonstration—never production security.
- **No Real GPS, Calls, or Payments**: Distances, ETAs, driver fleet units, customer phone placeholders, and demo earnings/revenue are static/sample estimates.

---

## Future Development Roadmap
1. **Mobile App Conversion (Flutter & Dart)**: Port the verified screens, navigation flows, and Navy/Orange/White Material 3 theme into a native Android/iOS Flutter codebase.
2. **Backend & Authentication**: Connect a real backend (e.g., Supabase or Firebase Auth + PostgreSQL/Firestore) with server-verified OTP/JWT authentication and role-based access control (RBAC).
3. **Real-Time Dispatch & Maps**: Integrate live geolocation, route distance calculation, and real-time booking status streams.
4. **Payments & Notifications**: Add payment gateway integration, digital receipts, and push notifications for booking updates.
