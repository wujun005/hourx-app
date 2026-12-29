package com.hourxportal.home

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterFragmentActivity() {
    private val bookingChannelId = "hourx_order_updates"
    private var mapsChannel: MethodChannel? = null
    private var notificationsChannel: MethodChannel? = null
    private var referralChannel: MethodChannel? = null
    private var pendingReferral: String? = null
    private var referralReady = false

    override fun onCreate(savedInstanceState: Bundle?) {
        // A restored activity may still carry the referral from its original launch.
        if (savedInstanceState == null) receiveReferral(intent)
        super.onCreate(savedInstanceState)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        receiveReferral(intent)
    }

    private fun receiveReferral(intent: Intent) {
        if (intent.action != Intent.ACTION_VIEW ||
            intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0
        ) return
        val url = intent.data ?: return
        if (!url.scheme.equals("hourxhome", ignoreCase = true) ||
            !url.encodedAuthority.equals("referral", ignoreCase = true) ||
            !(url.encodedPath.isNullOrEmpty() || url.encodedPath == "/") ||
            url.fragment != null || url.toString().length > 4096 ||
            url.getQueryParameters("ref").singleOrNull().isNullOrBlank()
        ) return
        if (referralReady) {
            referralChannel?.invokeMethod("onLink", url.toString())
        } else {
            pendingReferral = url.toString()
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        referralReady = false
        referralChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger, "hourx/referral"
        ).also { channel ->
            channel.setMethodCallHandler { call, result ->
                if (call.method == "takeInitialLink") {
                    referralReady = true
                    val link = pendingReferral
                    pendingReferral = null
                    result.success(link)
                } else {
                    result.notImplemented()
                }
            }
        }
        configurePushNotifications(flutterEngine)
        val mapsKey = readMapsKey()
        val places = AddressPlaces(applicationContext, mapsKey)
        mapsChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "hourx/maps_configuration"
        ).also { channel ->
            channel.setMethodCallHandler { call, result ->
                if (call.method == "isConfigured") {
                    result.success(!mapsKey.isNullOrBlank())
                } else {
                    places.handle(call, result)
                }
            }
        }
    }

    private fun configurePushNotifications(engine: FlutterEngine) {
        val manager = getSystemService(NotificationManager::class.java)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            manager.createNotificationChannel(
                NotificationChannel(
                    bookingChannelId,
                    getString(R.string.order_notifications_channel),
                    NotificationManager.IMPORTANCE_DEFAULT
                ).apply { lockscreenVisibility = Notification.VISIBILITY_PRIVATE }
            )
        }
        notificationsChannel = MethodChannel(
            engine.dartExecutor.binaryMessenger,
            "hourx/push_notifications"
        ).also { channel ->
            channel.setMethodCallHandler { call, result ->
                when (call.method) {
                    "channelEnabled" -> {
                        val enabled = Build.VERSION.SDK_INT < Build.VERSION_CODES.O ||
                            manager.getNotificationChannel(bookingChannelId)?.importance != NotificationManager.IMPORTANCE_NONE
                        result.success(enabled)
                    }
                    "openSettings" -> {
                        val intent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                                .putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                        } else {
                            Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName"))
                        }
                        startActivity(intent)
                        result.success(null)
                    }
                    "clearDelivered" -> {
                        manager.cancelAll()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        }
    }

    @Suppress("DEPRECATION")
    private fun readMapsKey(): String? = packageManager
        .getApplicationInfo(packageName, PackageManager.GET_META_DATA)
        .metaData?.getString("com.google.android.geo.API_KEY")

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        referralReady = false
        referralChannel?.setMethodCallHandler(null)
        referralChannel = null
        mapsChannel?.setMethodCallHandler(null)
        mapsChannel = null
        notificationsChannel?.setMethodCallHandler(null)
        notificationsChannel = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
