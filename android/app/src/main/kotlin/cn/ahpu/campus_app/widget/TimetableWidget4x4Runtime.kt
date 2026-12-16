package cn.ahpu.campus_app.widget

import android.appwidget.AppWidgetManager
import android.content.Context
import android.os.Build
import android.util.SizeF
import android.widget.RemoteViews
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import androidx.glance.appwidget.ExperimentalGlanceRemoteViewsApi
import androidx.glance.appwidget.GlanceRemoteViews
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout

/** 4×4 今明课表的直接组合与推送入口；与 4×2 / 2×2 共用刷新队列与本地快照。 */
@OptIn(ExperimentalGlanceRemoteViewsApi::class)
internal object TimetableWidget4x4Runtime {
    fun render(context: Context, manager: AppWidgetManager, ids: IntArray) {
        if (ids.isEmpty()) return
        val app = context.applicationContext
        val snapshot = TimetableWidgetData.read(app)
        val hostMeasured = TimetableWidgetGeometry.isOriginOsHome(app) || TimetableWidgetGeometry.isHonorHome(app)
        for (id in ids) {
            val options = manager.getAppWidgetOptions(id)
            val portrait = SizeF(
                options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH).toFloat(),
                options.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT).toFloat(),
            )
            val landscape = SizeF(
                options.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH).toFloat(),
                options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT).toFloat(),
            )
            val views = runBlocking {
                withTimeout(5_000L) {
                    suspend fun compose(size: SizeF): RemoteViews = GlanceRemoteViews().compose(
                        app,
                        DpSize(size.width.dp, size.height.dp),
                        appWidgetOptions = options,
                    ) { TimetableWidget4x4Content(snapshot) }.remoteViews
                    if (hostMeasured) {
                        compose(portrait)
                    } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                        val sizes = options.getParcelableArrayList<SizeF>(AppWidgetManager.OPTION_APPWIDGET_SIZES)
                            .orEmpty().distinct()
                        val exact = sizes.ifEmpty { listOf(portrait, landscape).distinct() }
                        val layouts = linkedMapOf<SizeF, RemoteViews>()
                        for (size in exact) layouts[size] = compose(size)
                        RemoteViews(layouts)
                    } else {
                        RemoteViews(compose(landscape), compose(portrait))
                    }
                }
            }
            manager.updateAppWidget(id, views)
        }
    }
}
