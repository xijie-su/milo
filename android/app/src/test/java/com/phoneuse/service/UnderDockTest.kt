package com.phoneuse.service

import com.phoneuse.screen.Bounds
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class UnderDockTest {
    private val app = Bounds(0, 0, 1168, 1712)

    @Test
    fun `a full screen window lies where it is`() = assertEquals(app, UnderDock.pictureAt(app, 1168, 1712))

    @Test
    fun `a dialog's picture has room for its shadow on every side`() =
        assertEquals(Bounds(60, 460, 1108, 1252), UnderDock.pictureAt(Bounds(100, 500, 1068, 1212), 1048, 792))

    @Test
    fun `a picture of another size is not that window as shown`() {
        assertNull(UnderDock.pictureAt(app, 584, 856)) // a scaled window
        assertNull(UnderDock.pictureAt(Bounds(0, 0, 400, 400), 1168, 1712))
    }
}
