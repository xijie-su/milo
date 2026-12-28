package com.phoneuse.phone

import android.app.Activity
import android.content.ContentUris
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.provider.MediaStore
import android.util.Log
import android.util.Size
import androidx.activity.ComponentActivity
import androidx.activity.result.IntentSenderRequest
import androidx.activity.result.contract.ActivityResultContracts
import com.phoneuse.service.PhoneUseAccessibilityService
import kotlinx.coroutines.CompletableDeferred
import java.security.MessageDigest
import java.time.Instant

/** 手机相册的清理：读列表、算小图、移进系统回收站（没有总权限时由系统弹一次框）。 */
class AndroidPhotoCleaner(private val context: Context) : PhotoCleaner {
    private val photos = AndroidPhotoSource(context)
    private val resolver get() = context.contentResolver

    override val readPermissions get() = photos.readPermissions
    override fun canRead() = photos.canRead()

    override fun shots(album: String?, max: Int): List<Shot> {
        val m = MediaStore.Images.Media.EXTERNAL_CONTENT_URI
        val columns = arrayOf(
            MediaStore.Images.Media._ID, MediaStore.Images.Media.DATE_TAKEN, MediaStore.Images.Media.DATE_ADDED, MediaStore.Images.Media.BUCKET_DISPLAY_NAME,
            MediaStore.Images.Media.RELATIVE_PATH, MediaStore.Images.Media.SIZE, MediaStore.Images.Media.WIDTH, MediaStore.Images.Media.HEIGHT, MediaStore.Images.Media.IS_FAVORITE,
        )
        val out = ArrayList<Shot>()
        resolver.query(
            m, columns, album?.let { "${MediaStore.Images.Media.BUCKET_DISPLAY_NAME} = ?" }, album?.let { arrayOf(it) }, "${MediaStore.Images.Media.DATE_ADDED} DESC",
        )?.use { c ->
            while (c.moveToNext() && out.size < max) {
                val taken = c.getLong(1).takeIf { it > 0 }?.let(Instant::ofEpochMilli) ?: c.getLong(2).takeIf { it > 0 }?.let(Instant::ofEpochSecond)
                out += Shot(
                    ContentUris.withAppendedId(m, c.getLong(0)).toString(), taken, c.getString(3), c.getString(4).orEmpty(),
                    c.getLong(5), c.getInt(6), c.getInt(7), c.getInt(8) == 1,
                )
            }
        }
        return out
    }

    override fun print(uri: String): PhotoPrint? = try {
        val b = resolver.loadThumbnail(Uri.parse(uri), Size(EDGE, EDGE), null).let { if (it.config == android.graphics.Bitmap.Config.HARDWARE) it.copy(android.graphics.Bitmap.Config.ARGB_8888, false) else it }
        if (b.width < 9 || b.height < 8) null else {
            val px = IntArray(b.width * b.height)
            b.getPixels(px, 0, b.width, 0, 0, b.width, b.height)
            for (i in px.indices) { val p = px[i]; px[i] = ((p shr 16 and 255) * 77 + (p shr 8 and 255) * 150 + (p and 255) * 29) shr 8 }
            PhotoPrint.of(px, b.width, b.height)
        }
    } catch (e: Exception) {
        null
    }

    override fun digest(uri: String): String? = try {
        resolver.openInputStream(Uri.parse(uri))?.use { input ->
            val sha = MessageDigest.getInstance("SHA-256")
            val buffer = ByteArray(1 shl 16)
            while (true) { val n = input.read(buffer); if (n < 0) break; sha.update(buffer, 0, n) }
            sha.digest().joinToString("") { "%02x".format(it) }
        }
    } catch (e: Exception) {
        null
    }

    override fun thumbnail(uri: String): ByteArray? = photos.thumbnail(uri, LOOK_EDGE)

    override fun direct(): Boolean = Environment.isExternalStorageManager() || Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && MediaStore.canManageMedia(context)

    override suspend fun trash(uris: List<String>, away: Boolean): Int? {
        val list = uris.map(Uri::parse)
        if (Environment.isExternalStorageManager()) {
            val value = ContentValues().apply { put(MediaStore.MediaColumns.IS_TRASHED, if (away) 1 else 0) }
            return list.count { u -> runCatching { resolver.update(u, value, null, null) > 0 }.onFailure { Log.w(TAG, "trash: ${it.javaClass.simpleName}") }.getOrDefault(false) }
        }
        var moved = 0
        for (part in list.chunked(AT_ONCE)) {
            if (!PhotoTrashActivity.ask(context, MediaStore.createTrashRequest(resolver, part, away))) return if (moved == 0) null else moved
            moved += part.size
        }
        return moved
    }

    private val store get() = context.getSharedPreferences("photo_trash", Context.MODE_PRIVATE)

    override var last: List<String>
        get() = store.getString("last", "").orEmpty().split('\n').filter { it.isNotBlank() }
        set(v) = store.edit().putString("last", v.joinToString("\n")).apply()

    private companion object {
        const val TAG = "PhotoCleaner"
        const val EDGE = 256
        const val LOOK_EDGE = 448
        /** 系统一次最多收 2000 张。 */
        const val AT_ONCE = 1_500
    }
}

/** 没有界面，只负责把系统的“移到回收站？”弹出来，并等用户点完。 */
class PhotoTrashActivity : ComponentActivity() {
    private val asking = registerForActivityResult(ActivityResultContracts.StartIntentSenderForResult()) { done(it.resultCode == Activity.RESULT_OK) }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (savedInstanceState != null) return
        val request = pending ?: return finish()
        asking.launch(IntentSenderRequest.Builder(request.intentSender).build())
    }

    private fun done(ok: Boolean) {
        answer?.complete(ok)
        finish()
        overridePendingTransition(0, 0)
    }

    override fun onDestroy() {
        if (isFinishing) answer?.complete(false)
        super.onDestroy()
    }

    companion object {
        @Volatile private var pending: android.app.PendingIntent? = null
        @Volatile private var answer: CompletableDeferred<Boolean>? = null

        suspend fun ask(context: Context, request: android.app.PendingIntent): Boolean {
            val wait = CompletableDeferred<Boolean>()
            answer?.complete(false)
            answer = wait
            pending = request
            val from: Context = PhoneUseAccessibilityService.instance ?: context
            from.startActivity(Intent(from, PhotoTrashActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_NO_ANIMATION))
            return try {
                wait.await()
            } finally {
                pending = null
            }
        }
    }
}
