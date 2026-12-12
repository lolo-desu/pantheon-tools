/*
 * Copyright (C) 2026 Milo / Pantheon Tools
 * SPDX-License-Identifier: GPL-3.0-or-later
 *
 * Pure Cairo + PangoCairo renderer for Gala Kimpanel.
 * Shared verbatim between libkimpanel.so (Gala plugin) and gala-kimpanel-preview.
 */

namespace GalaKimpanel {

    public struct HitRect {
        public double x;
        public double y;
        public double w;
        public double h;

        public bool contains (double px, double py) {
            return w > 0.0 && h > 0.0 && px >= x && px <= x + w && py >= y && py <= y + h;
        }
    }

    public class PanelState : GLib.Object {
        public string preedit_text { get; set; default = ""; }
        public int preedit_caret { get; set; default = -1; }
        public string aux_text { get; set; default = ""; }

        public bool show_preedit { get; set; default = false; }
        public bool show_aux { get; set; default = false; }
        public bool show_lookup { get; set; default = false; }

        public string[] labels = {};
        public string[] texts = {};
        public bool has_prev { get; set; default = false; }
        public bool has_next { get; set; default = false; }
        public int cursor_index { get; set; default = -1; }
        // Fcitx5 CandidateLayoutHint: 0 = NotSet, 1 = Vertical, 2 = Horizontal
        public int layout_hint { get; set; default = 0; }

        public bool vertical_default { get; set; default = false; }
        public bool dark_mode { get; set; default = false; }
        public string font_desc_str { get; set; default = "IBM Plex Sans 10.5"; }

        public int hovered_candidate { get; set; default = -1; }
        public bool hovered_prev { get; set; default = false; }
        public bool hovered_next { get; set; default = false; }

        public bool is_visible () {
            bool has_upper = (show_preedit && preedit_text.length > 0) ||
                             (show_aux && aux_text.length > 0);
            bool has_cands = show_lookup && texts.length > 0;
            return has_upper || has_cands;
        }

        public bool is_vertical () {
            if (layout_hint == 1) {
                return true;
            }
            if (layout_hint == 2) {
                return false;
            }
            return vertical_default;
        }
    }

    public class CandidateLayoutItem {
        public int index;
        public string label;
        public string text;
        public HitRect rect;
        public double label_w;
        public double label_h;
        public double label_baseline;
        public double text_w;
        public double text_h;
        public double text_baseline;
    }

    public class LayoutResult : GLib.Object {
        public double total_w;
        public double total_h;

        public double card_x;
        public double card_y;
        public double card_w;
        public double card_h;

        public bool has_upper;
        public string upper_text;
        public bool upper_is_preedit;
        public int upper_caret_byte;
        public double upper_x;
        public double upper_y;
        public double upper_w;
        public double upper_h;

        public bool has_candidates;
        public bool is_vertical;
        public GenericArray<CandidateLayoutItem> items = new GenericArray<CandidateLayoutItem> ();

        public bool show_pager;
        public HitRect prev_rect;
        public HitRect next_rect;

        public double font_size_pt;
        public Pango.FontDescription base_font;
        public Pango.FontDescription label_font;
    }

    public class PanelRenderer : GLib.Object {

        public static void rounded_rect_path (Cairo.Context cr, double x, double y, double w, double h, double r) {
            double rad = Math.fmin (r, Math.fmin (w * 0.5, h * 0.5));
            if (rad < 0.0) {
                rad = 0.0;
            }
            cr.new_sub_path ();
            cr.arc (x + w - rad, y + rad, rad, -Math.PI * 0.5, 0.0);
            cr.arc (x + w - rad, y + h - rad, rad, 0.0, Math.PI * 0.5);
            cr.arc (x + rad, y + h - rad, rad, Math.PI * 0.5, Math.PI);
            cr.arc (x + rad, y + rad, rad, Math.PI, Math.PI * 1.5);
            cr.close_path ();
        }

        private static Pango.Layout create_layout (Cairo.Context cr, Pango.FontDescription font, string text) {
            var layout = Pango.cairo_create_layout (cr);
            layout.set_font_description (font);
            layout.set_single_paragraph_mode (true);
            layout.set_text (text, -1);
            return layout;
        }

        private static void apply_crisp_font_options (Cairo.Context cr) {
            var opts = new Cairo.FontOptions ();
            opts.set_antialias (Cairo.Antialias.GRAY);
            opts.set_hint_style (Cairo.HintStyle.SLIGHT);
            opts.set_hint_metrics (Cairo.HintMetrics.ON);
            cr.set_font_options (opts);
        }

        private static double snap_px (double val, double scale) {
            if (scale <= 0.0) {
                return Math.round (val);
            }
            return Math.round (val * scale) / scale;
        }

        private static double crisp_stroke_width (double scale) {
            double s = (scale > 0.0) ? scale : 1.0;
            // Exact 1 physical px on 1.0x..1.5x, exact 2 physical px on 2.0x
            double phys_px = (s >= 1.75) ? Math.round (s) : 1.0;
            return phys_px / s;
        }

        public static LayoutResult compute_layout (PanelState state, double scale = 1.0) {
            var res = new LayoutResult ();
            double eff_scale = (scale > 0.0) ? scale : 1.0;

            // Scratch 1x1 surface configured at exact output device scale for Pango metrics
            var scratch_surf = new Cairo.ImageSurface (Cairo.Format.ARGB32, 1, 1);
            scratch_surf.set_device_scale (eff_scale, eff_scale);
            var cr = new Cairo.Context (scratch_surf);
            apply_crisp_font_options (cr);

            var base_font = Pango.FontDescription.from_string (
                state.font_desc_str.length > 0 ? state.font_desc_str : "IBM Plex Sans 10.5"
            );
            if (base_font.get_size () <= 0) {
                base_font.set_size ((int) (10.5 * Pango.SCALE));
            }
            var label_font = base_font.copy ();
            double base_size = (double) base_font.get_size ();
            label_font.set_size ((int) Math.round (base_size * ThemePalette.LABEL_SCALE));

            res.base_font = base_font;
            res.label_font = label_font;
            res.font_size_pt = base_size / (double) Pango.SCALE;

            // Upper row: Preedit or Aux
            res.has_upper = false;
            res.upper_text = "";
            res.upper_is_preedit = false;
            res.upper_caret_byte = -1;

            if (state.show_preedit && state.preedit_text.length > 0) {
                res.has_upper = true;
                res.upper_is_preedit = true;
                res.upper_text = state.preedit_text;
                if (state.preedit_caret >= 0) {
                    int char_len = state.preedit_text.char_count ();
                    int clamped = state.preedit_caret.clamp (0, char_len);
                    res.upper_caret_byte = state.preedit_text.index_of_nth_char (clamped);
                }
            } else if (state.show_aux && state.aux_text.length > 0) {
                res.has_upper = true;
                res.upper_is_preedit = false;
                res.upper_text = state.aux_text;
            }

            if (res.has_upper) {
                var u_layout = create_layout (cr, base_font, res.upper_text);
                int uw, uh;
                u_layout.get_pixel_size (out uw, out uh);
                res.upper_w = (double) uw;
                res.upper_h = (double) uh;
            }

            // Candidates
            int n = state.show_lookup ? state.texts.length : 0;
            res.has_candidates = n > 0;
            res.is_vertical = state.is_vertical ();
            res.show_pager = res.has_candidates && (state.has_prev || state.has_next);

            double max_item_h = 0.0;
            double max_item_w = 0.0;
            double max_label_w = 0.0;

            for (int i = 0; i < n; i++) {
                var item = new CandidateLayoutItem ();
                item.index = i;
                item.label = (i < state.labels.length) ? state.labels[i].strip () : "";
                item.text = state.texts[i];

                if (item.label.length > 0) {
                    var ll = create_layout (cr, label_font, item.label);
                    int lw, lh;
                    ll.get_pixel_size (out lw, out lh);
                    item.label_w = (double) lw;
                    item.label_h = (double) lh;
                    item.label_baseline = (double) ll.get_baseline () / (double) Pango.SCALE;
                    if (item.label_w > max_label_w) {
                        max_label_w = item.label_w;
                    }
                } else {
                    item.label_w = 0.0;
                    item.label_h = 0.0;
                    item.label_baseline = 0.0;
                }

                var tl = create_layout (cr, base_font, item.text);
                int tw, th;
                tl.get_pixel_size (out tw, out th);
                item.text_w = (double) tw;
                item.text_h = (double) th;
                item.text_baseline = (double) tl.get_baseline () / (double) Pango.SCALE;

                double content_h = Math.fmax (item.text_h, item.label_h);
                double pill_h = Math.ceil (content_h + ThemePalette.TEXT_PAD_Y * 2.0);
                double content_w = item.text_w;
                if (item.label_w > 0.0) {
                    content_w += item.label_w + ThemePalette.LABEL_GAP;
                }
                double pill_w = Math.ceil (content_w + ThemePalette.TEXT_PAD_X * 2.0);

                item.rect = HitRect () { x = 0.0, y = 0.0, w = pill_w, h = pill_h };
                if (pill_h > max_item_h) {
                    max_item_h = pill_h;
                }
                if (pill_w > max_item_w) {
                    max_item_w = pill_w;
                }
                res.items.add (item);
            }

            // Compute card inner dimensions & item positions
            res.card_x = ThemePalette.SHADOW_LEFT;
            res.card_y = ThemePalette.SHADOW_TOP;

            double inner_x = res.card_x + ThemePalette.CARD_PAD;
            double cur_y = res.card_y + ThemePalette.CARD_PAD;
            double content_w = 0.0;

            if (res.has_upper) {
                // Align preedit text horizontally with the first candidate's inner text padding
                double upper_pad_x = ThemePalette.TEXT_PAD_X;
                double upper_pad_top = 3.0;
                double upper_pad_bottom = res.has_candidates ? 2.0 : 3.0;
                res.upper_x = inner_x + upper_pad_x;
                res.upper_y = cur_y + upper_pad_top;

                double upper_row_w = res.upper_w + upper_pad_x * 2.0;
                if (upper_row_w > content_w) {
                    content_w = upper_row_w;
                }
                cur_y += upper_pad_top + res.upper_h + upper_pad_bottom;
                if (res.has_candidates) {
                    cur_y += ThemePalette.ROW_GAP;
                }
            }

            if (res.has_candidates) {
                if (!res.is_vertical) {
                    // Horizontal candidate bar (default Pantheon 8 style)
                    double cur_x = inner_x;
                    for (int i = 0; i < res.items.length; i++) {
                        unowned CandidateLayoutItem item = res.items[i];
                        item.rect.x = cur_x;
                        item.rect.y = cur_y;
                        item.rect.h = max_item_h;
                        cur_x += item.rect.w;
                        if (i + 1 < res.items.length) {
                            cur_x += ThemePalette.ITEM_GAP_X;
                        }
                    }

                    if (res.show_pager) {
                        cur_x += ThemePalette.PAGER_LEFT_MARGIN;
                        double pager_y = cur_y + Math.floor ((max_item_h - ThemePalette.PAGER_BTN_H) * 0.5);
                        res.prev_rect = HitRect () {
                            x = cur_x,
                            y = pager_y,
                            w = ThemePalette.PAGER_BTN_W,
                            h = ThemePalette.PAGER_BTN_H
                        };
                        cur_x += ThemePalette.PAGER_BTN_W + ThemePalette.PAGER_GAP;
                        res.next_rect = HitRect () {
                            x = cur_x,
                            y = pager_y,
                            w = ThemePalette.PAGER_BTN_W,
                            h = ThemePalette.PAGER_BTN_H
                        };
                        cur_x += ThemePalette.PAGER_BTN_W + 2.0;
                    }

                    double row_w = cur_x - inner_x;
                    if (row_w > content_w) {
                        content_w = row_w;
                    }
                    cur_y += max_item_h;
                } else {
                    // Vertical candidate list
                    double col_w = Math.fmax (max_item_w, content_w);
                    if (res.show_pager) {
                        double pager_row_w = ThemePalette.PAGER_BTN_W * 2.0 + ThemePalette.PAGER_GAP + ThemePalette.TEXT_PAD_X * 2.0;
                        col_w = Math.fmax (col_w, pager_row_w);
                    }
                    col_w = Math.fmax (col_w, 120.0);

                    for (int i = 0; i < res.items.length; i++) {
                        unowned CandidateLayoutItem item = res.items[i];
                        item.rect.x = inner_x;
                        item.rect.y = cur_y;
                        item.rect.w = col_w;
                        item.rect.h = max_item_h;
                        cur_y += item.rect.h;
                        if (i + 1 < res.items.length) {
                            cur_y += ThemePalette.ITEM_GAP_Y;
                        }
                    }

                    if (res.show_pager) {
                        cur_y += 4.0;
                        double right_x = inner_x + col_w - 2.0;
                        res.next_rect = HitRect () {
                            x = right_x - ThemePalette.PAGER_BTN_W,
                            y = cur_y,
                            w = ThemePalette.PAGER_BTN_W,
                            h = ThemePalette.PAGER_BTN_H
                        };
                        res.prev_rect = HitRect () {
                            x = res.next_rect.x - ThemePalette.PAGER_GAP - ThemePalette.PAGER_BTN_W,
                            y = cur_y,
                            w = ThemePalette.PAGER_BTN_W,
                            h = ThemePalette.PAGER_BTN_H
                        };
                        cur_y += ThemePalette.PAGER_BTN_H;
                    }

                    content_w = Math.fmax (content_w, col_w);
                }
            }

            // If pager is on the right in horizontal mode and upper row was wider, right-align pager cleanly
            if (res.has_candidates && !res.is_vertical && res.show_pager) {
                double right_edge = inner_x + content_w - 2.0;
                double delta = right_edge - (res.next_rect.x + res.next_rect.w);
                if (delta > 0.5) {
                    res.prev_rect.x += delta;
                    res.next_rect.x += delta;
                }
            }

            res.card_w = Math.ceil (content_w + ThemePalette.CARD_PAD * 2.0);
            res.card_h = Math.ceil ((cur_y - res.card_y) + ThemePalette.CARD_PAD);

            res.total_w = res.card_w + ThemePalette.SHADOW_LEFT + ThemePalette.SHADOW_RIGHT;
            res.total_h = res.card_h + ThemePalette.SHADOW_TOP + ThemePalette.SHADOW_BOTTOM;

            return res;
        }

        // Exact 1D Gaussian kernel for analytical feDropShadow parity with panel.svg
        private static double[] build_gaussian_kernel (double sigma, out int radius) {
            radius = (int) Math.ceil (sigma * 3.0);
            if (radius < 1) {
                radius = 1;
            }
            int len = radius * 2 + 1;
            double[] k = new double[len];
            double sum = 0.0;
            double denom = 2.0 * sigma * sigma;
            for (int i = -radius; i <= radius; i++) {
                double v = Math.exp (-(double) (i * i) / denom);
                k[i + radius] = v;
                sum += v;
            }
            for (int i = 0; i < len; i++) {
                k[i] /= sum;
            }
            return k;
        }

        private static void draw_gaussian_shadow (
            Cairo.Context cr,
            int buf_w,
            int buf_h,
            double card_x,
            double card_y,
            double card_w,
            double card_h,
            double radius,
            double dy,
            double sigma,
            double alpha
        ) {
            if (buf_w <= 0 || buf_h <= 0 || alpha <= 0.0) {
                return;
            }

            // Render crisp card alpha mask into an A8 surface at 1x logical resolution
            var mask = new Cairo.ImageSurface (Cairo.Format.A8, buf_w, buf_h);
            var mcr = new Cairo.Context (mask);
            mcr.set_operator (Cairo.Operator.SOURCE);
            mcr.set_source_rgba (0.0, 0.0, 0.0, 0.0);
            mcr.paint ();
            mcr.set_source_rgba (0.0, 0.0, 0.0, 1.0);
            rounded_rect_path (mcr, card_x, card_y + dy, card_w, card_h, radius);
            mcr.fill ();
            mask.flush ();

            int stride = mask.get_stride ();
            unowned uchar[] src = mask.get_data ();

            int krad;
            double[] kernel = build_gaussian_kernel (sigma, out krad);

            // Separable horizontal pass -> float temp buffer
            double[] tmp = new double[buf_w * buf_h];
            for (int y = 0; y < buf_h; y++) {
                int row_off = y * stride;
                int tmp_row = y * buf_w;
                for (int x = 0; x < buf_w; x++) {
                    double acc = 0.0;
                    for (int k = -krad; k <= krad; k++) {
                        int sx = x + k;
                        if (sx >= 0 && sx < buf_w) {
                            acc += (double) src[row_off + sx] * kernel[k + krad];
                        }
                    }
                    tmp[tmp_row + x] = acc;
                }
            }

            // Separable vertical pass -> write back scaled alpha into mask
            for (int y = 0; y < buf_h; y++) {
                int row_off = y * stride;
                for (int x = 0; x < buf_w; x++) {
                    double acc = 0.0;
                    for (int k = -krad; k <= krad; k++) {
                        int sy = y + k;
                        if (sy >= 0 && sy < buf_h) {
                            acc += tmp[sy * buf_w + x] * kernel[k + krad];
                        }
                    }
                    int v = (int) Math.round (acc * alpha);
                    src[row_off + x] = (uchar) v.clamp (0, 255);
                }
            }
            mask.mark_dirty ();

            cr.save ();
            cr.set_source_rgb (0.0, 0.0, 0.0);
            cr.mask_surface (mask, 0.0, 0.0);
            cr.restore ();
        }

        private static void draw_chevron (Cairo.Context cr, HitRect rect, bool is_prev, Rgba color, double alpha) {
            double cx = rect.x + rect.w * 0.5;
            double cy = rect.y + rect.h * 0.5;
            double dx = 1.9;
            double dy = 3.7;

            cr.save ();
            cr.set_source_rgba (color.r, color.g, color.b, color.a * alpha);
            cr.set_line_width (ThemePalette.CHEVRON_STROKE);
            cr.set_line_cap (Cairo.LineCap.ROUND);
            cr.set_line_join (Cairo.LineJoin.ROUND);

            cr.new_path ();
            if (is_prev) {
                cr.move_to (cx + dx, cy - dy);
                cr.line_to (cx - dx, cy);
                cr.line_to (cx + dx, cy + dy);
            } else {
                cr.move_to (cx - dx, cy - dy);
                cr.line_to (cx + dx, cy);
                cr.line_to (cx - dx, cy + dy);
            }
            cr.stroke ();
            cr.restore ();
        }

        public static void render (Cairo.Context cr, LayoutResult layout, PanelState state, double scale = 1.0) {
            var pal = ThemePalette.for_scheme (state.dark_mode);
            double eff_scale = (scale > 0.0) ? scale : 1.0;
            double sw = crisp_stroke_width (eff_scale);
            double half_sw = sw * 0.5;
            apply_crisp_font_options (cr);

            // 1. Clear surface to fully transparent
            cr.save ();
            cr.set_operator (Cairo.Operator.CLEAR);
            cr.paint ();
            cr.restore ();

            int buf_w = (int) Math.ceil (layout.total_w);
            int buf_h = (int) Math.ceil (layout.total_h);

            double card_x = snap_px (layout.card_x, eff_scale);
            double card_y = snap_px (layout.card_y, eff_scale);
            double card_w = snap_px (layout.card_x + layout.card_w, eff_scale) - card_x;
            double card_h = snap_px (layout.card_y + layout.card_h, eff_scale) - card_y;

            // 2. Dual-layer soft drop shadow matching panel.svg feDropShadow
            draw_gaussian_shadow (
                cr, buf_w, buf_h,
                card_x, card_y, card_w, card_h,
                ThemePalette.CARD_RADIUS,
                ThemePalette.AMBIENT_DY, ThemePalette.AMBIENT_SIGMA, pal.shadow_ambient_alpha
            );
            draw_gaussian_shadow (
                cr, buf_w, buf_h,
                card_x, card_y, card_w, card_h,
                ThemePalette.CARD_RADIUS,
                ThemePalette.CONTACT_DY, ThemePalette.CONTACT_SIGMA, pal.shadow_contact_alpha
            );

            // 3. Card body fill (vertical gradient, rx=11)
            var bg_pat = new Cairo.Pattern.linear (
                0.0, card_y,
                0.0, card_y + card_h
            );
            bg_pat.add_color_stop_rgba (0.0, pal.card_bg_top.r, pal.card_bg_top.g, pal.card_bg_top.b, pal.card_bg_top.a);
            bg_pat.add_color_stop_rgba (1.0, pal.card_bg_bottom.r, pal.card_bg_bottom.g, pal.card_bg_bottom.b, pal.card_bg_bottom.a);
            rounded_rect_path (cr, card_x, card_y, card_w, card_h, ThemePalette.CARD_RADIUS);
            cr.set_source (bg_pat);
            cr.fill ();

            // 4. Card outer 1-physical-px crisp border
            rounded_rect_path (
                cr,
                card_x + half_sw, card_y + half_sw,
                card_w - sw, card_h - sw,
                ThemePalette.CARD_RADIUS - half_sw
            );
            pal.card_border.apply (cr);
            cr.set_line_width (sw);
            cr.stroke ();

            // 5. Card inner 1-physical-px specular bevel
            double bevel_in = sw + half_sw;
            var bevel_pat = new Cairo.Pattern.linear (
                0.0, card_y + bevel_in,
                0.0, card_y + card_h - bevel_in
            );
            bevel_pat.add_color_stop_rgba (0.00, pal.card_bevel_top.r, pal.card_bevel_top.g, pal.card_bevel_top.b, pal.card_bevel_top.a);
            bevel_pat.add_color_stop_rgba (0.14, pal.card_bevel_mid.r, pal.card_bevel_mid.g, pal.card_bevel_mid.b, pal.card_bevel_mid.a);
            bevel_pat.add_color_stop_rgba (0.86, pal.card_bevel_mid.r, pal.card_bevel_mid.g, pal.card_bevel_mid.b, pal.card_bevel_mid.a);
            bevel_pat.add_color_stop_rgba (1.00, pal.card_bevel_bottom.r, pal.card_bevel_bottom.g, pal.card_bevel_bottom.b, pal.card_bevel_bottom.a);
            rounded_rect_path (
                cr,
                card_x + bevel_in, card_y + bevel_in,
                card_w - 3.0 * sw, card_h - 3.0 * sw,
                ThemePalette.CARD_RADIUS - bevel_in
            );
            cr.set_source (bevel_pat);
            cr.set_line_width (sw);
            cr.stroke ();

            // 6. Upper Preedit / Aux row (Two-line mode)
            if (layout.has_upper) {
                var u_layout = create_layout (cr, layout.base_font, layout.upper_text);
                if (layout.upper_is_preedit) {
                    pal.preedit_color.apply (cr);
                } else {
                    pal.aux_color.apply (cr);
                }
                double ux = snap_px (layout.upper_x, eff_scale);
                double uy = snap_px (layout.upper_y, eff_scale);
                cr.move_to (ux, uy);
                Pango.cairo_show_layout (cr, u_layout);

                // Crisp preedit caret beam
                if (layout.upper_is_preedit && layout.upper_caret_byte >= 0) {
                    Pango.Rectangle strong_pos, weak_pos;
                    u_layout.get_cursor_pos (layout.upper_caret_byte, out strong_pos, out weak_pos);
                    double cx = snap_px (ux + (double) strong_pos.x / (double) Pango.SCALE, eff_scale);
                    double cy = snap_px (uy + (double) strong_pos.y / (double) Pango.SCALE, eff_scale);
                    double ch = (double) strong_pos.height / (double) Pango.SCALE;
                    cr.save ();
                    pal.preedit_color.apply (cr);
                    cr.set_line_width (sw);
                    cr.move_to (cx + half_sw, cy + 1.0);
                    cr.line_to (cx + half_sw, cy + ch - 1.0);
                    cr.stroke ();
                    cr.restore ();
                }
            }

            // 7. Candidate items (Concentric R5 Blueberry highlight pill inside R11 card)
            for (int i = 0; i < layout.items.length; i++) {
                unowned CandidateLayoutItem item = layout.items[i];
                bool selected = (i == state.cursor_index);
                bool hovered = (!selected && i == state.hovered_candidate);

                double ix = snap_px (item.rect.x, eff_scale);
                double iy = snap_px (item.rect.y, eff_scale);
                double iw = snap_px (item.rect.x + item.rect.w, eff_scale) - ix;
                double ih = snap_px (item.rect.y + item.rect.h, eff_scale) - iy;

                if (selected) {
                    // Blueberry pill vertical gradient fill + exact physical-pixel border
                    var hl_pat = new Cairo.Pattern.linear (
                        0.0, iy + half_sw,
                        0.0, iy + ih - half_sw
                    );
                    hl_pat.add_color_stop_rgba (0.0, pal.pill_bg_top.r, pal.pill_bg_top.g, pal.pill_bg_top.b, pal.pill_bg_top.a);
                    hl_pat.add_color_stop_rgba (1.0, pal.pill_bg_bottom.r, pal.pill_bg_bottom.g, pal.pill_bg_bottom.b, pal.pill_bg_bottom.a);

                    rounded_rect_path (
                        cr,
                        ix + half_sw, iy + half_sw,
                        iw - sw, ih - sw,
                        ThemePalette.PILL_RADIUS - half_sw
                    );
                    cr.set_source (hl_pat);
                    cr.fill_preserve ();
                    pal.pill_border.apply (cr);
                    cr.set_line_width (sw);
                    cr.stroke ();

                    // Pill inner 1-physical-px specular bevel
                    var hl_bevel = new Cairo.Pattern.linear (
                        0.0, iy + bevel_in,
                        0.0, iy + ih - bevel_in
                    );
                    hl_bevel.add_color_stop_rgba (0.00, pal.pill_bevel_top.r, pal.pill_bevel_top.g, pal.pill_bevel_top.b, pal.pill_bevel_top.a);
                    hl_bevel.add_color_stop_rgba (0.18, pal.pill_bevel_mid.r, pal.pill_bevel_mid.g, pal.pill_bevel_mid.b, pal.pill_bevel_mid.a);
                    hl_bevel.add_color_stop_rgba (0.82, pal.pill_bevel_mid.r, pal.pill_bevel_mid.g, pal.pill_bevel_mid.b, pal.pill_bevel_mid.a);
                    hl_bevel.add_color_stop_rgba (1.00, pal.pill_bevel_bottom.r, pal.pill_bevel_bottom.g, pal.pill_bevel_bottom.b, pal.pill_bevel_bottom.a);
                    rounded_rect_path (
                        cr,
                        ix + bevel_in, iy + bevel_in,
                        iw - 3.0 * sw, ih - 3.0 * sw,
                        ThemePalette.PILL_RADIUS - bevel_in
                    );
                    cr.set_source (hl_bevel);
                    cr.set_line_width (sw);
                    cr.stroke ();
                } else if (hovered) {
                    rounded_rect_path (
                        cr,
                        ix, iy,
                        iw, ih,
                        ThemePalette.PILL_RADIUS
                    );
                    pal.hover_bg.apply (cr);
                    cr.fill ();
                }

                // Baseline-aligned label + candidate text snapped to physical pixels
                double tx = snap_px (ix + ThemePalette.TEXT_PAD_X, eff_scale);
                double text_y = snap_px (iy + (ih - item.text_h) * 0.5, eff_scale);

                if (item.label.length > 0) {
                    var ll = create_layout (cr, layout.label_font, item.label);
                    double label_y = snap_px (text_y + (item.text_baseline - item.label_baseline), eff_scale);
                    if (selected) {
                        pal.selected_label.apply (cr);
                    } else {
                        pal.normal_label.apply (cr);
                    }
                    cr.move_to (tx, label_y);
                    Pango.cairo_show_layout (cr, ll);
                    tx = snap_px (tx + item.label_w + ThemePalette.LABEL_GAP, eff_scale);
                }

                var tl = create_layout (cr, layout.base_font, item.text);
                if (selected) {
                    pal.selected_text.apply (cr);
                } else {
                    pal.normal_text.apply (cr);
                }
                cr.move_to (tx, text_y);
                Pango.cairo_show_layout (cr, tl);
            }

            // 8. Pager chevrons (< and >)
            if (layout.show_pager) {
                if (state.hovered_prev && state.has_prev) {
                    rounded_rect_path (
                        cr,
                        layout.prev_rect.x, layout.prev_rect.y,
                        layout.prev_rect.w, layout.prev_rect.h,
                        4.0
                    );
                    pal.hover_bg.apply (cr);
                    cr.fill ();
                }
                if (state.hovered_next && state.has_next) {
                    rounded_rect_path (
                        cr,
                        layout.next_rect.x, layout.next_rect.y,
                        layout.next_rect.w, layout.next_rect.h,
                        4.0
                    );
                    pal.hover_bg.apply (cr);
                    cr.fill ();
                }

                draw_chevron (cr, layout.prev_rect, true, pal.chevron_color, state.has_prev ? 1.0 : 0.28);
                draw_chevron (cr, layout.next_rect, false, pal.chevron_color, state.has_next ? 1.0 : 0.28);
            }
        }
    }
}
