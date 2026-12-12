/*
 * org.kde.StatusNotifierWatcher D-Bus server & fallback host client
 * SPDX-License-Identifier: MIT
 */

namespace Tray {
    [DBus (name = "org.kde.StatusNotifierWatcher")]
    private class WatcherDBusObject : Object {
        private unowned Watcher watcher;

        public WatcherDBusObject (Watcher watcher) {
            this.watcher = watcher;
        }

        public void register_status_notifier_item (string service, BusName sender) throws DBusError, IOError {
            watcher.handle_register_item (service, sender);
        }

        public void register_status_notifier_host (string service, BusName sender) throws DBusError, IOError {
            watcher.handle_register_host (service, sender);
        }

        public string[] registered_status_notifier_items {
            owned get {
                return watcher.get_registered_items ();
            }
        }

        public bool is_status_notifier_host_registered {
            get {
                return true;
            }
        }

        public int32 protocol_version {
            get {
                return 0;
            }
        }

        public signal void status_notifier_item_registered (string service);
        public signal void status_notifier_item_unregistered (string service);
        public signal void status_notifier_host_registered ();
        public signal void status_notifier_host_unregistered ();
    }

    private class RegisteredItem : Object {
        public string canonical_id { get; construct; }
        public string bus_name { get; construct; }
        public string object_path { get; construct; }
        public string sender { get; construct; }
        public string manager_key { get; construct; }
        public ItemIndicator indicator { get; construct; }

        public RegisteredItem (
            string canonical_id,
            string bus_name,
            string object_path,
            string sender,
            string manager_key,
            ItemIndicator indicator
        ) {
            Object (
                canonical_id: canonical_id,
                bus_name: bus_name,
                object_path: object_path,
                sender: sender,
                manager_key: manager_key,
                indicator: indicator
            );
        }
    }

    public class Watcher : Object {
        private const string WATCHER_BUS_NAME = "org.kde.StatusNotifierWatcher";
        private const string WATCHER_OBJECT_PATH = "/StatusNotifierWatcher";
        private const string WATCHER_INTERFACE = "org.kde.StatusNotifierWatcher";

        private DBusConnection? connection = null;
        private WatcherDBusObject? dbus_object = null;
        private uint watcher_name_id = 0;
        private uint host_name_id = 0;
        private uint object_reg_id = 0;
        private uint name_owner_sub_id = 0;
        private uint remote_reg_sub_id = 0;
        private uint remote_unreg_sub_id = 0;
        private bool owns_watcher = false;
        private uint item_counter = 0;

        private Gee.HashMap<string, RegisteredItem> items;
        private Gee.ArrayList<ItemIndicator> free_slots;
        private Gee.HashSet<string> hosts;
        private string host_bus_name;

        public Watcher () {
            items = new Gee.HashMap<string, RegisteredItem> ();
            free_slots = new Gee.ArrayList<ItemIndicator> ();
            hosts = new Gee.HashSet<string> ();
            host_bus_name = "org.kde.StatusNotifierHost-%d".printf ((int) Posix.getpid ());
        }

        public void start () {
            host_name_id = Bus.own_name (
                BusType.SESSION,
                host_bus_name,
                BusNameOwnerFlags.NONE,
                null,
                null,
                null
            );

            watcher_name_id = Bus.own_name (
                BusType.SESSION,
                WATCHER_BUS_NAME,
                BusNameOwnerFlags.NONE,
                on_bus_acquired,
                on_name_acquired,
                on_name_lost
            );
        }

        internal void handle_register_item (string service, string sender) {
            add_item_from_service (service, sender);
        }

        internal void handle_register_host (string service, string sender) {
            if (service != "") {
                hosts.add (service);
            } else {
                hosts.add (sender);
            }
            if (dbus_object != null) {
                dbus_object.status_notifier_host_registered ();
            }
        }

        internal string[] get_registered_items () {
            string[] list = new string[items.size];
            int i = 0;
            foreach (var key in items.keys) {
                list[i++] = key;
            }
            return list;
        }

        private void on_bus_acquired (DBusConnection conn, string name) {
            connection = conn;
            register_watcher_object ();
            subscribe_name_owner_changed ();
        }

        private void register_watcher_object () {
            if (connection == null || object_reg_id != 0) {
                return;
            }

            try {
                dbus_object = new WatcherDBusObject (this);
                object_reg_id = connection.register_object (WATCHER_OBJECT_PATH, dbus_object);
            } catch (Error e) {
                warning ("wingpanel-tray: failed to register StatusNotifierWatcher object: %s", e.message);
            }
        }

        private void subscribe_name_owner_changed () {
            if (connection == null || name_owner_sub_id != 0) {
                return;
            }

            name_owner_sub_id = connection.signal_subscribe (
                "org.freedesktop.DBus",
                "org.freedesktop.DBus",
                "NameOwnerChanged",
                "/org/freedesktop/DBus",
                null,
                DBusSignalFlags.NONE,
                on_name_owner_changed
            );
        }

        private void on_name_acquired (DBusConnection conn, string name) {
            connection = conn;
            owns_watcher = true;
            detach_remote_watcher ();
            hosts.add (host_bus_name);

            if (dbus_object != null) {
                dbus_object.status_notifier_host_registered ();
            }
        }

        private void on_name_lost (DBusConnection? conn, string name) {
            owns_watcher = false;
            if (conn != null) {
                connection = conn;
                attach_remote_watcher ();
            }
        }

        private void attach_remote_watcher () {
            if (connection == null || remote_reg_sub_id != 0) {
                return;
            }

            remote_reg_sub_id = connection.signal_subscribe (
                WATCHER_BUS_NAME,
                WATCHER_INTERFACE,
                "StatusNotifierItemRegistered",
                WATCHER_OBJECT_PATH,
                null,
                DBusSignalFlags.NONE,
                (conn, sender, path, iface, sig, parameters) => {
                    if (parameters.n_children () >= 1) {
                        string service = parameters.get_child_value (0).get_string ();
                        add_item_from_service (service, sender);
                    }
                }
            );

            remote_unreg_sub_id = connection.signal_subscribe (
                WATCHER_BUS_NAME,
                WATCHER_INTERFACE,
                "StatusNotifierItemUnregistered",
                WATCHER_OBJECT_PATH,
                null,
                DBusSignalFlags.NONE,
                (conn, sender, path, iface, sig, parameters) => {
                    if (parameters.n_children () >= 1) {
                        string service = parameters.get_child_value (0).get_string ();
                        remove_item_by_id (service);
                    }
                }
            );

            connection.call.begin (
                WATCHER_BUS_NAME,
                WATCHER_OBJECT_PATH,
                WATCHER_INTERFACE,
                "RegisterStatusNotifierHost",
                new Variant ("(s)", host_bus_name),
                null,
                DBusCallFlags.NONE,
                5000,
                null,
                (obj, res) => {
                    try {
                        connection.call.end (res);
                    } catch (Error e) {
                        debug ("wingpanel-tray: RegisterStatusNotifierHost on remote watcher failed: %s", e.message);
                    }
                }
            );

            connection.call.begin (
                WATCHER_BUS_NAME,
                WATCHER_OBJECT_PATH,
                "org.freedesktop.DBus.Properties",
                "Get",
                new Variant ("(ss)", WATCHER_INTERFACE, "RegisteredStatusNotifierItems"),
                new VariantType ("(v)"),
                DBusCallFlags.NONE,
                5000,
                null,
                (obj, res) => {
                    try {
                        var result = connection.call.end (res);
                        var inner = result.get_child_value (0).get_variant ();
                        if (inner.is_of_type (VariantType.STRING_ARRAY)) {
                            foreach (var svc in inner.get_strv ()) {
                                add_item_from_service (svc, "");
                            }
                        }
                    } catch (Error e) {
                        debug ("wingpanel-tray: remote RegisteredStatusNotifierItems query failed: %s", e.message);
                    }
                }
            );
        }

        private void detach_remote_watcher () {
            if (connection == null) {
                return;
            }
            if (remote_reg_sub_id != 0) {
                connection.signal_unsubscribe (remote_reg_sub_id);
                remote_reg_sub_id = 0;
            }
            if (remote_unreg_sub_id != 0) {
                connection.signal_unsubscribe (remote_unreg_sub_id);
                remote_unreg_sub_id = 0;
            }
        }

        private void on_name_owner_changed (
            DBusConnection conn,
            string? sender_name,
            string object_path,
            string interface_name,
            string signal_name,
            Variant parameters
        ) {
            if (parameters.n_children () < 3) {
                return;
            }

            string name = parameters.get_child_value (0).get_string ();
            string new_owner = parameters.get_child_value (2).get_string ();

            if (new_owner != "") {
                return;
            }

            hosts.remove (name);

            var to_remove = new Gee.ArrayList<string> ();
            foreach (var entry in items.entries) {
                var item = entry.value;
                if (item.bus_name == name || (item.sender != "" && item.sender == name)) {
                    to_remove.add (entry.key);
                }
            }

            foreach (var key in to_remove) {
                remove_item_by_id (key);
            }
        }

        private void add_item_from_service (string service, string sender) {
            if (connection == null) {
                return;
            }

            string bus_name;
            string object_path;

            if (service == "") {
                if (sender == "") {
                    return;
                }
                bus_name = sender;
                object_path = "/StatusNotifierItem";
            } else if (service.has_prefix ("/")) {
                bus_name = sender;
                object_path = service;
            } else if ("/" in service) {
                int slash = service.index_of_char ('/');
                bus_name = service.substring (0, slash);
                object_path = service.substring (slash);
            } else {
                bus_name = service;
                object_path = "/StatusNotifierItem";
            }

            if (bus_name == "" || !object_path.has_prefix ("/")) {
                return;
            }

            string canonical_id = "%s%s".printf (bus_name, object_path);
            if (items.has_key (canonical_id)) {
                items[canonical_id].indicator.refresh_properties ();
                return;
            }

            ItemIndicator indicator = acquire_slot (bus_name, object_path);
            string manager_key = "wingpanel-tray://slot/%s".printf (indicator.code_name);

            var reg = new RegisteredItem (
                canonical_id,
                bus_name,
                object_path,
                sender,
                manager_key,
                indicator
            );
            items[canonical_id] = reg;

            indicator.bind (bus_name, object_path);

            if (owns_watcher && dbus_object != null) {
                dbus_object.status_notifier_item_registered (canonical_id);
            }
        }

        private ItemIndicator acquire_slot (string bus_name, string object_path) {
            int64 now = get_monotonic_time ();
            for (int i = 0; i < free_slots.size; i++) {
                var slot = free_slots[i];
                if (now >= slot.cooldown_until) {
                    free_slots.remove_at (i);
                    return slot;
                }
            }

            item_counter++;
            string code_name = "ayatana-tray-%u".printf (item_counter);
            string manager_key = "wingpanel-tray://slot/%s".printf (code_name);
            var indicator = new ItemIndicator (connection, bus_name, object_path, code_name);

            indicator.ready.connect (() => {
                if (!indicator.registered_in_wingpanel) {
                    indicator.registered_in_wingpanel = true;
                    Wingpanel.IndicatorManager.get_default ().register_indicator (manager_key, indicator);
                }
            });

            indicator.vanished.connect (() => {
                string? matching_key = null;
                foreach (var entry in items.entries) {
                    if (entry.value.indicator == indicator) {
                        matching_key = entry.key;
                        break;
                    }
                }
                if (matching_key != null) {
                    remove_item_by_id (matching_key);
                }
            });

            return indicator;
        }

        private void remove_item_by_id (string canonical_id) {
            if (!items.has_key (canonical_id)) {
                return;
            }

            var reg = items[canonical_id];
            items.unset (canonical_id);

            // Detach & hide via visible=false (avoids upstream Wingpanel 8.0.4
            // IndicatorBar.remove_indicator Gee.ArrayList concurrent-modification abort)
            // and return the slot to the pool for zero-leak reuse.
            reg.indicator.detach ();
            if (reg.indicator.registered_in_wingpanel) {
                free_slots.add (reg.indicator);
            }

            if (owns_watcher && dbus_object != null) {
                dbus_object.status_notifier_item_unregistered (canonical_id);
            }
        }
    }
}
