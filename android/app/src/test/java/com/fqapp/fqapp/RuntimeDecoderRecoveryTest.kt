package com.fqapp.fqapp

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class RuntimeDecoderRecoveryTest {
    @Test fun `decoder diagnostic text is bounded and URL free`() {
        val safe = safeNativeDiagnosticInfo(
            "codec failed at https://cdn.invalid/audio?sign=secret " + "x".repeat(600)
        )

        assertTrue(safe!!.contains("<redacted-url>"))
        assertFalse(safe.contains("cdn.invalid"))
        assertFalse(safe.contains("sign=secret"))
        assertEquals(512, safe.length)
        assertNull(safeNativeDiagnosticInfo(null))
    }
}
