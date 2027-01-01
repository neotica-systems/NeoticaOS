package com.android.server.status;

import android.content.ContentResolver;
import android.content.Context;
import android.content.Intent;
import android.database.ContentObserver;
import android.net.Uri;
import android.os.Handler;
import android.os.Looper;
import android.os.SystemProperties;
import android.provider.Settings;
import android.util.Log;

/**
 * Mirrors Settings.System["neotica_emoji_style"] ("color" | "mono") into the
 * native system property persist.neotica.emoji_style read by libskia.so so
 * non-privileged ecosystem apps (such as NeoticaKeyboard with WRITE_SETTINGS)
 * can switch Color <-> Monochrome Emoji live with zero reboot.
 */
final class NeoticaEmojiStyleObserver extends ContentObserver {
    private static final String TAG = "NeoticaEmojiStyle";
    private static final String SETTING_KEY = "neotica_emoji_style";
    private static final String SYSPROP_KEY = "persist.neotica.emoji_style";
    private static final String ACTION_EMOJI_STYLE_CHANGED = "id.neotica.action.EMOJI_STYLE_CHANGED";
    private static final String EXTRA_STYLE = "style";

    private final Context mContext;

    private NeoticaEmojiStyleObserver(Context context, Handler handler) {
        super(handler);
        mContext = context;
    }

    static void register(Context context) {
        if (context == null) {
            return;
        }
        try {
            Handler handler = new Handler(Looper.getMainLooper());
            NeoticaEmojiStyleObserver observer = new NeoticaEmojiStyleObserver(context, handler);
            ContentResolver cr = context.getContentResolver();
            Uri uri = Settings.System.getUriFor(SETTING_KEY);
            if (uri != null) {
                cr.registerContentObserver(uri, false, observer);
            }
            observer.syncFromSettings(false);
        } catch (Throwable t) {
            Log.w(TAG, "Failed to register NeoticaEmojiStyleObserver", t);
        }
    }

    @Override
    public void onChange(boolean selfChange) {
        syncFromSettings(true);
    }

    private void syncFromSettings(boolean broadcast) {
        try {
            ContentResolver cr = mContext.getContentResolver();
            String raw = Settings.System.getString(cr, SETTING_KEY);
            if (raw == null || raw.length() == 0) {
                raw = SystemProperties.get(SYSPROP_KEY, "color");
            }
            String normalized = normalizeStyle(raw);
            String current = SystemProperties.get(SYSPROP_KEY, "");
            if (!normalized.equals(current)) {
                SystemProperties.set(SYSPROP_KEY, normalized);
            }
            if (broadcast) {
                Intent intent = new Intent(ACTION_EMOJI_STYLE_CHANGED);
                intent.putExtra(EXTRA_STYLE, normalized);
                mContext.sendBroadcast(intent);
            }
        } catch (Throwable t) {
            Log.w(TAG, "Failed to sync neotica_emoji_style", t);
        }
    }

    private static String normalizeStyle(String raw) {
        if (raw == null) {
            return "color";
        }
        String trimmed = raw.trim().toLowerCase();
        if ("mono".equals(trimmed) || "monochrome".equals(trimmed) ||
                "0".equals(trimmed) || "false".equals(trimmed)) {
            return "mono";
        }
        return "color";
    }
}
