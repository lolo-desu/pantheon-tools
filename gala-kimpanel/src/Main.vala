/*
 * Copyright (C) 2026 Milo / Pantheon Tools
 * SPDX-License-Identifier: GPL-3.0-or-later
 *
 * Gala 8.6.2 pure-Wayland kimpanel (org.kde.impanel) compositor plugin.
 */

namespace GalaKimpanel {

    public class Plugin : Gala.Plugin {
        private unowned Gala.WindowManager? wm = null;
        private UserConfig user_config;
        private PanelState state;
        private PopupActor? popup = null;
        private DBusService? dbus_service = null;
        private TrayBridge? tray_bridge = null;

        private GLib.Settings? elem_color_settings = null;
        private GLib.Settings? gnome_iface_settings = null;
        private bool actor_tracked = false;

        public override void initialize (Gala.WindowManager wm) {
            this.wm = wm;

            user_config = new UserConfig ();
            user_config.load_from_fcitx5 ();

            state = new PanelState ();
            state.font_desc_str = user_config.font_desc;
            state.vertical_default = user_config.vertical_candidate_list;

            init_color_scheme_watchers ();

            popup = new PopupActor (wm, state);
            popup.wheel_for_paging = user_config.wheel_for_paging;
            popup.visibility_toggled.connect (on_popup_visibility_toggled);
            wm.ui_group.add_child (popup);

            dbus_service = new DBusService ();
            tray_bridge = new TrayBridge (dbus_service);

            popup.candidate_clicked.connect ((idx) => {
                dbus_service.emit_select_candidate (idx);
            });
            popup.page_up_requested.connect (() => {
                dbus_service.emit_page_up ();
            });
            popup.page_down_requested.connect (() => {
                dbus_service.emit_page_down ();
            });

            dbus_service.spot_rect_updated.connect ((x, y, w, h, rel, sc) => {
                popup.set_spot_rect (x, y, w, h, rel, sc);
            });

            dbus_service.lookup_table_updated.connect ((labels, texts, has_prev, has_next, cursor, layout) => {
                state.labels = labels;
                state.texts = texts;
                state.has_prev = has_prev;
                state.has_next = has_next;
                state.cursor_index = cursor;
                state.layout_hint = layout;
                state.hovered_candidate = -1;
                state.hovered_prev = false;
                state.hovered_next = false;
                popup.sync_from_state ();
            });

            dbus_service.lookup_table_cursor_updated.connect ((cursor) => {
                if (state.cursor_index != cursor) {
                    state.cursor_index = cursor;
                    popup.redraw_only ();
                }
            });

            dbus_service.preedit_text_updated.connect ((text) => {
                if (state.preedit_text != text) {
                    state.preedit_text = text;
                    popup.sync_from_state ();
                }
            });

            dbus_service.preedit_caret_updated.connect ((caret) => {
                if (state.preedit_caret != caret) {
                    state.preedit_caret = caret;
                    popup.redraw_only ();
                }
            });

            dbus_service.aux_text_updated.connect ((text) => {
                if (state.aux_text != text) {
                    state.aux_text = text;
                    popup.sync_from_state ();
                }
            });

            dbus_service.show_preedit_changed.connect ((show) => {
                if (state.show_preedit != show) {
                    state.show_preedit = show;
                    popup.sync_from_state ();
                }
            });

            dbus_service.show_aux_changed.connect ((show) => {
                if (state.show_aux != show) {
                    state.show_aux = show;
                    popup.sync_from_state ();
                }
            });

            dbus_service.show_lookup_table_changed.connect ((show) => {
                if (state.show_lookup != show) {
                    state.show_lookup = show;
                    popup.sync_from_state ();
                }
            });

            dbus_service.enable_changed.connect ((enabled) => {
                if (!enabled) {
                    state.show_preedit = false;
                    state.show_aux = false;
                    state.show_lookup = false;
                    popup.hide_popup ();
                }
            });

            dbus_service.properties_registered.connect ((props) => {
                tray_bridge.on_properties_registered (props);
            });
            dbus_service.property_updated.connect ((prop) => {
                tray_bridge.on_property_updated (prop);
            });
            dbus_service.property_removed.connect ((key) => {
                tray_bridge.on_property_removed (key);
            });

            dbus_service.backend_state_changed.connect ((active) => {
                tray_bridge.set_active (active);
                if (!active) {
                    state.show_preedit = false;
                    state.show_aux = false;
                    state.show_lookup = false;
                    popup.hide_popup ();
                } else {
                    user_config.load_from_fcitx5 ();
                    state.font_desc_str = user_config.font_desc;
                    state.vertical_default = user_config.vertical_candidate_list;
                    popup.wheel_for_paging = user_config.wheel_for_paging;
                }
            });

            dbus_service.start ();
        }

        public override void destroy () {
            if (tray_bridge != null) {
                tray_bridge.destroy ();
                tray_bridge = null;
            }
            if (dbus_service != null) {
                dbus_service.stop ();
                dbus_service = null;
            }
            if (popup != null) {
                if (actor_tracked) {
                    untrack_actor (popup);
                    actor_tracked = false;
                    update_region ();
                }
                popup.destroy ();
                popup = null;
            }
            elem_color_settings = null;
            gnome_iface_settings = null;
        }

        private void on_popup_visibility_toggled (bool shown) {
            if (popup == null) {
                return;
            }
            if (shown && !actor_tracked) {
                track_actor (popup);
                actor_tracked = true;
                update_region ();
            } else if (!shown && actor_tracked) {
                untrack_actor (popup);
                actor_tracked = false;
                update_region ();
            }
        }

        private void init_color_scheme_watchers () {
            unowned var schema_source = SettingsSchemaSource.get_default ();
            if (schema_source != null) {
                var elem_schema = schema_source.lookup ("io.elementary.settings-daemon.prefers-color-scheme", true);
                if (elem_schema != null && elem_schema.has_key ("color-scheme")) {
                    elem_color_settings = new GLib.Settings ("io.elementary.settings-daemon.prefers-color-scheme");
                    elem_color_settings.changed["color-scheme"].connect (refresh_color_scheme);
                }

                var gnome_schema = schema_source.lookup ("org.gnome.desktop.interface", true);
                if (gnome_schema != null && gnome_schema.has_key ("color-scheme")) {
                    gnome_iface_settings = new GLib.Settings ("org.gnome.desktop.interface");
                    gnome_iface_settings.changed["color-scheme"].connect (refresh_color_scheme);
                }
            }

            Gala.Drawing.StyleManager.get_instance ().notify["prefers-color-scheme"].connect (refresh_color_scheme);
            refresh_color_scheme ();
        }

        private bool detect_dark_mode () {
            if (elem_color_settings != null) {
                string val = elem_color_settings.get_string ("color-scheme");
                if (val == "prefer-dark") {
                    return true;
                }
                if (val == "prefer-light") {
                    return false;
                }
            }
            if (gnome_iface_settings != null) {
                string val = gnome_iface_settings.get_string ("color-scheme");
                if (val == "prefer-dark") {
                    return true;
                }
                if (val == "prefer-light") {
                    return false;
                }
            }
            return Gala.Drawing.StyleManager.get_instance ().prefers_color_scheme == Gala.Drawing.StyleManager.ColorScheme.DARK;
        }

        private void refresh_color_scheme () {
            bool dark = detect_dark_mode ();
            if (state.dark_mode != dark) {
                state.dark_mode = dark;
                if (popup != null) {
                    popup.redraw_only ();
                }
            }
        }
    }
}

public Gala.PluginInfo register_plugin () {
    return Gala.PluginInfo () {
        name = "Kimpanel",
        author = "Milo / Pantheon Tools",
        plugin_type = typeof (GalaKimpanel.Plugin),
        provides = Gala.PluginFunction.ADDITION,
        load_priority = Gala.LoadPriority.DEFERRED
    };
}
