/*
 * Copyright (C) 2026 Milo / Pantheon Tools
 * SPDX-License-Identifier: GPL-3.0-or-later
 *
 * Exact visual palette and concentric R11/6px/R5 geometry matching the
 * elementary-pantheon / elementary-pantheon-dark Fcitx5 themes.
 */

namespace GalaKimpanel {

    public struct Rgba {
        public double r;
        public double g;
        public double b;
        public double a;

        public Rgba (double r, double g, double b, double a = 1.0) {
            this.r = r;
            this.g = g;
            this.b = b;
            this.a = a;
        }

        public static Rgba from_hex (uint32 hex, double alpha = 1.0) {
            return Rgba (
                ((hex >> 16) & 0xff) / 255.0,
                ((hex >> 8) & 0xff) / 255.0,
                (hex & 0xff) / 255.0,
                alpha
            );
        }

        public void apply (Cairo.Context cr) {
            cr.set_source_rgba (r, g, b, a);
        }
    }

    public class ThemePalette : GLib.Object {
        // Concentric geometry constants (panel.svg + highlight.svg + theme.conf)
        public const double SHADOW_LEFT = 14.0;
        public const double SHADOW_RIGHT = 14.0;
        public const double SHADOW_TOP = 11.0;
        public const double SHADOW_BOTTOM = 18.0;

        public const double CARD_RADIUS = 11.0;
        public const double CARD_PAD = 6.0;          // 11 - 6 = 5 concentric!
        public const double PILL_RADIUS = 5.0;

        public const double TEXT_PAD_X = 9.0;        // theme.conf TextMargin Left/Right
        public const double TEXT_PAD_Y = 5.0;        // theme.conf TextMargin Top/Bottom
        public const double LABEL_GAP = 4.0;         // Gap between label ("1.") and candidate text
        public const double ITEM_GAP_X = 2.0;        // Horizontal gap between candidates
        public const double ITEM_GAP_Y = 2.0;        // Vertical gap between candidates
        public const double ROW_GAP = 4.0;           // Gap between preedit row and candidate row
        public const double LABEL_SCALE = 0.90;      // LabelTextSizeFactor=90

        public const double PAGER_BTN_W = 16.0;
        public const double PAGER_BTN_H = 18.0;
        public const double PAGER_GAP = 2.0;
        public const double PAGER_LEFT_MARGIN = 4.0;
        public const double CHEVRON_STROKE = 1.55;

        public const int CARET_GAP = 6;              // Logical px below/above input caret

        // Dual feDropShadow parameters matching panel.svg
        public const double AMBIENT_DY = 3.0;
        public const double AMBIENT_SIGMA = 3.2;
        public const double CONTACT_DY = 1.0;
        public const double CONTACT_SIGMA = 1.0;

        public bool is_dark { get; private set; }

        public Rgba card_bg_top;
        public Rgba card_bg_bottom;
        public Rgba card_border;
        public Rgba card_bevel_top;
        public Rgba card_bevel_mid;
        public Rgba card_bevel_bottom;

        public double shadow_ambient_alpha;
        public double shadow_contact_alpha;

        public Rgba pill_bg_top;
        public Rgba pill_bg_bottom;
        public Rgba pill_border;
        public Rgba pill_bevel_top;
        public Rgba pill_bevel_mid;
        public Rgba pill_bevel_bottom;

        public Rgba hover_bg;

        public Rgba preedit_color;
        public Rgba aux_color;
        public Rgba normal_text;
        public Rgba normal_label;
        public Rgba selected_text;
        public Rgba selected_label;
        public Rgba chevron_color;
        public Rgba divider_color;

        public static ThemePalette for_scheme (bool dark) {
            var p = new ThemePalette ();
            p.is_dark = dark;

            if (!dark) {
                // elementary-pantheon (Light)
                p.card_bg_top = Rgba.from_hex (0xfcfcfc);
                p.card_bg_bottom = Rgba.from_hex (0xf7f7f7);
                p.card_border = Rgba (0.0, 0.0, 0.0, 0.20);
                p.card_bevel_top = Rgba (1.0, 1.0, 1.0, 0.85);
                p.card_bevel_mid = Rgba (1.0, 1.0, 1.0, 0.08);
                p.card_bevel_bottom = Rgba (1.0, 1.0, 1.0, 0.05);

                p.shadow_ambient_alpha = 0.16;
                p.shadow_contact_alpha = 0.12;

                p.pill_bg_top = Rgba.from_hex (0x52a3f6);
                p.pill_bg_bottom = Rgba.from_hex (0x3689e6);
                p.pill_border = Rgba.from_hex (0x0d52bf, 0.45);
                p.pill_bevel_top = Rgba (1.0, 1.0, 1.0, 0.35);
                p.pill_bevel_mid = Rgba (1.0, 1.0, 1.0, 0.06);
                p.pill_bevel_bottom = Rgba (1.0, 1.0, 1.0, 0.02);

                p.hover_bg = Rgba (0.0, 0.0, 0.0, 0.055);

                p.preedit_color = Rgba.from_hex (0x0d52bf);
                p.aux_color = Rgba.from_hex (0x555761);
                p.normal_text = Rgba.from_hex (0x333333);
                p.normal_label = Rgba.from_hex (0x7e8087);
                p.selected_text = Rgba.from_hex (0xffffff);
                p.selected_label = Rgba.from_hex (0xd6ebff);
                p.chevron_color = Rgba.from_hex (0x555761);
                p.divider_color = Rgba (0.0, 0.0, 0.0, 0.07);
            } else {
                // elementary-pantheon-dark (Dark)
                p.card_bg_top = Rgba.from_hex (0x383838);
                p.card_bg_bottom = Rgba.from_hex (0x303030);
                p.card_border = Rgba (0.0, 0.0, 0.0, 0.72);
                p.card_bevel_top = Rgba (1.0, 1.0, 1.0, 0.13);
                p.card_bevel_mid = Rgba (1.0, 1.0, 1.0, 0.06);
                p.card_bevel_bottom = Rgba (1.0, 1.0, 1.0, 0.05);

                p.shadow_ambient_alpha = 0.34;
                p.shadow_contact_alpha = 0.22;

                p.pill_bg_top = Rgba.from_hex (0x4998ee);
                p.pill_bg_bottom = Rgba.from_hex (0x3689e6);
                p.pill_border = Rgba.from_hex (0x002e99, 0.60);
                p.pill_bevel_top = Rgba (1.0, 1.0, 1.0, 0.28);
                p.pill_bevel_mid = Rgba (1.0, 1.0, 1.0, 0.06);
                p.pill_bevel_bottom = Rgba (1.0, 1.0, 1.0, 0.02);

                p.hover_bg = Rgba (1.0, 1.0, 1.0, 0.08);

                p.preedit_color = Rgba.from_hex (0x64baff);
                p.aux_color = Rgba.from_hex (0xc8c8c8);
                p.normal_text = Rgba.from_hex (0xf2f2f2);
                p.normal_label = Rgba.from_hex (0x9a9c9f);
                p.selected_text = Rgba.from_hex (0xffffff);
                p.selected_label = Rgba.from_hex (0xd6ebff);
                p.chevron_color = Rgba.from_hex (0xc8c8c8);
                p.divider_color = Rgba (1.0, 1.0, 1.0, 0.08);
            }

            return p;
        }
    }

    public class UserConfig : GLib.Object {
        public string font_desc { get; set; default = "IBM Plex Sans 10.5"; }
        public bool vertical_candidate_list { get; set; default = false; }
        public bool wheel_for_paging { get; set; default = true; }

        public void load_from_fcitx5 () {
            string path = Path.build_filename (
                Environment.get_user_config_dir (),
                "fcitx5", "conf", "classicui.conf"
            );
            string contents;
            try {
                if (!FileUtils.get_contents (path, out contents)) {
                    return;
                }
            } catch (Error e) {
                return;
            }

            foreach (unowned string raw_line in contents.split ("\n")) {
                string line = raw_line.strip ();
                if (line.length == 0 || line.has_prefix ("#")) {
                    continue;
                }
                int eq = line.index_of_char ('=');
                if (eq <= 0) {
                    continue;
                }
                string key = line.substring (0, eq).strip ();
                string val = line.substring (eq + 1).strip ();
                if (val.length >= 2 && val.has_prefix ("\"") && val.has_suffix ("\"")) {
                    val = val.substring (1, val.length - 2);
                }

                if (key == "Font" && val.length > 0) {
                    font_desc = val;
                } else if (key == "Vertical Candidate List") {
                    vertical_candidate_list = (val.ascii_down () == "true");
                } else if (key == "WheelForPaging") {
                    wheel_for_paging = (val.ascii_down () == "true");
                }
            }
        }
    }
}
