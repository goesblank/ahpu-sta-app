package cn.ahpu.campus_app.widget

import android.content.Context
import cn.ahpu.campus_app.NotifyStore
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Locale

/** 小组件中的安排类型；旧 payload 缺字段或未知值时按普通课程处理。 */
internal enum class WidgetItemKind(val label: String) {
    COURSE(""),
    EXAM("考试"),
    SCHEDULE("日程");

    companion object {
        fun parse(raw: String): WidgetItemKind = when (raw.trim().lowercase(Locale.US)) {
            "exam" -> EXAM
            // `other` 兼容直接使用 Flutter ScheduleKind.name 的过渡 payload。
            "schedule", "other" -> SCHEDULE
            else -> COURSE
        }
    }
}

/** 两种数据窗口统一执行教务有效期校验，旧 payload 未标来源时按教务处理。 */
internal class WidgetSourceStatus(root: JSONObject, now: Long) {
    private val expiresAt = root.optLong("jwxtExpiresAt").takeIf { it > 0 }
        ?: root.optLong("lastSyncedAt").takeIf { it > 0 }?.plus(JWXT_VALIDITY_MS)
    private val expired = expiresAt != null && now >= expiresAt
    private val rawReason = if (root.isNull("reason")) "" else root.optString("reason")
    private val jwxtUnavailable = rawReason == "jwxtUnbound" || rawReason == "jwxtExpired"
    private val hideJwxt = expired || jwxtUnavailable
    val hasIndependentLocalData = root.optBoolean("hasIndependentLocalData", false)
    val state = root.optString("state", "needsUpdate").let { rawState ->
        when {
            hideJwxt && !hasIndependentLocalData -> "needsUpdate"
            hideJwxt && (rawState == "loadFailed" || jwxtUnavailable) -> "ok"
            else -> rawState
        }
    }
    val reason = when {
        state != "needsUpdate" -> ""
        rawReason.isNotEmpty() -> rawReason
        expired -> "jwxtExpired"
        else -> ""
    }
    val jwxtExpiresAt = expiresAt?.takeUnless { hideJwxt }

    fun isVisible(item: JSONObject): Boolean = !hideJwxt || item.optString("origin") == "local"

    private companion object {
        const val JWXT_VALIDITY_MS = 7L * 24 * 60 * 60 * 1000
    }
}

/** Flutter 数据窗口中的一项课程、考试或日程；墙上时间每次读取都按当前时区解析。 */
internal data class WidgetCourse(
    val name: String,
    val kind: WidgetItemKind,
    val location: String,
    val teacher: String,
    val nodes: String,
    val start: Long,
    val end: Long,
    val lightColor: Int,
    val darkColor: Int,
) {
    /** 类型前置，紧凑布局省略末尾时仍能区分考试、日程与课程。 */
    val displayName: String get() = when {
        kind.label.isEmpty() -> name
        name.isEmpty() -> kind.label
        else -> "${kind.label} · $name"
    }
    val startLabel: String get() = if (kind == WidgetItemKind.COURSE) "上课" else "开始"
    val endLabel: String get() = if (kind == WidgetItemKind.COURSE) "下课" else "结束"
    val timeRange: String get() = "${widgetTime(start)}–${widgetTime(end)}"
}

/** 对应一个日期的完整数据，以及公共课表接口注入的明日首节。 */
internal data class WidgetDay(
    val date: String,
    val courses: List<WidgetCourse>,
    val tomorrowFirst: WidgetCourse?,
    val week: Int? = null,
)

/** 单日校园天气精简摘要（仅由 Dart 端在开启天气开关时注入）。 */
internal data class WidgetWeatherDay(
    val label: String,
    val minTemp: Int,
    val maxTemp: Int,
    val rainProb: Int,
    val precip: Boolean,
    val severe: Boolean,
    val advisory: String,
)

/** 桌面小组件轻量天气快照（过期 36 小时后自动静默隐藏）。 */
internal data class WidgetWeather(
    val campus: String,
    val fetchedAt: Long,
    val currentTemp: Int,
    val currentLabel: String,
    val currentPrecip: Boolean,
    val currentSevere: Boolean,
    val days: Map<String, WidgetWeatherDay>,
) {
    /** 优先展示 6 小时内实况温度天气，否则回落到当日预报温度区间。 */
    fun todayTag(now: Long): String? {
        val todayKey = NotifyStore.today(now)
        val fresh = fetchedAt > 0L && now - fetchedAt <= 6L * 60 * 60 * 1000L
        if (fresh && currentLabel.isNotBlank()) return "$currentLabel ${currentTemp}°"
        return dayTag(todayKey)
    }

    /** 4×2 / 4×6 顶栏使用的极简实况或当日天气标签。 */
    fun compactTodayTag(now: Long): String? {
        val todayKey = NotifyStore.today(now)
        val fresh = fetchedAt > 0L && now - fetchedAt <= 6L * 60 * 60 * 1000L
        if (fresh && currentLabel.isNotBlank()) return "$currentLabel ${currentTemp}°"
        val day = days[todayKey] ?: return null
        return if (day.label.isNotBlank()) "${day.label} ${day.minTemp}~${day.maxTemp}°" else null
    }

    /** 指定自然日的轻量天气标签（如「晴 6~17°」）。 */
    fun dayTag(dateKey: String): String? {
        val day = days[dateKey] ?: return null
        if (day.label.isBlank()) return null
        return "${day.label} ${day.minTemp}~${day.maxTemp}°"
    }

    /** 4×2 双栏顶栏用的超紧凑单日天气标签（如「晴 17°」），节省横向空间。 */
    fun ultraCompactDayTag(dateKey: String): String? {
        val day = days[dateKey] ?: return null
        if (day.label.isBlank()) return null
        return "${day.label} ${day.maxTemp}°"
    }

    fun isTodayPrecip(todayKey: String): Boolean =
        currentPrecip || days[todayKey]?.precip == true

    /** 仅在今明存在异常天气时返回单行出行提示与严重标记；晴好天气返回 null。 */
    fun advisoryFor(todayKey: String, tomorrowKey: String): Pair<String, Boolean>? {
        val todayDay = days[todayKey]
        if (todayDay != null && todayDay.advisory.isNotBlank()) {
            return todayDay.advisory to todayDay.severe
        }
        val tomorrowDay = days[tomorrowKey]
        if (tomorrowDay != null && tomorrowDay.advisory.isNotBlank()) {
            return tomorrowDay.advisory to tomorrowDay.severe
        }
        return null
    }
}

/** 随色卡或自定义背景同步给 2×2 / 4×2 桌面的卡片背景颜色。 */
internal data class WidgetTheme(
    val bgLight: Int,
    val bgDark: Int,
)

/** 原生展示使用的设置；隐藏的字段在解析入口再次过滤。 */
internal data class WidgetPreferences(
    val courseCount: Int = 2,
    val showCount: Boolean = true,
    val showLocation: Boolean = true,
    val showTeacher: Boolean = true,
    val showPeriod: Boolean = true,
    val wideDual: Boolean = true,
)

/** 一次渲染的不可变快照，确保课表、倒计时和日期使用同一个时刻。 */
internal data class WidgetSnapshot(
    val now: Long,
    val preferences: WidgetPreferences = WidgetPreferences(),
    val days: List<WidgetDay> = emptyList(),
    val state: String = "needsUpdate",
    val hasCache: Boolean = false,
    val reason: String = "",
    val jwxtExpiresAt: Long? = null,
    val widgetTheme: WidgetTheme? = null,
    val weather: WidgetWeather? = null,
) {
    val today: WidgetDay? get() = days.firstOrNull { it.date == NotifyStore.today(now) }
    val tomorrowDay: WidgetDay? get() {
        val date = Calendar.getInstance().apply {
            timeInMillis = now
            add(Calendar.DAY_OF_MONTH, 1)
        }.timeInMillis
        return days.firstOrNull { it.date == NotifyStore.today(date) }
    }
    val pending: List<WidgetCourse> get() = today?.courses.orEmpty().filter { it.end > now }
    val usable: Boolean get() = today != null && (state == "ok" || state == "loadFailed" && hasCache)
    val tomorrow: WidgetCourse? get() {
        val date = Calendar.getInstance().apply {
            timeInMillis = now
            add(Calendar.DAY_OF_MONTH, 1)
        }.timeInMillis
        return today?.tomorrowFirst?.takeIf { NotifyStore.today(it.start) == NotifyStore.today(date) }
    }
    val statusDetail: String get() = when {
        reason == "jwxtUnbound" -> "打开 App 登录并同步"
        state == "loadFailed" -> "网络异常，请打开课表重试"
        else -> "打开 App 查看课表"
    }
    val statusTitle: String get() = when {
        !usable && state == "loadFailed" -> "课表加载失败"
        !usable -> "课表需要更新"
        today?.courses.isNullOrEmpty() -> "今天没有安排"
        today?.courses.orEmpty().all { it.kind == WidgetItemKind.COURSE } -> "今天的课上完了"
        else -> "今天的安排已结束"
    }
}

internal fun widgetTime(time: Long): String = SimpleDateFormat("HH:mm", Locale.US).format(time)

/** 只读取现有桥接存储，为每次直接组合提供不可变快照。 */
internal object TimetableWidgetData {
    fun read(context: Context, now: Long = System.currentTimeMillis()): WidgetSnapshot = try {
        parse(NotifyStore.prefs(context).getString(NotifyStore.KEY_WIDGET, null), now)
    } catch (_: Exception) {
        WidgetSnapshot(now)
    }

    fun parse(json: String?, now: Long): WidgetSnapshot {
        if (json.isNullOrBlank()) return WidgetSnapshot(now)
        return try {
            val root = JSONObject(json)
            val source = WidgetSourceStatus(root, now)
            val p = root.optJSONObject("prefs") ?: JSONObject()
            val preferences = WidgetPreferences(
                courseCount = p.optInt("courseCount", 2).takeIf { it in 1..3 } ?: 2,
                showCount = p.optBoolean("showCount", true),
                showLocation = p.optBoolean("showLocation", true),
                showTeacher = p.optBoolean("showTeacher", true),
                showPeriod = p.optBoolean("showPeriod", true),
                wideDual = p.optBoolean("wideDual", true),
            )
            fun course(o: JSONObject?): WidgetCourse? {
                if (o == null || !source.isVisible(o)) return null
                val start = NotifyStore.parseLocal(o.optString("start")) ?: return null
                val end = NotifyStore.parseLocal(o.optString("end")) ?: return null
                if (end <= start) return null
                fun text(key: String) = if (o.isNull(key)) "" else o.optString(key).trim()
                return WidgetCourse(
                    name = text("name"),
                    kind = WidgetItemKind.parse(text("kind")),
                    location = if (preferences.showLocation) text("location") else "",
                    teacher = if (preferences.showTeacher) text("teacherFirst") else "",
                    nodes = if (preferences.showPeriod) text("nodes") else "",
                    start = start, end = end,
                    lightColor = o.optLong("color", 0).toInt(),
                    darkColor = o.optLong("colorDark", 0).toInt(),
                )
            }
            val array = root.optJSONArray("days")
            val days = buildList {
                for (index in 0 until (array?.length() ?: 0)) {
                    val day = array?.optJSONObject(index) ?: continue
                    val items = day.optJSONArray("items")
                    val courses = buildList {
                        for (item in 0 until (items?.length() ?: 0)) {
                            course(items?.optJSONObject(item))?.let { add(it) }
                        }
                    }.sortedBy { it.start }
                    // 显式 null 表示明天没有安排，不能回退到旧的顶层注入值。
                    val tomorrow = if (day.has("tomorrowFirst")) day.optJSONObject("tomorrowFirst")
                        else root.optJSONObject("tomorrowFirst")
                    val first = if (tomorrow != null && !source.isVisible(tomorrow))
                        course(day.optJSONObject("localTomorrowFirst")) else course(tomorrow)
                    val weekNum = day.optInt("week", 0).takeIf { it > 0 }
                    add(WidgetDay(day.optString("date"), courses, first, weekNum))
                }
            }
            val themeObj = root.optJSONObject("widgetTheme")
            val widgetTheme = themeObj?.let { t ->
                val top = t.optLong("bgLight", 0).toInt()
                val end = t.optLong("bgLightEnd", 0).toInt()
                val dark = t.optLong("bgDark", 0).toInt()
                if (top != 0 && dark != 0) {
                    val light = if (end != 0) {
                        androidx.core.graphics.ColorUtils.blendARGB(top, end, 0.45f)
                    } else {
                        top
                    }
                    WidgetTheme(bgLight = light, bgDark = dark)
                } else {
                    null
                }
            }
            val weather = parseWeather(root.optJSONObject("weather"), now)
            WidgetSnapshot(
                now = now,
                preferences = preferences,
                days = days,
                state = source.state,
                hasCache = root.optBoolean("hasCache", false),
                reason = source.reason,
                jwxtExpiresAt = source.jwxtExpiresAt,
                widgetTheme = widgetTheme,
                weather = weather,
            )
        } catch (_: Exception) {
            WidgetSnapshot(now)
        }
    }

    internal fun parseWeather(obj: JSONObject?, now: Long): WidgetWeather? {
        if (obj == null) return null
        val fetchedAt = obj.optLong("fetchedAt", 0L)
        if (fetchedAt > 0L && now - fetchedAt > WEATHER_STALE_MS) return null
        val daysObj = obj.optJSONObject("days")
        val days = buildMap<String, WidgetWeatherDay> {
            val keys = daysObj?.keys() ?: return@buildMap
            while (keys.hasNext()) {
                val dateKey = keys.next()
                val d = daysObj.optJSONObject(dateKey) ?: continue
                put(
                    dateKey,
                    WidgetWeatherDay(
                        label = d.optString("label", "").trim(),
                        minTemp = d.optInt("minTemp", 0),
                        maxTemp = d.optInt("maxTemp", 0),
                        rainProb = d.optInt("rainProb", 0),
                        precip = d.optBoolean("precip", false),
                        severe = d.optBoolean("severe", false),
                        advisory = d.optString("advisory", "").trim(),
                    ),
                )
            }
        }
        val currentLabel = obj.optString("currentLabel", "").trim()
        if (currentLabel.isEmpty() && days.isEmpty()) return null
        return WidgetWeather(
            campus = obj.optString("campus", "").trim(),
            fetchedAt = fetchedAt,
            currentTemp = obj.optInt("currentTemp", 0),
            currentLabel = currentLabel,
            currentPrecip = obj.optBoolean("currentPrecip", false),
            currentSevere = obj.optBoolean("currentSevere", false),
            days = days,
        )
    }

    private const val WEATHER_STALE_MS = 36L * 60 * 60 * 1000L

}
