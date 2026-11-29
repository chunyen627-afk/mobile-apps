package io.github.chunyen627afk.watch7bridge

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class ImportantSourceTest {
    @Test fun allowsCallsMessagesAndLine() {
        for (app in listOf("com.apple.mobilephone", "com.apple.MobileSMS", "jp.naver.line", "com.apple.facetime")) {
            assertTrue(isImportantSource(app, false))
        }
        assertTrue(isImportantSource("example.callProvider", true))
    }

    @Test fun excludesOtherAppsAndSimilarNames() {
        for (app in listOf("example.store", "jp.naver.line.ads", "com.apple.Maps", "")) {
            assertFalse(isImportantSource(app, false))
        }
    }
}
