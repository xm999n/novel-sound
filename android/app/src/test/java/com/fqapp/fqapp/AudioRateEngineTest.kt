package com.fqapp.fqapp

import org.junit.Assert.assertEquals
import org.junit.Test

/**
 * issue #129：听书倍速改用系统混音器时伸缩（AudioTrack/APM），修复高倍速下的
 * 电音/金属感。这里只测纯逻辑：名字解析与纯音频播放器的变速选择。
 */
class AudioRateEngineTest {
    @Test fun `missing or unknown names fall back to the built-in engine`() {
        // issue #170：默认与 Dart 侧一致退回内建 Sonic（1.0.121 的行为）。
        assertEquals(AudioRateEngine.BUILT_IN, AudioRateEngine.fromName(null))
        assertEquals(AudioRateEngine.BUILT_IN, AudioRateEngine.fromName(""))
        assertEquals(AudioRateEngine.BUILT_IN, AudioRateEngine.fromName("sonic2"))
    }

    @Test fun `known names are parsed case insensitively`() {
        assertEquals(AudioRateEngine.PLATFORM, AudioRateEngine.fromName("platform"))
        assertEquals(AudioRateEngine.PLATFORM, AudioRateEngine.fromName("PLATFORM"))
        assertEquals(AudioRateEngine.BUILT_IN, AudioRateEngine.fromName("builtIn"))
    }

    @Test fun `dart and kotlin enum names stay in sync`() {
        // Dart 侧用 `name` 序列化（builtIn，不是 BUILT_IN），两边靠 wireName
        // 逐字对齐，否则设置静默失效。
        assertEquals(
            listOf("wsola", "platform", "builtIn"),
            AudioRateEngine.entries.map { it.wireName },
        )
    }

    @Test fun `audio players honour the selected engine`() {
        val wsola = PlayerBuildOptions(audioOnly = true, rateEngine = AudioRateEngine.WSOLA)
        assertEquals(AudioRateEngine.WSOLA, wsola.effectiveRateEngine)

        val platform = PlayerBuildOptions(audioOnly = true, rateEngine = AudioRateEngine.PLATFORM)
        assertEquals(AudioRateEngine.PLATFORM, platform.effectiveRateEngine)

        val compat = PlayerBuildOptions(audioOnly = true, rateEngine = AudioRateEngine.BUILT_IN)
        assertEquals(AudioRateEngine.BUILT_IN, compat.effectiveRateEngine)
    }
}
