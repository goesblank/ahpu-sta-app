package cn.ahpu.campus_app

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Bundle
import cn.ahpu.campus_app.widget.TimetableWidget4x4Runtime
import cn.ahpu.campus_app.widget.TimetableWidgetUpdates

/** 4×4 今明课表（左右并排显示今天与明天课程及轻量天气联动）。 */
class TimetableWidget4x4Provider : AppWidgetProvider() {
    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            TimetableWidgetUpdates.ACTION_REFRESH -> {
                val manager = AppWidgetManager.getInstance(context)
                update(context, manager, manager.getAppWidgetIds(ComponentName(context, javaClass)), "refresh4x4")
            }
            else -> super.onReceive(context, intent)
        }
    }

    override fun onUpdate(context: Context, manager: AppWidgetManager, appWidgetIds: IntArray) {
        update(context, manager, appWidgetIds, "update4x4")
    }

    override fun onAppWidgetOptionsChanged(context: Context, manager: AppWidgetManager, id: Int, options: Bundle) {
        update(context, manager, intArrayOf(id), "resize4x4")
    }

    override fun onDisabled(context: Context) {
        val pending = goAsync()
        TimetableNativeWork.background(context, "widget.disabled4x4", "widget_broadcast_failed", pending::finish) {
            TimetableWidgetUpdates.schedule(context)
        }
    }

    private fun update(context: Context, manager: AppWidgetManager, ids: IntArray, stage: String) {
        val pending = goAsync()
        val app = context.applicationContext
        TimetableNativeWork.background(app, "widget.$stage", "widget_broadcast_failed", pending::finish) {
            TimetableWidget4x4Runtime.render(app, manager, ids)
            TimetableWidgetUpdates.schedule(app)
        }
    }
}
