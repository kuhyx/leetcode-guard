package com.kuhy.leetcode_guard

import android.app.ActivityManager
import android.app.admin.DevicePolicyManager
import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.util.Log
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // A new engine shows no problem page, so nothing may be held: this ends
        // a hold whose page died with the old one.
        endHold()
        // screen_hold.dart
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.kuhy.leetcode_guard/hold")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "hold" -> result.success(startHold())
                    "release" -> result.success(endHold())
                    else -> result.notImplemented()
                }
            }
        // external_launch.dart: a kuhytutor:// link goes to com.kuhy.tutor
        // only; a phone slot's test build of the tutor claims the same scheme.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.kuhy.leetcode_guard/open")
            .setMethodCallHandler { call, result ->
                if (call.method != "view") return@setMethodCallHandler result.notImplemented()
                val url = call.argument<String>("url")
                val pkg = call.argument<String>("package")
                if (url == null || pkg == null) return@setMethodCallHandler result.success(false)
                val view = Intent(Intent.ACTION_VIEW, Uri.parse(url)).setPackage(pkg)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                try {
                    startActivity(view)
                    result.success(true)
                } catch (_: ActivityNotFoundException) {
                    result.success(false)
                }
            }
    }

    /**
     * True only when the phone is really held. An app that focus-owner does not
     * list would merely be "pinned", which two buttons undo: that is not a hold,
     * so it is not even tried.
     */
    private fun startHold(): Boolean {
        if (isHeld()) return true
        if (!getSystemService(DevicePolicyManager::class.java).isLockTaskPermitted(packageName)) return false
        try {
            startLockTask()
        } catch (e: RuntimeException) {
            // Not in front right now; the next check asks again.
            Log.w("LeetGuard", "startLockTask refused", e)
        }
        return isHeld()
    }

    private fun endHold(): Boolean {
        if (!isHeld()) return true
        try {
            stopLockTask()
        } catch (e: RuntimeException) {
            // Another app started this hold, so only that app may end it.
            Log.w("LeetGuard", "stopLockTask refused", e)
        }
        return !isHeld()
    }

    private fun isHeld(): Boolean =
        getSystemService(ActivityManager::class.java).lockTaskModeState ==
            ActivityManager.LOCK_TASK_MODE_LOCKED
}
