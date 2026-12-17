package com.zill.zill_vpn

import android.app.Application
import android.content.Intent
import android.os.Build
import android.util.Log
import java.io.File
import java.io.PrintWriter
import java.io.StringWriter
import kotlin.system.exitProcess

/** يلتقط أي توقف ويعرضه بشاشة CrashActivity حتى نعرف السبب بدون كمبيوتر. */
class ZillApplication : Application() {
    override fun onCreate() {
        super.onCreate()
        val previous = Thread.getDefaultUncaughtExceptionHandler()
        Thread.setDefaultUncaughtExceptionHandler { thread, e ->
            try {
                val sw = StringWriter()
                e.printStackTrace(PrintWriter(sw))
                val report = buildString {
                    append("Android ${Build.VERSION.RELEASE} (SDK ${Build.VERSION.SDK_INT}) · ")
                    append("${Build.MANUFACTURER} ${Build.MODEL}\n")
                    append("Thread: ${thread.name}\n\n")
                    append(sw.toString())
                }
                File(filesDir, "crash.txt").writeText(report)
                Log.e("ZillCrash", report)
                startActivity(
                    Intent(this, CrashActivity::class.java)
                        .putExtra("report", report)
                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK)
                )
            } catch (_: Throwable) {
                previous?.uncaughtException(thread, e)
            }
            android.os.Process.killProcess(android.os.Process.myPid())
            exitProcess(10)
        }
    }
}
