package io.github.chunyen627afk.watch7bridge

import android.app.Activity
import android.os.Bundle
import android.view.Gravity
import android.widget.LinearLayout
import android.widget.ScrollView
import android.app.AlertDialog
import android.widget.Button
import android.widget.TextView

/** 每個 iPhone App 的通知開關。清單來自曾經送過通知的 App。 */
class AppsActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val rules = AppRules(this)
        val pad = (resources.displayMetrics.density * 28).toInt()
        val col = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(pad, pad, pad, pad)
        }
        col.addView(TextView(this).apply {
            text = "要在手錶顯示哪些 App 的通知"
            textSize = 14f
            gravity = Gravity.CENTER
            setPadding(0, 0, 0, 16)
        })
        val apps = rules.seen()
        if (apps.isEmpty()) {
            col.addView(TextView(this).apply {
                text = "還沒有收過任何通知。收過之後 App 才會出現在這裡。"
                textSize = 12f
                gravity = Gravity.CENTER
            })
        }
        for (id in apps) {
            val name = BridgeService.appLabel(id)
            val modes = arrayOf("依 iPhone 提醒", "只顯示，不震動", "關閉")
            val button = Button(this)
            fun selected() = when {
                !rules.isAllowed(id) -> 2
                rules.isQuiet(id) -> 1
                else -> 0
            }
            fun updateLabel() { button.text = "$name\n${modes[selected()]}" }
            updateLabel()
            button.setOnClickListener {
                AlertDialog.Builder(this)
                    .setTitle(name)
                    .setSingleChoiceItems(modes, selected()) { dialog, choice ->
                        rules.setAllowed(id, choice != 2)
                        rules.setQuiet(id, choice == 1)
                        updateLabel()
                        dialog.dismiss()
                    }.show()
            }
            col.addView(button)
        }
        setContentView(ScrollView(this).apply { addView(col) })
    }
}
