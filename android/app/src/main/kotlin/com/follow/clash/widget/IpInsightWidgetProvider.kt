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
        val score = prefs.getInt(KEY_SCORE, -1)
        val grade = prefs.getString(KEY_GRADE, "待体检") ?: "待体检"
        val ip = prefs.getString(KEY_IP, "打开 FlClash 体检") ?: "打开 FlClash 体检"
        val meta = prefs.getString(KEY_META, "点击查看多源 IP 与 AI 报告") ?: ""
        val aiSummary = prefs.getString(KEY_AI, "AI —") ?: "AI —"
        val updated = prefs.getString(KEY_UPDATED, "") ?: ""

        for (appWidgetId in appWidgetIds) {
            updateAppWidget(
                context = context,
                appWidgetManager = appWidgetManager,
                appWidgetId = appWidgetId,
                score = score,
                grade = grade,
                ip = ip,
                meta = meta,
                aiSummary = aiSummary,
                updated = updated,
            )
        }
    }

    companion object {
        private const val PREFS_NAME = "flclash_ip_insight_widget"
        private const val KEY_SCORE = "score"
        private const val KEY_GRADE = "grade"
        private const val KEY_IP = "ip"
        private const val KEY_META = "meta"
        private const val KEY_AI = "ai"
        private const val KEY_UPDATED = "updated"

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
            appWidgetManager.updateAppWidget(appWidgetId, views)
        }
    }
}
