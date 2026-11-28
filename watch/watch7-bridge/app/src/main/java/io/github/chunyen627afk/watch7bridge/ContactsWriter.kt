package io.github.chunyen627afk.watch7bridge

import android.Manifest
import android.content.ContentProviderOperation
import android.content.Context
import android.content.pm.PackageManager
import android.provider.ContactsContract
import android.provider.ContactsContract.CommonDataKinds.Phone
import android.provider.ContactsContract.CommonDataKinds.StructuredName
import android.provider.ContactsContract.Data
import android.provider.ContactsContract.RawContacts
import org.json.JSONObject
import java.io.File

/**
 * 把 iPhone 送來的聯絡人寫進手錶的系統聯絡人，讓手錶的電話 App 在來電時顯示名字。
 * 只管理自己寫入的項目（SOURCE_ID 以 w7b: 開頭），每次匯入先清掉上一批，不動其他聯絡人。
 */
object ContactsWriter {
    private const val PREFIX = "w7b:"
    private const val PENDING = "contacts-pending.json"

    fun hasPermission(ctx: Context): Boolean =
        ctx.checkSelfPermission(Manifest.permission.WRITE_CONTACTS) == PackageManager.PERMISSION_GRANTED &&
            ctx.checkSelfPermission(Manifest.permission.READ_CONTACTS) == PackageManager.PERMISSION_GRANTED

    fun savePending(ctx: Context, json: String) {
        File(ctx.filesDir, PENDING).writeText(json)
    }

    fun hasPending(ctx: Context): Boolean = File(ctx.filesDir, PENDING).exists()

    /** 寫入暫存的清單。回傳寫入的人數；沒有權限或沒有暫存時回傳 -1。 */
    fun applyPending(ctx: Context): Int {
        val file = File(ctx.filesDir, PENDING)
        if (!file.exists() || !hasPermission(ctx)) return -1
        val list = JSONObject(file.readText()).optJSONArray("list") ?: return -1
        val resolver = ctx.contentResolver
        val syncUri = RawContacts.CONTENT_URI.buildUpon()
            .appendQueryParameter(ContactsContract.CALLER_IS_SYNCADAPTER, "true").build()
        resolver.delete(syncUri, RawContacts.SOURCE_ID + " LIKE ?", arrayOf("$PREFIX%"))

        var ops = ArrayList<ContentProviderOperation>()
        var written = 0
        fun flush() {
            if (ops.isNotEmpty()) resolver.applyBatch(ContactsContract.AUTHORITY, ops)
            ops = ArrayList()
        }
        for (i in 0 until list.length()) {
            val entry = list.optJSONObject(i) ?: continue
            val name = entry.optString("n")
            val phones = entry.optJSONArray("p") ?: continue
            if (name.isBlank() || phones.length() == 0) continue
            val raw = ops.size
            ops.add(
                ContentProviderOperation.newInsert(RawContacts.CONTENT_URI)
                    .withValue(RawContacts.ACCOUNT_TYPE, null)
                    .withValue(RawContacts.ACCOUNT_NAME, null)
                    .withValue(RawContacts.SOURCE_ID, PREFIX + i)
                    .build(),
            )
            ops.add(
                ContentProviderOperation.newInsert(Data.CONTENT_URI)
                    .withValueBackReference(Data.RAW_CONTACT_ID, raw)
                    .withValue(Data.MIMETYPE, StructuredName.CONTENT_ITEM_TYPE)
                    .withValue(StructuredName.DISPLAY_NAME, name)
                    .build(),
            )
            for (p in 0 until phones.length()) {
                ops.add(
                    ContentProviderOperation.newInsert(Data.CONTENT_URI)
                        .withValueBackReference(Data.RAW_CONTACT_ID, raw)
                        .withValue(Data.MIMETYPE, Phone.CONTENT_ITEM_TYPE)
                        .withValue(Phone.NUMBER, phones.optString(p))
                        .withValue(Phone.TYPE, Phone.TYPE_MOBILE)
                        .build(),
                )
            }
            written++
            // 每批不超過系統上限，且同一位聯絡人的操作不拆開
            if (ops.size > 300) flush()
        }
        flush()
        file.delete()
        return written
    }
}
