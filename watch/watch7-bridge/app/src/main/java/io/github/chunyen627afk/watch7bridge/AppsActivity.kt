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
        col.addView(android.widget.Switch(this).apply {
            text = "只收來電、簡訊與 LINE"
            isChecked = rules.importantOnly
            setOnCheckedChangeListener { _, enabled ->
                rules.importantOnly = enabled
                BridgeService.instance?.applyNotificationFilter()
                recreate()
            }
        })
        val apps = rules.seen().filter { !rules.importantOnly || isImportantSource(it, false) }
        if (apps.isEmpty()) {
            col.addView(TextView(this).apply {
                text = "尚未收到符合目前設定的通知。"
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
