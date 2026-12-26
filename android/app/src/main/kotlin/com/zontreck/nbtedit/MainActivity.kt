package com.zontreck.nbtedit

import android.content.pm.PackageManager
import android.os.Build
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/** Answers lib/astara/device.dart. */
class MainActivity : FlutterActivity() {
    private var asking: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "nbtedit/device")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "name" -> result.success(deviceName())
                    // Differs for each app that isn't ours, and stays when the app
                    // is installed again.
                    "id" ->
                        result.success(
                            Settings.Secure.getString(contentResolver, Settings.Secure.ANDROID_ID),
                        )
                    "localNetwork" -> askForLocalNetwork(result)
                    else -> result.notImplemented()
                }
            }
    }

    private fun deviceName(): String {
        val name =
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N_MR1) {
                Settings.Global.getString(contentResolver, Settings.Global.DEVICE_NAME)
            } else {
                null
            }
        return name?.takeIf { it.isNotBlank() } ?: Build.MODEL
    }

    /** Older versions than Android 17 don't know this permission. */
    private fun askForLocalNetwork(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < 37 ||
            checkSelfPermission(LOCAL_NETWORK) == PackageManager.PERMISSION_GRANTED
        ) {
            result.success(true)
            return
        }
        asking?.success(false)
        asking = result
        requestPermissions(arrayOf(LOCAL_NETWORK), REQUEST)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != REQUEST) return
        asking?.success(grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED)
        asking = null
    }

    private companion object {
        const val LOCAL_NETWORK = "android.permission.ACCESS_LOCAL_NETWORK"
        const val REQUEST = 4711
    }
}
