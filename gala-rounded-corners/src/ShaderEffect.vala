/*
 * Copyright (C) 2026 Milo / Pantheon Tools
 * SPDX-License-Identifier: GPL-3.0-or-later
 *
 * Mutter 51 / Cogl GPU fragment shader effect that enforces identical anti-aliased
 * 4-corner rounding inside each window's frame_rect while preserving CSD drop shadows
 * outside frame_rect and avoiding premultiplied-alpha black fringing.
 */

namespace GalaRoundedCorners {

    public class RoundedCornersEffect : Clutter.ShaderEffect {
        public const string SHADER_DECLARATIONS = """
            uniform vec4 u_bounds;
            uniform vec2 u_actor_size;
            uniform float u_radius;
            uniform float u_scale;
            uniform float u_keep_shadow;
            uniform float u_border_alpha;
            uniform vec3 u_border_color;

            float gala_rc_sdf (vec2 p, vec4 bounds, float radius) {
                vec2 half_size = max ((bounds.zw - bounds.xy) * 0.5, vec2 (1.0));
                float r = clamp (radius, 0.0, min (half_size.x, half_size.y));
                vec2 center = (bounds.xy + bounds.zw) * 0.5;
                vec2 q = abs (p - center) - (half_size - vec2 (r));
                return length (max (q, vec2 (0.0))) + min (max (q.x, q.y), 0.0) - r;
            }
        """;

        public const string SHADER_POST = """
            if (u_radius > 0.5 && u_actor_size.x > 1.0 && u_actor_size.y > 1.0) {
                vec2 rc_p = cogl_tex_coord0_in.xy * u_actor_size;
                vec2 rc_half = max ((u_bounds.zw - u_bounds.xy) * 0.5, vec2 (1.0));
                float rc_r = clamp (u_radius, 0.0, min (rc_half.x, rc_half.y));
                vec2 rc_center = (u_bounds.xy + u_bounds.zw) * 0.5;
                vec2 rc_q = abs (rc_p - rc_center) - (rc_half - vec2 (rc_r));

                bool rc_in_corner = (rc_q.x > 0.0 && rc_q.y > 0.0);
                if (rc_in_corner || u_border_alpha > 0.001) {
                    float rc_d = rc_in_corner
                        ? (length (rc_q) - rc_r)
                        : gala_rc_sdf (rc_p, u_bounds, rc_r);
                    float rc_scale = max (u_scale, 0.5);
                    float rc_d_px = rc_d * rc_scale;

                    float rc_inside = smoothstep (0.5, -0.5, rc_d_px);

                    float rc_box_d = max (
                        max (u_bounds.x - rc_p.x, rc_p.x - u_bounds.z),
                        max (u_bounds.y - rc_p.y, rc_p.y - u_bounds.w)
                    );
                    float rc_feather = max (2.0, rc_r * 0.55);
                    float rc_outside_frame = smoothstep (0.0, rc_feather, rc_box_d);
                    float rc_src_alpha = cogl_color_out.a / max (cogl_color_in.a, 0.001);
                    float rc_native_shadow = (1.0 - smoothstep (0.30, 0.45, rc_src_alpha)) * smoothstep (-0.5, 0.5, rc_d_px);

                    float rc_mask = max (rc_inside, u_keep_shadow * max (rc_outside_frame, rc_native_shadow));

                    if (u_border_alpha > 0.001 && rc_d_px <= 0.5) {
                        float rc_bw = max (1.0, rc_scale);
                        float rc_inner = smoothstep (-rc_bw - 0.5, -rc_bw + 0.5, rc_d_px);
                        float rc_ring = rc_inner * rc_inside * u_border_alpha * cogl_color_out.a;
                        cogl_color_out.rgb = mix (cogl_color_out.rgb, u_border_color * cogl_color_out.a, rc_ring);
                    }

                    cogl_color_out *= rc_mask;
                }
            }
        """;

        private float last_left = -1.0f;
        private float last_top = -1.0f;
        private float last_right = -1.0f;
        private float last_bottom = -1.0f;
        private float last_actor_w = -1.0f;
        private float last_actor_h = -1.0f;
        private float last_radius = -1.0f;
        private float last_scale = -1.0f;
        private float last_keep_shadow = -1.0f;
        private float last_border_alpha = -1.0f;
        private float last_border_r = -1.0f;
        private float last_border_g = -1.0f;
        private float last_border_b = -1.0f;

        public RoundedCornersEffect () {
            Object ();
        }

        public override Cogl.Snippet get_static_snippet () {
            return new Cogl.Snippet (
                Cogl.SnippetHook.FRAGMENT,
                SHADER_DECLARATIONS,
                SHADER_POST
            );
        }

        public void update_params (
            float left,
            float top,
            float right,
            float bottom,
            float actor_w,
            float actor_h,
            float radius,
            float scale,
            bool keep_shadow,
            float border_alpha,
            float border_r,
            float border_g,
            float border_b
        ) {
            bool dirty = false;

            if (Math.fabsf (left - last_left) > 0.01f ||
                Math.fabsf (top - last_top) > 0.01f ||
                Math.fabsf (right - last_right) > 0.01f ||
                Math.fabsf (bottom - last_bottom) > 0.01f) {
                last_left = left;
                last_top = top;
                last_right = right;
                last_bottom = bottom;
                set_uniform_float ("u_bounds", 4, { left, top, right, bottom });
                dirty = true;
            }

            if (Math.fabsf (actor_w - last_actor_w) > 0.01f ||
                Math.fabsf (actor_h - last_actor_h) > 0.01f) {
                last_actor_w = actor_w;
                last_actor_h = actor_h;
                set_uniform_float ("u_actor_size", 2, { actor_w, actor_h });
                dirty = true;
            }

            if (Math.fabsf (radius - last_radius) > 0.01f) {
                last_radius = radius;
                set_uniform_float ("u_radius", 1, { radius });
                dirty = true;
            }

            float clamped_scale = (scale > 0.25f) ? scale : 1.0f;
            if (Math.fabsf (clamped_scale - last_scale) > 0.001f) {
                last_scale = clamped_scale;
                set_uniform_float ("u_scale", 1, { clamped_scale });
                dirty = true;
            }

            float ks = keep_shadow ? 1.0f : 0.0f;
            if (Math.fabsf (ks - last_keep_shadow) > 0.01f) {
                last_keep_shadow = ks;
                set_uniform_float ("u_keep_shadow", 1, { ks });
                dirty = true;
            }

            if (Math.fabsf (border_alpha - last_border_alpha) > 0.001f) {
                last_border_alpha = border_alpha;
                set_uniform_float ("u_border_alpha", 1, { border_alpha });
                dirty = true;
            }

            if (Math.fabsf (border_r - last_border_r) > 0.001f ||
                Math.fabsf (border_g - last_border_g) > 0.001f ||
                Math.fabsf (border_b - last_border_b) > 0.001f) {
                last_border_r = border_r;
                last_border_g = border_g;
                last_border_b = border_b;
                set_uniform_float ("u_border_color", 3, { border_r, border_g, border_b });
                dirty = true;
            }

            if (dirty) {
                queue_repaint ();
            }
        }

        public override void paint_target (Clutter.PaintNode node, Clutter.PaintContext paint_context) {
            // Keep AA width exact per StageView (critical for mixed-DPI setups like DP-1 1.0x + HDMI-2 1.25x)
            unowned Clutter.StageView? view = paint_context.get_stage_view ();
            if (view != null) {
                float view_scale = view.get_scale ();
                if (view_scale > 0.25f && Math.fabsf (view_scale - last_scale) > 0.001f) {
                    last_scale = view_scale;
                    set_uniform_float ("u_scale", 1, { view_scale });
                }
            }
            base.paint_target (node, paint_context);
        }
    }
}
