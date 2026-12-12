package com.dampchat.dampchat

import android.app.Activity
import android.content.ClipData
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle

/**
 * dampchat's entry in the system share sheet (ACTION_SEND and
 * ACTION_SEND_MULTIPLE: files, photos, videos, text and links).
 *
 * The share sheet starts its target inside the sharing app's task, which
 * would start a second copy of the app (and a second Matrix client on the
 * same database). This invisible activity only hands what was shared to
 * dampchat's own MainActivity, in its own task, and closes. Read access
 * to the shared content URIs is passed along with them.
 */
class ShareActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val source = intent
        if (savedInstanceState == null && source != null) forward(source)
        finish()
    }

    private fun forward(source: Intent) {
        val uris = sharedUris(source)
        val text = source.getCharSequenceExtra(Intent.EXTRA_TEXT)?.toString()?.trim()
            .takeUnless { it.isNullOrEmpty() }
            // Some apps only send a subject (e.g. a page title with no link).
            ?: source.getCharSequenceExtra(Intent.EXTRA_SUBJECT)?.toString()?.trim()
        if (uris.isEmpty() && text.isNullOrEmpty()) return
        val target = Intent(this, MainActivity::class.java).apply {
            action = MainActivity.ACTION_SHARE
            putExtra(MainActivity.EXTRA_SHARE_TEXT, text ?: "")
            putParcelableArrayListExtra(MainActivity.EXTRA_SHARE_URIS, ArrayList(uris))
            putExtra(MainActivity.EXTRA_SHARE_TYPE, source.type)
            if (uris.isNotEmpty()) {
                // Carries the read grant for every URI to MainActivity.
                val clip = ClipData.newRawUri("shared", uris[0])
                for (uri in uris.drop(1)) clip.addItem(ClipData.Item(uri))
                clipData = clip
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            // dampchat's existing task (or a new one), with the running
            // MainActivity getting onNewIntent instead of a second copy.
            addFlags(
                Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_CLEAR_TOP or
                    Intent.FLAG_ACTIVITY_SINGLE_TOP,
            )
        }
        try {
            startActivity(target)
        } catch (e: Exception) {
            android.util.Log.w("dampchat", "Could not open dampchat for a share", e)
        }
    }

    private fun sharedUris(source: Intent): List<Uri> {
        val out = LinkedHashSet<Uri>()
        when (source.action) {
            Intent.ACTION_SEND -> streamExtra(source)?.let { out.add(it) }
            Intent.ACTION_SEND_MULTIPLE -> streamListExtra(source)?.let { out.addAll(it) }
        }
        // Android copies EXTRA_STREAM into the ClipData; some apps only
        // set the ClipData.
        source.clipData?.let { clip ->
            for (i in 0 until clip.itemCount) clip.getItemAt(i).uri?.let { out.add(it) }
        }
        // Only other apps' content URIs: a file:// URI (or one of our own
        // providers) could point another app at dampchat's private files
        // (its database, keys) and get them uploaded.
        return out.filter {
            it.scheme == "content" && it.authority?.startsWith(packageName) != true
        }
    }

    @Suppress("DEPRECATION")
    private fun streamExtra(source: Intent): Uri? =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            source.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
        } else {
            source.getParcelableExtra(Intent.EXTRA_STREAM) as? Uri
        }

    @Suppress("DEPRECATION")
    private fun streamListExtra(source: Intent): List<Uri>? =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            source.getParcelableArrayListExtra(Intent.EXTRA_STREAM, Uri::class.java)
        } else {
            source.getParcelableArrayListExtra<Uri>(Intent.EXTRA_STREAM)
        }
}
