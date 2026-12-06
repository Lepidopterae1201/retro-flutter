// Phalène Music, a music player.
// Copyright (C) 2026 Lepidopterae1201
// SPDX-License-Identifier: GPL-3.0-only
//
// This program is free software: you can redistribute it and/or modify it
// under the terms of the GNU General Public License version 3 as published by
// the Free Software Foundation. It is distributed WITHOUT ANY WARRANTY; see
// the file LICENSE for the details.

package dev.lepidopterae.retro_phalene

import android.content.Context
import android.net.Uri
import android.os.Handler
import android.os.Looper
import androidx.mediarouter.media.MediaRouteSelector
import androidx.mediarouter.media.MediaRouter
import com.google.android.gms.cast.CastMediaControlIntent
import com.google.android.gms.cast.MediaInfo
import com.google.android.gms.cast.MediaLoadRequestData
import com.google.android.gms.cast.MediaMetadata
import com.google.android.gms.cast.MediaSeekOptions
import com.google.android.gms.cast.MediaStatus
import com.google.android.gms.cast.framework.CastContext
import com.google.android.gms.cast.framework.CastOptions
import com.google.android.gms.cast.framework.CastSession
import com.google.android.gms.cast.framework.OptionsProvider
import com.google.android.gms.cast.framework.SessionManagerListener
import com.google.android.gms.cast.framework.SessionProvider
import com.google.android.gms.cast.framework.media.CastMediaOptions
import com.google.android.gms.common.images.WebImage
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

private const val RECEIVER = CastMediaControlIntent.DEFAULT_MEDIA_RECEIVER_APPLICATION_ID

class CastSetup : OptionsProvider {
    override fun getCastOptions(context: Context): CastOptions = CastOptions.Builder()
        .setReceiverApplicationId(RECEIVER)
        // The application already has its notification.
        .setCastMediaOptions(CastMediaOptions.Builder().setNotificationOptions(null).build())
        .build()

    override fun getAdditionalSessionProviders(context: Context): List<SessionProvider>? = null
}

/** Finds the devices, connects, and passes on what Dart asks. */
class CastBridge(private val context: Context, private val channel: MethodChannel) {
    private val main = Handler(Looper.getMainLooper())
    private var listening = false
    private val selector = MediaRouteSelector.Builder()
        .addControlCategory(CastMediaControlIntent.categoryForCast(RECEIVER))
        .build()

    private val routes = object : MediaRouter.Callback() {
        override fun onRouteAdded(router: MediaRouter, route: MediaRouter.RouteInfo) = send(router)
        override fun onRouteRemoved(router: MediaRouter, route: MediaRouter.RouteInfo) = send(router)
        override fun onRouteChanged(router: MediaRouter, route: MediaRouter.RouteInfo) = send(router)
    }

    private fun send(router: MediaRouter) {
        channel.invokeMethod(
            "devices",
            router.routes.filter { !it.isDefault && it.matchesSelector(selector) }
                .associate { it.id to it.name }
        )
    }

    private val session: CastSession?
        get() = CastContext.getSharedInstance(context).sessionManager.currentCastSession

    private val status = object : Runnable {
        override fun run() {
            val current = session?.takeIf { it.isConnected } ?: return
            current.remoteMediaClient?.let {
                val state = when (it.playerState) {
                    MediaStatus.PLAYER_STATE_PLAYING -> "playing"
                    MediaStatus.PLAYER_STATE_PAUSED -> "paused"
                    else -> "other"
                }
                channel.invokeMethod(
                    "status",
                    mapOf(
                        "state" to state,
                        "position" to it.approximateStreamPosition.toInt(),
                        "volume" to current.volume,
                    )
                )
            }
            main.postDelayed(this, 1000)
        }
    }

    private val sessions = object : SessionManagerListener<CastSession> {
        private fun on(session: CastSession) {
            channel.invokeMethod("session", session.castDevice?.friendlyName ?: "Appareil")
            main.removeCallbacks(status)
            main.post(status)
        }

        private fun off() {
            main.removeCallbacks(status)
            channel.invokeMethod("session", null)
        }

        override fun onSessionStarted(session: CastSession, sessionId: String) = on(session)
        override fun onSessionResumed(session: CastSession, wasSuspended: Boolean) = on(session)
        override fun onSessionEnded(session: CastSession, error: Int) = off()
        override fun onSessionStartFailed(session: CastSession, error: Int) {
            channel.invokeMethod("failed", null)
        }

        override fun onSessionResumeFailed(session: CastSession, error: Int) = off()
        override fun onSessionStarting(session: CastSession) {}
        override fun onSessionEnding(session: CastSession) {}
        override fun onSessionResuming(session: CastSession, sessionId: String) {}
        override fun onSessionSuspended(session: CastSession, reason: Int) {}
    }

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        try {
            val manager = CastContext.getSharedInstance(context).sessionManager
            if (!listening) {
                manager.addSessionManagerListener(sessions, CastSession::class.java)
                listening = true
            }
            val router = MediaRouter.getInstance(context)
            val media = session?.remoteMediaClient
            when (call.method) {
                "scan" -> {
                    router.addCallback(selector, routes, MediaRouter.CALLBACK_FLAG_REQUEST_DISCOVERY)
                    send(router)
                    session?.takeIf { it.isConnected }?.let {
                        channel.invokeMethod("session", it.castDevice?.friendlyName ?: "Appareil")
                    }
                }

                "stopScan" -> router.removeCallback(routes)
                "connect" -> router.routes.firstOrNull { it.id == call.arguments }?.let(router::selectRoute)
                "disconnect" -> manager.endCurrentSession(true)
                "play" -> media?.play()
                "pause" -> media?.pause()
                "seek" -> media?.seek(
                    MediaSeekOptions.Builder().setPosition((call.arguments as Number).toLong()).build()
                )

                "speed" -> media?.setPlaybackRate((call.arguments as Double).coerceIn(0.5, 2.0))
                "volume" -> session?.volume = call.arguments as Double
                "load" -> media?.load(request(call))
                else -> return result.notImplemented()
            }
            result.success(null)
        } catch (e: Exception) {
            result.error("cast", e.message, null)
        }
    }

    private fun request(call: MethodCall): MediaLoadRequestData {
        val metadata = MediaMetadata(MediaMetadata.MEDIA_TYPE_MUSIC_TRACK).apply {
            putString(MediaMetadata.KEY_TITLE, call.argument<String>("title")!!)
            putString(MediaMetadata.KEY_ARTIST, call.argument<String>("artist")!!)
            call.argument<String>("image")?.let { addImage(WebImage(Uri.parse(it))) }
        }
        val url = call.argument<String>("url")!!
        val info = MediaInfo.Builder(url)
            .setContentUrl(url)
            .setContentType(call.argument<String>("type")!!)
            .setStreamType(
                if (call.argument<Boolean>("live") == true) MediaInfo.STREAM_TYPE_LIVE
                else MediaInfo.STREAM_TYPE_BUFFERED
            )
            .setMetadata(metadata)
            .build()
        return MediaLoadRequestData.Builder()
            .setMediaInfo(info)
            .setAutoplay(call.argument<Boolean>("playing")!!)
            .setCurrentTime(call.argument<Number>("position")!!.toLong())
            .setPlaybackRate(call.argument<Double>("speed")!!.coerceIn(0.5, 2.0))
            .build()
    }
}
