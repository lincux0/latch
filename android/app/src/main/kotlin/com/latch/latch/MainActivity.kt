package com.latch.latch

import android.os.Bundle
import android.view.WindowManager
import io.flutter.embedding.android.FlutterFragmentActivity

class MainActivity : FlutterFragmentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Keep screenshots and screen recording available across the whole app.
        window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
    }
}
