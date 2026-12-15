package com.magpiethebrand.journal

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.content.res.Configuration
import android.os.Bundle
import android.view.View
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetPlugin
import es.antonborri.home_widget.HomeWidgetProvider

/**
 * The capture widget: New entry, Photo, Video, Voice and Today's second,
 * under the streak. Each tap opens the app with `chirp://action/<type>`,
 * which lib/services/home_widget_sync.dart hands to AppActions.
 */
class CaptureWidgetProvider : HomeWidgetProvider() {

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences,
    ) {
        for (id in appWidgetIds) draw(context, appWidgetManager, id, widgetData)
        ChirpWidgets.wakeAtMidnight(context, CaptureWidgetProvider::class.java, MIDNIGHT_REQUEST)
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
        val options = manager.getAppWidgetOptions(id)
        // * About 64dp per button; narrow widgets keep the first ones.
        val width = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 0)
        val shown = if (width <= 0) BUTTONS.size else (width / 64).coerceIn(1, BUTTONS.size)
        // * A widget is tallest in portrait. One row high has no room for
        // * the header, and a very short one none for the names either.
        val portrait =
            context.resources.configuration.orientation != Configuration.ORIENTATION_LANDSCAPE
        val height = options.getInt(
            if (portrait) AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT
            else AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT,
            0,
        )
        val names = height <= 0 || height >= 76
        val header = height <= 0 || height >= 112
        views.setViewVisibility(R.id.header, if (header) View.VISIBLE else View.GONE)
        for (button in BUTTONS.withIndex()) {
            val (view, name, action) = button.value
            views.setViewVisibility(view, if (button.index < shown) View.VISIBLE else View.GONE)
            views.setViewVisibility(name, if (names) View.VISIBLE else View.GONE)
            views.setOnClickPendingIntent(view, ChirpWidgets.open(context, action))
        }
        ChirpWidgets.showStreak(context, views, data, unit = false)
        views.setOnClickPendingIntent(R.id.streak, ChirpWidgets.open(context, "open_streaks"))
        val done = ChirpWidgets.clipDone(data)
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
            Triple(R.id.btn_new_entry, R.id.name_new_entry, "new_entry"),
            Triple(R.id.btn_photo, R.id.name_photo, "new_photo_entry"),
            Triple(R.id.btn_video, R.id.name_video, "new_video_entry"),
            Triple(R.id.btn_voice, R.id.name_voice, "new_voice_entry"),
            Triple(R.id.btn_clip, R.id.name_clip, "todays_clip"),
        )
    }
}
