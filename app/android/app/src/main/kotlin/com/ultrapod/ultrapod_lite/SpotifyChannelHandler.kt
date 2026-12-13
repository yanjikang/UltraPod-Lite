package com.ultrapod.ultrapod_lite

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.lang.reflect.Proxy

/**
 * Android 端 Spotify OAuth 2.0 (PKCE) 深链回调与 SpotifyAppRemote Platform Channel 处理器
 *
 * - OAuth 授权通过系统浏览器拉起，并在 MainActivity.onNewIntent 拦截 ultrapod://spotify-callback 返回给 Flutter；
 * - App Remote 通过安全反射桥接官方 spotify-app-remote AAR（放入 app/android/app/libs/ 即可生效），
 *   未放置 AAR 或未安装 Spotify 官方客户端时零错构建并返回清晰的引导状态。
 */
class SpotifyChannelHandler(
    private val activity: Activity,
    messenger: BinaryMessenger,
) : MethodChannel.MethodCallHandler, EventChannel.StreamHandler {

    companion object {
        const val METHOD_CHANNEL = "com.ultrapod.ultrapod_lite/spotify"
        const val EVENT_CHANNEL = "com.ultrapod.ultrapod_lite/spotify/events"
        private const val SPOTIFY_PACKAGE = "com.spotify.music"
        private const val APP_REMOTE_CLASS = "com.spotify.android.appremote.api.SpotifyAppRemote"
        private const val CONNECTION_PARAMS_CLASS =
            "com.spotify.android.appremote.api.ConnectionParams"
        private const val CONNECTION_PARAMS_BUILDER_CLASS =
            "com.spotify.android.appremote.api.ConnectionParams\$Builder"
        private const val CONNECTION_LISTENER_CLASS =
            "com.spotify.android.appremote.api.Connector\$ConnectionListener"
        private const val EVENT_CALLBACK_CLASS =
            "com.spotify.protocol.client.Subscription\$EventCallback"
    }

    private val methodChannel = MethodChannel(messenger, METHOD_CHANNEL)
    private val eventChannel = EventChannel(messenger, EVENT_CHANNEL)
    private val mainHandler = Handler(Looper.getMainLooper())

    private var eventSink: EventChannel.EventSink? = null
    private var pendingOAuthResult: MethodChannel.Result? = null
    private var pendingCallbackScheme: String = "ultrapod"
    private var appRemoteInstance: Any? = null

    init {
        methodChannel.setMethodCallHandler(this)
        eventChannel.setStreamHandler(this)
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        eventSink = events
    }

    override fun onCancel(arguments: Any?) {
        eventSink = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "getStatus" -> result.success(buildStatusMap())
            "launchOAuthSession" -> {
                val url = (call.argument<String>("authorizeUrl") ?: "").trim()
                val scheme = (call.argument<String>("callbackScheme") ?: "ultrapod").trim()
                handleLaunchOAuth(url, scheme, result)
            }
            "connectAppRemote" -> {
                val clientId = (call.argument<String>("clientId") ?: "").trim()
                val redirectUri =
                    (call.argument<String>("redirectUri") ?: "ultrapod://spotify-callback").trim()
                handleConnectAppRemote(clientId, redirectUri, result)
            }
            "disconnectAppRemote" -> {
                disconnectRemote()
                result.success(null)
            }
            "playUri" -> {
                val uri = (call.argument<String>("uri") ?: "").trim()
                result.success(invokePlayerUriCommand("play", uri))
            }
            "queueUri" -> {
                val uri = (call.argument<String>("uri") ?: "").trim()
                result.success(invokePlayerUriCommand("queue", uri))
            }
            "play" -> {
                invokeSimplePlayerCommand("resume")
                result.success(null)
            }
            "pause", "stop" -> {
                invokeSimplePlayerCommand("pause")
                result.success(null)
            }
            "seek" -> {
                val posMs = (call.argument<Number>("positionMs")?.toLong() ?: 0L).coerceAtLeast(0L)
                invokeSeek(posMs)
                result.success(null)
            }
            "skipToNext" -> {
                invokeSimplePlayerCommand("skipNext")
                result.success(null)
            }
            "skipToPrevious" -> {
                invokeSimplePlayerCommand("skipPrevious")
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    /** 供 MainActivity.onNewIntent 调用，拦截 OAuth 深链回调 */
    fun handleNewIntent(intent: Intent?): Boolean {
        val data: Uri = intent?.data ?: return false
        if (!data.scheme.equals(pendingCallbackScheme, ignoreCase = true)) {
            return false
        }
        val pending = pendingOAuthResult ?: return false
        pendingOAuthResult = null
        mainHandler.post {
            pending.success(data.toString())
        }
        return true
    }

    private fun handleLaunchOAuth(
        authorizeUrl: String,
        callbackScheme: String,
        result: MethodChannel.Result,
    ) {
        if (authorizeUrl.isEmpty()) {
            result.success(null)
            return
        }
        try {
            pendingOAuthResult?.success(null)
            pendingOAuthResult = result
            pendingCallbackScheme = callbackScheme.ifEmpty { "ultrapod" }
            val intent = Intent(Intent.ACTION_VIEW, Uri.parse(authorizeUrl)).apply {
                addCategory(Intent.CATEGORY_BROWSABLE)
            }
            activity.startActivity(intent)
        } catch (_: Exception) {
            pendingOAuthResult = null
            result.success(null)
        }
    }

    private fun handleConnectAppRemote(
        clientId: String,
        redirectUri: String,
        result: MethodChannel.Result,
    ) {
        if (!isSpotifyAppInstalled()) {
            result.success(
                buildStatusMap(
                    overrideState = "appNotInstalled",
                    overrideMessage = "未检测到本机 Spotify 官方客户端，请先安装并登录 Spotify App"
                )
            )
            return
        }
        if (!isSpotifySdkBundled()) {
            result.success(
                buildStatusMap(
                    overrideState = "sdkNotBundled",
                    overrideMessage = "未检测到 spotify-app-remote AAR（放入 app/android/app/libs/ 即可启用，Web API 浏览仍正常可用）"
                )
            )
            return
        }
        if (clientId.isEmpty()) {
            result.success(
                buildStatusMap(
                    overrideState = "authFailed",
                    overrideMessage = "请先配置 Spotify Developer Client ID"
                )
            )
            return
        }

        try {
            disconnectRemote()
            val builderClass = Class.forName(CONNECTION_PARAMS_BUILDER_CLASS)
            val builder = builderClass.getConstructor(String::class.java).newInstance(clientId)
            builderClass.getMethod("setRedirectUri", String::class.java).invoke(builder, redirectUri)
            builderClass.getMethod("showAuthView", Boolean::class.javaPrimitiveType)
                .invoke(builder, true)
            val connectionParams = builderClass.getMethod("build").invoke(builder)

            val listenerClass = Class.forName(CONNECTION_LISTENER_CLASS)
            var replied = false
            val listener = Proxy.newProxyInstance(
                listenerClass.classLoader,
                arrayOf(listenerClass)
            ) { _, method, args ->
                when (method.name) {
                    "onConnected" -> {
                        appRemoteInstance = args?.firstOrNull()
                        subscribePlayerState()
                        if (!replied) {
                            replied = true
                            mainHandler.post {
                                result.success(
                                    buildStatusMap(
                                        overrideState = "connected",
                                        overrideMessage = "Android SpotifyAppRemote 已连接"
                                    )
                                )
                            }
                        }
                    }
                    "onFailure" -> {
                        val err = args?.firstOrNull() as? Throwable
                        val rawMsg = err?.message ?: "连接 SpotifyAppRemote 失败"
                        val lower = rawMsg.lowercase()
                        val code = when {
                            lower.contains("not installed") || lower.contains("couldnotfindspotifyapp") ->
                                "appNotInstalled"
                            lower.contains("premium") || lower.contains("subscription") ->
                                "notPremium"
                            else -> "authFailed"
                        }
                        if (!replied) {
                            replied = true
                            mainHandler.post {
                                result.success(
                                    buildStatusMap(
                                        overrideState = code,
                                        overrideMessage = rawMsg
                                    )
                                )
                            }
                        }
                    }
                }
                null
            }

            val remoteClass = Class.forName(APP_REMOTE_CLASS)
            val paramsClass = Class.forName(CONNECTION_PARAMS_CLASS)
            remoteClass.getMethod(
                "connect",
                Context::class.java,
                paramsClass,
                listenerClass
            ).invoke(null, activity.applicationContext, connectionParams, listener)
        } catch (e: Exception) {
            result.success(
                buildStatusMap(
                    overrideState = "authFailed",
                    overrideMessage = "初始化 SpotifyAppRemote 失败: ${e.message}"
                )
            )
        }
    }

    private fun subscribePlayerState() {
        val remote = appRemoteInstance ?: return
        runCatching {
            val playerApi = remote.javaClass.getMethod("getPlayerApi").invoke(remote) ?: return
            val subscription =
                playerApi.javaClass.getMethod("subscribeToPlayerState").invoke(playerApi) ?: return
            val callbackClass = Class.forName(EVENT_CALLBACK_CLASS)
            val callback = Proxy.newProxyInstance(
                callbackClass.classLoader,
                arrayOf(callbackClass)
            ) { _, method, args ->
                if (method.name == "onEvent") {
                    val stateObj = args?.firstOrNull()
                    pushPlayerState(stateObj)
                }
                null
            }
            subscription.javaClass.getMethod("setEventCallback", callbackClass)
                .invoke(subscription, callback)
        }
    }

    private fun pushPlayerState(stateObj: Any?) {
        val sink = eventSink ?: return
        if (stateObj == null) return
        runCatching {
            val isPaused = runCatching {
                stateObj.javaClass.getField("isPaused").getBoolean(stateObj)
            }.getOrDefault(true)
            val posMs = runCatching {
                stateObj.javaClass.getField("playbackPosition").getLong(stateObj)
            }.getOrDefault(0L)
            val trackObj = runCatching {
                stateObj.javaClass.getField("track").get(stateObj)
            }.getOrNull()
            val rawUri = runCatching {
                trackObj?.javaClass?.getField("uri")?.get(trackObj) as? String
            }.getOrNull()
            val durMs = runCatching {
                trackObj?.javaClass?.getField("duration")?.getLong(trackObj)
            }.getOrNull()
            val trackId = if (rawUri != null && rawUri.startsWith("spotify:track:")) {
                "sp:${rawUri.removePrefix("spotify:track:")}"
            } else {
                null
            }

            mainHandler.post {
                sink.success(
                    mapOf(
                        "isPlaying" to !isPaused,
                        "positionMs" to posMs.coerceAtLeast(0L),
                        "durationMs" to durMs,
                        "trackId" to trackId,
                    )
                )
            }
        }
    }

    private fun invokePlayerUriCommand(methodName: String, uri: String): Map<String, Any> {
        val remote = appRemoteInstance
            ?: return mapOf("ok" to false, "message" to "SpotifyAppRemote 未连接")
        if (uri.isEmpty()) {
            return mapOf("ok" to false, "message" to "Spotify URI 为空")
        }
        return try {
            val playerApi = remote.javaClass.getMethod("getPlayerApi").invoke(remote)
            playerApi?.javaClass?.getMethod(methodName, String::class.java)?.invoke(playerApi, uri)
            mapOf("ok" to true)
        } catch (e: Exception) {
            mapOf("ok" to false, "message" to "SpotifyAppRemote 指令失败: ${e.message}")
        }
    }

    private fun invokeSimplePlayerCommand(methodName: String) {
        val remote = appRemoteInstance ?: return
        runCatching {
            val playerApi = remote.javaClass.getMethod("getPlayerApi").invoke(remote)
            playerApi?.javaClass?.getMethod(methodName)?.invoke(playerApi)
        }
    }

    private fun invokeSeek(posMs: Long) {
        val remote = appRemoteInstance ?: return
        runCatching {
            val playerApi = remote.javaClass.getMethod("getPlayerApi").invoke(remote)
            playerApi?.javaClass?.getMethod("seekTo", Long::class.javaPrimitiveType)
                ?.invoke(playerApi, posMs)
        }
    }

    private fun disconnectRemote() {
        val remote = appRemoteInstance ?: return
        appRemoteInstance = null
        runCatching {
            val remoteClass = Class.forName(APP_REMOTE_CLASS)
            remoteClass.getMethod("disconnect", remoteClass).invoke(null, remote)
        }
    }

    private fun isSpotifyAppInstalled(): Boolean {
        return try {
            val pm = activity.packageManager
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                pm.getPackageInfo(SPOTIFY_PACKAGE, PackageManager.PackageInfoFlags.of(0))
            } else {
                @Suppress("DEPRECATION")
                pm.getPackageInfo(SPOTIFY_PACKAGE, 0)
            }
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun isSpotifySdkBundled(): Boolean {
        return try {
            Class.forName(APP_REMOTE_CLASS)
            true
        } catch (_: ClassNotFoundException) {
            false
        }
    }

    private fun isRemoteConnected(): Boolean {
        val remote = appRemoteInstance ?: return false
        return runCatching {
            remote.javaClass.getMethod("isConnected").invoke(remote) as? Boolean ?: false
        }.getOrDefault(false)
    }

    private fun buildStatusMap(
        overrideState: String? = null,
        overrideMessage: String? = null,
    ): Map<String, Any?> {
        val installed = isSpotifyAppInstalled()
        val sdkBundled = isSpotifySdkBundled()
        val connected = isRemoteConnected()
        val state = overrideState ?: when {
            !installed -> "appNotInstalled"
            !sdkBundled -> "sdkNotBundled"
            connected -> "connected"
            else -> "disconnected"
        }
        val message = overrideMessage ?: when (state) {
            "connected" -> "Android SpotifyAppRemote 已连接"
            "appNotInstalled" -> "未检测到本机 Spotify 官方客户端，请先安装"
            "sdkNotBundled" -> "未放入 spotify-app-remote AAR（Web API 浏览可用）"
            else -> "点击连接本机 Spotify 客户端"
        }
        return mapOf(
            "platform" to "android",
            "connectionState" to state,
            "isSpotifyAppInstalled" to installed,
            "isSdkBundled" to sdkBundled,
            "isConnected" to connected,
            "message" to message
        )
    }

    fun dispose() {
        pendingOAuthResult = null
        disconnectRemote()
        methodChannel.setMethodCallHandler(null)
        eventChannel.setStreamHandler(null)
    }
}
