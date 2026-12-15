package com.magpiethebrand.journal

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetProvider

/** The small widget: Nib and the streak. A tap anywhere starts an entry. */
class SmallWidgetProvider : HomeWidgetProvider() {

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences,
    ) {
        for (id in appWidgetIds) {
            val views = RemoteViews(context.packageName, R.layout.small_widget)
            val streak = ChirpWidgets.showStreak(context, views, widgetData, unit = true)
            val write = context.getString(R.string.capture_widget_new_entry)
            views.setContentDescription(
                R.id.small_widget,
                if (streak == null) write else "$write. $streak",
            )
            views.setOnClickPendingIntent(R.id.small_widget, ChirpWidgets.open(context, "new_entry"))
            appWidgetManager.updateAppWidget(id, views)
        }
        ChirpWidgets.wakeAtMidnight(context, SmallWidgetProvider::class.java, MIDNIGHT_REQUEST)
    }

    private companion object {
        const val MIDNIGHT_REQUEST = 4102
    }
}
