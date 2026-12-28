package com.phoneuse.helper

import android.annotation.SuppressLint
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.service.quicksettings.Tile
import android.service.quicksettings.TileService
import androidx.activity.ComponentActivity
import com.phoneuse.R
import com.phoneuse.i18n.cn
import com.phoneuse.service.ForegroundStart
import kotlinx.coroutines.Job
import kotlinx.coroutines.MainScope
import kotlinx.coroutines.cancel
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch

/** 让悬浮球在别的应用上面也能用麦克风：系统只允许在本程序有界面时启动的这种服务。球在它就在。 */
class HelperService : Service() {
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_CLOSE) {
            VoiceHelper.close()
            stopSelf()
            return START_NOT_STICKY
        }
        // 每次启动都必须走到 startForeground，否则系统会让程序崩溃。
        _ready.value = ForegroundStart.start(
            this, NOTIFICATION, notification(), ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE,
            allowed = hasMicrophone(this),
        )
        if (!_ready.value || !VoiceHelper.open.value) {
            _ready.value = false
            stopForeground(STOP_FOREGROUND_REMOVE)
            stopSelf()
        }
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        _ready.value = false
        super.onDestroy()
    }

    private fun notification(): Notification {
        getSystemService(NotificationManager::class.java).createNotificationChannel(
            NotificationChannel(CHANNEL, cn("语音助理"), NotificationManager.IMPORTANCE_LOW),
        )
        val close = PendingIntent.getService(
            this, 0, Intent(this, HelperService::class.java).setAction(ACTION_CLOSE),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        return Notification.Builder(this, CHANNEL)
            .setSmallIcon(R.drawable.ic_stat_phoneuse)
            .setContentTitle(cn("${VoiceHelper.NAME}待命中"))
            .setContentText(cn("喊“${VoiceHelper.NAME}”才会接话"))
            .setOngoing(true)
            .addAction(Notification.Action.Builder(null, cn("关闭"), close).build())
            .build()
    }

    companion object {
        private const val CHANNEL = "voice_helper"
        private const val NOTIFICATION = 7302
        private const val ACTION_CLOSE = "com.phoneuse.helper.CLOSE"

        private val _ready = MutableStateFlow(false)
        val ready: StateFlow<Boolean> = _ready.asStateFlow()

        fun start(context: Context) {
            runCatching { context.startForegroundService(Intent(context, HelperService::class.java)) }
        }

        fun stop(context: Context) {
            context.stopService(Intent(context, HelperService::class.java))
        }
    }
}

/** 桌面图标“米洛”：点一下球就出来，自己没有界面。 */
class HelperLaunchActivity : ComponentActivity() {
    private var opened = false

    override fun onResume() {
        super.onResume()
        if (!opened) {
            opened = true
            VoiceHelper.open(this)
        }
        finish()
    }
}

/** 下拉快捷开关。 */
class HelperTile : TileService() {
    private val scope = MainScope()
    private var watch: Job? = null

    override fun onStartListening() {
        watch = scope.launch {
            VoiceHelper.open.collect { on ->
                qsTile?.run {
                    state = if (on) Tile.STATE_ACTIVE else Tile.STATE_INACTIVE
                    updateTile()
                }
            }
        }
    }

    override fun onStopListening() {
        watch?.cancel()
    }

    override fun onDestroy() {
        scope.cancel()
        super.onDestroy()
    }

    override fun onClick() {
        if (VoiceHelper.open.value) VoiceHelper.close() else if (isLocked) unlockAndRun(::launch) else launch()
    }

    @SuppressLint("StartActivityAndCollapseDeprecated")
    private fun launch() {
        val intent = Intent(this, HelperLaunchActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        if (Build.VERSION.SDK_INT >= 34) {
            startActivityAndCollapse(PendingIntent.getActivity(this, 0, intent, PendingIntent.FLAG_IMMUTABLE))
        } else {
            @Suppress("DEPRECATION")
            startActivityAndCollapse(intent)
        }
    }
}
