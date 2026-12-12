/*
 * Per-StatusNotifierItem Wingpanel.Indicator implementation
 * Handles IconName, IconThemePath, IconPixmap (ARGB32), ToolTip, Title, Status,
 * left/right/middle click, scroll, and native DBusMenu popover.
 * SPDX-License-Identifier: MIT
 */

namespace Tray {
    internal class UserIconTheme : Object {
        private static UserIconTheme? instance = null;

        public signal void changed ();

        private GLib.Settings? iface_settings = null;
        private Gtk.IconTheme custom_theme;
        private string active_theme_name = "";

        private UserIconTheme () {
            custom_theme = new Gtk.IconTheme ();

            unowned var schema_source = SettingsSchemaSource.get_default ();
            if (schema_source != null) {
                var schema = schema_source.lookup ("org.gnome.desktop.interface", true);
                if (schema != null && schema.has_key ("icon-theme")) {
                    iface_settings = new GLib.Settings ("org.gnome.desktop.interface");
                    iface_settings.changed["icon-theme"].connect (() => {
                        sync_theme_name ();
                        changed ();
                    });
                }
            }

            sync_theme_name ();
        }

        public static UserIconTheme get_default () {
            if (instance == null) {
                instance = new UserIconTheme ();
            }
            return instance;
        }

        private void sync_theme_name () {
            string name = "";
            if (iface_settings != null) {
                name = iface_settings.get_string ("icon-theme").strip ();
            }
            if (name == "") {
                unowned var display = Gdk.Display.get_default ();
                if (display != null) {
                    name = Gtk.IconTheme.get_for_display (display).theme_name;
                }
            }
            if (name != "" && name != active_theme_name) {
                active_theme_name = name;
                custom_theme.set_theme_name (name);
            }
        }

        private bool lookup_in_theme (
            Gtk.Image image,
            string icon_name,
            int pixel_size,
            int scale,
            bool prefer_symbolic
        ) {
            unowned var display = Gdk.Display.get_default ();
            Gtk.IconTheme? display_theme = display != null ? Gtk.IconTheme.get_for_display (display) : null;
            bool wingpanel_overrode_theme = (
                display_theme != null &&
                active_theme_name != "" &&
                display_theme.theme_name != active_theme_name
            );

            // 1. Check user's configured GSettings icon theme first (e.g. elementary-pantheon-milo)
            //    since io.elementary.wingpanel hardcodes gtk-icon-theme-name="elementary".
            if (wingpanel_overrode_theme) {
                if (prefer_symbolic && !icon_name.has_suffix ("-symbolic") && custom_theme.has_icon (icon_name + "-symbolic")) {
                    var p = custom_theme.lookup_icon (
                        icon_name + "-symbolic",
                        null,
                        pixel_size,
                        scale,
                        Gtk.TextDirection.NONE,
                        Gtk.IconLookupFlags.FORCE_SYMBOLIC
                    );
                    if (p != null) {
                        image.set_from_paintable (p);
                        return true;
                    }
                }
                if (custom_theme.has_icon (icon_name)) {
                    var flags = icon_name.has_suffix ("-symbolic")
                        ? Gtk.IconLookupFlags.FORCE_SYMBOLIC
                        : Gtk.IconLookupFlags.NONE;
                    var p = custom_theme.lookup_icon (
                        icon_name,
                        null,
                        pixel_size,
                        scale,
                        Gtk.TextDirection.NONE,
                        flags
                    );
                    if (p != null) {
                        image.set_from_paintable (p);
                        return true;
                    }
                }
            }

            // 2. Standard display IconTheme lookup
            if (display_theme != null) {
                if (prefer_symbolic && !icon_name.has_suffix ("-symbolic") && display_theme.has_icon (icon_name + "-symbolic")) {
                    image.set_from_icon_name (icon_name + "-symbolic");
                    return true;
                }
                if (display_theme.has_icon (icon_name)) {
                    image.set_from_icon_name (icon_name);
                    return true;
                }
            }

            return false;
        }

        public bool apply_to_image (
            Gtk.Image image,
            string name,
            int pixel_size,
            int scale,
            bool is_fcitx,
            bool prefer_symbolic = true
        ) {
            if (name == "") {
                return false;
            }
            int eff_scale = scale >= 1 ? scale : 1;

            // Prefer dedicated Pantheon symbolic English keycap [A] for Fcitx keyboard mode
            // without overriding generic input-keyboard-symbolic in Settings/apps.
            if (is_fcitx && (name == "input-keyboard-symbolic" || name == "input-keyboard")) {
                if (lookup_in_theme (image, "fcitx-kbd-symbolic", pixel_size, eff_scale, true)) {
                    return true;
                }
            }

            return lookup_in_theme (image, name, pixel_size, eff_scale, prefer_symbolic);
        }
    }

    private class PixmapData : Object {
        public int32 width;
        public int32 height;
        public uint8[] argb_bytes;

        public PixmapData (int32 width, int32 height, owned uint8[] argb_bytes) {
            this.width = width;
            this.height = height;
            this.argb_bytes = (owned) argb_bytes;
        }
    }

    public class ItemIndicator : Wingpanel.Indicator {
        private const string SNI_INTERFACE = "org.kde.StatusNotifierItem";
        private const int ICON_PIXEL_SIZE = 16;

        public signal void ready ();
        public signal void vanished ();

        private DBusConnection connection;
        private string bus_name;
        private string object_path;

        private Gtk.Box? display_box = null;
        private Gtk.Image? icon_image = null;
        private Gtk.Label? ayatana_label = null;
        private DBusMenuView? menu_view = null;

        private uint signal_sub_id = 0;
        private uint refresh_timeout_id = 0;
        private bool is_registered = false;
        private bool is_ready = false;
        private bool active = false;
        private uint64 generation = 0;
        public int64 cooldown_until { get; private set; default = 0; }

        // Cached SNI properties
        private string item_id = "";
        private string item_title = "";
        private string item_status = "Active";
        private string icon_name = "";
        private string attention_icon_name = "";
        private string icon_theme_path = "";
        private string menu_path = "";
        private string x_ayatana_label = "";
        private string tooltip_title = "";
        private string tooltip_body = "";
        private bool item_is_menu = false;

        private Gee.ArrayList<PixmapData> icon_pixmaps;
        private Gee.ArrayList<PixmapData> attention_pixmaps;

        public ItemIndicator (
            DBusConnection connection,
            string bus_name,
            string object_path,
            string code_name
        ) {
            Object (code_name: code_name);
            this.connection = connection;
            this.bus_name = bus_name;
            this.object_path = object_path;
        }

        construct {
            icon_pixmaps = new Gee.ArrayList<PixmapData> ();
            attention_pixmaps = new Gee.ArrayList<PixmapData> ();
            visible = false;
        }

        public bool registered_in_wingpanel {
            get { return is_registered; }
            set { is_registered = value; }
        }

        public void bind (string new_bus_name, string new_object_path) {
            detach_internal (false);

            generation++;
            bus_name = new_bus_name;
            object_path = new_object_path;
            active = true;
            is_ready = false;

            item_id = "";
            item_title = "";
            item_status = "Active";
            icon_name = "";
            attention_icon_name = "";
            icon_theme_path = "";
            menu_path = "";
            x_ayatana_label = "";
            tooltip_title = "";
            tooltip_body = "";
            item_is_menu = false;
            icon_pixmaps.clear ();
            attention_pixmaps.clear ();

            if (menu_view != null) {
                menu_view.rebind (bus_name);
            }

            signal_sub_id = connection.signal_subscribe (
                bus_name,
                SNI_INTERFACE,
                null,
                object_path,
                null,
                DBusSignalFlags.NONE,
                on_sni_signal
            );

            refresh_properties ();
        }

        public void start () {
            bind (bus_name, object_path);
        }

        public void detach () {
            detach_internal (true);
        }

        private void detach_internal (bool hide_indicator) {
            generation++;
            active = false;
            is_ready = false;

            if (refresh_timeout_id != 0) {
                Source.remove (refresh_timeout_id);
                refresh_timeout_id = 0;
            }
            if (signal_sub_id != 0) {
                connection.signal_unsubscribe (signal_sub_id);
                signal_sub_id = 0;
            }
            if (menu_view != null) {
                menu_view.teardown ();
            }
            if (hide_indicator) {
                this.close ();
                this.visible = false;
                cooldown_until = get_monotonic_time () + 600000;
            }
        }

        public override Gtk.Widget get_display_widget () {
            if (display_box == null) {
                display_box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 4) {
                    valign = Gtk.Align.CENTER,
                    halign = Gtk.Align.CENTER
                };

                icon_image = new Gtk.Image () {
                    pixel_size = ICON_PIXEL_SIZE,
                    valign = Gtk.Align.CENTER,
                    halign = Gtk.Align.CENTER
                };
                icon_image.notify["scale-factor"].connect (() => {
                    update_icon ();
                });
                UserIconTheme.get_default ().changed.connect (() => {
                    update_icon ();
                });
                display_box.append (icon_image);

                ayatana_label = new Gtk.Label ("") {
                    valign = Gtk.Align.CENTER,
                    visible = false
                };
                display_box.append (ayatana_label);

                setup_input_controllers (display_box);
                apply_ui_state ();
            }

            return display_box;
        }

        public override Gtk.Widget? get_widget () {
            if (menu_view == null) {
                menu_view = new DBusMenuView (connection, bus_name);
                menu_view.request_close.connect (() => {
                    this.close ();
                });
                menu_view.request_activate.connect (() => {
                    call_activate (false);
                });
                menu_view.set_fallback_title (get_display_name ());
                if (menu_path != "") {
                    menu_view.set_menu_path (menu_path);
                }
            }

            return menu_view;
        }

        public override void opened () {
            if (menu_view != null) {
                menu_view.on_opened ();
            }
        }

        public override void closed () {
            if (menu_view != null) {
                menu_view.on_closed ();
            }
        }

        private void setup_input_controllers (Gtk.Widget target) {
            // Left click: Activate(x, y) unless ItemIsMenu == true (which bubbles to Wingpanel popover)
            var left_click = new Gtk.GestureClick () {
                button = Gdk.BUTTON_PRIMARY
            };
            left_click.pressed.connect ((gesture, n_press, x, y) => {
                if (!item_is_menu) {
                    gesture.set_state (Gtk.EventSequenceState.CLAIMED);
                    call_activate (true);
                }
                // When item_is_menu == true, let event bubble to Wingpanel's IndicatorEntry
                // so Wingpanel opens its native IndicatorPopover cleanly.
            });
            target.add_controller (left_click);

            // Right click: Open native DBusMenu popover if available, else ContextMenu(x, y)
            var right_click = new Gtk.GestureClick () {
                button = Gdk.BUTTON_SECONDARY
            };
            right_click.pressed.connect ((gesture, n_press, x, y) => {
                gesture.set_state (Gtk.EventSequenceState.CLAIMED);
                if (has_dbusmenu ()) {
                    toggle_wingpanel_popover ();
                } else {
                    call_context_menu ();
                }
            });
            target.add_controller (right_click);

            // Middle click: SecondaryActivate(x, y)
            var middle_click = new Gtk.GestureClick () {
                button = Gdk.BUTTON_MIDDLE
            };
            middle_click.pressed.connect ((gesture, n_press, x, y) => {
                gesture.set_state (Gtk.EventSequenceState.CLAIMED);
                call_secondary_activate ();
            });
            target.add_controller (middle_click);

            // Scroll wheel: Scroll(delta, orientation)
            var scroll = new Gtk.EventControllerScroll (
                Gtk.EventControllerScrollFlags.VERTICAL | Gtk.EventControllerScrollFlags.HORIZONTAL
            );
            scroll.scroll.connect ((dx, dy) => {
                if (dy.abs () > 0.01) {
                    call_scroll ((int32) Math.round (dy * 120.0), "vertical");
                    return Gdk.EVENT_STOP;
                }
                if (dx.abs () > 0.01) {
                    call_scroll ((int32) Math.round (dx * 120.0), "horizontal");
                    return Gdk.EVENT_STOP;
                }
                return Gdk.EVENT_PROPAGATE;
            });
            target.add_controller (scroll);
        }

        private bool has_dbusmenu () {
            return menu_path != "" && menu_path != "/";
        }

        private void toggle_wingpanel_popover () {
            unowned var app = GLib.Application.get_default ();
            if (app != null) {
                app.activate_action ("toggle-indicator", new Variant.string (code_name));
            }
        }

        private void call_activate (bool fallback_to_menu) {
            if (!active) {
                return;
            }
            uint64 gen = generation;

            connection.call.begin (
                bus_name,
                object_path,
                SNI_INTERFACE,
                "Activate",
                new Variant ("(ii)", 0, 0),
                null,
                DBusCallFlags.NONE,
                3000,
                null,
                (obj, res) => {
                    try {
                        connection.call.end (res);
                    } catch (Error e) {
                        debug ("wingpanel-tray: Activate failed for %s: %s", bus_name, e.message);
                        if (fallback_to_menu && has_dbusmenu () && active && gen == generation) {
                            toggle_wingpanel_popover ();
                        }
                    }
                }
            );
        }

        private void call_secondary_activate () {
            if (!active) {
                return;
            }

            connection.call.begin (
                bus_name,
                object_path,
                SNI_INTERFACE,
                "SecondaryActivate",
                new Variant ("(ii)", 0, 0),
                null,
                DBusCallFlags.NONE,
                3000,
                null,
                (obj, res) => {
                    try {
                        connection.call.end (res);
                    } catch (Error e) {
                        debug ("wingpanel-tray: SecondaryActivate failed for %s: %s", bus_name, e.message);
                    }
                }
            );
        }

        private void call_context_menu () {
            if (!active) {
                return;
            }
            uint64 gen = generation;

            connection.call.begin (
                bus_name,
                object_path,
                SNI_INTERFACE,
                "ContextMenu",
                new Variant ("(ii)", 0, 0),
                null,
                DBusCallFlags.NONE,
                3000,
                null,
                (obj, res) => {
                    try {
                        connection.call.end (res);
                    } catch (Error e) {
                        debug ("wingpanel-tray: ContextMenu failed for %s: %s", bus_name, e.message);
                        if (has_dbusmenu () && active && gen == generation) {
                            toggle_wingpanel_popover ();
                        }
                    }
                }
            );
        }

        private void call_scroll (int32 delta, string orientation) {
            if (!active) {
                return;
            }

            connection.call.begin (
                bus_name,
                object_path,
                SNI_INTERFACE,
                "Scroll",
                new Variant ("(is)", delta, orientation),
                null,
                DBusCallFlags.NONE,
                2000,
                null,
                (obj, res) => {
                    try {
                        connection.call.end (res);
                    } catch (Error e) {
                        debug ("wingpanel-tray: Scroll failed for %s: %s", bus_name, e.message);
                    }
                }
            );
        }

        private void on_sni_signal (
            DBusConnection conn,
            string? sender_name,
            string object_path,
            string interface_name,
            string signal_name,
            Variant parameters
        ) {
            if (!active) {
                return;
            }

            switch (signal_name) {
                case "NewStatus":
                    if (parameters.n_children () >= 1 && parameters.get_child_value (0).is_of_type (VariantType.STRING)) {
                        item_status = parameters.get_child_value (0).get_string ();
                        apply_ui_state ();
                    }
                    schedule_refresh ();
                    break;
                case "NewIconThemePath":
                    if (parameters.n_children () >= 1 && parameters.get_child_value (0).is_of_type (VariantType.STRING)) {
                        icon_theme_path = parameters.get_child_value (0).get_string ();
                    }
                    schedule_refresh ();
                    break;
                case "XAyatanaNewLabel":
                    if (parameters.n_children () >= 1 && parameters.get_child_value (0).is_of_type (VariantType.STRING)) {
                        x_ayatana_label = parameters.get_child_value (0).get_string ();
                        apply_ui_state ();
                    }
                    break;
                case "NewIcon":
                case "NewAttentionIcon":
                case "NewOverlayIcon":
                case "NewTitle":
                case "NewToolTip":
                    schedule_refresh ();
                    break;
            }
        }

        private void schedule_refresh () {
            if (!active || refresh_timeout_id != 0) {
                return;
            }
            refresh_timeout_id = Timeout.add (30, () => {
                refresh_timeout_id = 0;
                refresh_properties ();
                return Source.REMOVE;
            });
        }

        public void refresh_properties () {
            if (!active) {
                return;
            }
            uint64 gen = generation;

            connection.call.begin (
                bus_name,
                object_path,
                "org.freedesktop.DBus.Properties",
                "GetAll",
                new Variant ("(s)", SNI_INTERFACE),
                new VariantType ("(a{sv})"),
                DBusCallFlags.NONE,
                3000,
                null,
                (obj, res) => {
                    if (!active || gen != generation) {
                        return;
                    }
                    try {
                        var reply = connection.call.end (res);
                        var dict = reply.get_child_value (0);
                        parse_properties_dict (dict);
                        finish_refresh ();
                    } catch (Error e) {
                        if (e is DBusError.SERVICE_UNKNOWN || e is DBusError.NAME_HAS_NO_OWNER || e is DBusError.UNKNOWN_OBJECT) {
                            vanished ();
                            return;
                        }
                        debug ("wingpanel-tray: GetAll failed for %s%s (%s), falling back to individual Get", bus_name, object_path, e.message);
                        fetch_properties_individually (gen);
                    }
                }
            );
        }

        private void fetch_properties_individually (uint64 gen) {
            string[] prop_names = {
                "Id", "Title", "Status", "IconName", "IconPixmap",
                "AttentionIconName", "AttentionIconPixmap",
                "IconThemePath", "Menu", "ItemIsMenu", "ToolTip", "XAyatanaLabel"
            };

            int remaining = prop_names.length;
            foreach (var prop in prop_names) {
                string prop_copy = prop;
                connection.call.begin (
                    bus_name,
                    object_path,
                    "org.freedesktop.DBus.Properties",
                    "Get",
                    new Variant ("(ss)", SNI_INTERFACE, prop_copy),
                    new VariantType ("(v)"),
                    DBusCallFlags.NONE,
                    2000,
                    null,
                    (obj, res) => {
                        if (!active || gen != generation) {
                            return;
                        }
                        try {
                            var reply = connection.call.end (res);
                            var val = reply.get_child_value (0).get_variant ();
                            apply_single_property (prop_copy, val);
                        } catch (Error e) {
                            // optional property missing
                        }
                        remaining--;
                        if (remaining == 0) {
                            finish_refresh ();
                        }
                    }
                );
            }
        }

        private void parse_properties_dict (Variant dict) {
            var iter = dict.iterator ();
            string? key = null;
            Variant? val = null;
            while (iter.next ("{sv}", &key, &val)) {
                if (key != null && val != null) {
                    apply_single_property (key, val);
                }
            }
        }

        private void apply_single_property (string key, Variant val) {
            switch (key) {
                case "Id":
                    if (val.is_of_type (VariantType.STRING)) {
                        item_id = val.get_string ();
                    }
                    break;
                case "Title":
                    if (val.is_of_type (VariantType.STRING)) {
                        item_title = val.get_string ();
                    }
                    break;
                case "Status":
                    if (val.is_of_type (VariantType.STRING)) {
                        item_status = val.get_string ();
                    }
                    break;
                case "IconName":
                    if (val.is_of_type (VariantType.STRING)) {
                        icon_name = val.get_string ();
                    }
                    break;
                case "AttentionIconName":
                    if (val.is_of_type (VariantType.STRING)) {
                        attention_icon_name = val.get_string ();
                    }
                    break;
                case "IconThemePath":
                    if (val.is_of_type (VariantType.STRING)) {
                        icon_theme_path = val.get_string ();
                    }
                    break;
                case "ItemIsMenu":
                    if (val.is_of_type (VariantType.BOOLEAN)) {
                        item_is_menu = val.get_boolean ();
                    }
                    break;
                case "Menu":
                    if (val.is_of_type (VariantType.OBJECT_PATH) || val.is_of_type (VariantType.STRING)) {
                        menu_path = val.get_string ();
                    }
                    break;
                case "XAyatanaLabel":
                    if (val.is_of_type (VariantType.STRING)) {
                        x_ayatana_label = val.get_string ();
                    }
                    break;
                case "IconPixmap":
                    parse_pixmap_array (val, icon_pixmaps);
                    break;
                case "AttentionIconPixmap":
                    parse_pixmap_array (val, attention_pixmaps);
                    break;
                case "ToolTip":
                    parse_tooltip (val);
                    break;
            }
        }

        private static void parse_pixmap_array (Variant val, Gee.ArrayList<PixmapData> target) {
            target.clear ();
            if (!val.is_container ()) {
                return;
            }

            var iter = val.iterator ();
            Variant? elem = null;
            while ((elem = iter.next_value ()) != null) {
                if (!elem.is_container () || elem.n_children () < 3) {
                    continue;
                }
                var w_v = elem.get_child_value (0);
                var h_v = elem.get_child_value (1);
                var bytes_v = elem.get_child_value (2);

                if (!w_v.is_of_type (VariantType.INT32) || !h_v.is_of_type (VariantType.INT32)) {
                    continue;
                }

                int32 w = w_v.get_int32 ();
                int32 h = h_v.get_int32 ();
                size_t expected = (size_t) w * (size_t) h * 4;
                if (w <= 0 || h <= 0 || w > 1024 || h > 1024) {
                    continue;
                }

                size_t n_bytes = bytes_v.get_size ();
                if (n_bytes < expected) {
                    continue;
                }

                unowned uint8[] raw = (uint8[]) bytes_v.get_data ();
                uint8[] copy = new uint8[expected];
                Memory.copy (copy, raw, expected);
                target.add (new PixmapData (w, h, (owned) copy));
            }
        }

        private void parse_tooltip (Variant val) {
            tooltip_title = "";
            tooltip_body = "";

            if (val.is_of_type (VariantType.STRING)) {
                tooltip_title = clean_plain_text (val.get_string ());
                return;
            }

            if (val.is_container () && val.n_children () >= 4) {
                var t_v = val.get_child_value (2);
                var d_v = val.get_child_value (3);
                if (t_v.is_of_type (VariantType.STRING)) {
                    tooltip_title = clean_plain_text (t_v.get_string ());
                }
                if (d_v.is_of_type (VariantType.STRING)) {
                    tooltip_body = clean_plain_text (d_v.get_string ());
                }
            }
        }

        private void finish_refresh () {
            if (!active) {
                return;
            }

            apply_ui_state ();

            if (menu_view != null) {
                menu_view.set_fallback_title (get_display_name ());
                menu_view.set_menu_path (menu_path);
            }

            if (!is_ready) {
                is_ready = true;
                visible = true;
                ready ();
            }
        }

        private void apply_ui_state () {
            if (display_box == null || icon_image == null) {
                return;
            }

            update_icon ();
            update_tooltip ();

            if (ayatana_label != null) {
                string trimmed = x_ayatana_label.strip ();
                ayatana_label.label = trimmed;
                ayatana_label.visible = trimmed != "";
            }
        }

        private string get_display_name () {
            if (item_title != "") {
                return item_title;
            }
            if (tooltip_title != "") {
                return tooltip_title;
            }
            if (item_id != "") {
                return item_id;
            }
            return bus_name;
        }

        private void update_tooltip () {
            if (display_box == null) {
                return;
            }

            string tip = "";
            if (tooltip_title != "" && tooltip_body != "" && tooltip_body != tooltip_title) {
                tip = "%s\n%s".printf (tooltip_title, tooltip_body);
            } else if (tooltip_title != "") {
                tip = tooltip_title;
            } else if (tooltip_body != "") {
                tip = tooltip_body;
            } else if (item_title != "") {
                tip = item_title;
            } else if (item_id != "") {
                tip = item_id;
            }

            display_box.tooltip_text = tip != "" ? tip : null;
        }

        private void update_icon () {
            if (icon_image == null) {
                return;
            }

            int scale = icon_image.get_scale_factor ();
            if (scale < 1) {
                scale = 1;
            }
            int target_px = ICON_PIXEL_SIZE * scale;

            if (item_status == "NeedsAttention") {
                if (try_apply_icon (attention_icon_name, attention_pixmaps, target_px, scale)) {
                    return;
                }
            }

            if (try_apply_icon (icon_name, icon_pixmaps, target_px, scale)) {
                return;
            }

            icon_image.set_from_icon_name ("application-x-executable-symbolic");
        }

        private bool try_apply_icon (
            string name,
            Gee.ArrayList<PixmapData> pixmaps,
            int target_px,
            int scale
        ) {
            // 1. Absolute path passed as IconName (common in Electron / WeChat / QQ)
            if (name.has_prefix ("/") && FileUtils.test (name, FileTest.IS_REGULAR)) {
                var paintable = load_paintable_from_file (name, target_px, scale);
                if (paintable != null) {
                    icon_image.set_from_paintable (paintable);
                    return true;
                }
            }

            // 2. Custom IconThemePath lookup (direct files, Gtk.IconTheme, common subdirs)
            if (name != "" && icon_theme_path != "" && FileUtils.test (icon_theme_path, FileTest.IS_DIR)) {
                var paintable = load_from_theme_path (icon_theme_path, name, target_px, scale);
                if (paintable != null) {
                    icon_image.set_from_paintable (paintable);
                    return true;
                }
            }

            // 3. User's GSettings IconTheme (bypassing Wingpanel's hardcoded "elementary")
            //    with fallback to system GTK4 display IconTheme.
            if (name != "") {
                bool is_fcitx = (item_id == "Fcitx" || item_id.ascii_down ().has_prefix ("fcitx"));
                if (UserIconTheme.get_default ().apply_to_image (icon_image, name, ICON_PIXEL_SIZE, scale, is_fcitx, true)) {
                    return true;
                }
            }

            // 4. IconPixmap (ARGB32 network-byte-order buffers used by Electron/Qt/Steam/QQ/WeChat/Discord)
            if (pixmaps.size > 0) {
                var tex = texture_from_pixmaps (pixmaps, target_px);
                if (tex != null) {
                    icon_image.set_from_paintable (tex);
                    return true;
                }
            }

            return false;
        }

        private static Gdk.Paintable? load_from_theme_path (
            string theme_path,
            string icon_name,
            int target_px,
            int scale
        ) {
            string[] exts = { "", ".svg", ".png", ".xpm", ".ico" };

            // 2a. Direct file in theme_path (Electron / Sunshine / Steam temp icon dirs)
            foreach (var ext in exts) {
                string candidate = Path.build_filename (theme_path, icon_name + ext);
                if (FileUtils.test (candidate, FileTest.IS_REGULAR)) {
                    var p = load_paintable_from_file (candidate, target_px, scale);
                    if (p != null) {
                        return p;
                    }
                }
            }

            // 2b. Structured icon theme inside theme_path via isolated Gtk.IconTheme
            var custom_theme = new Gtk.IconTheme ();
            custom_theme.add_search_path (theme_path);
            if (custom_theme.has_icon (icon_name)) {
                return custom_theme.lookup_icon (
                    icon_name,
                    null,
                    ICON_PIXEL_SIZE,
                    scale,
                    Gtk.TextDirection.NONE,
                    Gtk.IconLookupFlags.NONE
                );
            }

            // 2c. Common unstructured subdirectories inside IconThemePath
            string[] subdirs = {
                "hicolor/scalable/apps",
                "hicolor/scalable/status",
                "hicolor/48x48/apps",
                "hicolor/32x32/apps",
                "hicolor/24x24/apps",
                "hicolor/22x22/apps",
                "hicolor/16x16/apps",
                "scalable/apps",
                "scalable/status",
                "apps",
                "status"
            };
            foreach (var sub in subdirs) {
                foreach (var ext in exts) {
                    string candidate = Path.build_filename (theme_path, sub, icon_name + ext);
                    if (FileUtils.test (candidate, FileTest.IS_REGULAR)) {
                        var p = load_paintable_from_file (candidate, target_px, scale);
                        if (p != null) {
                            return p;
                        }
                    }
                }
            }

            return null;
        }

        private static Gdk.Paintable? load_paintable_from_file (string path, int target_px, int scale) {
            if (path.down ().has_suffix (".svg")) {
                var file = File.new_for_path (path);
                return new Gtk.IconPaintable.for_file (file, ICON_PIXEL_SIZE, scale);
            }

            try {
                return Gdk.Texture.from_filename (path);
            } catch (Error e) {
                // Fallback via GdkPixbuf (handles .xpm, .ico, unusual formats)
                try {
                    var pixbuf = new Gdk.Pixbuf.from_file_at_scale (path, target_px, target_px, true);
                    var fmt = pixbuf.has_alpha ? Gdk.MemoryFormat.R8G8B8A8 : Gdk.MemoryFormat.R8G8B8;
                    return new Gdk.MemoryTexture (
                        pixbuf.width,
                        pixbuf.height,
                        fmt,
                        pixbuf.read_pixel_bytes (),
                        pixbuf.rowstride
                    );
                } catch (Error e2) {
                    return null;
                }
            }
        }

        private static Gdk.Texture? texture_from_pixmaps (Gee.ArrayList<PixmapData> pixmaps, int target_px) {
            PixmapData? best = null;
            foreach (var pm in pixmaps) {
                if (best == null) {
                    best = pm;
                    continue;
                }
                bool best_enough = best.width >= target_px;
                bool pm_enough = pm.width >= target_px;
                if (pm_enough && !best_enough) {
                    best = pm;
                } else if (pm_enough && best_enough && pm.width < best.width) {
                    best = pm;
                } else if (!pm_enough && !best_enough && pm.width > best.width) {
                    best = pm;
                }
            }

            if (best == null || best.width <= 0 || best.height <= 0) {
                return null;
            }

            size_t pixel_count = (size_t) best.width * (size_t) best.height;
            uint8[] rgba = new uint8[pixel_count * 4];

            // Convert SNI ARGB32 (network byte order: [A, R, G, B]) -> GDK R8G8B8A8 ([R, G, B, A])
            for (size_t i = 0; i < pixel_count; i++) {
                size_t off = i * 4;
                rgba[off + 0] = best.argb_bytes[off + 1]; // R
                rgba[off + 1] = best.argb_bytes[off + 2]; // G
                rgba[off + 2] = best.argb_bytes[off + 3]; // B
                rgba[off + 3] = best.argb_bytes[off + 0]; // A
            }

            return new Gdk.MemoryTexture (
                best.width,
                best.height,
                Gdk.MemoryFormat.R8G8B8A8,
                new Bytes.take ((owned) rgba),
                best.width * 4
            );
        }

        private static string clean_plain_text (string raw) {
            if (!("<" in raw)) {
                return raw.strip ();
            }
            // Strip simple HTML tags some Qt/Electron apps embed in ToolTip strings
            try {
                var br_re = new Regex ("<br\\s*/?>", RegexCompileFlags.CASELESS);
                string s = br_re.replace (raw, -1, 0, "\n");
                var tag_re = new Regex ("<[^>]+>");
                s = tag_re.replace (s, -1, 0, "");
                return s.strip ();
            } catch (RegexError e) {
                return raw.strip ();
            }
        }
    }
}
