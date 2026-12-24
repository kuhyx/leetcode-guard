package com.kuhy.leetcode_guard

import android.app.ActivityManager
import android.app.admin.DevicePolicyManager
import android.content.ActivityNotFoundException
import android.content.Intent
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.AudioPlaybackConfiguration
import android.net.Uri
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.provider.AlarmClock
import android.util.Log
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val main = Handler(Looper.getMainLooper())

    /**
     * A held screen shows no notifications, and an alarm shows itself as one
     * while the phone is in use: it would ring with no way to stop it. So when
     * an alarm sounds, the clock comes up. By name, because it is the one clock
     * focus-owner lists: with a second one, Android would ask which to open.
     */
    private val alarms = object : AudioManager.AudioPlaybackCallback() {
        private var sounding = false

        override fun onPlaybackConfigChanged(configs: List<AudioPlaybackConfiguration>) {
            val before = sounding
            sounding = hasAlarm(configs)
            if (!before && sounding && isHeld()) showClock()
        }
    }

    private fun hasAlarm(configs: List<AudioPlaybackConfiguration>): Boolean =
        configs.any { it.audioAttributes.usage == AudioAttributes.USAGE_ALARM }

    private fun showClock() {
        try {
            startActivity(
                Intent(AlarmClock.ACTION_SHOW_ALARMS)
                    .setPackage("com.kuhy.clock")
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            )
        } catch (e: RuntimeException) {
            // Not installed, or not listed.
            Log.w("LeetGuard", "the clock did not open", e)
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        getSystemService(AudioManager::class.java).registerAudioPlaybackCallback(alarms, main)
    }

    override fun onDestroy() {
        getSystemService(AudioManager::class.java).unregisterAudioPlaybackCallback(alarms)
        super.onDestroy()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // A new engine shows no problem page, so nothing may be held: this ends
        // a hold whose page died with the old one.
        endHold {}
        // screen_hold.dart
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.kuhy.leetcode_guard/hold")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "hold" -> startHold(result::success)
                    "release" -> endHold(result::success)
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
     * Tells [done] whether the phone is really held. An app that focus-owner
     * does not list would merely be "pinned", which two buttons undo: that is
     * not a hold, so it is not even tried.
     */
    private fun startHold(done: (Boolean) -> Unit) {
        if (isHeld()) return done(true)
        if (!getSystemService(DevicePolicyManager::class.java).isLockTaskPermitted(packageName)) return done(false)
        try {
            startLockTask()
        } catch (e: RuntimeException) {
            // Not in front right now; the next check asks again.
            Log.w("LeetGuard", "startLockTask refused", e)
            return done(false)
        }
        settle(true, SETTLE_TRIES) { held ->
            // One that rang before the hold is hidden by it just the same.
            val audio = getSystemService(AudioManager::class.java)
            if (held && hasAlarm(audio.activePlaybackConfigurations)) showClock()
            done(held)
        }
    }

    private fun endHold(done: (Boolean) -> Unit) {
        if (!isHeld()) return done(true)
        try {
            stopLockTask()
        } catch (e: RuntimeException) {
            // Another app started this hold, so only that app may end it.
            Log.w("LeetGuard", "stopLockTask refused", e)
            return done(false)
        }
        settle(false, SETTLE_TRIES, done)
    }

    /**
     * Android starts and ends a hold a moment after the call returns. Asked
     * right away it says "not held", and Back then left a page that was about
     * to be held.
     */
    private fun settle(held: Boolean, tries: Int, done: (Boolean) -> Unit) {
        if (isHeld() == held || tries == 0) return done(isHeld() == held)
        main.postDelayed({ settle(held, tries - 1, done) }, SETTLE_MS)
    }

    private fun isHeld(): Boolean =
        getSystemService(ActivityManager::class.java).lockTaskModeState ==
            ActivityManager.LOCK_TASK_MODE_LOCKED

    private companion object {
        /** Two seconds for Android to start or end a hold. */
        const val SETTLE_TRIES = 40
        const val SETTLE_MS = 50L
    }
}
