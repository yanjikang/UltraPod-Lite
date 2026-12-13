package com.ultrapod.ultrapod_lite

import android.content.Intent
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : AudioServiceActivity() {
    private var appleMusicHandler: AppleMusicChannelHandler? = null
    private var spotifyHandler: SpotifyChannelHandler? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        appleMusicHandler = AppleMusicChannelHandler(
            activity = this,
            messenger = messenger,
        )
        spotifyHandler = SpotifyChannelHandler(
            activity = this,
            messenger = messenger,
        )
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        spotifyHandler?.handleNewIntent(intent)
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (appleMusicHandler?.handleActivityResult(requestCode, resultCode, data) == true) {
            return
        }
        super.onActivityResult(requestCode, resultCode, data)
    }

    override fun onDestroy() {
        appleMusicHandler?.dispose()
        appleMusicHandler = null
        spotifyHandler?.dispose()
        spotifyHandler = null
        super.onDestroy()
    }
}
