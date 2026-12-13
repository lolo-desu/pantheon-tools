/*
 * Copyright (C) 2026 Milo / Pantheon Tools
 * SPDX-License-Identifier: GPL-3.0-or-later
 *
 * Per-window lifecycle manager attaching/detaching RoundedCornersEffect cleanly.
 *
 * Design notes:
 *  - Wayland windows attach to Meta.WindowActor so subsurfaces (video/WebGL/Electron)
 *    are rounded together with the main surface.
 *  - XWayland (X11) windows attach to MetaSurfaceActorX11 (first child of MetaWindowActor)
 *    so Mutter's server-side MetaShadow stays completely intact and unshifted.
 *  - Fullscreen, maximized, half-tiled, and minimized windows have the effect REMOVED
 *    (not merely disabled) so Mutter 51 Direct Scanout / unredirect stays active at 200Hz.
 */

namespace GalaRoundedCorners {

    public class TrackedWindow : GLib.Object {
        public const string EFFECT_NAME = "gala-rounded-corners";

        private unowned Meta.Window window;
        private unowned Meta.Display display;
        private unowned Config config;
        private unowned WindowTracker manager;

        private unowned Meta.WindowActor? window_actor = null;
        private unowned Clutter.Actor? target_actor = null;
        private RoundedCornersEffect? effect = null;
        private bool disposed = false;

        private ulong win_size_id = 0;
        private ulong win_pos_id = 0;
        private ulong win_max_h_id = 0;
        private ulong win_max_v_id = 0;
        private ulong win_fs_id = 0;
        private ulong win_min_id = 0;
        private ulong win_wmclass_id = 0;
        private ulong win_unmanaging_id = 0;
        private ulong win_unmanaged_id = 0;

        private ulong wa_child_added_id = 0;
        private ulong wa_destroy_id = 0;

        private ulong target_w_id = 0;
        private ulong target_h_id = 0;
        private ulong target_scale_id = 0;
        private ulong target_destroy_id = 0;

        public TrackedWindow (
            Meta.Window window,
            Meta.Display display,
            Config config,
            WindowTracker manager
        ) {
            this.window = window;
            this.display = display;
            this.config = config;
            this.manager = manager;

            win_size_id = window.size_changed.connect (sync);
            win_pos_id = window.position_changed.connect (sync);
            win_max_h_id = window.notify["maximized-horizontally"].connect (sync);
            win_max_v_id = window.notify["maximized-vertically"].connect (sync);
            win_fs_id = window.notify["fullscreen"].connect (sync);
            win_min_id = window.notify["minimized"].connect (sync);
            win_wmclass_id = window.notify["wm-class"].connect (sync);
            win_unmanaging_id = window.unmanaging.connect (on_window_closing);
            win_unmanaged_id = window.unmanaged.connect (on_window_closing);

            bind_window_actor (window.get_compositor_private () as Meta.WindowActor);
            sync ();
        }

        public void bind_window_actor (Meta.WindowActor? actor) {
            if (disposed || actor == null || actor == window_actor || actor.is_destroyed ()) {
                return;
            }
            unbind_window_actor ();
            window_actor = actor;
            wa_child_added_id = window_actor.child_added.connect (() => {
                sync ();
            });
            wa_destroy_id = window_actor.destroy.connect (() => {
                detach_target ();
                clear_window_actor_refs ();
            });
        }

        public void sync () {
            if (disposed) {
                return;
            }

            if (window_actor == null) {
                bind_window_actor (window.get_compositor_private () as Meta.WindowActor);
            }

            if (window_actor == null || window_actor.is_destroyed ()) {
                detach_target ();
                return;
            }

            if (!should_round ()) {
                detach_effect_only ();
                return;
            }

            unowned Clutter.Actor? desired_target = resolve_target_actor ();
            if (desired_target == null) {
                detach_effect_only ();
                return;
            }

            if (target_actor != desired_target) {
                detach_target ();
                attach_target (desired_target);
            }

            if (effect == null) {
                // Clean up any leftover instance with the same name just in case
                target_actor.remove_effect_by_name (EFFECT_NAME);
                effect = new RoundedCornersEffect ();
                target_actor.add_effect_with_name (EFFECT_NAME, effect);
            }

            update_uniforms ();
        }

        public void dispose_tracking () {
            if (disposed) {
                return;
            }
            disposed = true;

            detach_target ();
            unbind_window_actor ();

            disconnect_if_set (window, ref win_size_id);
            disconnect_if_set (window, ref win_pos_id);
            disconnect_if_set (window, ref win_max_h_id);
            disconnect_if_set (window, ref win_max_v_id);
            disconnect_if_set (window, ref win_fs_id);
            disconnect_if_set (window, ref win_min_id);
            disconnect_if_set (window, ref win_wmclass_id);
            disconnect_if_set (window, ref win_unmanaging_id);
            disconnect_if_set (window, ref win_unmanaged_id);
        }

        private void on_window_closing () {
            manager.untrack_window (window);
        }

        private bool should_round () {
            if (!config.enabled || config.radius <= 0.5f) {
                return false;
            }

            if (window.is_override_redirect ()) {
                return false;
            }

            switch (window.get_window_type ()) {
                case Meta.WindowType.NORMAL:
                case Meta.WindowType.DIALOG:
                case Meta.WindowType.MODAL_DIALOG:
                case Meta.WindowType.UTILITY:
                    break;
                default:
                    return false;
            }

            // Critical: completely remove effect for fullscreen (preserves 200Hz Direct Scanout),
            // maximized, half-tiled, and minimized windows.
            if (window.is_fullscreen () ||
                window.is_maximized () ||
                window.maximized_horizontally ||
                window.maximized_vertically ||
                window.get_tile_match () != null ||
                window.minimized) {
                return false;
            }

            if (config.is_excluded (
                    window.get_wm_class (),
                    window.get_wm_class_instance (),
                    window.get_gtk_application_id ())) {
                return false;
            }

            Mtk.Rectangle frame = window.get_frame_rect ();
            Mtk.Rectangle buf = window.get_buffer_rect ();
            if (frame.width < 16 || frame.height < 16 || buf.width < 16 || buf.height < 16) {
                return false;
            }

            return true;
        }

        private unowned Clutter.Actor? resolve_target_actor () {
            if (window_actor == null || window_actor.is_destroyed ()) {
                return null;
            }
            if (window.get_client_type () == Meta.WindowClientType.X11) {
                // Target MetaSurfaceActorX11 child so Mutter's MetaShadow stays intact
                return window_actor.get_first_child ();
            }
            // Target MetaWindowActorWayland so all subsurfaces are clipped together
            return window_actor;
        }

        private void attach_target (Clutter.Actor actor) {
            target_actor = actor;
            target_w_id = target_actor.notify["width"].connect (sync);
            target_h_id = target_actor.notify["height"].connect (sync);
            target_scale_id = target_actor.notify["resource-scale"].connect (sync);
            target_destroy_id = target_actor.destroy.connect (() => {
                effect = null;
                clear_target_refs ();
            });
        }

        private void detach_effect_only () {
            if (effect != null && target_actor != null) {
                target_actor.remove_effect (effect);
            }
            effect = null;
        }

        private void detach_target () {
            if (target_actor != null) {
                if (effect != null) {
                    target_actor.remove_effect (effect);
                }
                disconnect_if_set (target_actor, ref target_w_id);
                disconnect_if_set (target_actor, ref target_h_id);
                disconnect_if_set (target_actor, ref target_scale_id);
                disconnect_if_set (target_actor, ref target_destroy_id);
            }
            effect = null;
            target_actor = null;
        }

        private void clear_target_refs () {
            target_w_id = 0;
            target_h_id = 0;
            target_scale_id = 0;
            target_destroy_id = 0;
            target_actor = null;
        }

        private void unbind_window_actor () {
            if (window_actor != null) {
                disconnect_if_set (window_actor, ref wa_child_added_id);
                disconnect_if_set (window_actor, ref wa_destroy_id);
            }
            window_actor = null;
        }

        private void clear_window_actor_refs () {
            wa_child_added_id = 0;
            wa_destroy_id = 0;
            window_actor = null;
        }

        private void update_uniforms () {
            if (effect == null || target_actor == null || window_actor == null) {
                return;
            }

            Mtk.Rectangle frame = window.get_frame_rect ();
            Mtk.Rectangle buf = window.get_buffer_rect ();

            float off_x = 0.0f;
            float off_y = 0.0f;
            if (target_actor != window_actor) {
                target_actor.get_position (out off_x, out off_y);
            }

            float left = (float) (frame.x - buf.x) - off_x;
            float top = (float) (frame.y - buf.y) - off_y;
            float right = left + (float) frame.width;
            float bottom = top + (float) frame.height;

            float actor_w = (float) buf.width;
            float actor_h = (float) buf.height;
            if (actor_w <= 1.0f || actor_h <= 1.0f) {
                Clutter.ActorBox alloc = target_actor.get_allocation_box ();
                actor_w = alloc.get_width ();
                actor_h = alloc.get_height ();
            }

            bool has_csd_margin = config.keep_csd_shadows && (
                (left > 1.0f) ||
                (top > 1.0f) ||
                (right < actor_w - 1.0f) ||
                (bottom < actor_h - 1.0f)
            );

            float scale = target_actor.get_resource_scale ();
            if (scale <= 0.25f) {
                int mon = window.get_monitor ();
                if (mon >= 0) {
                    scale = display.get_monitor_scale (mon);
                }
            }
            if (scale <= 0.25f) {
                scale = 1.0f;
            }

            float border_rgb = manager.dark_mode ? 1.0f : 0.0f;

            effect.update_params (
                left,
                top,
                right,
                bottom,
                actor_w,
                actor_h,
                config.radius,
                scale,
                has_csd_margin,
                config.border_alpha,
                border_rgb,
                border_rgb,
                border_rgb
            );
        }

        private static void disconnect_if_set (GLib.Object? obj, ref ulong id) {
            if (obj != null && id != 0) {
                if (SignalHandler.is_connected (obj, id)) {
                    obj.disconnect (id);
                }
            }
            id = 0;
        }
    }

    public class WindowTracker : GLib.Object {
        public bool dark_mode { get; set; default = false; }

        private unowned Gala.WindowManager wm;
        private unowned Meta.Display display;
        private Config config;
        private HashTable<unowned Meta.Window, TrackedWindow> tracked;

        private ulong window_created_id = 0;
        private ulong window_monitor_id = 0;
        private ulong window_group_added_id = 0;
        private ulong config_changed_id = 0;

        public WindowTracker (Gala.WindowManager wm, Config config) {
            this.wm = wm;
            this.display = wm.get_display ();
            this.config = config;
            this.tracked = new HashTable<unowned Meta.Window, TrackedWindow> (direct_hash, direct_equal);

            config_changed_id = config.changed.connect (sync_all);
            window_created_id = display.window_created.connect (on_window_created);
            window_monitor_id = display.window_entered_monitor.connect (on_window_entered_monitor);
            window_group_added_id = wm.window_group.child_added.connect (on_window_group_child_added);

            // Attach to every existing window actor already managed by Gala
            foreach (unowned Meta.WindowActor actor in display.get_compositor ().get_window_actors ()) {
                track_window_actor (actor);
            }
        }

        public void sync_all () {
            tracked.foreach ((w, tw) => {
                tw.sync ();
            });
        }

        public void untrack_window (Meta.Window window) {
            TrackedWindow? tw = tracked.lookup (window);
            if (tw != null) {
                tw.dispose_tracking ();
                tracked.remove (window);
            }
        }

        public void destroy () {
            if (window_created_id != 0 && SignalHandler.is_connected (display, window_created_id)) {
                display.disconnect (window_created_id);
            }
            window_created_id = 0;

            if (window_monitor_id != 0 && SignalHandler.is_connected (display, window_monitor_id)) {
                display.disconnect (window_monitor_id);
            }
            window_monitor_id = 0;

            if (window_group_added_id != 0 && SignalHandler.is_connected (wm.window_group, window_group_added_id)) {
                wm.window_group.disconnect (window_group_added_id);
            }
            window_group_added_id = 0;

            if (config_changed_id != 0 && SignalHandler.is_connected (config, config_changed_id)) {
                config.disconnect (config_changed_id);
            }
            config_changed_id = 0;

            tracked.foreach ((w, tw) => {
                tw.dispose_tracking ();
            });
            tracked.remove_all ();
        }

        private void on_window_created (Meta.Window window) {
            ensure_tracked (window, window.get_compositor_private () as Meta.WindowActor);
        }

        private void on_window_entered_monitor (int monitor_index, Meta.Window window) {
            TrackedWindow? tw = tracked.lookup (window);
            if (tw != null) {
                tw.sync ();
            }
        }

        private void on_window_group_child_added (Clutter.Actor child) {
            unowned Meta.WindowActor? wa = child as Meta.WindowActor;
            if (wa != null) {
                track_window_actor (wa);
            }
        }

        private void track_window_actor (Meta.WindowActor actor) {
            if (actor.is_destroyed ()) {
                return;
            }
            unowned Meta.Window? win = actor.get_meta_window ();
            if (win != null) {
                ensure_tracked (win, actor);
            }
        }

        private void ensure_tracked (Meta.Window window, Meta.WindowActor? actor) {
            TrackedWindow? existing = tracked.lookup (window);
            if (existing != null) {
                if (actor != null) {
                    existing.bind_window_actor (actor);
                }
                existing.sync ();
                return;
            }

            var tw = new TrackedWindow (window, display, config, this);
            if (actor != null) {
                tw.bind_window_actor (actor);
                tw.sync ();
            }
            tracked.insert (window, tw);
        }
    }
}
