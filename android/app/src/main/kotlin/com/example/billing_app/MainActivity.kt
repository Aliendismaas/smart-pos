package com.example.billing_app

import android.os.Build
import android.provider.ContactsContract.CommonDataKinds.Phone
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import kotlin.concurrent.thread

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // "TECNO KI5q": shown to the owner in the list of signed-in phones.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "smart_pos/device")
            .setMethodCallHandler { call, result ->
                if (call.method == "name") {
                    val maker = Build.MANUFACTURER.replaceFirstChar { it.uppercase() }
                    val model = Build.MODEL
                    result.success(
                        if (model.startsWith(maker, ignoreCase = true)) model else "$maker $model"
                    )
                } else {
                    result.notImplemented()
                }
            }
        // Names and numbers for "Choose from contacts". Dart has asked for
        // the permission by then.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "smart_pos/contacts")
            .setMethodCallHandler { call, result ->
                if (call.method != "list") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                // Off the main thread: there can be thousands.
                thread {
                    val read = runCatching { readContacts() }
                    runOnUiThread {
                        read.fold(
                            { result.success(it) },
                            { result.error("contacts", it.message, null) },
                        )
                    }
                }
            }
    }

    private fun readContacts(): List<Map<String, String?>> {
        val rows = mutableListOf<Map<String, String?>>()
        contentResolver.query(
            Phone.CONTENT_URI,
            arrayOf(Phone.CONTACT_ID, Phone.DISPLAY_NAME_PRIMARY, Phone.NUMBER),
            null, null, null,
        )?.use { cursor ->
            while (cursor.moveToNext()) {
                rows.add(
                    mapOf(
                        "id" to cursor.getString(0),
                        "name" to cursor.getString(1),
                        "phone" to cursor.getString(2),
                    )
                )
            }
        }
        return rows
    }
}
