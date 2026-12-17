package dev.dhamm.komora

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class ChapterChangeTest {
    @Test fun baselineDoesNotNotify() {
        assertFalse(hasNewChapters(null, listOf("3", "2")))
        assertFalse(hasNewChapters(emptyList(), listOf("3")))
    }
    @Test fun onlyNewChaptersBeforeKnownOnesNotify() {
        assertTrue(hasNewChapters(listOf("2", "1"), listOf("3", "2", "1")))
        assertFalse(hasNewChapters(listOf("3", "2", "1"), listOf("2", "1", "0")))
        assertFalse(hasNewChapters(listOf("2", "1"), listOf("2", "1")))
        assertFalse(hasNewChapters(listOf("2", "1"), listOf("9", "8")))
    }
}
