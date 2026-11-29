package io.github.chunyen627afk.watch7bridge

import org.junit.Assert.assertEquals
import org.junit.Test

class NotificationPreviewTest {
    @Test fun usesAvailableSubtitleAndPreservesGroupMessage() {
        assertEquals(NotificationPreview("工作群組", "小明：到了"), NotificationPreview.from("LINE", "未知", "工作群組", "小明：到了", false))
        assertEquals(NotificationPreview("小明", "群組\n到了"), NotificationPreview.from("LINE", "小明", "群組", "到了", false))
    }
    @Test fun doesNotInventIdentityForPrivateCallsOrHiddenMessages() {
        assertEquals(NotificationPreview("電話 來電（手機未提供名稱）", ""), NotificationPreview.from("電話", "Unknown Caller", "", "", true))
        assertEquals(NotificationPreview("LINE", "你有新訊息"), NotificationPreview.from("LINE", "LINE", "", "你有新訊息", false))
    }
}
