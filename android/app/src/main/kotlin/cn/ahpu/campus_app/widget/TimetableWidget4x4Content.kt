package cn.ahpu.campus_app.widget

import android.content.Context
import android.content.res.Configuration
import android.os.Build
import android.widget.RemoteViews
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.graphics.ColorUtils
import androidx.glance.ColorFilter
import androidx.glance.GlanceModifier
import androidx.glance.ImageProvider
import androidx.glance.LocalContext
import androidx.glance.LocalSize
import androidx.glance.action.clickable
import androidx.glance.appwidget.AndroidRemoteViews
import androidx.glance.appwidget.action.actionStartActivity
import androidx.glance.appwidget.appWidgetBackground
import androidx.glance.appwidget.cornerRadius
import androidx.glance.background
import androidx.glance.layout.Alignment
import androidx.glance.layout.Box
import androidx.glance.layout.Column
import androidx.glance.layout.Row
import androidx.glance.layout.Spacer
import androidx.glance.layout.fillMaxHeight
import androidx.glance.layout.fillMaxSize
import androidx.glance.layout.fillMaxWidth
import androidx.glance.layout.height
import androidx.glance.layout.padding
import androidx.glance.layout.width
import androidx.glance.semantics.contentDescription
import androidx.glance.semantics.semantics
import androidx.glance.text.FontFamily
import androidx.glance.text.Text
import androidx.glance.text.TextAlign
import androidx.glance.text.TextStyle
import androidx.glance.unit.ColorProvider
import cn.ahpu.campus_app.NotifyStore
import cn.ahpu.campus_app.R
import java.util.Calendar

private val LocalDualWidgetTheme = staticCompositionLocalOf<WidgetTheme?> { null }

/** 4×4 今明课表：左右两栏并排展示今天与明天课程，并克制融入双校区天气信息。 */
@Composable
internal fun TimetableWidget4x4Content(data: WidgetSnapshot) {
    val context = LocalContext.current
    val originOs = TimetableWidgetGeometry.isOriginOsHome(context)
    val honorHome = TimetableWidgetGeometry.isHonorHome(context)
    val cacheWarning = if (data.state == "loadFailed" && data.usable) "更新失败，请打开课表刷新" else ""
    val bgTint = data.widgetTheme?.let {
        ColorFilter.tint(androidx.glance.color.ColorProvider(Color(it.bgLight), Color(it.bgDark)))
    }
    val surface = GlanceModifier.appWidgetBackground()
        .background(ImageProvider(R.drawable.wg_bg), colorFilter = bgTint)
        .cornerRadius(20.dp)
        .clickable(actionStartActivity(NotifyStore.widgetLaunchIntent(context)))
        .then(
            if (cacheWarning.isNotEmpty()) GlanceModifier.semantics { contentDescription = cacheWarning }
            else GlanceModifier,
        )

    CompositionLocalProvider(LocalDualWidgetTheme provides data.widgetTheme) {
        if (honorHome) {
            val views = RemoteViews(context.packageName, R.layout.widget_square_container)
            AndroidRemoteViews(views, R.id.wg_square_content, GlanceModifier.fillMaxSize()) {
                DualTimetableCard(data, surface)
            }
        } else if (originOs) {
            DualTimetableCard(data, surface)
        } else {
            val hostSize = LocalSize.current
            Box(GlanceModifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                DualTimetableCard(
                    data,
                    GlanceModifier.width(hostSize.width).height(hostSize.height).then(surface),
                )
            }
        }
    }
}

@Composable
private fun DualTimetableCard(data: WidgetSnapshot, surface: GlanceModifier) {
    val context = LocalContext.current
    val openToday = actionStartActivity(NotifyStore.widgetLaunchIntent(context, NotifyStore.ROUTE_TIMETABLE))
    val openTomorrow = actionStartActivity(
        NotifyStore.widgetLaunchIntent(context, "${NotifyStore.ROUTE_TIMETABLE}?focus=tomorrow"),
    )

    val todayCal = Calendar.getInstance().apply { timeInMillis = data.now }
    val tomorrowCal = Calendar.getInstance().apply {
        timeInMillis = data.now
        add(Calendar.DAY_OF_MONTH, 1)
    }
    val todayKey = NotifyStore.today(data.now)
    val tomorrowKey = NotifyStore.today(tomorrowCal.timeInMillis)
    val todayDay = data.today
    val tomorrowDay = data.tomorrowDay
    val weather = data.weather
    val advisory = weather?.advisoryFor(todayKey, tomorrowKey)

    val todayHeader = dualDateHeader("今天", todayCal, todayDay?.week)
    val tomorrowHeader = dualDateHeader("明天", tomorrowCal, tomorrowDay?.week)
    val todayWeatherTag = weather?.todayTag(data.now)
    val tomorrowWeatherTag = weather?.dayTag(tomorrowKey)
    val todayPrecip = weather?.isTodayPrecip(todayKey) == true
    val tomorrowPrecip = weather?.days?.get(tomorrowKey)?.precip == true

    Column(GlanceModifier.fillMaxSize().then(surface).padding(10.dp)) {
        if (!data.usable) {
            Column(
                GlanceModifier.fillMaxWidth().defaultWeight(),
                verticalAlignment = Alignment.CenterVertically,
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                DualLabel(data.statusTitle, 15f, R.color.wg_t1, medium = true, lines = 2, align = TextAlign.Center)
                Spacer(GlanceModifier.height(6.dp))
                DualLabel(data.statusDetail, 11f, R.color.wg_t3, lines = 2, align = TextAlign.Center)
                Spacer(GlanceModifier.height(12.dp))
                Box(
                    GlanceModifier.height(40.dp).background(ImageProvider(R.drawable.wg_button))
                        .clickable(openToday).padding(horizontal = 16.dp),
                    contentAlignment = Alignment.Center,
                ) {
                    DualLabel(
                        if (data.state == "loadFailed") "打开课表重试" else "打开 App",
                        12f,
                        R.color.wg_on_acc,
                    )
                }
            }
        } else {
            val maxItems = if (advisory != null) 4 else 5
            val todayAll = todayDay?.courses.orEmpty()
            val todayShown = selectDualCourses(todayAll, data.now, isToday = true, limit = maxItems)
            val tomorrowAll = tomorrowDay?.courses.orEmpty()
            val tomorrowShown = selectDualCourses(tomorrowAll, data.now, isToday = false, limit = maxItems)

            Row(GlanceModifier.fillMaxWidth().defaultWeight(), verticalAlignment = Alignment.Top) {
                DayColumn(
                    header = todayHeader,
                    weatherTag = todayWeatherTag,
                    weatherAccent = todayPrecip,
                    courses = todayShown,
                    totalCount = todayAll.size,
                    data = data,
                    isToday = true,
                    modifier = GlanceModifier.defaultWeight().fillMaxHeight().clickable(openToday),
                )
                Spacer(GlanceModifier.width(6.dp))
                Box(
                    GlanceModifier.width(1.dp).fillMaxHeight()
                        .padding(vertical = 3.dp)
                        .background(dualWidgetColor(context, R.color.wg_divider, LocalDualWidgetTheme.current)),
                ) {}
                Spacer(GlanceModifier.width(6.dp))
                DayColumn(
                    header = tomorrowHeader,
                    weatherTag = tomorrowWeatherTag,
                    weatherAccent = tomorrowPrecip,
                    courses = tomorrowShown,
                    totalCount = tomorrowAll.size,
                    data = data,
                    isToday = false,
                    modifier = GlanceModifier.defaultWeight().fillMaxHeight().clickable(openTomorrow),
                )
            }
            if (advisory != null) {
                Spacer(GlanceModifier.height(5.dp))
                Box(
                    GlanceModifier.fillMaxWidth().height(1.dp)
                        .background(dualWidgetColor(context, R.color.wg_divider, LocalDualWidgetTheme.current)),
                ) {}
                Spacer(GlanceModifier.height(4.dp))
                DualLabel(
                    text = advisory.first,
                    size = 10f,
                    color = if (advisory.second) R.color.wg_brk_text else R.color.wg_acc,
                    lines = 1,
                )
            }
        }
    }
}

@Composable
private fun DayColumn(
    header: String,
    weatherTag: String?,
    weatherAccent: Boolean,
    courses: List<WidgetCourse>,
    totalCount: Int,
    data: WidgetSnapshot,
    isToday: Boolean,
    modifier: GlanceModifier,
) {
    val hidden = totalCount - courses.size
    Column(modifier) {
        Row(GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            DualLabel(header, 11f, R.color.wg_t1, medium = true, lines = 1, modifier = GlanceModifier.defaultWeight())
            if (data.preferences.showCount && hidden > 0) {
                DualLabel("+$hidden", 9.5f, R.color.wg_link, lines = 1, modifier = GlanceModifier.padding(start = 3.dp))
            }
        }
        if (!weatherTag.isNullOrBlank()) {
            Spacer(GlanceModifier.height(1.dp))
            DualLabel(
                weatherTag,
                9.5f,
                if (weatherAccent) R.color.wg_acc else R.color.wg_t3,
                lines = 1,
            )
        }
        Spacer(GlanceModifier.height(5.dp))
        if (courses.isEmpty()) {
            Box(
                GlanceModifier.fillMaxWidth().defaultWeight(),
                contentAlignment = Alignment.Center,
            ) {
                DualLabel("无课程", 12f, R.color.wg_t3, align = TextAlign.Center)
            }
        } else {
            val compact = courses.size >= 4
            Column(GlanceModifier.fillMaxWidth().defaultWeight()) {
                courses.forEachIndexed { index, course ->
                    if (index > 0) Spacer(GlanceModifier.height(if (compact) 3.dp else 5.dp))
                    DualCourseCard(
                        course = course,
                        ended = isToday && course.end <= data.now,
                        ongoing = isToday && course.start <= data.now && course.end > data.now,
                        compact = compact,
                    )
                }
            }
        }
    }
}

@Composable
private fun DualCourseCard(
    course: WidgetCourse,
    ended: Boolean,
    ongoing: Boolean,
    compact: Boolean,
) {
    val context = LocalContext.current
    val chipTint = dualChipTint(LocalDualWidgetTheme.current)
    val timeText = listOf(course.nodes, course.timeRange).filter { it.isNotBlank() }.joinToString(" · ")
    val roomTeacher = listOf(course.location, course.teacher).filter { it.isNotBlank() }.joinToString(" · ")
    val compactSub = listOf(course.timeRange, course.location.ifBlank { course.teacher })
        .filter { it.isNotBlank() }.joinToString(" · ")
    val desc = listOf(course.displayName, timeText, roomTeacher).filter { it.isNotBlank() }.joinToString("，")

    Box(
        GlanceModifier.fillMaxWidth()
            .background(ImageProvider(R.drawable.wg_chip), colorFilter = chipTint)
            .padding(horizontal = 6.dp, vertical = if (compact) 3.dp else 4.dp)
            .semantics { contentDescription = desc },
        contentAlignment = Alignment.CenterStart,
    ) {
        AndroidRemoteViews(
            dualCourseBarViews(context, course, ended),
            R.id.wg_course_content,
            GlanceModifier.fillMaxWidth(),
        ) {
            Column(GlanceModifier.fillMaxWidth()) {
                DualLabel(
                    text = course.displayName,
                    size = if (compact) 11f else 12f,
                    color = if (ended) R.color.wg_t3 else if (ongoing) R.color.wg_acc else R.color.wg_t1,
                    medium = !ended,
                    lines = 1,
                )
                if (compact) {
                    if (compactSub.isNotBlank()) {
                        Spacer(GlanceModifier.height(1.dp))
                        DualLabel(compactSub, 9.5f, R.color.wg_t3, lines = 1)
                    }
                } else {
                    if (timeText.isNotBlank()) {
                        Spacer(GlanceModifier.height(1.dp))
                        DualLabel(timeText, 9.5f, R.color.wg_t3, lines = 1)
                    }
                    if (roomTeacher.isNotBlank()) {
                        Spacer(GlanceModifier.height(1.dp))
                        DualLabel(roomTeacher, 9.5f, R.color.wg_t3, lines = 1)
                    }
                }
            }
        }
    }
}

private fun selectDualCourses(
    courses: List<WidgetCourse>,
    now: Long,
    isToday: Boolean,
    limit: Int,
): List<WidgetCourse> {
    if (courses.size <= limit) return courses
    if (!isToday) return courses.take(limit)
    val upcoming = courses.filter { it.end > now }
    return if (upcoming.isNotEmpty()) upcoming.take(limit) else courses.takeLast(limit)
}

private fun dualDateHeader(prefix: String, cal: Calendar, week: Int?): String {
    val weekdays = listOf("周日", "周一", "周二", "周三", "周四", "周五", "周六")
    val month = cal.get(Calendar.MONTH) + 1
    val day = cal.get(Calendar.DAY_OF_MONTH)
    val wd = weekdays[cal.get(Calendar.DAY_OF_WEEK) - 1]
    val weekPart = if (week != null && week > 0) " 第${week}周" else ""
    return "$prefix $month.$day $wd$weekPart"
}

private fun dualCourseBarViews(context: Context, course: WidgetCourse, ended: Boolean): RemoteViews {
    val colors = dualCourseColor(context, course, ended)
    return RemoteViews(context.packageName, R.layout.widget_course_content).apply {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            setColorInt(
                R.id.wg_course_bar,
                "setColorFilter",
                colors.getColor(dualThemeContext(context, false)).toArgb(),
                colors.getColor(dualThemeContext(context, true)).toArgb(),
            )
        } else {
            setInt(R.id.wg_course_bar, "setColorFilter", colors.getColor(context).toArgb())
        }
    }
}

private fun dualChipTint(theme: WidgetTheme?): ColorFilter? = theme?.let {
    ColorFilter.tint(
        androidx.glance.color.ColorProvider(
            Color(dualChipColor(it.bgLight, night = false)),
            Color(dualChipColor(it.bgDark, night = true)),
        ),
    )
}

private fun dualChipColor(background: Int, night: Boolean): Int {
    val opaque = ColorUtils.setAlphaComponent(background, 255)
    val darkSurface = ColorUtils.calculateLuminance(opaque) < 0.35
    val (overlay, ratio) = when {
        !darkSurface -> 0xFFFFFFFF.toInt() to 0x7A / 255f
        night -> 0xFF32353E.toInt() to 0x4D / 255f
        else -> 0xFFFFFFFF.toInt() to 0x3D / 255f
    }
    return ColorUtils.blendARGB(opaque, overlay, ratio)
}

@Composable
private fun DualLabel(
    text: String,
    size: Float,
    color: Int,
    modifier: GlanceModifier = GlanceModifier,
    medium: Boolean = false,
    lines: Int = 1,
    align: TextAlign = TextAlign.Start,
) {
    Text(
        text,
        modifier,
        style = TextStyle(
            color = dualWidgetColor(LocalContext.current, color, LocalDualWidgetTheme.current),
            fontSize = size.sp,
            fontFamily = FontFamily(if (medium) "sans-serif-medium" else "sans-serif"),
            textAlign = align,
        ),
        maxLines = lines,
    )
}

private fun dualWidgetColor(context: Context, resource: Int, theme: WidgetTheme? = null): ColorProvider {
    fun resolve(night: Boolean): Color {
        if (theme != null) {
            val bg = if (night) theme.bgDark else theme.bgLight
            val darkSurface = ColorUtils.calculateLuminance(bg) < 0.35
            return when (resource) {
                R.color.wg_t1 -> if (darkSurface) Color(0xFFF2F3F5) else Color(0xFF171A1F)
                R.color.wg_t2 -> if (darkSurface) Color(0xFFC8CBD2) else Color(0xFF4A4F66)
                R.color.wg_t3 -> if (darkSurface) Color(0xFFAAB1C1) else Color(0xFF5F6675)
                R.color.wg_divider -> if (darkSurface) Color(0x26FFFFFF) else Color(0x1F000000)
                R.color.wg_weekday -> if (darkSurface) Color(0xFF8ECAFF) else Color(0xFF005CAF)
                R.color.wg_link -> if (darkSurface) Color(0xFF8ECAFF) else Color(0xFF005CAF)
                else -> Color(dualThemeContext(context, night).getColor(resource))
            }
        }
        return Color(dualThemeContext(context, night).getColor(resource))
    }
    return androidx.glance.color.ColorProvider(resolve(false), resolve(true))
}

private fun dualThemeContext(context: Context, night: Boolean): Context {
    val configuration = Configuration(context.resources.configuration).apply {
        uiMode = (uiMode and Configuration.UI_MODE_NIGHT_MASK.inv()) or
            if (night) Configuration.UI_MODE_NIGHT_YES else Configuration.UI_MODE_NIGHT_NO
    }
    return context.createConfigurationContext(configuration)
}

private fun dualCourseColor(context: Context, course: WidgetCourse, ended: Boolean): ColorProvider {
    fun color(night: Boolean): Color {
        val themed = dualThemeContext(context, night)
        if (ended) return Color(themed.getColor(R.color.wg_divider))
        val raw = if (night) course.darkColor else course.lightColor
        val initial = if (raw != 0) ColorUtils.setAlphaComponent(raw, 255) else themed.getColor(R.color.wg_acc)
        val target = themed.getColor(R.color.wg_t1)
        for (step in 0..10) {
            val value = ColorUtils.blendARGB(initial, target, step / 10f)
            if (minOf(
                    ColorUtils.calculateContrast(value, themed.getColor(R.color.wg_bg)),
                    ColorUtils.calculateContrast(value, themed.getColor(R.color.wg_chip)),
                ) >= 3.0
            ) return Color(value)
        }
        return Color(target)
    }
    return androidx.glance.color.ColorProvider(color(false), color(true))
}
