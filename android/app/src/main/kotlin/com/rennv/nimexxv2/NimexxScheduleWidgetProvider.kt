package com.rennv.nimexxv2

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.content.Intent
import android.widget.RemoteViews

/**
 * Android Home Screen Widget displaying today's favorite releasing anime schedule.
 */
class NimexxScheduleWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray
    ) {
        val prefs = context.getSharedPreferences(MainActivity.WIDGET_PREFS, Context.MODE_PRIVATE)
        val title = prefs.getString(MainActivity.WIDGET_KEY_TITLE, "Nimexx • Jadwal Hari Ini")
            ?: "Nimexx • Jadwal Hari Ini"
        val body = prefs.getString(
            MainActivity.WIDGET_KEY_BODY,
            "Buka Nimexx untuk menyinkronkan jadwal anime favoritmu."
        ) ?: "Buka Nimexx untuk menyinkronkan jadwal anime favoritmu."

        val openIntent = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
            putExtra("type", "schedule_reminder")
            putExtra("openRoute", "/schedule")
        }
        val pending = PendingIntent.getActivity(
            context,
            202,
            openIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        for (appWidgetId in appWidgetIds) {
            val views = RemoteViews(context.packageName, R.layout.nimexx_schedule_widget)
            views.setTextViewText(R.id.widget_title, title)
            views.setTextViewText(R.id.widget_body, body)
            views.setOnClickPendingIntent(R.id.widget_root, pending)
            appWidgetManager.updateAppWidget(appWidgetId, views)
        }
    }
}
