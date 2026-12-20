package local.photosearch.app

import android.app.Activity
import android.graphics.Color
import android.os.Build
import android.os.Bundle
import android.view.Gravity
import android.view.View
import android.view.WindowInsets
import android.view.WindowInsetsController
import android.widget.FrameLayout
import android.widget.MediaController
import android.widget.VideoView

/** Plays one video full screen, starting at the moment that matched the search. */
class VideoActivity : Activity() {
    private lateinit var video: VideoView
    private var position = 0

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val id = intent.getLongExtra(ID, -1)
        val start = savedInstanceState?.getInt("pos") ?: intent.getLongExtra(MS, 0).toInt()
        val root = FrameLayout(this).apply { setBackgroundColor(Color.BLACK) }
        video = VideoView(this)
        root.addView(video, FrameLayout.LayoutParams(
            FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.WRAP_CONTENT, Gravity.CENTER,
        ))
        setContentView(root)
        if (Build.VERSION.SDK_INT >= 30) {
            window.insetsController?.let {
                it.hide(WindowInsets.Type.systemBars())
                it.systemBarsBehavior = WindowInsetsController.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
            }
        } else {
            @Suppress("DEPRECATION")
            root.systemUiVisibility = View.SYSTEM_UI_FLAG_FULLSCREEN or View.SYSTEM_UI_FLAG_HIDE_NAVIGATION or
                View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY
        }
        val controls = MediaController(this)
        controls.setAnchorView(video)
        video.setMediaController(controls)
        video.setVideoURI(Videos.uri(id))
        video.setOnPreparedListener { mp ->
            if (start > 0) mp.seekTo(start.toLong(), android.media.MediaPlayer.SEEK_CLOSEST)
            video.start()
            controls.show(2500)
        }
        video.setOnErrorListener { _, _, _ -> finish(); true }
        root.setOnClickListener { if (controls.isShowing) controls.hide() else controls.show(2500) }
    }

    override fun onPause() {
        super.onPause()
        position = video.currentPosition
        video.pause()
    }

    override fun onResume() {
        super.onResume()
        if (position > 0) { video.seekTo(position); video.start() }
    }

    override fun onSaveInstanceState(out: Bundle) {
        super.onSaveInstanceState(out)
        out.putInt("pos", video.currentPosition)
    }

    companion object {
        const val ID = "id"
        const val MS = "ms"
    }
}
