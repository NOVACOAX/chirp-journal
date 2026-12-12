package com.magpiethebrand.journal

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.net.Uri
import android.os.Bundle
import android.view.View
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetPlugin
import es.antonborri.home_widget.HomeWidgetProvider
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale

/**
 * The capture widget: New entry, Photo, Video, Voice and Today's second.
 * Each button opens the app with `chirp://action/<shortcut type>`, which
 * lib/services/home_widget_sync.dart hands to AppActions like a shortcut.
 */
class CaptureWidgetProvider : HomeWidgetProvider() {

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences,
    ) {
        for (id in appWidgetIds) draw(context, appWidgetManager, id, widgetData)
        wakeAtMidnight(context)
    }

    /**
     * Redraws every capture widget just after midnight, so yesterday's tick
     * goes even if Chirp isn't opened. Inexact: a few minutes late is fine.
     */
    private fun wakeAtMidnight(context: Context) {
        val manager = AppWidgetManager.getInstance(context)
        val ids = manager.getAppWidgetIds(ComponentName(context, CaptureWidgetProvider::class.java))
        val intent = Intent(context, CaptureWidgetProvider::class.java).apply {
            action = AppWidgetManager.ACTION_APPWIDGET_UPDATE
            putExtra(AppWidgetManager.EXTRA_APPWIDGET_IDS, ids)
        }
        val pending = PendingIntent.getBroadcast(
            context,
            MIDNIGHT_REQUEST,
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

    override fun onAppWidgetOptionsChanged(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int,
        newOptions: Bundle,
    ) {
        super.onAppWidgetOptionsChanged(context, appWidgetManager, appWidgetId, newOptions)
        draw(context, appWidgetManager, appWidgetId, HomeWidgetPlugin.getData(context))
    }

    private fun draw(
        context: Context,
        manager: AppWidgetManager,
        id: Int,
        data: SharedPreferences,
    ) {
        val views = RemoteViews(context.packageName, R.layout.capture_widget)
        // * About 64dp per button; narrow widgets keep the first ones.
        val width = manager.getAppWidgetOptions(id)
            .getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 0)
        val shown = if (width <= 0) BUTTONS.size else (width / 64).coerceIn(1, BUTTONS.size)
        BUTTONS.forEachIndexed { i, (view, action) ->
            views.setViewVisibility(view, if (i < shown) View.VISIBLE else View.GONE)
            views.setOnClickPendingIntent(
                view,
                HomeWidgetLaunchIntent.getActivity(
                    context,
                    MainActivity::class.java,
                    Uri.parse("chirp://action/$action"),
                ),
            )
        }
        // * The app saves the day of today's clip; it only counts on that day.
        val today = SimpleDateFormat("yyyy-MM-dd", Locale.US).format(Date())
        val done = data.getString("clip_day", "") == today
        views.setViewVisibility(R.id.clip_done, if (done) View.VISIBLE else View.GONE)
        views.setContentDescription(
            R.id.btn_clip,
            context.getString(
                if (done) R.string.capture_widget_clip_done else R.string.capture_widget_clip,
            ),
        )
        manager.updateAppWidget(id, views)
    }

    private companion object {
        const val MIDNIGHT_REQUEST = 4101
        val BUTTONS = listOf(
            R.id.btn_new_entry to "new_entry",
            R.id.btn_photo to "new_photo_entry",
            R.id.btn_video to "new_video_entry",
            R.id.btn_voice to "new_voice_entry",
            R.id.btn_clip to "todays_clip",
        )
    }
}
