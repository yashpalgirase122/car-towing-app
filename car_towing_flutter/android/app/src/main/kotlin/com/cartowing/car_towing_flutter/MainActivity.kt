package com.cartowing.car_towing_flutter

import android.Manifest
import android.annotation.SuppressLint
import android.app.Dialog
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Color
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.view.ViewGroup
import android.webkit.JavascriptInterface
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.LinearLayout
import android.widget.TextView
import androidx.core.content.FileProvider
import com.google.firebase.FirebaseApp
import com.google.firebase.messaging.FirebaseMessaging
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject
import java.io.File

class MainActivity : FlutterActivity() {
    companion object {
        private const val STORAGE_CHANNEL = "com.cartowing.app/storage"
        private const val LOCATION_CHANNEL = "com.cartowing.app/location"
        private const val UPDATER_CHANNEL = "com.cartowing.app/updater"
        private const val RAZORPAY_CHANNEL = "com.cartowing.app/razorpay"
        private const val NOTIFICATIONS_CHANNEL = "com.cartowing.app/notifications"
        private const val PREFS_NAME = "car_towing_session_prefs"
        private const val REQ_LOCATION_CODE = 4401
        private const val REQ_NOTIFICATION_CODE = 4402
    }

    private var pendingLocationResult: MethodChannel.Result? = null
    private var pendingNotifPermResult: MethodChannel.Result? = null
    private var pendingRazorpayResult: MethodChannel.Result? = null
    private var activeRazorpayDialog: Dialog? = null
    private val mainHandler = Handler(Looper.getMainLooper())

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        val prefs = getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, STORAGE_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getString" -> {
                        val key = call.argument<String>("key")
                        result.success(if (key != null) prefs.getString(key, null) else null)
                    }
                    "setString" -> {
                        val key = call.argument<String>("key")
                        val value = call.argument<String>("value")
                        if (key != null && value != null) {
                            prefs.edit().putString(key, value).apply()
                        }
                        result.success(true)
                    }
                    "remove" -> {
                        val key = call.argument<String>("key")
                        if (key != null) {
                            prefs.edit().remove(key).apply()
                        }
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, LOCATION_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getCurrentLocation" -> handleGetCurrentLocation(result)
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, UPDATER_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getAppVersionInfo" -> result.success(readAppVersionInfo())
                    "getUpdateStorageDir" -> {
                        val dir = File(filesDir, "updates")
                        if (!dir.exists()) dir.mkdirs()
                        result.success(dir.absolutePath)
                    }
                    "canRequestPackageInstalls" -> {
                        val allowed = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            packageManager.canRequestPackageInstalls()
                        } else {
                            true
                        }
                        result.success(allowed)
                    }
                    "openUnknownAppsSettings" -> openUnknownAppsSettings(result)
                    "verifyAndInstallApk" -> {
                        val filePath = call.argument<String>("filePath")
                        val expectedVersionCode = (call.argument<Number>("expectedVersionCode"))?.toLong()
                        val expectedSha256 = call.argument<String>("expectedSha256")
                        verifyAndInstallApk(filePath, expectedVersionCode, expectedSha256, result)
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, RAZORPAY_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "openCheckout" -> openRazorpayTestCheckout(call.arguments as? Map<*, *>, result)
                    else -> result.notImplemented()
                }
            }

        val notifChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, NOTIFICATIONS_CHANNEL)
        BookingNotificationHelper.attachChannel(notifChannel)
        notifChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "requestPermission" -> handleRequestNotificationPermission(result)
                "getFcmToken" -> handleGetFcmToken(result)
                "getInitialNotification" -> result.success(BookingNotificationHelper.extractPayload(intent))
                "showLocalNotification" -> {
                    val title = call.argument<String>("title") ?: "CAR TOWING APP"
                    val body = call.argument<String>("body") ?: ""
                    val rawData = call.argument<Map<*, *>>("data")
                    val strMap = mutableMapOf<String, String>()
                    rawData?.forEach { (k, v) ->
                        if (k != null && v != null) strMap[k.toString()] = v.toString()
                    }
                    BookingNotificationHelper.showSystemNotification(applicationContext, title, body, strMap)
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val payload = BookingNotificationHelper.extractPayload(intent)
        if (payload != null) {
            BookingNotificationHelper.emitToFlutter("onNotificationOpened", payload)
        }
    }

    private fun handleRequestNotificationPermission(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            val granted = checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
                PackageManager.PERMISSION_GRANTED
            if (granted) {
                BookingNotificationHelper.ensureChannel(applicationContext)
                result.success(true)
                return
            }
            pendingNotifPermResult = result
            requestPermissions(
                arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                REQ_NOTIFICATION_CODE
            )
            return
        }
        BookingNotificationHelper.ensureChannel(applicationContext)
        result.success(true)
    }

    private fun handleGetFcmToken(result: MethodChannel.Result) {
        try {
            if (FirebaseApp.getApps(applicationContext).isEmpty()) {
                result.success(
                    mapOf(
                        "available" to false,
                        "reason" to "Firebase is not configured yet (add android/app/google-services.json)."
                    )
                )
                return
            }
            FirebaseMessaging.getInstance().token
                .addOnSuccessListener { token ->
                    result.success(
                        mapOf(
                            "available" to !token.isNullOrBlank(),
                            "token" to token
                        )
                    )
                }
                .addOnFailureListener { err ->
                    result.success(
                        mapOf(
                            "available" to false,
                            "reason" to (err.message ?: "Unable to fetch FCM token.")
                        )
                    )
                }
        } catch (ex: Exception) {
            result.success(
                mapOf(
                    "available" to false,
                    "reason" to (ex.message ?: "FCM unavailable in this build.")
                )
            )
        }
    }

    @SuppressLint("SetJavaScriptEnabled")
    private fun openRazorpayTestCheckout(args: Map<*, *>?, result: MethodChannel.Result) {
        val keyId = (args?.get("keyId") as? String)?.trim() ?: ""
        val orderId = (args?.get("orderId") as? String)?.trim() ?: ""
        val amountPaise = (args?.get("amountPaise") as? Number)?.toLong() ?: 0L
        val email = (args?.get("email") as? String)?.trim() ?: ""
        val phone = (args?.get("phone") as? String)?.trim() ?: ""
        val description = (args?.get("description") as? String)?.trim() ?: "CAR TOWING APP Service"

        if (!keyId.startsWith("rzp_test_") || orderId.isEmpty() || amountPaise <= 0L) {
            result.error(
                "INVALID_TEST_CHECKOUT",
                "Only Razorpay Test Mode keys (rzp_test_) and valid server orders are allowed.",
                null
            )
            return
        }

        if (pendingRazorpayResult != null) {
            result.error("CHECKOUT_BUSY", "A payment window is already open.", null)
            return
        }
        pendingRazorpayResult = result

        val dialog = Dialog(this, android.R.style.Theme_DeviceDefault_Light_NoActionBar)
        activeRazorpayDialog = dialog
        var finished = false

        fun finishSuccess(paymentId: String, rzpOrderId: String, signature: String) {
            mainHandler.post {
                if (finished) return@post
                finished = true
                dialog.dismiss()
                activeRazorpayDialog = null
                val res = pendingRazorpayResult
                pendingRazorpayResult = null
                res?.success(
                    mapOf(
                        "razorpay_payment_id" to paymentId,
                        "razorpay_order_id" to rzpOrderId,
                        "razorpay_signature" to signature
                    )
                )
            }
        }

        fun finishFailure(code: String, msg: String) {
            mainHandler.post {
                if (finished) return@post
                finished = true
                dialog.dismiss()
                activeRazorpayDialog = null
                val res = pendingRazorpayResult
                pendingRazorpayResult = null
                res?.error(code, msg, null)
            }
        }

        dialog.setOnCancelListener {
            finishFailure("PAYMENT_CANCELLED", "Payment was cancelled.")
        }

        val container = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(Color.parseColor("#0B162C"))
        }
        val header = TextView(this).apply {
            text = "CAR TOWING APP • Razorpay Test Checkout (Tap Back to Cancel)"
            setTextColor(Color.WHITE)
            textSize = 13f
            setPadding(36, 28, 36, 28)
        }
        val webView = WebView(this).apply {
            settings.javaScriptEnabled = true
            settings.domStorageEnabled = true
            webViewClient = WebViewClient()
            addJavascriptInterface(object {
                @JavascriptInterface
                fun onPaymentSuccess(paymentId: String, rzpOrderId: String, signature: String) {
                    finishSuccess(paymentId, rzpOrderId, signature)
                }

                @JavascriptInterface
                fun onPaymentError(code: String, desc: String) {
                    finishFailure("PAYMENT_FAILED", desc.ifBlank { "Payment failed ($code)." })
                }

                @JavascriptInterface
                fun onPaymentDismiss() {
                    finishFailure("PAYMENT_CANCELLED", "Payment checkout dismissed.")
                }
            }, "AndroidCheckout")
        }

        val payloadJson = JSONObject().apply {
            put("key", keyId)
            put("amount", amountPaise)
            put("currency", "INR")
            put("name", "CAR TOWING APP")
            put("description", description)
            put("order_id", orderId)
            put("prefill", JSONObject().apply {
                if (email.isNotEmpty()) put("email", email)
                if (phone.isNotEmpty()) put("contact", phone)
            })
            put("theme", JSONObject().apply { put("color", "#FF6B1A") })
        }.toString()

        val html = """
            <!doctype html>
            <html>
              <head>
                <meta name="viewport" content="width=device-width, initial-scale=1.0" />
                <script src="https://checkout.razorpay.com/v1/checkout.js"></script>
              </head>
              <body style="margin:0;background:#0b162c;color:#fff;font-family:sans-serif;display:flex;align-items:center;justify-content:center;height:100vh;">
                <div style="text-align:center;padding:20px;">Opening Razorpay Test Checkout...</div>
                <script>
                  (function() {
                    try {
                      var opts = $payloadJson;
                      opts.handler = function(resp) {
                        AndroidCheckout.onPaymentSuccess(resp.razorpay_payment_id || '', resp.razorpay_order_id || '', resp.razorpay_signature || '');
                      };
                      opts.modal = {
                        ondismiss: function() { AndroidCheckout.onPaymentDismiss(); }
                      };
                      var rzp = new Razorpay(opts);
                      rzp.on('payment.failed', function(err) {
                        var desc = (err && err.error && err.error.description) ? err.error.description : 'Payment failed';
                        AndroidCheckout.onPaymentError((err && err.error && err.error.code) || 'FAILED', desc);
                      });
                      rzp.open();
                    } catch (e) {
                      AndroidCheckout.onPaymentError('INIT_ERROR', e.message || 'Unable to load Razorpay Checkout');
                    }
                  })();
                </script>
              </body>
            </html>
        """.trimIndent()

        container.addView(header)
        container.addView(
            webView,
            LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.MATCH_PARENT
            )
        )
        dialog.setContentView(container)
        dialog.show()
        webView.loadDataWithBaseURL("https://checkout.razorpay.com", html, "text/html", "UTF-8", null)
    }

    private fun readAppVersionInfo(): Map<String, Any> {
        return try {
            val info = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                packageManager.getPackageInfo(
                    packageName,
                    PackageManager.PackageInfoFlags.of(0)
                )
            } else {
                @Suppress("DEPRECATION")
                packageManager.getPackageInfo(packageName, 0)
            }
            val code = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                info.longVersionCode
            } else {
                @Suppress("DEPRECATION")
                info.versionCode.toLong()
            }
            mapOf(
                "versionName" to (info.versionName ?: "1.0.0"),
                "versionCode" to code,
                "packageName" to packageName
            )
        } catch (_: Exception) {
            mapOf(
                "versionName" to "1.0.0",
                "versionCode" to 1L,
                "packageName" to packageName
            )
        }
    }

    private fun openUnknownAppsSettings(result: MethodChannel.Result) {
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val intent = Intent(
                    Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                    Uri.parse("package:$packageName")
                )
                intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                startActivity(intent)
            }
            result.success(true)
        } catch (ex: Exception) {
            result.error(
                "SETTINGS_UNAVAILABLE",
                ex.message ?: "Unable to open Install Unknown Apps settings.",
                null
            )
        }
    }

    private fun readCertSha256Set(info: android.content.pm.PackageInfo?): Set<String> {
        if (info == null) return emptySet()
        val sigs = try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                info.signingInfo?.apkContentsSigners
            } else {
                @Suppress("DEPRECATION")
                info.signatures
            }
        } catch (_: Exception) {
            null
        } ?: return emptySet()

        val out = mutableSetOf<String>()
        val digest = java.security.MessageDigest.getInstance("SHA-256")
        for (sig in sigs) {
            try {
                val hash = digest.digest(sig.toByteArray())
                out.add(hash.joinToString("") { "%02x".format(it) })
            } catch (_: Exception) {
                // Ignore malformed entry
            }
        }
        return out
    }

    private fun verifyAndInstallApk(
        filePath: String?,
        expectedVersionCode: Long?,
        expectedSha256: String?,
        result: MethodChannel.Result
    ) {
        if (filePath.isNullOrBlank()) {
            result.error("INVALID_APK", "APK file path is missing.", null)
            return
        }
        val apkFile = File(filePath)
        if (!apkFile.exists() || !apkFile.isFile || apkFile.length() <= 0L) {
            result.error("INVALID_APK", "Downloaded APK file is missing or empty.", null)
            return
        }

        if (!expectedSha256.isNullOrBlank()) {
            val actualHash = try {
                val digest = java.security.MessageDigest.getInstance("SHA-256")
                val buf = ByteArray(8192)
                apkFile.inputStream().use { input ->
                    var read = input.read(buf)
                    while (read != -1) {
                        digest.update(buf, 0, read)
                        read = input.read(buf)
                    }
                }
                digest.digest().joinToString("") { "%02x".format(it) }
            } catch (_: Exception) {
                ""
            }
            if (!actualHash.equals(expectedSha256.trim(), ignoreCase = true)) {
                result.error(
                    "CHECKSUM_MISMATCH",
                    "Downloaded APK checksum verification failed. Please retry download.",
                    null
                )
                return
            }
        }

        // Parse archive with Android's PackageManager (including signing certs) before handing to installer
        val sigFlag = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            PackageManager.GET_SIGNING_CERTIFICATES
        } else {
            @Suppress("DEPRECATION")
            PackageManager.GET_SIGNATURES
        }
        val archiveInfo = try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                packageManager.getPackageArchiveInfo(
                    apkFile.absolutePath,
                    PackageManager.PackageInfoFlags.of(sigFlag.toLong())
                )
            } else {
                @Suppress("DEPRECATION")
                packageManager.getPackageArchiveInfo(apkFile.absolutePath, sigFlag)
            }
        } catch (_: Exception) {
            null
        }

        if (archiveInfo == null) {
            result.error(
                "INVALID_APK",
                "Downloaded file is not a valid Android APK package.",
                null
            )
            return
        }

        if (archiveInfo.packageName != packageName) {
            result.error(
                "PACKAGE_MISMATCH",
                "Update APK package (${archiveInfo.packageName}) does not match installed app ($packageName).",
                null
            )
            return
        }

        val installedCerts = readCertSha256Set(
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    packageManager.getPackageInfo(
                        packageName,
                        PackageManager.PackageInfoFlags.of(sigFlag.toLong())
                    )
                } else {
                    @Suppress("DEPRECATION")
                    packageManager.getPackageInfo(packageName, sigFlag)
                }
            } catch (_: Exception) {
                null
            }
        )
        val archiveCerts = readCertSha256Set(archiveInfo)
        if (installedCerts.isNotEmpty() && archiveCerts.isNotEmpty() &&
            installedCerts.intersect(archiveCerts).isEmpty()
        ) {
            result.error(
                "SIGNING_KEY_MISMATCH",
                "This update uses a different signing certificate than your currently installed build. Uninstall the older build once and install this release APK cleanly so future updates install automatically in place.",
                null
            )
            return
        }

        val apkVersionCode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            archiveInfo.longVersionCode
        } else {
            @Suppress("DEPRECATION")
            archiveInfo.versionCode.toLong()
        }
        val installedCode = (readAppVersionInfo()["versionCode"] as? Long) ?: 0L
        if (apkVersionCode < installedCode) {
            result.error(
                "DOWNGRADE_BLOCKED",
                "Downloaded APK build ($apkVersionCode) is older than installed build ($installedCode).",
                null
            )
            return
        }
        if (expectedVersionCode != null && expectedVersionCode > 0 && apkVersionCode < expectedVersionCode) {
            result.error(
                "VERSION_MISMATCH",
                "Downloaded APK build ($apkVersionCode) does not match expected release ($expectedVersionCode).",
                null
            )
            return
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            !packageManager.canRequestPackageInstalls()
        ) {
            result.error(
                "INSTALL_PERMISSION_REQUIRED",
                "Allow 'Install unknown apps' for CAR TOWING APP in Android Settings to install the update.",
                null
            )
            return
        }

        try {
            val contentUri = FileProvider.getUriForFile(
                this,
                "$packageName.fileprovider",
                apkFile
            )
            val installIntent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(contentUri, "application/vnd.android.package-archive")
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(installIntent)
            result.success(true)
        } catch (ex: Exception) {
            result.error(
                "INSTALL_LAUNCH_FAILED",
                ex.message ?: "Unable to open Android package installer.",
                null
            )
        }
    }

    private fun handleGetCurrentLocation(result: MethodChannel.Result) {
        val fineGranted = checkSelfPermission(
            Manifest.permission.ACCESS_FINE_LOCATION
        ) == PackageManager.PERMISSION_GRANTED
        val coarseGranted = checkSelfPermission(
            Manifest.permission.ACCESS_COARSE_LOCATION
        ) == PackageManager.PERMISSION_GRANTED

        if (!fineGranted && !coarseGranted) {
            pendingLocationResult = result
            requestPermissions(
                arrayOf(
                    Manifest.permission.ACCESS_FINE_LOCATION,
                    Manifest.permission.ACCESS_COARSE_LOCATION
                ),
                REQ_LOCATION_CODE
            )
            return
        }
        fetchSingleFix(result)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REQ_NOTIFICATION_CODE) {
            val res = pendingNotifPermResult
            pendingNotifPermResult = null
            if (res == null) return
            val granted = grantResults.any { it == PackageManager.PERMISSION_GRANTED }
            if (granted) {
                BookingNotificationHelper.ensureChannel(applicationContext)
            }
            res.success(granted)
            return
        }
        if (requestCode == REQ_LOCATION_CODE) {
            val res = pendingLocationResult
            pendingLocationResult = null
            if (res == null) return
            val granted = grantResults.any { it == PackageManager.PERMISSION_GRANTED }
            if (granted) {
                fetchSingleFix(res)
            } else {
                res.error(
                    "PERMISSION_DENIED",
                    "Location permission denied. Allow GPS access in Android Settings.",
                    null
                )
            }
        }
    }

    @Suppress("MissingPermission")
    private fun fetchSingleFix(result: MethodChannel.Result) {
        val lm = getSystemService(Context.LOCATION_SERVICE) as? LocationManager
        if (lm == null) {
            result.error("GPS_UNAVAILABLE", "Location manager is unavailable.", null)
            return
        }

        val gpsOn = lm.isProviderEnabled(LocationManager.GPS_PROVIDER)
        val netOn = lm.isProviderEnabled(LocationManager.NETWORK_PROVIDER)
        if (!gpsOn && !netOn) {
            result.error(
                "GPS_DISABLED",
                "Device location services are disabled. Turn on GPS and retry.",
                null
            )
            return
        }

        val provider = if (gpsOn) LocationManager.GPS_PROVIDER else LocationManager.NETWORK_PROVIDER
        val lastKnown = listOfNotNull(
            lm.getLastKnownLocation(LocationManager.GPS_PROVIDER),
            lm.getLastKnownLocation(LocationManager.NETWORK_PROVIDER)
        ).maxByOrNull { it.time }

        if (lastKnown != null && (System.currentTimeMillis() - lastKnown.time) < 90_000) {
            result.success(
                mapOf(
                    "lat" to lastKnown.latitude,
                    "lng" to lastKnown.longitude,
                    "accuracy" to lastKnown.accuracy.toDouble()
                )
            )
            return
        }

        var completed = false
        val listener = object : LocationListener {
            override fun onLocationChanged(location: Location) {
                if (completed) return
                completed = true
                lm.removeUpdates(this)
                result.success(
                    mapOf(
                        "lat" to location.latitude,
                        "lng" to location.longitude,
                        "accuracy" to location.accuracy.toDouble()
                    )
                )
            }

            override fun onProviderEnabled(provider: String) {}
            override fun onProviderDisabled(provider: String) {}
            @Deprecated("Deprecated in Android API")
            override fun onStatusChanged(provider: String?, status: Int, extras: Bundle?) {}
        }

        try {
            lm.requestLocationUpdates(provider, 0L, 0f, listener, Looper.getMainLooper())
            mainHandler.postDelayed({
                if (completed) return@postDelayed
                completed = true
                lm.removeUpdates(listener)
                if (lastKnown != null) {
                    result.success(
                        mapOf(
                            "lat" to lastKnown.latitude,
                            "lng" to lastKnown.longitude,
                            "accuracy" to lastKnown.accuracy.toDouble()
                        )
                    )
                } else {
                    result.error(
                        "TIMEOUT",
                        "GPS signal timed out. Try again outdoors or pick your point on the map.",
                        null
                    )
                }
            }, 10_000L)
        } catch (ex: Exception) {
            if (!completed) {
                completed = true
                result.error("GPS_ERROR", ex.message ?: "Unable to read GPS location.", null)
            }
        }
    }
}
