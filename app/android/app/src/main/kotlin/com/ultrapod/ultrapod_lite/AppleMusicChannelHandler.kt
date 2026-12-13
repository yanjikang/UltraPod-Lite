package com.ultrapod.ultrapod_lite

import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.lang.reflect.Proxy

/**
 * Android 端 Apple Music (MusicKit for Android) Platform Channel 处理器
 *
 * 采用安全反射桥接官方 musickitauth / mediaplayback AAR：
 * - 当开发者将官方 MusicKit for Android AAR 放入 app/android/app/libs/ 时，自动启用原生授权与回放控制；
 * - 未放置 AAR 或未安装 Apple Music 官方客户端时，保持 Gradle 零错构建并返回清晰的中文引导状态。
 */
class AppleMusicChannelHandler(
    private val activity: Activity,
    messenger: BinaryMessenger,
) : MethodChannel.MethodCallHandler, EventChannel.StreamHandler {

    companion object {
        const val METHOD_CHANNEL = "com.ultrapod.ultrapod_lite/apple_music"
        const val EVENT_CHANNEL = "com.ultrapod.ultrapod_lite/apple_music/events"
        const val REQUEST_CODE_AUTH = 44201
        private const val APPLE_MUSIC_PACKAGE = "com.apple.android.music"
        private const val AUTH_FACTORY_CLASS =
            "com.apple.android.music.authentication.api.AuthenticationFactory"
        private const val PLAYER_FACTORY_CLASS =
            "com.apple.android.music.playback.controller.MediaPlayerControllerFactory"
        private const val TOKEN_PROVIDER_CLASS =
            "com.apple.android.music.authentication.api.TokenProvider"
        private const val CATALOG_QUEUE_BUILDER_CLASS =
            "com.apple.android.music.playback.queue.CatalogPlaybackQueueItemProvider\$Builder"
        private const val MEDIA_ITEM_TYPE_CLASS =
            "com.apple.android.music.playback.model.MediaItemType"
    }

    private val methodChannel = MethodChannel(messenger, METHOD_CHANNEL)
    private val eventChannel = EventChannel(messenger, EVENT_CHANNEL)
    private val mainHandler = Handler(Looper.getMainLooper())

    private var eventSink: EventChannel.EventSink? = null
    private var pendingAuthResult: MethodChannel.Result? = null
    private var authManagerInstance: Any? = null
    private var playerControllerInstance: Any? = null
    private var lastMusicUserToken: String? = null
    private var lastDeveloperToken: String? = null

    private val progressRunnable = object : Runnable {
        override fun run() {
            pushPlaybackSnapshot()
            mainHandler.postDelayed(this, 500L)
        }
    }

    init {
        methodChannel.setMethodCallHandler(this)
        eventChannel.setStreamHandler(this)
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        eventSink = events
        mainHandler.removeCallbacks(progressRunnable)
        mainHandler.post(progressRunnable)
    }

    override fun onCancel(arguments: Any?) {
        mainHandler.removeCallbacks(progressRunnable)
        eventSink = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "getStatus" -> result.success(buildStatusMap())
            "authorize" -> {
                val devToken = (call.argument<String>("developerToken") ?: "").trim()
                if (devToken.isNotEmpty()) {
                    lastDeveloperToken = devToken
                }
                handleAuthorize(devToken, result)
            }
            "fetchLibraryCatalog" -> {
                result.success(
                    mapOf(
                        "tracks" to emptyList<Map<String, Any>>(),
                        "playlists" to emptyList<Map<String, Any>>(),
                        "errorMessage" to if (lastMusicUserToken.isNullOrEmpty()) {
                            "Android 端请先完成 Apple Music 授权并配置 Developer Token"
                        } else {
                            "Android 端已持有 Music User Token，正在通过 Apple Music REST API 同步"
                        }
                    )
                )
            }
            "playTrackIds" -> {
                val ids = call.argument<List<String>>("trackIds") ?: emptyList()
                val startIndex = call.argument<Int>("startIndex") ?: 0
                val devToken = (call.argument<String>("developerToken") ?: lastDeveloperToken ?: "").trim()
                val userToken = (call.argument<String>("musicUserToken") ?: lastMusicUserToken ?: "").trim()
                if (devToken.isNotEmpty()) lastDeveloperToken = devToken
                if (userToken.isNotEmpty()) lastMusicUserToken = userToken
                result.success(handlePlayTrackIds(ids, startIndex, devToken, userToken))
            }
            "play" -> {
                invokePlayerMethod("play")
                pushPlaybackSnapshot()
                result.success(null)
            }
            "pause" -> {
                invokePlayerMethod("pause")
                pushPlaybackSnapshot()
                result.success(null)
            }
            "stop" -> {
                invokePlayerMethod("stop")
                pushPlaybackSnapshot()
                result.success(null)
            }
            "seek" -> {
                val posMs = (call.argument<Number>("positionMs")?.toLong() ?: 0L).coerceAtLeast(0L)
                invokeSeek(posMs)
                pushPlaybackSnapshot()
                result.success(null)
            }
            "skipToNext" -> {
                invokePlayerMethod("skipToNextItem")
                pushPlaybackSnapshot()
                result.success(null)
            }
            "skipToPrevious" -> {
                invokePlayerMethod("skipToPreviousItem")
                pushPlaybackSnapshot()
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    fun handleActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != REQUEST_CODE_AUTH) return false
        val pending = pendingAuthResult ?: return true
        pendingAuthResult = null

        val manager = authManagerInstance
        if (manager == null || data == null) {
            pending.success(
                buildStatusMap(
                    overrideStatus = "denied",
                    overrideMessage = "Apple Music 授权已取消"
                )
            )
            return true
        }

        try {
            val handleMethod = manager.javaClass.getMethod("handleTokenResult", Intent::class.java)
            val tokenResult = handleMethod.invoke(manager, data)
            val isError = tokenResult?.javaClass?.getMethod("isError")?.invoke(tokenResult) as? Boolean ?: true
            if (!isError) {
                val token = tokenResult?.javaClass?.getMethod("getMusicUserToken")
                    ?.invoke(tokenResult) as? String
                if (!token.isNullOrBlank()) {
                    lastMusicUserToken = token.trim()
                    pending.success(
                        buildStatusMap(
                            overrideStatus = "authorized",
                            overrideMessage = "Apple Music Android 授权成功"
                        )
                    )
                    return true
                }
            }
            val errObj = tokenResult?.javaClass?.getMethod("getError")?.invoke(tokenResult)
            pending.success(
                buildStatusMap(
                    overrideStatus = "denied",
                    overrideMessage = "Apple Music 授权失败: ${errObj ?: "用户拒绝或令牌无效"}"
                )
            )
        } catch (e: Exception) {
            pending.success(
                buildStatusMap(
                    overrideStatus = "denied",
                    overrideMessage = "解析 Apple Music 授权结果失败: ${e.message}"
                )
            )
        }
        return true
    }

    private fun handleAuthorize(devToken: String, result: MethodChannel.Result) {
        if (!isMusicKitSdkBundled()) {
            result.success(
                buildStatusMap(
                    overrideStatus = "sdkNotBundled",
                    overrideMessage = "请先将官方 musickitauth / mediaplayback AAR 放入 app/android/app/libs/"
                )
            )
            return
        }
        if (!isAppleMusicAppInstalled()) {
            result.success(
                buildStatusMap(
                    overrideStatus = "appNotInstalled",
                    overrideMessage = "未检测到 Apple Music 官方客户端，请先安装并登录"
                )
            )
            return
        }
        if (devToken.isEmpty()) {
            result.success(
                buildStatusMap(
                    overrideStatus = "notDetermined",
                    overrideMessage = "请先在配置页填写 Apple Developer Token (JWT)"
                )
            )
            return
        }

        try {
            val factoryClass = Class.forName(AUTH_FACTORY_CLASS)
            val createMethod = factoryClass.getMethod(
                "createAuthenticationManager",
                android.content.Context::class.java
            )
            val manager = createMethod.invoke(null, activity)
            authManagerInstance = manager

            val intentBuilder = manager.javaClass
                .getMethod("createIntentBuilder", String::class.java)
                .invoke(manager, devToken)
            val authIntent = intentBuilder.javaClass
                .getMethod("build")
                .invoke(intentBuilder) as Intent

            pendingAuthResult = result
            @Suppress("DEPRECATION")
            activity.startActivityForResult(authIntent, REQUEST_CODE_AUTH)
        } catch (e: Exception) {
            pendingAuthResult = null
            result.success(
                buildStatusMap(
                    overrideStatus = "notDetermined",
                    overrideMessage = "启动 Apple Music 官方授权页失败: ${e.message}"
                )
            )
        }
    }

    private fun handlePlayTrackIds(
        trackIds: List<String>,
        startIndex: Int,
        devToken: String,
        userToken: String,
    ): Map<String, Any> {
        if (!isMusicKitSdkBundled()) {
            return mapOf(
                "ok" to false,
                "message" to "未集成 MusicKit for Android SDK AAR"
            )
        }
        if (devToken.isEmpty() || userToken.isEmpty()) {
            return mapOf(
                "ok" to false,
                "message" to "缺少 Developer Token 或 Music User Token，请先授权"
            )
        }
        if (trackIds.isEmpty()) {
            return mapOf("ok" to false, "message" to "播放队列为空")
        }

        return try {
            val controller = ensureMediaPlayerController(devToken, userToken)
                ?: return mapOf("ok" to false, "message" to "初始化 MusicKit 播放器失败")

            val builderClass = Class.forName(CATALOG_QUEUE_BUILDER_CLASS)
            val builder = builderClass.getDeclaredConstructor().newInstance()
            val mediaItemTypeClass = Class.forName(MEDIA_ITEM_TYPE_CLASS)
            val songType = mediaItemTypeClass.getField("SONG").getInt(null)
            val containersMethod = builderClass.getMethod(
                "tracks",
                Int::class.javaPrimitiveType,
                Array<String>::class.java
            )
            containersMethod.invoke(builder, songType, trackIds.toTypedArray())
            val startIdxSafe = startIndex.coerceIn(0, trackIds.size - 1)
            runCatching {
                builderClass.getMethod("startItemIndex", Int::class.javaPrimitiveType)
                    .invoke(builder, startIdxSafe)
            }
            val queueProvider = builderClass.getMethod("build").invoke(builder)

            val prepareMethod = controller.javaClass.methods.firstOrNull {
                it.name == "prepare" && it.parameterTypes.size == 2
            }
            prepareMethod?.invoke(controller, queueProvider, true)
            invokePlayerMethod("play")
            pushPlaybackSnapshot()
            mapOf("ok" to true)
        } catch (e: Exception) {
            mapOf(
                "ok" to false,
                "message" to "MusicKit Android 播放启动失败: ${e.message}"
            )
        }
    }

    private fun ensureMediaPlayerController(devToken: String, userToken: String): Any? {
        if (playerControllerInstance != null) return playerControllerInstance
        return try {
            val tokenProviderInterface = Class.forName(TOKEN_PROVIDER_CLASS)
            val tokenProvider = Proxy.newProxyInstance(
                tokenProviderInterface.classLoader,
                arrayOf(tokenProviderInterface)
            ) { _, method, _ ->
                when (method.name) {
                    "getDeveloperToken" -> devToken
                    "getUserToken" -> userToken
                    else -> null
                }
            }
            val factoryClass = Class.forName(PLAYER_FACTORY_CLASS)
            val createLocal = factoryClass.getMethod(
                "createLocalController",
                android.content.Context::class.java,
                tokenProviderInterface
            )
            val ctrl = createLocal.invoke(null, activity.applicationContext, tokenProvider)
            playerControllerInstance = ctrl
            ctrl
        } catch (_: Exception) {
            null
        }
    }

    private fun invokePlayerMethod(methodName: String) {
        val ctrl = playerControllerInstance ?: return
        runCatching {
            ctrl.javaClass.getMethod(methodName).invoke(ctrl)
        }
    }

    private fun invokeSeek(posMs: Long) {
        val ctrl = playerControllerInstance ?: return
        runCatching {
            ctrl.javaClass.getMethod("seekToPosition", Long::class.javaPrimitiveType)
                .invoke(ctrl, posMs)
        }
    }

    private fun pushPlaybackSnapshot() {
        val sink = eventSink ?: return
        val ctrl = playerControllerInstance ?: return
        runCatching {
            val stateVal = ctrl.javaClass.getMethod("getPlaybackState").invoke(ctrl) as? Int ?: 0
            // MusicKit Android PlaybackState.PLAYING == 2
            val isPlaying = stateVal == 2
            val posMs = ctrl.javaClass.getMethod("getCurrentPosition").invoke(ctrl) as? Long ?: 0L
            val durMs = ctrl.javaClass.getMethod("getDuration").invoke(ctrl) as? Long ?: 0L
            sink.success(
                mapOf(
                    "isPlaying" to isPlaying,
                    "positionMs" to posMs.coerceAtLeast(0L),
                    "durationMs" to if (durMs > 0L) durMs else null,
                )
            )
        }
    }

    private fun isMusicKitSdkBundled(): Boolean {
        return try {
            Class.forName(AUTH_FACTORY_CLASS)
            Class.forName(PLAYER_FACTORY_CLASS)
            true
        } catch (_: ClassNotFoundException) {
            false
        }
    }

    private fun isAppleMusicAppInstalled(): Boolean {
        return try {
            val pm = activity.packageManager
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                pm.getPackageInfo(APPLE_MUSIC_PACKAGE, PackageManager.PackageInfoFlags.of(0))
            } else {
                @Suppress("DEPRECATION")
                pm.getPackageInfo(APPLE_MUSIC_PACKAGE, 0)
            }
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun buildStatusMap(
        overrideStatus: String? = null,
        overrideMessage: String? = null,
    ): Map<String, Any?> {
        val sdkBundled = isMusicKitSdkBundled()
        val appInstalled = isAppleMusicAppInstalled()
        val hasToken = !lastMusicUserToken.isNullOrBlank()

        val status = overrideStatus ?: when {
            !sdkBundled -> "sdkNotBundled"
            !appInstalled -> "appNotInstalled"
            hasToken -> "authorized"
            else -> "notDetermined"
        }

        val message = overrideMessage ?: when (status) {
            "sdkNotBundled" -> "未检测到 MusicKit for Android AAR（可放至 app/android/app/libs/，或直接用 Token 同步）"
            "appNotInstalled" -> "未安装 Apple Music Android 客户端"
            "authorized" -> "Apple Music Android 已授权，可进行官方回放控制"
            else -> "请配置 Developer Token 并点击授权连接 Apple Music App"
        }

        return mapOf(
            "platform" to "android",
            "authStatus" to status,
            "hasActiveSubscription" to hasToken,
            "nativePlaybackReady" to (sdkBundled && appInstalled && hasToken),
            "isOfficialAppInstalled" to appInstalled,
            "isSdkBundled" to sdkBundled,
            "musicUserToken" to lastMusicUserToken,
            "message" to message
        )
    }

    fun dispose() {
        mainHandler.removeCallbacks(progressRunnable)
        runCatching {
            playerControllerInstance?.javaClass?.getMethod("release")
                ?.invoke(playerControllerInstance)
        }
        playerControllerInstance = null
        methodChannel.setMethodCallHandler(null)
        eventChannel.setStreamHandler(null)
    }
}
