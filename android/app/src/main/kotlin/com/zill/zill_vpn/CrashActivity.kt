package com.zill.zill_vpn

import android.app.Activity
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Intent
import android.graphics.Color
import android.os.Bundle
import android.view.Gravity
import android.widget.Button
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import android.widget.Toast
import java.io.File

/** شاشة تعرض سبب التوقف، ويا زر نسخ ومشاركة. تشتغل بعملية منفصلة (:crash). */
class CrashActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val report = intent.getStringExtra("report")
            ?: File(filesDir, "crash.txt").takeIf { it.exists() }?.readText()
            ?: "ماكو تقرير."

        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(Color.parseColor("#070708"))
            setPadding(32, 64, 32, 32)
        }
        root.addView(TextView(this).apply {
            text = "ظِل VPN توقف — صوّر هاي الشاشة أو انسخ التقرير ودزه"
            setTextColor(Color.parseColor("#E8C268"))
            textSize = 16f
            gravity = Gravity.START
            setPadding(0, 0, 0, 24)
        })
        val buttons = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL }
        buttons.addView(Button(this).apply {
            text = "نسخ"
            setOnClickListener {
                val cm = getSystemService(CLIPBOARD_SERVICE) as ClipboardManager
                cm.setPrimaryClip(ClipData.newPlainText("zill crash", report))
                Toast.makeText(this@CrashActivity, "تم النسخ", Toast.LENGTH_SHORT).show()
            }
        })
        buttons.addView(Button(this).apply {
            text = "مشاركة"
            setOnClickListener {
                startActivity(Intent.createChooser(
                    Intent(Intent.ACTION_SEND).setType("text/plain")
                        .putExtra(Intent.EXTRA_TEXT, report), "مشاركة التقرير"))
            }
        })
        root.addView(buttons)
        root.addView(ScrollView(this).apply {
            addView(TextView(this@CrashActivity).apply {
                text = report
                setTextColor(Color.parseColor("#F4F1FB"))
                textSize = 11f
                setTextIsSelectable(true)
                setPadding(0, 24, 0, 0)
            })
        })
        setContentView(root)
    }
}
