package com.phoneuse.ui

import androidx.compose.runtime.Composable
import androidx.compose.runtime.State
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.remember
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeoutOrNull

/**
 * A setting as it is from the very first frame. With collectAsState the page first showed [fallback], and its switches
 * and labels changed a moment later. The settings file is in memory by the time any page is shown (the theme was read
 * from it), so this does not wait for the disk; if it ever should, the page opens with [fallback] as before.
 */
@Composable
internal fun <T : R, R> Flow<T>.collectNow(fallback: R): State<R> {
    val first = remember(this) { runBlocking { withTimeoutOrNull(60) { Now(first()) } } }
    return collectAsState(if (first != null) first.value else fallback)
}

private class Now<T>(val value: T)
