package com.giandomenicodonofrio.aac_adaptive_poc

import org.junit.Assert.*
import org.junit.Test

class HeartRateMeasurementTest {
    private fun bytes(vararg v: Int) = v.map { it.toByte() }.toByteArray()

    @Test fun eightBitWithoutRr() {
        val p = parseHeartRate(bytes(0, 72))!!
        assertEquals(72, p.bpm)
        assertEquals("unknown", p.contact)
        assertTrue(p.rrTicks.isEmpty())
    }

    @Test fun sixteenBitWithEnergyAndMultipleRr() {
        val p = parseHeartRate(bytes(31, 44, 1, 10, 0, 0, 4, 0, 3))!!
        assertEquals(300, p.bpm)
        assertEquals("detected", p.contact)
        assertEquals(listOf(1024, 768), p.rrTicks)
        assertEquals(listOf(1000.0, 750.0), p.rrMs)
    }

    @Test fun rejectsTruncatedAndUnexpectedBytes() {
        assertNull(parseHeartRate(bytes(1, 72)))
        assertNull(parseHeartRate(bytes(16, 72, 0)))
        assertNull(parseHeartRate(bytes(16, 72)))
        assertNull(parseHeartRate(bytes(8, 72, 0)))
        assertNull(parseHeartRate(bytes(0, 72, 0)))
    }

    @Test fun rmssdNeedsContinuousWindowAndResetsOnGap() {
        val w = RrWindow()
        val p = HeartPacket(60, "detected", listOf(1024))
        for (i in 0L..44L) assertNull(w.add(i * 1000, p))
        val r = w.add(45000, p)!!
        assertEquals(0.0, r.value, 0.0001)
        assertEquals(46, r.count)
        assertNull(w.add(52000, p))
    }

    @Test fun poorContactAndInvalidIntervalsReset() {
        val w = RrWindow()
        val p = HeartPacket(60, "detected", listOf(1024))
        for (i in 0L..45L) w.add(i * 1000, p)
        assertNull(w.add(46000, HeartPacket(60, "poor", listOf(1024))))
        assertNull(w.add(47000, p))
        assertNull(w.add(48000, HeartPacket(60, "unknown", listOf(0))))
    }
}
