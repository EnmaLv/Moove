package com.uptp.moove

import android.content.Context
import android.hardware.camera2.CameraManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.uptp.moove/app_lifecycle"
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "moveToBackground" -> {
                    moveTaskToBack(true)
                    result.success(null)
                }
                "hasCamera" -> {
                    val hasCam = try {
                        val manager = getSystemService(Context.CAMERA_SERVICE) as? CameraManager
                        manager?.cameraIdList?.isNotEmpty() == true
                    } catch (_: Exception) {
                        false
                    }
                    result.success(hasCam)
                }
                else -> result.notImplemented()
            }
        }
    }
}
