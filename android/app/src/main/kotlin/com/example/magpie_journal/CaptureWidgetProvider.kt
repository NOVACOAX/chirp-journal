package com.magpiethebrand.journal

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.net.Uri
import android.os.Bundle
import android.view.View
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetPlugin
import es.antonborri.home_widget.HomeWidgetProvider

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
        val done = data.getBoolean("has_clip_today", false)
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
        val BUTTONS = listOf(
            R.id.btn_new_entry to "new_entry",
            R.id.btn_photo to "new_photo_entry",
            R.id.btn_video to "new_video_entry",
            R.id.btn_voice to "new_voice_entry",
            R.id.btn_clip to "todays_clip",
        )
    }
}
