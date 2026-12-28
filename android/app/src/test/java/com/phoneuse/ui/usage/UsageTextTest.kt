package com.phoneuse.ui.usage

import com.phoneuse.usage.DayUsage
import com.phoneuse.usage.RequestKind
import org.junit.Assert.assertEquals
import org.junit.Test
import java.time.LocalDate

class UsageTextTest {
    @Test fun dayLabels() {
        val sunday = DayUsage(LocalDate.of(2026, 11, 1), emptyMap())
        assertEquals("일", UsageText.dayLabel(sunday, isToday = false))
        assertEquals("오늘", UsageText.dayLabel(sunday, isToday = true))
    }

    @Test fun shares() {
        val shares = UsageText.shares(mapOf(RequestKind.DEVICE to 1, RequestKind.CHAT to 1, RequestKind.SEARCH to 1))
        assertEquals(100, shares.values.sum())
        assertEquals(emptyMap<RequestKind, Int>(), UsageText.shares(emptyMap()))
    }

    @Test fun tokensAreShortened() {
        assertEquals("812", UsageText.short(812))
        assertEquals("9999", UsageText.short(9_999))
        assertEquals("3.4만", UsageText.short(34_000))
        assertEquals("1.2억", UsageText.short(120_000_000))
        assertEquals("1억", UsageText.short(99_999_000))
        assertEquals(5, DayUsage(LocalDate.of(2026, 11, 1), emptyMap(), 2, 3).tokens)
    }
}
