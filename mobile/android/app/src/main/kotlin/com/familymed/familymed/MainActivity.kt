package com.familymed.familymed

import android.Manifest
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var phoneActions: PhoneActions? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "familymed/notifications")
            .setMethodCallHandler { call, result ->
                if (call.method == "openSettingsIfRefused") {
                    if (!canAskAgain()) startActivity(notificationSettings())
                    result.success(null)
                } else {
                    result.notImplemented()
                }
            }
        phoneActions = PhoneActions(this).also {
            MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "familymed/phone")
                .setMethodCallHandler(it)
        }
    }

    override fun onDestroy() {
        phoneActions?.close()
        super.onDestroy()
    }

    /** False once Android no longer shows its own question. */
    private fun canAskAgain() =
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            shouldShowRequestPermissionRationale(Manifest.permission.POST_NOTIFICATIONS)

    private fun notificationSettings() =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                .putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
        } else {
            Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName"))
        }
}
