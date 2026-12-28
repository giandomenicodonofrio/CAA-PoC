package com.giandomenicodonofrio.aac_adaptive_poc

import org.junit.Assert.*
import org.junit.Test

class SensoryEngineTest {
    private fun engine() = SensoryEngine(72.0, 6.5, 2000, 8000)

    @Test fun pcmNumericAndDigitalSilence() {
        assertEquals(40.0, pcmLevel(shortArrayOf(100, -100), 2)!!, 0.0001)
        assertNull(pcmLevel(shortArrayOf(0, 0), 2))
        assertNull(pcmLevel(shortArrayOf(100), 2))
        assertEquals(5.0, motionMagnitude(3f, 4f, 0f), 0.0001)
    }

    @Test fun sustainedNoiseAndRecovery() {
        val e = engine()
        for (t in 0L..2000L step 200) { e.updateNoise(80.0, t); e.tick(t) }
        assertEquals("alert", e.state)
        e.updateNoise(40.0, 2200); e.tick(2200)
        e.tick(10200)
        assertEquals("calm", e.state)
        assertNull(e.noise)
    }

    @Test fun alternatingChannelsDoNotAccumulate() {
        val e = engine()
        for (t in 0L..5000L step 200) {
            val high = t % 400 == 0L
            e.updateNoise(if (high) 80.0 else 40.0, t)
            e.updateMotion(if (high) 1.0 else 9.0, t)
            e.tick(t)
        }
        assertEquals("calm", e.state)
    }

    @Test fun staleAndSpeechSuppressedSamplesDoNotTrigger() {
        val e = engine()
        e.updateNoise(90.0, 0)
        e.tick(2500)
        assertNull(e.noise)
        assertEquals("calm", e.state)
        e.updateNoise(90.0, 3000)
        e.clearNoise()
        e.tick(6000)
        assertEquals("calm", e.state)
    }

    @Test fun sustainedMotionTriggersIndependently() {
        val e = engine()
        for (t in 0L..2000L step 200) { e.updateMotion(9.0, t); e.tick(t) }
        assertEquals("alert", e.state)
        assertNull(e.noise)
    }
}
