package com.follow.clash.widget

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.widget.RemoteViews
import com.follow.clash.MainActivity
import com.follow.clash.R
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

class IpInsightWidgetProvider : AppWidgetProvider() {

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
    ) {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val current = prefs.getInt(KEY_SCHEMA, 0) == SNAPSHOT_SCHEMA
        val score = if (current) prefs.getInt(KEY_SCORE, -1) else -1
        val grade = if (current) prefs.getString(KEY_GRADE, null) else null
        val ip = if (current) prefs.getString(KEY_IP, null) else null
        val meta = if (current) prefs.getString(KEY_META, null) else null
        val aiSummary = if (current) prefs.getString(KEY_AI, null) else null
        val updated = if (current) prefs.getString(KEY_UPDATED, null) else null

        for (appWidgetId in appWidgetIds) {
            updateAppWidget(
                context = context,
                appWidgetManager = appWidgetManager,
                appWidgetId = appWidgetId,
                score = score,
                grade = grade ?: "待体检",
                ip = ip ?: "打开 FlClash 体检",
                meta = meta ?: "点击查看多源 IP 与 AI 报告",
                aiSummary = aiSummary ?: "AI —",
                updated = updated ?: "",
            )
        }
    }

    companion object {
        const val ACTION_REFRESH_WIDGET = "com.follow.clash.widget.ACTION_REFRESH_IP_INSIGHT"

        private const val PREFS_NAME = "flclash_ip_insight_widget"
        private const val KEY_SCHEMA = "schema"
        private const val SNAPSHOT_SCHEMA = 2
        private const val KEY_SCORE = "score"
        private const val KEY_GRADE = "grade"
        private const val KEY_IP = "ip"
        private const val KEY_META = "meta"
        private const val KEY_AI = "ai"
        private const val KEY_UPDATED = "updated"

        fun redactCachedIp(context: Context) {
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            if (prefs.contains(KEY_IP)) {
                prefs.edit().putString(KEY_IP, "••••").apply()
            }
            refresh(context)
        }

        fun refresh(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(ComponentName(context, IpInsightWidgetProvider::class.java))
            if (ids.isEmpty()) return
            IpInsightWidgetProvider().onUpdate(context, manager, ids)
        }

        fun updateFromFlutter(
            context: Context,
            score: Int,
            grade: String,
            ip: String,
            meta: String,
            aiSummary: String,
        ) {
            val timeStr = SimpleDateFormat("HH:mm", Locale.getDefault()).format(Date())
            context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                .edit()
                .putInt(KEY_SCHEMA, SNAPSHOT_SCHEMA)
                .putInt(KEY_SCORE, score)
                .putString(KEY_GRADE, grade)
                .putString(KEY_IP, ip)
                .putString(KEY_META, meta)
                .putString(KEY_AI, aiSummary)
                .putString(KEY_UPDATED, timeStr)
                .apply()

            val manager = AppWidgetManager.getInstance(context)
            val component = ComponentName(context, IpInsightWidgetProvider::class.java)
            val ids = manager.getAppWidgetIds(component)
            if (ids.isEmpty()) return

            for (id in ids) {
                updateAppWidget(
                    context = context,
                    appWidgetManager = manager,
                    appWidgetId = id,
                    score = score,
                    grade = grade,
                    ip = ip,
                    meta = meta,
                    aiSummary = aiSummary,
                    updated = timeStr,
                )
            }
        }

        private fun updateAppWidget(
            context: Context,
            appWidgetManager: AppWidgetManager,
            appWidgetId: Int,
            score: Int,
            grade: String,
            ip: String,
            meta: String,
            aiSummary: String,
            updated: String,
        ) {
            val views = RemoteViews(context.packageName, R.layout.widget_ip_insight)
            views.setTextViewText(R.id.widget_score, if (score >= 0) "$score" else "—")
            views.setTextViewText(R.id.widget_grade, grade)
            views.setTextViewText(R.id.widget_ip, ip)
            views.setTextViewText(R.id.widget_meta, meta)
            views.setTextViewText(
                R.id.widget_ai,
                if (updated.isNotEmpty()) "$aiSummary · $updated" else aiSummary,
            )

            val scoreColor = when {
                score < 0 -> Color.parseColor("#64748B")
                score >= 70 -> Color.parseColor("#16A34A")
                score >= 50 -> Color.parseColor("#D97706")
                else -> Color.parseColor("#DC2626")
            }
            views.setTextColor(R.id.widget_score, scoreColor)
            views.setTextColor(R.id.widget_grade, scoreColor)

            val launchIntent = Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
            }
            val pending = PendingIntent.getActivity(
                context,
                appWidgetId,
                launchIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            views.setOnClickPendingIntent(R.id.widget_root, pending)

            val refreshIntent = Intent(context, MainActivity::class.java).apply {
                action = ACTION_REFRESH_WIDGET
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
            }
            val refreshPending = PendingIntent.getActivity(
                context,
                appWidgetId,
                refreshIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            views.setOnClickPendingIntent(R.id.widget_refresh_btn, refreshPending)

            appWidgetManager.updateAppWidget(appWidgetId, views)
        }
    }
}
