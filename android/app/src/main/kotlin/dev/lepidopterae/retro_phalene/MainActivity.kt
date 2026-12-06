// Phalène Music, a music player.
// Copyright (C) 2026 Lepidopterae1201
// SPDX-License-Identifier: GPL-3.0-only
//
// This program is free software: you can redistribute it and/or modify it
// under the terms of the GNU General Public License version 3 as published by
// the Free Software Foundation. It is distributed WITHOUT ANY WARRANTY; see
// the file LICENSE for the details.

package dev.lepidopterae.retro_phalene

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.MediaStore
import android.view.WindowManager
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

private const val ALLOW_WRITE = 4207

class MainActivity : AudioServiceActivity() {
    private var waiting: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val casting = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "retro_phalene/cast")
        val cast = CastBridge(applicationContext, casting)
        casting.setMethodCallHandler(cast::handle)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "retro_phalene/jam")
            .setMethodCallHandler { call, result ->
                val service = Intent(applicationContext, JamService::class.java)
                    .putExtra("title", call.arguments as? String)
                when (call.method) {
                    "start" -> if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        applicationContext.startForegroundService(service)
                    } else {
                        applicationContext.startService(service)
                    }
                    "stop" -> applicationContext.stopService(service)
                    "background" -> moveTaskToBack(true)
                    "screen" -> if (call.arguments == true) {
                        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                    } else {
                        window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                    }
                    else -> return@setMethodCallHandler result.notImplemented()
                }
                result.success(null)
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "retro_phalene/widget")
            .setMethodCallHandler { call, result ->
                if (call.method != "update") return@setMethodCallHandler result.notImplemented()
                PlayerWidget.remember(
                    applicationContext,
                    call.argument<String>("title"),
                    call.argument<String>("artist"),
                    call.argument<Boolean>("playing") ?: false,
                    call.argument<String>("cover"),
                )
                result.success(null)
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "retro_phalene/files")
            .setMethodCallHandler { call, result ->
                if (call.method != "allowWrite") return@setMethodCallHandler result.notImplemented()
                try {
                    allowWrite(call.arguments<List<String>>()!!, result)
                } catch (e: Exception) {
                    waiting = null
                    result.error("write", e.message, null)
                }
            }
    }

    /** Asks the system for the right to change these files of the shared folders. */
    private fun allowWrite(paths: List<String>, result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) {
            return result.error("write", "Android 11 ou plus récent est nécessaire", null)
        }
        if (waiting != null) return result.success(false)
        val uris = paths.map { uriOf(it) ?: return result.error("write", "Fichier inconnu d'Android : $it", null) }
        waiting = result
        val request = MediaStore.createWriteRequest(contentResolver, uris)
        startIntentSenderForResult(request.intentSender, ALLOW_WRITE, null, 0, 0, 0)
    }

    private fun uriOf(path: String): Uri? {
        val audio = MediaStore.Audio.Media.getContentUri(MediaStore.VOLUME_EXTERNAL)
        return contentResolver.query(
            audio,
            arrayOf(MediaStore.Audio.Media._ID),
            MediaStore.Audio.Media.DATA + "=?",
            arrayOf(path),
            null,
        )?.use { if (it.moveToFirst()) Uri.withAppendedPath(audio, it.getLong(0).toString()) else null }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode == ALLOW_WRITE) {
            waiting?.success(resultCode == Activity.RESULT_OK)
            waiting = null
            return
        }
        super.onActivityResult(requestCode, resultCode, data)
    }
}
