package io.github.chunyen627afk.watch7bridge

import android.app.PendingIntent
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import androidx.wear.protolayout.ActionBuilders
import androidx.wear.protolayout.LayoutElementBuilders
import androidx.wear.protolayout.ModifiersBuilders
import androidx.wear.protolayout.ResourceBuilders
import androidx.wear.protolayout.TimelineBuilders
import androidx.wear.tiles.RequestBuilders
import androidx.wear.tiles.TileBuilders
import androidx.wear.tiles.TileService
import androidx.wear.watchface.complications.data.ComplicationData
import androidx.wear.watchface.complications.data.ComplicationType
import androidx.wear.watchface.complications.data.PlainComplicationText
import androidx.wear.watchface.complications.data.ShortTextComplicationData
import androidx.wear.watchface.complications.datasource.ComplicationDataSourceService
import androidx.wear.watchface.complications.datasource.ComplicationRequest
import androidx.wear.watchface.complications.datasource.ComplicationDataSourceUpdateRequester
import com.google.common.util.concurrent.Futures
import com.google.common.util.concurrent.ListenableFuture

/** A glance at the current link. Neither surface wakes the phone to fetch readings. */
class LinkTileService : TileService() {
    override fun onTileRequest(requestParams: RequestBuilders.TileRequest): ListenableFuture<TileBuilders.Tile> {
        val service = BridgeService.instance
        val battery = service?.battery ?: -1
        val open = ActionBuilders.LaunchAction.Builder().setAndroidActivity(ActionBuilders.AndroidActivity.Builder()
            .setPackageName(packageName).setClassName(MainActivity::class.java.name).build()).build()
        val clickable = ModifiersBuilders.Clickable.Builder().setId("open_link").setOnClick(open).build()
        val col = LayoutElementBuilders.Column.Builder().setModifiers(ModifiersBuilders.Modifiers.Builder()
            .setClickable(clickable).build())
        for (line in listOf("手錶連結", service?.stateText ?: "尚未連線",
            if (battery in 0..100) "iPhone 電量 $battery%" else "等待手機電量")) {
            col.addContent(LayoutElementBuilders.Text.Builder().setText(line).build())
        }
        val layout = LayoutElementBuilders.Layout.Builder().setRoot(col.build()).build()
        val timeline = TimelineBuilders.Timeline.Builder().addTimelineEntry(
            TimelineBuilders.TimelineEntry.Builder().setLayout(layout).build()).build()
        return Futures.immediateFuture(TileBuilders.Tile.Builder().setResourcesVersion("1").setTileTimeline(timeline).build())
    }

    override fun onTileResourcesRequest(requestParams: RequestBuilders.ResourcesRequest):
        ListenableFuture<ResourceBuilders.Resources> = Futures.immediateFuture(ResourceBuilders.Resources.Builder().setVersion("1").build())
}

class PhoneBatteryComplication : ComplicationDataSourceService() {
    override fun onComplicationRequest(request: ComplicationRequest, listener: ComplicationRequestListener) {
        listener.onComplicationData(data(BridgeService.instance?.battery ?: -1))
    }

    override fun getPreviewData(type: ComplicationType): ComplicationData? =
        if (type == ComplicationType.SHORT_TEXT) data(75) else null

    private fun data(battery: Int): ShortTextComplicationData {
        val label = if (battery in 0..100) "$battery%" else "—"
        fun text(value: String) = PlainComplicationText.Builder(value).build()
        val launch = PendingIntent.getActivity(this, 1, Intent(this, MainActivity::class.java),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        return ShortTextComplicationData.Builder(text(label), text("iPhone 電量 $label")).setTitle(text("iPhone"))
            .setTapAction(launch).build()
    }
}

internal fun refreshLinkSurfaces(ctx: Context) {
    TileService.getUpdater(ctx).requestUpdate(LinkTileService::class.java)
    ComplicationDataSourceUpdateRequester.create(ctx, ComponentName(ctx, PhoneBatteryComplication::class.java)).requestUpdateAll()
}
