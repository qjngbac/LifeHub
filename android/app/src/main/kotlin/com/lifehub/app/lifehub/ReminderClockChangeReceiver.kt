package com.lifehub.app.lifehub

import android.app.AlarmManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.util.Log
import androidx.work.ExistingWorkPolicy
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.workDataOf
import dev.fluttercommunity.workmanager.BackgroundWorker
import dev.fluttercommunity.workmanager.SharedPreferenceHelper
import java.util.concurrent.Executor

class ReminderClockChangeReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            Intent.ACTION_TIMEZONE_CHANGED,
            Intent.ACTION_TIME_CHANGED,
            AlarmManager.ACTION_SCHEDULE_EXACT_ALARM_PERMISSION_STATE_CHANGED -> Unit
            else -> return
        }
        if (SharedPreferenceHelper.getCallbackHandle(context) == -1L) return

        val pending = goAsync()
        try {
            val request = OneTimeWorkRequestBuilder<BackgroundWorker>()
                .setInputData(workDataOf(BackgroundWorker.DART_TASK_KEY to "lifehub.periodicReminderRefresh"))
                .build()
            WorkManager.getInstance(context).enqueueUniqueWork(
                "lifehub-clock-reminder-refresh",
                ExistingWorkPolicy.APPEND_OR_REPLACE,
                request,
            ).result.addListener({ pending.finish() }, Executor { it.run() })
        } catch (error: RuntimeException) {
            Log.w("LifeHubReminders", "Could not enqueue reminder refresh", error)
            pending.finish()
        }
    }
}
