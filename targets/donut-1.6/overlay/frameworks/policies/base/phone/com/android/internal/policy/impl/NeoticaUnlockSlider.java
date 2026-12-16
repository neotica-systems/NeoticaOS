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

package com.android.internal.policy.impl;

import com.android.internal.R;

import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.Rect;
import android.graphics.RectF;
import android.os.SystemClock;
import android.view.MotionEvent;
import android.view.View;

/**
 * NeoticaOS touch unlock control: an indigo pill track with a round emblem
 * thumb. Drag the thumb past the threshold to unlock; releasing early snaps
 * it back. The hardware Menu key keeps working as a fallback (see
 * {@link LockScreen}).
 */
class NeoticaUnlockSlider extends View {

    interface OnUnlockListener {
        void onUnlock();
    }

    private static final float UNLOCK_THRESHOLD = 0.75f;
    private static final int SNAP_BACK_MS = 220;

    private static final int COLOR_TRACK = 0xcc292653;
    private static final int COLOR_TRACK_STROKE = 0x99788acc;
    private static final int COLOR_FILL = 0x66788acc;
    private static final int COLOR_THUMB = 0xff5c6bc0;
    private static final int COLOR_THUMB_RING = 0xffc8d4ff;
    private static final int COLOR_LABEL = 0xffc8d4ff;

    private final float mDensity;
    private final Paint mPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint mTextPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final RectF mRect = new RectF();
    private final RectF mThumbRect = new RectF();
    private final Rect mEmblemSrc = new Rect();
    private final String mLabel;
    private final Bitmap mEmblem;

    private OnUnlockListener mListener;

    private boolean mDragging = false;
    private float mDragOffset;
    // thumb travel position, 0 = start edge, 1 = end edge
    private float mProgress = 0f;

    private boolean mSnapping = false;
    private long mSnapStart;
    private float mSnapFrom;

    NeoticaUnlockSlider(Context context) {
        super(context);
        mDensity = context.getResources().getDisplayMetrics().density;
        mLabel = context.getString(R.string.neotica_slide_to_unlock);
        mEmblem = BitmapFactory.decodeResource(context.getResources(),
                R.drawable.neotica_lock_emblem);
        if (mEmblem != null) {
            mEmblemSrc.set(0, 0, mEmblem.getWidth(), mEmblem.getHeight());
        }
        mTextPaint.setTextSize(16f * mDensity);
        mTextPaint.setTextAlign(Paint.Align.CENTER);
        mTextPaint.setColor(COLOR_LABEL);
        setFocusable(false);
    }

    void setOnUnlockListener(OnUnlockListener listener) {
        mListener = listener;
    }

    /** Put the thumb back at the start (called when the screen shows again). */
    void reset() {
        mDragging = false;
        mSnapping = false;
        mProgress = 0f;
        invalidate();
    }

    @Override
    protected void onMeasure(int widthMeasureSpec, int heightMeasureSpec) {
        final int w = View.MeasureSpec.getSize(widthMeasureSpec);
        setMeasuredDimension(w, (int) (56f * mDensity));
    }

    private float thumbSize() {
        return getHeight() - 8f * mDensity;
    }

    private float travel() {
        return getWidth() - thumbSize() - 8f * mDensity;
    }

    private void layoutThumb() {
        final float size = thumbSize();
        final float left = 4f * mDensity + mProgress * travel();
        final float top = (getHeight() - size) / 2f;
        mThumbRect.set(left, top, left + size, top + size);
    }

    @Override
    protected void onDraw(Canvas canvas) {
        if (mSnapping) {
            final long elapsed = SystemClock.uptimeMillis() - mSnapStart;
            if (elapsed >= SNAP_BACK_MS) {
                mSnapping = false;
                mProgress = 0f;
            } else {
                final float t = (float) elapsed / SNAP_BACK_MS;
                final float inv = 1f - t;
                // ease-out
                mProgress = mSnapFrom * (1f - (1f - inv * inv));
            }
        }

        final int w = getWidth();
        final int h = getHeight();
        final float radius = h / 2f;
        layoutThumb();

        // track
        mRect.set(1f, 1f, w - 1f, h - 1f);
        mPaint.setStyle(Paint.Style.FILL);
        mPaint.setColor(COLOR_TRACK);
        canvas.drawRoundRect(mRect, radius, radius, mPaint);

        // progress fill, from the left edge to the middle of the thumb
        if (mProgress > 0f) {
            mRect.set(1f, 1f, mThumbRect.centerX() + radius / 2f, h - 1f);
            mPaint.setColor(COLOR_FILL);
            canvas.drawRoundRect(mRect, radius, radius, mPaint);
        }

        mRect.set(1f, 1f, w - 1f, h - 1f);
        mPaint.setStyle(Paint.Style.STROKE);
        mPaint.setStrokeWidth(1f * mDensity);
        mPaint.setColor(COLOR_TRACK_STROKE);
        canvas.drawRoundRect(mRect, radius, radius, mPaint);

        // label fades out as the thumb moves
        final int alpha = (int) (255f * Math.max(0f, 1f - mProgress * 1.6f));
        if (alpha > 0) {
            mTextPaint.setAlpha(alpha);
            final float baseline = h / 2f - (mTextPaint.ascent() + mTextPaint.descent()) / 2f;
            final float labelCenter = (thumbSize() + 8f * mDensity + w) / 2f;
            canvas.drawText(mLabel, labelCenter, baseline, mTextPaint);
        }

        // thumb
        final float cx = mThumbRect.centerX();
        final float cy = mThumbRect.centerY();
        final float tr = mThumbRect.width() / 2f;
        mPaint.setStyle(Paint.Style.FILL);
        mPaint.setColor(COLOR_THUMB);
        canvas.drawCircle(cx, cy, tr, mPaint);
        mPaint.setStyle(Paint.Style.STROKE);
        mPaint.setStrokeWidth(2f * mDensity);
        mPaint.setColor(COLOR_THUMB_RING);
        canvas.drawCircle(cx, cy, tr - 1f * mDensity, mPaint);
        if (mEmblem != null) {
            final float inset = tr * 0.28f;
            mRect.set(mThumbRect.left + inset, mThumbRect.top + inset,
                    mThumbRect.right - inset, mThumbRect.bottom - inset);
            mPaint.setStyle(Paint.Style.FILL);
            mPaint.setFilterBitmap(true);
            canvas.drawBitmap(mEmblem, mEmblemSrc, mRect, mPaint);
        }

        if (mSnapping) {
            invalidate();
        }
    }

    @Override
    public boolean onTouchEvent(MotionEvent event) {
        final float x = event.getX();
        switch (event.getAction()) {
            case MotionEvent.ACTION_DOWN:
                layoutThumb();
                // generous touch slop around the thumb
                final float slop = 12f * mDensity;
                if (x >= mThumbRect.left - slop && x <= mThumbRect.right + slop) {
                    mSnapping = false;
                    mDragging = true;
                    mDragOffset = x - mThumbRect.left;
                    return true;
                }
                return false;
            case MotionEvent.ACTION_MOVE:
                if (mDragging) {
                    final float left = x - mDragOffset - 4f * mDensity;
                    final float t = travel();
                    mProgress = t <= 0f ? 0f : Math.max(0f, Math.min(1f, left / t));
                    invalidate();
                    return true;
                }
                return false;
            case MotionEvent.ACTION_UP:
            case MotionEvent.ACTION_CANCEL:
                if (mDragging) {
                    mDragging = false;
                    if (event.getAction() == MotionEvent.ACTION_UP
                            && mProgress >= UNLOCK_THRESHOLD) {
                        if (mListener != null) {
                            mListener.onUnlock();
                        }
                    } else {
                        mSnapFrom = mProgress;
                        mSnapStart = SystemClock.uptimeMillis();
                        mSnapping = true;
                    }
                    invalidate();
                    return true;
                }
                return false;
        }
        return false;
    }
}
