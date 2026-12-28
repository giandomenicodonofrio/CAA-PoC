package com.giandomenicodonofrio.aac_adaptive_poc

import org.junit.Assert.*
import org.junit.Test

class LiveShadowTest {
    private fun env(end: Long, noise: Double = 40.0, motion: Double = 1.0) =
        (0L..end step 1000).map { EnvSample(it, noise, motion, false) }
    private fun heart(end: Long) = (1000L..end step 1000).map {
        CardiacSample(it, 1, 60, "detected", if (it >= 60000) 20.0 else null,
            if (it >= 60000) 46 else null, if (it >= 60000) 45000 else null)
    }
    private fun fit(mode: String = "environment") =
        fitShadow("0123456789abcdef", "P-0123456789ab", mode, 180000, env(180000), heart(180000))

    @Test fun robustBaselineAndFixedFusion() {
        val m = fit()
        assertEquals(2.0, m.channels.getValue("noise").scale, 0.00001)
        val p = estimateShadow(m, 10000, env(10000, 60.0, 3.0), emptyList(), 11, 0)
        assertEquals(10.0, p.score!!, 0.00001)
        assertEquals("deviation", p.status)
    }

    @Test fun causalWindowsAndMissingChannelAbstain() {
        val m = fit()
        val data = env(10000) + EnvSample(11000, 200.0, 100.0, false)
        val p = estimateShadow(m, 10000, data, emptyList(), 12, 0)
        assertEquals(0.0, p.score!!, 0.00001)
        val muted = data.map { if (it.ms >= 7000) it.copy(tts = true) else it }
        val missing = estimateShadow(m, 10000, muted, emptyList(), 12, 0)
        assertNull(missing.score)
        assertEquals("missing_noise", missing.reason)
    }

    @Test fun cardiacModesNeverFallBackToEnvironment() {
        val m = fit("environment_hr")
        val p = estimateShadow(m, 10000, env(10000), emptyList(), 11, 0)
        assertNull(p.score)
        assertEquals("missing_hr", p.reason)
        val mixed = heart(10000).map { if (it.ms > 8000) it.copy(segment = 2) else it }
        assertNull(estimateShadow(m, 10000, env(10000), mixed, 11, 10).score)
    }

    @Test fun rmssdRequiresWindowAndFreshness() {
        val m = fit("environment_hr_rmssd")
        val p = estimateShadow(m, 60000, env(60000), heart(60000), 61, 60)
        assertEquals(0.0, p.score!!, 0.00001)
        assertNull(estimateShadow(m, 55000, env(55000), heart(55000), 56, 55).score)
        assertNull(estimateShadow(m, 70000, env(70000), heart(60000), 71, 60).score)
    }

    @Test(expected = IllegalArgumentException::class)
    fun shortBaselineRejected() {
        fitShadow("a", "p", "environment", 30000, env(30000), emptyList())
    }
}
