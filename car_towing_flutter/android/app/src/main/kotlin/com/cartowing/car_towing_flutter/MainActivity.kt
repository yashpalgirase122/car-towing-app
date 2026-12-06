package com.cartowing.car_towing_flutter

import android.Manifest
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    companion object {
        private const val STORAGE_CHANNEL = "com.cartowing.app/storage"
        private const val LOCATION_CHANNEL = "com.cartowing.app/location"
        private const val UPDATER_CHANNEL = "com.cartowing.app/updater"
        private const val PREFS_NAME = "car_towing_session_prefs"
        private const val REQ_LOCATION_CODE = 4401
    }

    private var pendingLocationResult: MethodChannel.Result? = null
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
                        verifyAndInstallApk(filePath, result)
                    }
                    else -> result.notImplemented()
                }
            }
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

    private fun verifyAndInstallApk(filePath: String?, result: MethodChannel.Result) {
        if (filePath.isNullOrBlank()) {
            result.error("INVALID_APK", "APK file path is missing.", null)
            return
        }
        val apkFile = File(filePath)
        if (!apkFile.exists() || !apkFile.isFile || apkFile.length() <= 0L) {
            result.error("INVALID_APK", "Downloaded APK file is missing or empty.", null)
            return
        }

        // Parse archive with Android's PackageManager before handing to system installer
        val archiveInfo = try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                packageManager.getPackageArchiveInfo(
                    apkFile.absolutePath,
                    PackageManager.PackageInfoFlags.of(0)
                )
            } else {
                @Suppress("DEPRECATION")
                packageManager.getPackageArchiveInfo(apkFile.absolutePath, 0)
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
