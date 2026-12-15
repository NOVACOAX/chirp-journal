package com.magpiethebrand.journal

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.net.Uri
import android.view.View
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import java.text.ParseException
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale
import kotlin.math.roundToInt

/**
 * What both Chirp widgets share. The app saves `clip_day`, `written_day` and
 * `streak_plan` (lib/services/home_widget_sync.dart); nothing from an entry
 * is in them. The iPhone widgets read the same three (ios/ChirpWidgets).
 */
internal object ChirpWidgets {

    private fun format() = SimpleDateFormat("yyyy-MM-dd", Locale.US)

    private fun today(): String = format().format(Date())

    /** The app saves a day, so the tick and flame only count on that day. */
    fun clipDone(data: SharedPreferences) = data.getString("clip_day", "") == today()

    fun written(data: SharedPreferences) = data.getString("written_day", "") == today()

    /**
     * Today's streak from "2026-12-15:8,8,0": the number for that day and
     * the ones after it. Null when signed out.
     */
    fun streak(data: SharedPreferences): Int? {
        val parts = data.getString("streak_plan", "").orEmpty().split(":")
        if (parts.size != 2) return null
        val counts = parts[1].split(",").mapNotNull { it.toIntOrNull() }
        if (counts.isEmpty()) return null
        val first = try {
            format().parse(parts[0])
        } catch (e: ParseException) {
            null
        } ?: return null
        val now = format().parse(today()) ?: return null
        // * Rounded: a day is 23 or 25 hours when the clocks change.
        val days = ((now.time - first.time) / 86_400_000.0).roundToInt()
        return counts[days.coerceIn(0, counts.size - 1)]
    }

    /** Fills the flame and number, or hides them when signed out. */
    fun showStreak(context: Context, views: RemoteViews, data: SharedPreferences, unit: Boolean): String? {
        val streak = streak(data)
        views.setViewVisibility(R.id.streak, if (streak == null) View.GONE else View.VISIBLE)
        if (streak == null) return null
        val written = written(data)
        views.setImageViewResource(
            R.id.streak_flame,
            if (written) R.drawable.widget_ic_flame else R.drawable.widget_ic_flame_outline,
        )
        val days = context.resources.getQuantityString(R.plurals.widget_days, streak, streak)
        views.setTextViewText(R.id.streak_count, if (unit) days else "$streak")
        val says = context.getString(
            if (written) R.string.widget_streak_written else R.string.widget_streak_unwritten,
            days,
        )
        views.setContentDescription(R.id.streak, says)
        return says
    }

    fun open(context: Context, action: String): PendingIntent = HomeWidgetLaunchIntent.getActivity(
        context,
        MainActivity::class.java,
        Uri.parse("chirp://action/$action"),
    )

    /**
     * Redraws every [widget] just after midnight, so the tick and streak are
     * right even if Chirp isn't opened. Inexact: a few minutes late is fine.
     */
    fun wakeAtMidnight(context: Context, widget: Class<out AppWidgetProvider>, request: Int) {
        val ids = AppWidgetManager.getInstance(context).getAppWidgetIds(ComponentName(context, widget))
        val intent = Intent(context, widget).apply {
            action = AppWidgetManager.ACTION_APPWIDGET_UPDATE
            putExtra(AppWidgetManager.EXTRA_APPWIDGET_IDS, ids)
        }
        val pending = PendingIntent.getBroadcast(
            context,
            request,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val alarms = context.getSystemService(AlarmManager::class.java) ?: return
        if (ids.isEmpty()) {
            alarms.cancel(pending)
            return
        }
        val next = Calendar.getInstance().apply {
            add(Calendar.DAY_OF_YEAR, 1)
            set(Calendar.HOUR_OF_DAY, 0)
            set(Calendar.MINUTE, 1)
            set(Calendar.SECOND, 0)
            set(Calendar.MILLISECOND, 0)
        }
        alarms.set(AlarmManager.RTC, next.timeInMillis, pending)
    }
}
