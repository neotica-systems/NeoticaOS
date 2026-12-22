/*
 * Copyright (C) 2026 Neotica Systems
 *
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *      http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

package com.android.server.status;

import com.android.internal.R;

import android.content.ActivityNotFoundException;
import android.content.BroadcastReceiver;
import android.content.ContentResolver;
import android.content.Context;
import android.content.Intent;
import android.content.IntentFilter;
import android.database.ContentObserver;
import android.media.AudioManager;
import android.net.wifi.WifiManager;
import android.os.Handler;
import android.os.IHardwareService;
import android.os.ServiceManager;
import android.provider.Settings;
import android.util.Log;
import android.view.View;
import android.widget.ImageView;
import android.widget.TextView;

/**
 * NeoticaOS Quick Toggles controller for the expanded notification shade.
 *
 * Wires the header Settings gear button plus four quick-toggle tiles:
 * Wi-Fi, Sound (Ring / Vibrate / Silent), Brightness (Low / Med / High),
 * and Auto-Rotation. Long-pressing any tile opens its Settings screen.
 *
 * Note: StatusBarService is constructed BEFORE ConnectivityService (wifi) and
 * AudioService (audio) in SystemServer. The constructor therefore only binds
 * views and listeners; receiver/observer registration and initial state refresh
 * are deferred to {@link #systemReady()}.
 */
class NeoticaQuickToggles {
    private static final String TAG = "NeoticaQuickToggles";

    private static final int BRIGHTNESS_LOW = 40;
    private static final int BRIGHTNESS_MED = 135;
    private static final int BRIGHTNESS_HIGH = 255;

    private static final int COLOR_TEXT_ON = 0xfff8f9ff;
    private static final int COLOR_TEXT_OFF = 0xff8c96c8;

    private static final int COLOR_IND_ON = 0xff788acc;
    private static final int COLOR_IND_BRIGHT = 0xffa4b6ff;
    private static final int COLOR_IND_MID = 0xaa788acc;
    private static final int COLOR_IND_DIM = 0x55788acc;
    private static final int COLOR_IND_OFF = 0x33788acc;

    private static final int ALPHA_ON = 255;
    private static final int ALPHA_OFF = 110;

    private final Context mContext;
    private final StatusBarService mService;
    private final Handler mHandler = new Handler();

    private final ImageView mWifiIcon;
    private final TextView mWifiLabel;
    private final View mWifiInd;

    private final ImageView mSoundIcon;
    private final TextView mSoundLabel;
    private final View mSoundInd;

    private final ImageView mBrightIcon;
    private final TextView mBrightLabel;
    private final View mBrightInd;

    private final ImageView mRotateIcon;
    private final TextView mRotateLabel;
    private final View mRotateInd;

    private boolean mReady = false;

    NeoticaQuickToggles(Context context, StatusBarService service, View expanded) {
        mContext = context;
        mService = service;

        View settingsBtn = expanded.findViewById(R.id.neoticaSettingsButton);
        if (settingsBtn != null) {
            settingsBtn.setOnClickListener(new View.OnClickListener() {
                public void onClick(View v) {
                    launchSettings(Settings.ACTION_SETTINGS);
                }
            });
        }

        View wifiTile = expanded.findViewById(R.id.neoticaQsWifi);
        mWifiIcon = (ImageView) expanded.findViewById(R.id.neoticaQsWifiIcon);
        mWifiLabel = (TextView) expanded.findViewById(R.id.neoticaQsWifiLabel);
        mWifiInd = expanded.findViewById(R.id.neoticaQsWifiInd);
        if (wifiTile != null) {
            wifiTile.setOnClickListener(new View.OnClickListener() {
                public void onClick(View v) {
                    toggleWifi();
                }
            });
            wifiTile.setOnLongClickListener(new View.OnLongClickListener() {
                public boolean onLongClick(View v) {
                    launchSettings(Settings.ACTION_WIFI_SETTINGS);
                    return true;
                }
            });
        }

        View soundTile = expanded.findViewById(R.id.neoticaQsSound);
        mSoundIcon = (ImageView) expanded.findViewById(R.id.neoticaQsSoundIcon);
        mSoundLabel = (TextView) expanded.findViewById(R.id.neoticaQsSoundLabel);
        mSoundInd = expanded.findViewById(R.id.neoticaQsSoundInd);
        if (soundTile != null) {
            soundTile.setOnClickListener(new View.OnClickListener() {
                public void onClick(View v) {
                    cycleSound();
                }
            });
            soundTile.setOnLongClickListener(new View.OnLongClickListener() {
                public boolean onLongClick(View v) {
                    launchSettings(Settings.ACTION_SOUND_SETTINGS);
                    return true;
                }
            });
        }

        View brightTile = expanded.findViewById(R.id.neoticaQsBrightness);
        mBrightIcon = (ImageView) expanded.findViewById(R.id.neoticaQsBrightnessIcon);
        mBrightLabel = (TextView) expanded.findViewById(R.id.neoticaQsBrightnessLabel);
        mBrightInd = expanded.findViewById(R.id.neoticaQsBrightnessInd);
        if (brightTile != null) {
            brightTile.setOnClickListener(new View.OnClickListener() {
                public void onClick(View v) {
                    cycleBrightness();
                }
            });
            brightTile.setOnLongClickListener(new View.OnLongClickListener() {
                public boolean onLongClick(View v) {
                    launchSettings(Settings.ACTION_DISPLAY_SETTINGS);
                    return true;
                }
            });
        }

        View rotateTile = expanded.findViewById(R.id.neoticaQsRotation);
        mRotateIcon = (ImageView) expanded.findViewById(R.id.neoticaQsRotationIcon);
        mRotateLabel = (TextView) expanded.findViewById(R.id.neoticaQsRotationLabel);
        mRotateInd = expanded.findViewById(R.id.neoticaQsRotationInd);
        if (rotateTile != null) {
            rotateTile.setOnClickListener(new View.OnClickListener() {
                public void onClick(View v) {
                    toggleRotation();
                }
            });
            rotateTile.setOnLongClickListener(new View.OnLongClickListener() {
                public boolean onLongClick(View v) {
                    launchSettings(Settings.ACTION_DISPLAY_SETTINGS);
                    return true;
                }
            });
        }
    }

    /**
     * Called from {@link StatusBarService#systemReady()} once ConnectivityService,
     * AudioService, and all other system services have registered with ServiceManager.
     */
    void systemReady() {
        if (mReady) {
            return;
        }
        mReady = true;
        try {
            IntentFilter filter = new IntentFilter();
            filter.addAction(WifiManager.WIFI_STATE_CHANGED_ACTION);
            filter.addAction(AudioManager.RINGER_MODE_CHANGED_ACTION);
            mContext.registerReceiver(mReceiver, filter);

            ContentResolver cr = mContext.getContentResolver();
            cr.registerContentObserver(
                    Settings.System.getUriFor(Settings.System.SCREEN_BRIGHTNESS),
                    false, mSettingsObserver);
            cr.registerContentObserver(
                    Settings.System.getUriFor(Settings.System.ACCELEROMETER_ROTATION),
                    false, mSettingsObserver);
        } catch (Throwable t) {
            Log.w(TAG, "Failed to register quick-toggle observers", t);
        }
        refresh();
    }

    private final BroadcastReceiver mReceiver = new BroadcastReceiver() {
        @Override
        public void onReceive(Context context, Intent intent) {
            refresh();
        }
    };

    private final ContentObserver mSettingsObserver = new ContentObserver(mHandler) {
        @Override
        public void onChange(boolean selfChange) {
            refresh();
        }
    };

    void refresh() {
        if (!mReady) {
            return;
        }
        refreshWifi();
        refreshSound();
        refreshBrightness();
        refreshRotation();
    }

    private WifiManager getWifiManager() {
        // Avoid calling getSystemService(WIFI_SERVICE) if the binder service is absent,
        // because ApplicationContext caches sWifiManager statically on first call.
        if (ServiceManager.getService(Context.WIFI_SERVICE) == null) {
            return null;
        }
        return (WifiManager) mContext.getSystemService(Context.WIFI_SERVICE);
    }

    private AudioManager getAudioManager() {
        if (ServiceManager.getService(Context.AUDIO_SERVICE) == null) {
            return null;
        }
        return (AudioManager) mContext.getSystemService(Context.AUDIO_SERVICE);
    }

    private void launchSettings(String action) {
        try {
            Intent intent = new Intent(action);
            intent.setFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_CLEAR_TOP);
            mContext.startActivity(intent);
        } catch (ActivityNotFoundException e) {
            Log.w(TAG, "Unable to launch settings action: " + action, e);
        } catch (Throwable t) {
            Log.w(TAG, "Error launching settings action: " + action, t);
        }
        mService.performCollapse();
    }

    // ------------------------------------------------------------------ Wi-Fi

    private void toggleWifi() {
        try {
            WifiManager wm = getWifiManager();
            if (wm == null) {
                launchSettings(Settings.ACTION_WIFI_SETTINGS);
                return;
            }
            int state = wm.getWifiState();
            boolean enable = (state != WifiManager.WIFI_STATE_ENABLED
                    && state != WifiManager.WIFI_STATE_ENABLING);
            if (!wm.setWifiEnabled(enable)) {
                // On emulator/Goldfish without a Wi-Fi HAL, fall back to Wireless Settings
                launchSettings(Settings.ACTION_WIRELESS_SETTINGS);
                return;
            }
        } catch (Throwable t) {
            Log.w(TAG, "Wi-Fi toggle unavailable", t);
            launchSettings(Settings.ACTION_WIRELESS_SETTINGS);
            return;
        }
        refreshWifi();
    }

    private void refreshWifi() {
        if (mWifiIcon == null) return;
        try {
            WifiManager wm = getWifiManager();
            int state = (wm != null) ? wm.getWifiState() : WifiManager.WIFI_STATE_DISABLED;
            boolean on = (state == WifiManager.WIFI_STATE_ENABLED
                    || state == WifiManager.WIFI_STATE_ENABLING);
            mWifiIcon.setAlpha(on ? ALPHA_ON : ALPHA_OFF);
            mWifiLabel.setTextColor(on ? COLOR_TEXT_ON : COLOR_TEXT_OFF);
            mWifiInd.setBackgroundColor(on ? COLOR_IND_ON : COLOR_IND_OFF);
        } catch (Throwable t) {
            Log.w(TAG, "Failed to refresh Wi-Fi state", t);
        }
    }

    // ------------------------------------------------------------------ Sound

    private void cycleSound() {
        try {
            AudioManager am = getAudioManager();
            if (am == null) return;
            int mode = am.getRingerMode();
            if (mode == AudioManager.RINGER_MODE_NORMAL) {
                am.setRingerMode(AudioManager.RINGER_MODE_VIBRATE);
            } else if (mode == AudioManager.RINGER_MODE_VIBRATE) {
                am.setRingerMode(AudioManager.RINGER_MODE_SILENT);
            } else {
                am.setRingerMode(AudioManager.RINGER_MODE_NORMAL);
            }
        } catch (Throwable t) {
            Log.w(TAG, "Failed to cycle sound mode", t);
        }
        refreshSound();
    }

    private void refreshSound() {
        if (mSoundIcon == null) return;
        try {
            AudioManager am = getAudioManager();
            int mode = (am != null) ? am.getRingerMode() : AudioManager.RINGER_MODE_NORMAL;
            if (mode == AudioManager.RINGER_MODE_SILENT) {
                mSoundIcon.setImageResource(R.drawable.neotica_ic_qs_silent);
                mSoundIcon.setAlpha(ALPHA_OFF);
                mSoundLabel.setText(R.string.neotica_qs_silent);
                mSoundLabel.setTextColor(COLOR_TEXT_OFF);
                mSoundInd.setBackgroundColor(COLOR_IND_OFF);
            } else if (mode == AudioManager.RINGER_MODE_VIBRATE) {
                mSoundIcon.setImageResource(R.drawable.neotica_ic_qs_vibrate);
                mSoundIcon.setAlpha(ALPHA_ON);
                mSoundLabel.setText(R.string.neotica_qs_vibrate);
                mSoundLabel.setTextColor(COLOR_TEXT_ON);
                mSoundInd.setBackgroundColor(COLOR_IND_BRIGHT);
            } else {
                mSoundIcon.setImageResource(R.drawable.neotica_ic_qs_sound);
                mSoundIcon.setAlpha(ALPHA_ON);
                mSoundLabel.setText(R.string.neotica_qs_sound);
                mSoundLabel.setTextColor(COLOR_TEXT_ON);
                mSoundInd.setBackgroundColor(COLOR_IND_ON);
            }
        } catch (Throwable t) {
            Log.w(TAG, "Failed to refresh sound state", t);
        }
    }

    // ------------------------------------------------------------- Brightness

    private int getBrightness() {
        return Settings.System.getInt(mContext.getContentResolver(),
                Settings.System.SCREEN_BRIGHTNESS, BRIGHTNESS_MED);
    }

    private void cycleBrightness() {
        try {
            int cur = getBrightness();
            int next;
            if (cur < 90) {
                next = BRIGHTNESS_MED;
            } else if (cur < 200) {
                next = BRIGHTNESS_HIGH;
            } else {
                next = BRIGHTNESS_LOW;
            }
            Settings.System.putInt(mContext.getContentResolver(),
                    Settings.System.SCREEN_BRIGHTNESS, next);
            IHardwareService hw = IHardwareService.Stub.asInterface(
                    ServiceManager.getService("hardware"));
            if (hw != null) {
                hw.setBacklights(next);
            }
        } catch (Throwable t) {
            Log.w(TAG, "Unable to set screen backlight", t);
        }
        refreshBrightness();
    }

    private void refreshBrightness() {
        if (mBrightIcon == null) return;
        try {
            int cur = getBrightness();
            if (cur < 90) {
                mBrightIcon.setAlpha(155);
                mBrightLabel.setText(R.string.neotica_qs_brightness_low);
                mBrightLabel.setTextColor(COLOR_TEXT_OFF);
                mBrightInd.setBackgroundColor(COLOR_IND_DIM);
            } else if (cur < 200) {
                mBrightIcon.setAlpha(215);
                mBrightLabel.setText(R.string.neotica_qs_brightness_med);
                mBrightLabel.setTextColor(COLOR_TEXT_ON);
                mBrightInd.setBackgroundColor(COLOR_IND_MID);
            } else {
                mBrightIcon.setAlpha(ALPHA_ON);
                mBrightLabel.setText(R.string.neotica_qs_brightness_high);
                mBrightLabel.setTextColor(COLOR_TEXT_ON);
                mBrightInd.setBackgroundColor(COLOR_IND_BRIGHT);
            }
        } catch (Throwable t) {
            Log.w(TAG, "Failed to refresh brightness state", t);
        }
    }

    // ---------------------------------------------------------- Auto-Rotation

    private boolean isRotationEnabled() {
        return Settings.System.getInt(mContext.getContentResolver(),
                Settings.System.ACCELEROMETER_ROTATION, 0) != 0;
    }

    private void toggleRotation() {
        try {
            boolean next = !isRotationEnabled();
            Settings.System.putInt(mContext.getContentResolver(),
                    Settings.System.ACCELEROMETER_ROTATION, next ? 1 : 0);
        } catch (Throwable t) {
            Log.w(TAG, "Failed to toggle rotation", t);
        }
        refreshRotation();
    }

    private void refreshRotation() {
        if (mRotateIcon == null) return;
        try {
            boolean on = isRotationEnabled();
            mRotateIcon.setAlpha(on ? ALPHA_ON : ALPHA_OFF);
            mRotateLabel.setTextColor(on ? COLOR_TEXT_ON : COLOR_TEXT_OFF);
            mRotateInd.setBackgroundColor(on ? COLOR_IND_ON : COLOR_IND_OFF);
        } catch (Throwable t) {
            Log.w(TAG, "Failed to refresh rotation state", t);
        }
    }
}
