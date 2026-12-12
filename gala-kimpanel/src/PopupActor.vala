/*
 * Copyright (C) 2026 Milo / Pantheon Tools
 * SPDX-License-Identifier: GPL-3.0-or-later
 *
 * Pure-Wayland Clutter.Actor + Gala.Drawing.Canvas popup rendered directly
 * inside Gala's compositor ui_group at native fractional HiDPI scale.
 */

namespace GalaKimpanel {

    public class PopupActor : Clutter.Actor {
        private unowned Gala.WindowManager wm;
        private Gala.Drawing.Canvas canvas;
        private PanelState state;
        private LayoutResult? current_layout = null;

        private float current_scale = 1.0f;
        private float canvas_scale = 0.0f;
        private int canvas_w = 0;
        private int canvas_h = 0;
        private int active_mon_idx = -1;

        // Latest caret / spot rectangle from Fcitx5
        private int spot_x = 0;
        private int spot_y = 0;
        private int spot_w = 0;
        private int spot_h = 0;
        private bool spot_relative = false;
        private double spot_client_scale = 1.0;
        private bool has_spot = false;

        public bool wheel_for_paging { get; set; default = true; }

        public signal void candidate_clicked (int index);
        public signal void page_up_requested ();
        public signal void page_down_requested ();
        public signal void visibility_toggled (bool shown);

        public PopupActor (Gala.WindowManager wm, PanelState state) {
            this.wm = wm;
            this.state = state;

            reactive = true;
            visible = false;

            // Texture is always rendered at exact 1:1 monitor physical pixels and
            // positioned on exact physical-pixel-aligned logical coordinates, so
            // NEAREST guarantees zero OpenGL bilinear softening.
            set_content_scaling_filters (Clutter.ScalingFilter.NEAREST, Clutter.ScalingFilter.NEAREST);

            canvas = new Gala.Drawing.Canvas ();
            canvas.draw.connect (on_canvas_draw);
            content = canvas;
        }

        private int resolve_monitor_for_spot (Mtk.Rectangle spot) {
            unowned Meta.Display display = wm.get_display ();
            int sh = spot.height > 0 ? spot.height : 20;
            int sy = spot.height > 0 ? spot.y : spot.y - 20;
            Mtk.Rectangle query_rect = {
                spot.x,
                sy,
                spot.width > 0 ? spot.width : 1,
                sh
            };
            int mon_idx = display.get_monitor_index_for_rect (query_rect);
            if (mon_idx < 0) {
                mon_idx = display.get_current_monitor ();
            }
            if (mon_idx < 0) {
                mon_idx = display.get_primary_monitor ();
            }
            return mon_idx;
        }

        // Always query Mutter's exact fractional monitor scale (e.g. 1.25f).
        // NEVER use Clutter.Actor.get_resource_scale(), which calls ceilf() in
        // Mutter 51 (returning 2.0f on a 1.25x monitor and causing 0.625x blur!).
        private float resolve_monitor_scale (int mon_idx) {
            unowned Meta.Display display = wm.get_display ();
            int idx = mon_idx;
            if (idx < 0) {
                idx = display.get_current_monitor ();
            }
            if (idx < 0) {
                idx = display.get_primary_monitor ();
            }
            if (idx >= 0) {
                float ms = display.get_monitor_scale (idx);
                if (ms > 0.0f) {
                    return ms;
                }
            }
            return 1.0f;
        }

        public override void resource_scale_changed () {
            // Re-sync from Mutter's true fractional monitor scale rather than
            // Clutter's ceilf() resource scale so 1.25x never gets clobbered to 2.0x.
            float ms = resolve_monitor_scale (active_mon_idx);
            if (ms > 0.0f && Math.fabsf (ms - current_scale) > 0.001f) {
                current_scale = ms;
                if (visible && state.is_visible ()) {
                    sync_from_state ();
                }
            }
        }

        public void set_spot_rect (int x, int y, int w, int h, bool relative, double client_scale) {
            spot_x = x;
            spot_y = y;
            spot_w = w;
            spot_h = h;
            spot_relative = relative;
            spot_client_scale = (client_scale > 0.0) ? client_scale : 1.0;
            has_spot = true;

            if (visible && current_layout != null) {
                Mtk.Rectangle spot = resolve_stage_spot_rect ();
                int mon_idx = resolve_monitor_for_spot (spot);
                float target_scale = resolve_monitor_scale (mon_idx);
                if (Math.fabsf (target_scale - current_scale) > 0.001f) {
                    current_scale = target_scale;
                    current_layout = PanelRenderer.compute_layout (state, (double) current_scale);
                    reposition_with_spot (spot, mon_idx);
                    if (!apply_canvas_geometry ()) {
                        canvas.invalidate ();
                    }
                    queue_redraw ();
                } else {
                    reposition_with_spot (spot, mon_idx);
                }
            }
        }

        public void sync_from_state () {
            if (!state.is_visible ()) {
                hide_popup ();
                return;
            }

            Mtk.Rectangle spot = resolve_stage_spot_rect ();
            int mon_idx = resolve_monitor_for_spot (spot);
            current_scale = resolve_monitor_scale (mon_idx);

            current_layout = PanelRenderer.compute_layout (state, (double) current_scale);
            reposition_with_spot (spot, mon_idx);
            bool already_drawn = apply_canvas_geometry ();

            bool was_visible = visible;
            visible = true;
            unowned Clutter.Actor? parent = get_parent ();
            if (parent != null) {
                parent.set_child_above_sibling (this, null);
            }

            if (!already_drawn) {
                canvas.invalidate ();
            }
            queue_redraw ();

            if (!was_visible) {
                visibility_toggled (true);
            }
        }

        public void hide_popup () {
            state.hovered_candidate = -1;
            state.hovered_prev = false;
            state.hovered_next = false;

            if (visible) {
                visible = false;
                visibility_toggled (false);
            }
        }

        public void redraw_only () {
            if (!visible || current_layout == null) {
                return;
            }
            canvas.invalidate ();
            queue_redraw ();
        }

        // Compute smallest integer step q <= 8 so q * scale is an exact integer
        // (e.g. 1.25 -> 4, 1.5 -> 2, 1.75 -> 4, 2.0 -> 1) for 1:1 physical pixels.
        private static int scale_alignment_quantum (float scale) {
            for (int q = 1; q <= 8; q++) {
                float prod = scale * (float) q;
                if (Math.fabsf (prod - Math.roundf (prod)) < 0.002f) {
                    return q;
                }
            }
            return 1;
        }

        private static int align_up (int val, int quantum) {
            if (quantum <= 1) {
                return val;
            }
            int rem = val % quantum;
            return rem == 0 ? val : val + (quantum - rem);
        }

        private static int snap_nearest (int val, int quantum) {
            if (quantum <= 1) {
                return val;
            }
            return (int) Math.round ((double) val / (double) quantum) * quantum;
        }

        private bool apply_canvas_geometry () {
            if (current_layout == null) {
                return false;
            }
            int quantum = scale_alignment_quantum (current_scale);
            int w = align_up ((int) Math.ceil (current_layout.total_w), quantum);
            int h = align_up ((int) Math.ceil (current_layout.total_h), quantum);

            bool scale_changed = Math.fabsf (current_scale - canvas_scale) > 0.001f;
            bool size_changed = (w != canvas_w || h != canvas_h);
            bool already_drawn = false;

            if (scale_changed) {
                bool had_size = (canvas_w > 0 && canvas_h > 0);
                canvas_scale = current_scale;
                canvas.set_scale_factor (current_scale);
                if (had_size && !size_changed) {
                    already_drawn = true;
                }
            }
            if (size_changed) {
                canvas_w = w;
                canvas_h = h;
                set_size ((float) w, (float) h);
                canvas.set_size (w, h);
                already_drawn = true;
            }
            return already_drawn;
        }

        private Mtk.Rectangle resolve_stage_spot_rect () {
            unowned Meta.Display display = wm.get_display ();
            unowned Meta.Window? focus_win = display.get_focus_window ();

            if (!has_spot) {
                if (focus_win != null) {
                    var fr = focus_win.get_frame_rect ();
                    return {
                        fr.x + fr.width / 2,
                        fr.y + fr.height - 60,
                        1,
                        20
                    };
                }
                int mon = display.get_current_monitor ();
                var mg = display.get_monitor_geometry (mon);
                return {
                    mg.x + mg.width / 2,
                    mg.y + mg.height / 2,
                    1,
                    20
                };
            }

            if (spot_relative && focus_win != null) {
                double inv = 1.0 / spot_client_scale;
                Mtk.Rectangle proto = {
                    (int) Math.round ((double) spot_x * inv),
                    (int) Math.round ((double) spot_y * inv),
                    (int) Math.round ((double) spot_w * inv),
                    (int) Math.round ((double) spot_h * inv)
                };
                var stage_rect = focus_win.protocol_to_stage_rect (proto);

                var win_actor = focus_win.get_compositor_private () as Clutter.Actor;
                if (win_actor != null) {
                    stage_rect.x += (int) Math.round (win_actor.x);
                    stage_rect.y += (int) Math.round (win_actor.y);
                } else {
                    var buf = focus_win.get_buffer_rect ();
                    stage_rect.x += buf.x;
                    stage_rect.y += buf.y;
                }
                return stage_rect;
            }

            Mtk.Rectangle abs_rect = { spot_x, spot_y, spot_w, spot_h };
            if (focus_win != null) {
                return focus_win.protocol_to_stage_rect (abs_rect);
            }
            return abs_rect;
        }

        private void reposition_with_spot (Mtk.Rectangle spot, int mon_idx) {
            if (current_layout == null) {
                return;
            }
            unowned Meta.Display display = wm.get_display ();
            active_mon_idx = mon_idx;

            int sx = spot.x;
            int sy = spot.y;
            int sh = spot.height;
            if (sh <= 0) {
                sh = 20;
                sy -= 20;
            }

            Mtk.Rectangle mon = display.get_monitor_geometry (mon_idx);

            double card_w = current_layout.card_w;
            double card_h = current_layout.card_h;
            double edge_margin = 6.0;

            // Place visible card border cleanly 6px below caret
            double card_x = (double) sx;
            double card_y = (double) (sy + sh + ThemePalette.CARET_GAP);

            // Flip cleanly above caret if bottom would overflow the monitor
            double mon_bottom = (double) (mon.y + mon.height) - edge_margin;
            if (card_y + card_h > mon_bottom) {
                double above_y = (double) sy - card_h - (double) ThemePalette.CARET_GAP;
                if (above_y >= (double) mon.y + edge_margin) {
                    card_y = above_y;
                } else {
                    card_y = Math.fmax ((double) mon.y + edge_margin, mon_bottom - card_h);
                }
            }

            // Clamp horizontally & vertically inside the active monitor
            double min_x = (double) mon.x + edge_margin;
            double max_x = (double) (mon.x + mon.width) - card_w - edge_margin;
            if (max_x < min_x) {
                card_x = min_x;
            } else {
                card_x = card_x.clamp (min_x, max_x);
            }

            double min_y = (double) mon.y + edge_margin;
            double max_y = (double) (mon.y + mon.height) - card_h - edge_margin;
            if (max_y < min_y) {
                card_y = min_y;
            } else {
                card_y = card_y.clamp (min_y, max_y);
            }

            // Snap actor origin relative to monitor origin onto an exact
            // scale-alignment quantum (e.g. multiple of 4px at 1.25x => exact
            // integer physical pixel 5n, zero subpixel sampling blur).
            int quantum = scale_alignment_quantum (current_scale);
            int rel_x = (int) Math.round ((card_x - ThemePalette.SHADOW_LEFT) - (double) mon.x);
            int rel_y = (int) Math.round ((card_y - ThemePalette.SHADOW_TOP) - (double) mon.y);
            float actor_x = (float) (mon.x + snap_nearest (rel_x, quantum));
            float actor_y = (float) (mon.y + snap_nearest (rel_y, quantum));
            set_position (actor_x, actor_y);
        }

        private void on_canvas_draw (Cairo.Context cr, int width, int height) {
            if (current_layout == null) {
                return;
            }
            PanelRenderer.render (cr, current_layout, state, (double) current_scale);
        }

        private bool event_to_local (Clutter.Event event, out float lx, out float ly) {
            float sx, sy;
            event.get_coords (out sx, out sy);
            return transform_stage_point (sx, sy, out lx, out ly);
        }

        private bool update_hover (double lx, double ly) {
            if (current_layout == null) {
                return false;
            }
            int new_cand = -1;
            bool new_prev = false;
            bool new_next = false;

            if (current_layout.show_pager) {
                if (current_layout.prev_rect.contains (lx, ly)) {
                    new_prev = true;
                } else if (current_layout.next_rect.contains (lx, ly)) {
                    new_next = true;
                }
            }

            if (!new_prev && !new_next) {
                for (int i = 0; i < current_layout.items.length; i++) {
                    if (current_layout.items[i].rect.contains (lx, ly)) {
                        new_cand = current_layout.items[i].index;
                        break;
                    }
                }
            }

            bool changed = (new_cand != state.hovered_candidate) ||
                           (new_prev != state.hovered_prev) ||
                           (new_next != state.hovered_next);
            if (changed) {
                state.hovered_candidate = new_cand;
                state.hovered_prev = new_prev;
                state.hovered_next = new_next;
                redraw_only ();
            }
            return changed;
        }

        public override bool motion_event (Clutter.Event event) {
            float lx, ly;
            if (event_to_local (event, out lx, out ly)) {
                update_hover ((double) lx, (double) ly);
            }
            return Clutter.EVENT_PROPAGATE;
        }

        public override bool leave_event (Clutter.Event event) {
            if (state.hovered_candidate != -1 || state.hovered_prev || state.hovered_next) {
                state.hovered_candidate = -1;
                state.hovered_prev = false;
                state.hovered_next = false;
                redraw_only ();
            }
            return Clutter.EVENT_PROPAGATE;
        }

        public override bool button_press_event (Clutter.Event event) {
            if (current_layout == null) {
                return Clutter.EVENT_PROPAGATE;
            }
            uint32 button = event.get_button ();
            if (button != Clutter.Button.PRIMARY) {
                return Clutter.EVENT_PROPAGATE;
            }

            float lx, ly;
            if (!event_to_local (event, out lx, out ly)) {
                return Clutter.EVENT_PROPAGATE;
            }

            if (current_layout.show_pager) {
                if (current_layout.prev_rect.contains (lx, ly)) {
                    if (state.has_prev) {
                        page_up_requested ();
                    }
                    return Clutter.EVENT_STOP;
                }
                if (current_layout.next_rect.contains (lx, ly)) {
                    if (state.has_next) {
                        page_down_requested ();
                    }
                    return Clutter.EVENT_STOP;
                }
            }

            for (int i = 0; i < current_layout.items.length; i++) {
                if (current_layout.items[i].rect.contains (lx, ly)) {
                    candidate_clicked (current_layout.items[i].index);
                    return Clutter.EVENT_STOP;
                }
            }

            return Clutter.EVENT_PROPAGATE;
        }

        public override bool scroll_event (Clutter.Event event) {
            if (!wheel_for_paging || current_layout == null || !current_layout.has_candidates) {
                return Clutter.EVENT_PROPAGATE;
            }

            switch (event.get_scroll_direction ()) {
                case Clutter.ScrollDirection.UP:
                case Clutter.ScrollDirection.LEFT:
                    if (state.has_prev) {
                        page_up_requested ();
                    }
                    return Clutter.EVENT_STOP;

                case Clutter.ScrollDirection.DOWN:
                case Clutter.ScrollDirection.RIGHT:
                    if (state.has_next) {
                        page_down_requested ();
                    }
                    return Clutter.EVENT_STOP;

                default:
                    return Clutter.EVENT_PROPAGATE;
            }
        }
    }
}
