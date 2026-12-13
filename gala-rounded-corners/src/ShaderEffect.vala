/*
 * Copyright (C) 2026 Milo / Pantheon Tools
 * SPDX-License-Identifier: GPL-3.0-or-later
 *
 * Mutter 51 / Cogl GPU fragment shader effect that enforces identical anti-aliased
 * 4-corner rounding inside each window's frame_rect while seamlessly remapping the
 * window's own live drop shadow (CSD or XWayland MetaShadow) radially around all 4
 * rounded corners — eliminating both "上圆下方" square corners and bright triangular
 * shadow notches with zero premultiplied-alpha fringing.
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

            vec4 gala_rc_sample_shadow (sampler2D tex_sampler, vec2 pt, vec2 actor_size, vec4 color_in) {
                vec2 uv = pt / actor_size;
                if (uv.x <= 0.001 || uv.x >= 0.999 || uv.y <= 0.001 || uv.y >= 0.999) {
                    return vec4 (0.0);
                }
                vec4 s = texture2D (tex_sampler, uv);
                // Guard against sampling opaque window body / non-shadow decorations
                if (s.a > 0.72) {
                    return vec4 (0.0);
                }
                return s * color_in;
            }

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
                vec2 rc_delta = rc_p - rc_center;
                vec2 rc_inner_half = rc_half - vec2 (rc_r);
                vec2 rc_q = abs (rc_delta) - rc_inner_half;

                bool rc_in_corner = (rc_q.x > 0.0 && rc_q.y > 0.0);
                if (rc_in_corner) {
                    float rc_scale = max (u_scale, 0.5);
                    float rc_dist_c = length (rc_q);
                    float rc_d = rc_dist_c - rc_r;
                    float rc_d_px = rc_d * rc_scale;

                    if (rc_d_px > -0.5) {
                        float rc_win_mask = smoothstep (0.5, -0.5, rc_d_px);

                        vec4 rc_shadow = vec4 (0.0);
                        if (u_keep_shadow > 0.5) {
                            vec2 rc_sign = vec2 (
                                rc_delta.x < 0.0 ? -1.0 : 1.0,
                                rc_delta.y < 0.0 ? -1.0 : 1.0
                            );
                            vec2 rc_c = rc_center + rc_sign * rc_inner_half;

                            // Smoothly step past any 1px CSS outline at d=0, decaying to 0.0
                            // for d >= 3.5px so the remapped corner shadow matches the straight
                            // edge shadow with zero seam.
                            float rc_d_pos = max (rc_d, 0.0);
                            float rc_pad = mix (1.5, 0.0, clamp (rc_d_pos / 3.5, 0.0, 1.0));
                            float rc_ds = rc_d_pos + rc_pad;

                            vec2 rc_ph = vec2 (
                                rc_sign.x < 0.0 ? (u_bounds.x - rc_ds) : (u_bounds.z + rc_ds),
                                rc_c.y
                            );
                            vec2 rc_pv = vec2 (
                                rc_c.x,
                                rc_sign.y < 0.0 ? (u_bounds.y - rc_ds) : (u_bounds.w + rc_ds)
                            );

                            vec4 rc_sh = gala_rc_sample_shadow (cogl_sampler0, rc_ph, u_actor_size, cogl_color_in);
                            vec4 rc_sv = gala_rc_sample_shadow (cogl_sampler0, rc_pv, u_actor_size, cogl_color_in);

                            // C1-continuous angular blend (dir.x^2 + dir.y^2 == 1.0)
                            vec2 rc_dir = rc_q / max (rc_dist_c, 0.0001);
                            float rc_wy = rc_dir.y * rc_dir.y;
                            rc_shadow = mix (rc_sh, rc_sv, rc_wy);
                        }

                        if (u_border_alpha > 0.001 && rc_d_px <= 0.5) {
                            float rc_bw = max (1.0, rc_scale);
                            float rc_inner = smoothstep (-rc_bw - 0.5, -rc_bw + 0.5, rc_d_px);
                            float rc_ring = rc_inner * rc_win_mask * u_border_alpha * cogl_color_out.a;
                            cogl_color_out.rgb = mix (cogl_color_out.rgb, u_border_color * cogl_color_out.a, rc_ring);
                        }

                        // Premultiplied Porter-Duff OVER: clipped window edge over remapped shadow
                        vec4 rc_win = cogl_color_out * rc_win_mask;
                        cogl_color_out = rc_win + rc_shadow * (1.0 - rc_win.a);
                    } else if (u_border_alpha > 0.001) {
                        float rc_bw = max (1.0, rc_scale);
                        float rc_inner = smoothstep (-rc_bw - 0.5, -rc_bw + 0.5, rc_d_px);
                        float rc_ring = rc_inner * u_border_alpha * cogl_color_out.a;
                        cogl_color_out.rgb = mix (cogl_color_out.rgb, u_border_color * cogl_color_out.a, rc_ring);
                    }
                } else if (u_border_alpha > 0.001) {
                    float rc_scale = max (u_scale, 0.5);
                    float rc_d_px = gala_rc_sdf (rc_p, u_bounds, rc_r) * rc_scale;
                    if (rc_d_px <= 0.5) {
                        float rc_inside = smoothstep (0.5, -0.5, rc_d_px);
                        float rc_bw = max (1.0, rc_scale);
                        float rc_inner = smoothstep (-rc_bw - 0.5, -rc_bw + 0.5, rc_d_px);
                        float rc_ring = rc_inner * rc_inside * u_border_alpha * cogl_color_out.a;
                        cogl_color_out.rgb = mix (cogl_color_out.rgb, u_border_color * cogl_color_out.a, rc_ring);
                    }
                }
            }
        """;

        // Stored logical window frame relative to buffer origin (used to recompute FBO bounds
        // accurately inside paint_target when PaintVolume shifts, e.g., XWayland MetaShadow focus change)
        private float frame_off_x = 0.0f;
        private float frame_off_y = 0.0f;
        private float frame_w = 0.0f;
        private float frame_h = 0.0f;
        private float buf_w = 0.0f;
        private float buf_h = 0.0f;
        private bool allow_keep_shadow = true;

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

        public void update_window_geometry (
            float frame_off_x,
            float frame_off_y,
            float frame_w,
            float frame_h,
            float buf_w,
            float buf_h,
            float radius,
            float scale,
            bool allow_keep_shadow,
            float border_alpha,
            float border_r,
            float border_g,
            float border_b
        ) {
            this.frame_off_x = frame_off_x;
            this.frame_off_y = frame_off_y;
            this.frame_w = frame_w;
            this.frame_h = frame_h;
            this.buf_w = buf_w;
            this.buf_h = buf_h;
            this.allow_keep_shadow = allow_keep_shadow;

            bool dirty = sync_fbo_bounds ();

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

        private bool sync_fbo_bounds () {
            float fbo_x = 0.0f;
            float fbo_y = 0.0f;
            float fbo_w = buf_w;
            float fbo_h = buf_h;

            unowned Clutter.Actor? actor = get_actor ();
            if (actor != null) {
                unowned Clutter.PaintVolume? pv = actor.get_paint_volume ();
                if (pv != null) {
                    float pvw = pv.get_width ();
                    float pvh = pv.get_height ();
                    if (pvw > 1.0f && pvh > 1.0f) {
                        Graphene.Point3D orig = pv.get_origin ();
                        fbo_x = orig.x;
                        fbo_y = orig.y;
                        fbo_w = pvw;
                        fbo_h = pvh;
                    }
                }
                if (fbo_w <= 1.0f || fbo_h <= 1.0f) {
                    Clutter.ActorBox alloc = actor.get_allocation_box ();
                    fbo_w = alloc.get_width ();
                    fbo_h = alloc.get_height ();
                }
            }

            float left = frame_off_x - fbo_x;
            float top = frame_off_y - fbo_y;
            float right = left + frame_w;
            float bottom = top + frame_h;

            bool has_shadow_margin = allow_keep_shadow && (
                (left > 1.5f) ||
                (top > 1.5f) ||
                (right < fbo_w - 1.5f) ||
                (bottom < fbo_h - 1.5f)
            );
            float ks = has_shadow_margin ? 1.0f : 0.0f;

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

            if (Math.fabsf (fbo_w - last_actor_w) > 0.01f ||
                Math.fabsf (fbo_h - last_actor_h) > 0.01f) {
                last_actor_w = fbo_w;
                last_actor_h = fbo_h;
                set_uniform_float ("u_actor_size", 2, { fbo_w, fbo_h });
                dirty = true;
            }

            if (Math.fabsf (ks - last_keep_shadow) > 0.01f) {
                last_keep_shadow = ks;
                set_uniform_float ("u_keep_shadow", 1, { ks });
                dirty = true;
            }

            return dirty;
        }

        public override void paint_target (Clutter.PaintNode node, Clutter.PaintContext paint_context) {
            // Re-sync FBO bounds against live PaintVolume (catches XWayland MetaShadow
            // focus/unfocus expansion without extra signals)
            sync_fbo_bounds ();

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
