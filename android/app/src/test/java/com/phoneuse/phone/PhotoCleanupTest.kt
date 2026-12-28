package com.phoneuse.phone

import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import java.time.Duration
import java.time.Instant
import kotlin.random.Random

class PhotoCleanupTest {
    private val now = Instant.parse("2026-12-27T00:00:00Z")

    private class Album(val shots: List<Shot>, val prints: Map<String, PhotoPrint>, val files: Map<String, String> = emptyMap(), val straight: Boolean = true) : PhotoCleaner {
        val moved = ArrayList<Pair<List<String>, Boolean>>()
        var allowed = true
        override val readPermissions = listOf("p")
        override fun canRead() = true
        override fun shots(album: String?, max: Int) = shots.filter { album == null || it.album == album }
        override fun print(uri: String) = prints[uri]
        override fun digest(uri: String) = files[uri] ?: uri
        override fun thumbnail(uri: String) = uri.toByteArray()
        override fun direct() = straight
        override suspend fun trash(uris: List<String>, away: Boolean): Int? = if (!allowed) null else uris.size.also { moved += uris to away }
        override var last: List<String> = emptyList()
    }

    private fun uri(n: Int) = "content://media/external/images/media/$n"
    private fun shot(n: Int, seconds: Long = n * 3600L, size: Long = 1000L + n, folder: String = "DCIM/Camera/", album: String = "Camera", fav: Boolean = false, days: Long = 100) =
        Shot(uri(n), now.minus(Duration.ofDays(days)).plusSeconds(seconds), album, folder, size, 4000, 3000, fav)
    private val good = PhotoPrint(0x0F0F0F0F0F0F0F0FL, 500.0, 120.0, 40.0)

    @Before fun fresh() = PhotoCleanup.forget()

    @Test fun findsCopiesBurstsFailedShotsAndOldScreenshots() = runTest {
        val shots = listOf(
            shot(1, 0, 5000), shot(2, 9000, 5000), // 一模一样的两张
            shot(3, 20000), shot(4, 20004), shot(5, 20008), // 连拍
            shot(6, 40000), // 糊的
            shot(7, 50000), // 看着糊，其实认得出
            shot(8, folder = "Pictures/Screenshots/", album = "Screenshots"), shot(9, folder = "Pictures/Screenshots/", album = "Screenshots"),
            shot(10, folder = "Pictures/Screenshots/", album = "Screenshots", days = 2), // 前几天的
            shot(11, 60000, fav = true),
        )
        val prints = shots.associate { it.uri to PhotoPrint(Random(it.uri.hashCode()).nextLong(), 500.0, 120.0, 40.0) } +
            mapOf(uri(3) to good, uri(4) to good.copy(sharp = 900.0), uri(5) to good, uri(6) to good.copy(hash = 1, sharp = 3.0), uri(7) to good.copy(hash = -1, sharp = 20.0), uri(11) to good.copy(sharp = 1.0))
        val album = Album(shots, prints, mapOf(uri(1) to "same", uri(2) to "same"))
        val asked = HashMap<JunkKind, List<String>>()
        val tool = PhotoCleanup(album, { kind, images ->
            asked[kind] = images.map { String(it) }
            images.mapIndexedNotNull { i, b -> (i + 1).takeIf { String(b) in setOf(uri(6), uri(8)) } }.toSet()
        }) { now }
        val text = (tool.junk(emptyList(), null, null) as PhoneReply.Ok).text
        assertTrue(text, text.contains("duplicates") && text.contains("scan 1: 5 useless"))
        assertEquals(setOf(uri(6), uri(7)), asked.getValue(JunkKind.FAILED).toSet())
        assertEquals("neither the favorite nor this week's", setOf(uri(8), uri(9)), asked.getValue(JunkKind.SCREENSHOT).toSet())

        val cards = ArrayList<String>()
        val done = tool.trash(1, emptyList(), emptyList(), null) { cards += it; true }
        assertTrue(done.text, done is PhoneReply.Ok && done.text.startsWith("OK: moved 5 of 5"))
        assertEquals(setOf(uri(2), uri(3), uri(5), uri(6), uri(8)), album.moved.single().first.toSet())
        assertTrue(cards.single().contains("5"))
        assertTrue(tool.undo().text.startsWith("OK: brought 5"))
        assertEquals(false, album.moved.last().second)
    }

    @Test fun onlyTheNamedKindsMoveAndADenialMovesNothing() = runTest {
        val shots = listOf(shot(1, 0, 5000), shot(2, 9000, 5000), shot(3, folder = "Pictures/Screenshots/", album = "Screenshots"))
        val album = Album(shots, emptyMap(), mapOf(uri(1) to "same", uri(2) to "same"))
        val tool = PhotoCleanup(album, { _, images -> (1..images.size).toSet() }) { now }
        tool.junk(emptyList(), null, null)
        assertEquals(PhoneReply.Cancelled, tool.trash(1, listOf("duplicates"), emptyList(), null) { false })
        assertTrue(album.moved.isEmpty())
        tool.trash(1, listOf("duplicates"), emptyList(), null) { true }
        assertEquals(listOf(uri(2)), album.moved.single().first)
        assertTrue("the scan is used up", tool.trash(1, emptyList(), emptyList(), null) { true } is PhoneReply.Failed)
    }

    @Test fun thePhonesOwnQuestionIsNotAskedTwice() = runTest {
        val album = Album(listOf(shot(1)), emptyMap(), straight = false)
        var asked = 0
        PhotoCleanup(album, null) { now }.trash(null, emptyList(), listOf(uri(1)), null) { asked++; true }
        assertEquals(0, asked)
        album.allowed = false
        assertEquals(PhoneReply.Cancelled, PhotoCleanup(album, null) { now }.trash(null, emptyList(), listOf(uri(1)), null) { true })
    }

    @Test fun aWholeAlbumKeepsItsFavorites() = runTest {
        val album = Album(listOf(shot(1, album = "旧图"), shot(2, album = "旧图", fav = true), shot(3)), emptyMap())
        PhotoCleanup(album, null) { now }.trash(null, emptyList(), emptyList(), "旧图") { true }
        assertEquals(listOf(uri(1)), album.moved.single().first)
    }

    @Test fun anUnreadableAnswerKeepsEverything() {
        assertEquals(setOf(1, 3, 5, 6, 7), ModelPhotoSorter.numbers("1, 3，5-7", 20))
        assertEquals(emptySet<Int>(), ModelPhotoSorter.numbers("0", 20))
        assertNull(ModelPhotoSorter.numbers("第 3 张是 2024 年的收据", 20))
        assertNull(ModelPhotoSorter.numbers("21", 20))
        assertNull(ModelPhotoSorter.numbers("", 20))
    }

    @Test fun printsTellSharpFromBlurredAndAlikeFromDifferent() {
        val w = 64; val h = 48
        val noise = IntArray(w * h) { Random(it).nextInt(256) }
        val ramp = IntArray(w * h) { (it % w) * 255 / w }
        val black = IntArray(w * h) { 2 }
        assertTrue(!PhotoPrint.of(noise, w, h).failed)
        assertTrue("no edges at all", PhotoPrint.of(ramp, w, h).failed)
        assertTrue(PhotoPrint.of(black, w, h).failed)
        assertTrue(PhotoPrint.of(ramp, w, h).like(PhotoPrint.of(IntArray(w * h) { minOf(255, ramp[it] + 3) }, w, h)))
        assertTrue(!PhotoPrint.of(ramp, w, h).like(PhotoPrint.of(IntArray(w * h) { 255 - ramp[it] }, w, h)))
    }
}
