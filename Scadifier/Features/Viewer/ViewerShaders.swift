/// Compiled when the viewer starts, so building needs no separate Metal toolchain.
nonisolated enum ViewerShaders {
    static let source = """
        #include <metal_stdlib>
        using namespace metal;

        struct Vertex {
            packed_float3 position;
            packed_float3 normal;
            uint color;
        };

        struct LineVertex {
            packed_float3 position;
            packed_float4 color;
        };

        struct Uniforms {
            float4x4 viewProjection;
            float4x4 view;
            // The eye, and 1 in w for an orthographic view.
            float4 eye;
            // Toward the eye, and in w how far edges are pulled that way.
            float4 back;
            float2 viewport;
            float lineWidth;
            // The height of the model's lowest point.
            float bed;
            // What is kept is where dot(section.xyz, point) + section.w >= 0.
            float4 section;
        };

        // How the mesh's triangles are colored.
        struct Surface {
            float4 color;
            float4 mark;
            // 0: own color, lit. 1: `color`, flat. 2: overhangs. 3: own color, see-through.
            // 4: own color, flat.
            uint mode;
        };

        struct Fragment {
            float4 position [[position]];
            float3 normal;
            float4 color;
            float lit;
        };

        vertex Fragment meshVertex(
            uint id [[vertex_id]],
            const device Vertex *vertices [[buffer(0)]],
            constant Uniforms &uniforms [[buffer(1)]],
            constant Surface &surface [[buffer(2)]]
        ) {
            Vertex v = vertices[id];
            Fragment out;
            float3 position = float3(v.position);
            float3 normal = float3(v.normal);
            out.position = uniforms.viewProjection * float4(position, 1);
            out.normal = (uniforms.view * float4(normal, 0)).xyz;
            out.color = unpack_unorm4x8_to_float(v.color);
            out.lit = 1;
            if (surface.mode == 1) {
                out.color = surface.color;
                out.lit = 0;
            } else if (surface.mode == 2) {
                // Steeper than 45 degrees past vertical, unless it rests on the bed.
                bool resting = normal.z < -0.999 && position.z <= uniforms.bed + 0.001;
                out.color = normal.z < -0.7075 && !resting ? surface.mark : surface.color;
            } else if (surface.mode == 3) {
                out.color.a *= 0.22;
            } else if (surface.mode == 4) {
                out.color.a = 1;
                out.lit = 0;
            }
            return out;
        }

        // Lit from over the viewer's left shoulder, so every view is readable.
        fragment float4 meshFragment(Fragment in [[stage_in]]) {
            if (in.lit == 0) return in.color;
            float3 n = normalize(in.normal);
            if (n.z < 0) n = -n;
            float key = max(dot(n, normalize(float3(-0.4, 0.55, 0.73))), 0.0);
            float fill = max(dot(n, normalize(float3(0.7, -0.2, 0.68))), 0.0);
            float light = 0.34 + 0.56 * key + 0.18 * fill;
            return float4(in.color.rgb * light, in.color.a);
        }

        struct Edge {
            packed_float3 a;
            packed_float3 b;
            packed_float3 m;
            packed_float3 n;
            uint isSharp;
            uint color;
        };

        struct Stroke {
            // Used unless the line takes its body's color.
            float4 color;
            float4 background;
            // Length of each dash and gap in pixels; 0 for a solid line.
            float dash;
            // How much of the line's color is left over the background.
            float strength;
            uint usesBodyColor;
        };

        struct EdgeFragment {
            float4 position [[position]];
            float along [[center_no_perspective]];
            float3 body [[flat]];
            float3 world;
        };

        // Makes the segment from a to b into one corner of a line of the chosen width.
        static void widen(
            thread EdgeFragment &out,
            float3 a,
            float3 b,
            uint id,
            constant Uniforms &uniforms
        ) {
            bool orthographic = uniforms.eye.w > 0.5;
            // Toward the eye, so the faces an edge borders do not hide it.
            a += orthographic ? uniforms.back.xyz * uniforms.back.w : (uniforms.eye.xyz - a) * 0.001;
            b += orthographic ? uniforms.back.xyz * uniforms.back.w : (uniforms.eye.xyz - b) * 0.001;
            float4 p = uniforms.viewProjection * float4(a, 1);
            float4 q = uniforms.viewProjection * float4(b, 1);
            // Cut at the near plane before dividing by depth.
            if (p.z < 0 && q.z < 0) return;
            if (p.z < 0) p = mix(p, q, p.z / (p.z - q.z));
            if (q.z < 0) q = mix(q, p, q.z / (q.z - p.z));

            float2 half_ = uniforms.viewport * 0.5;
            float2 span = (q.xy / q.w - p.xy / p.w) * half_;
            float length_ = length(span);
            float2 direction = length_ > 0.0001 ? span / length_ : float2(1, 0);
            float2 side = float2(-direction.y, direction.x);

            const float2 corners[6] = {
                float2(0, -1), float2(1, -1), float2(0, 1),
                float2(0, 1), float2(1, -1), float2(1, 1),
            };
            float2 corner = corners[id];
            float width = uniforms.lineWidth * 0.5;
            // The ends reach a little past, so lines meet without notches.
            float2 offset = side * corner.y * width + direction * (corner.x * 2 - 1) * width * 0.5;
            float4 position = corner.x == 0 ? p : q;
            position.xy += offset / half_ * position.w;
            out.position = position;
            out.along = corner.x * length_;
            out.world = corner.x == 0 ? a : b;
        }

        // One instance per edge: two triangles making a line of a chosen width.
        vertex EdgeFragment edgeVertex(
            uint id [[vertex_id]],
            uint instance [[instance_id]],
            const device Edge *edges [[buffer(0)]],
            constant Uniforms &uniforms [[buffer(1)]]
        ) {
            Edge e = edges[instance];
            float3 a = float3(e.a);
            float3 b = float3(e.b);
            bool orthographic = uniforms.eye.w > 0.5;
            EdgeFragment out;
            out.position = float4(0);
            out.along = 0;
            out.world = float3(0);
            out.body = unpack_unorm4x8_to_float(e.color).rgb;

            // A soft edge shows only where one of its faces turns away.
            if (e.isSharp == 0) {
                float3 toEye = orthographic ? uniforms.back.xyz : uniforms.eye.xyz - a;
                if (dot(float3(e.m), toEye) * dot(float3(e.n), toEye) > 0) return out;
            }

            widen(out, a, b, id, uniforms);
            return out;
        }

        // The cut's outline, one instance per triangle: the segment where the
        // section plane crosses it, or nothing.
        vertex EdgeFragment outlineVertex(
            uint id [[vertex_id]],
            uint instance [[instance_id]],
            const device Vertex *vertices [[buffer(0)]],
            constant Uniforms &uniforms [[buffer(1)]]
        ) {
            EdgeFragment out;
            out.position = float4(0);
            out.along = 0;
            out.body = float3(0);
            out.world = float3(0);

            float3 corners[3];
            float heights[3];
            for (int i = 0; i < 3; i++) {
                corners[i] = float3(vertices[instance * 3 + i].position);
                heights[i] = dot(uniforms.section.xyz, corners[i]) + uniforms.section.w;
            }
            float3 ends[2];
            int found = 0;
            for (int i = 0; i < 3 && found < 2; i++) {
                int j = (i + 1) % 3;
                if ((heights[i] >= 0) != (heights[j] >= 0)) {
                    ends[found++] = mix(corners[i], corners[j], heights[i] / (heights[i] - heights[j]));
                }
            }
            if (found == 2) widen(out, ends[0], ends[1], id, uniforms);
            return out;
        }

        fragment float4 edgeFragment(
            EdgeFragment in [[stage_in]],
            constant Stroke &stroke [[buffer(0)]],
            constant Uniforms &uniforms [[buffer(1)]]
        ) {
            // Cut away with the surface. The slack keeps edges lying in the cut.
            float slack = uniforms.back.w * 2;
            if (dot(uniforms.section.xyz, in.world) + uniforms.section.w < -slack) discard_fragment();
            if (stroke.dash > 0 && fmod(in.along, stroke.dash * 2) > stroke.dash) discard_fragment();
            float3 color = stroke.usesBodyColor != 0 ? in.body : stroke.color.rgb;
            // Faded by mixing, not by transparency, which would show beads where
            // segments overlap.
            return float4(mix(stroke.background.rgb, color, stroke.strength), 1);
        }

        vertex Fragment lineVertex(
            uint id [[vertex_id]],
            const device LineVertex *vertices [[buffer(0)]],
            constant Uniforms &uniforms [[buffer(1)]]
        ) {
            LineVertex v = vertices[id];
            Fragment out;
            out.position = uniforms.viewProjection * float4(float3(v.position), 1);
            out.normal = float3(0, 0, 1);
            out.color = float4(v.color);
            out.lit = 0;
            return out;
        }

        fragment float4 lineFragment(Fragment in [[stage_in]]) {
            return in.color;
        }

        // Wall thickness: the grid of values, and the colors they run through.
        struct Field {
            float4 origin;
            float4 size;
            float4 low;
            float4 middle;
            float4 high;
            // Hatching color, and in w the distance between its lines.
            float4 hatch;
            // x: the thickest a ray measures. y: one over the largest thickness.
            float4 thin;
        };

        struct Measured {
            float4 position [[position]];
            float3 world;
            float3 normal;
            // Into the model from its surface, in the model's own coordinates.
            float3 inward;
            // What a ray found and 1, or zeros where it found no thin wall. Blended
            // apart, so a corner without one does not pull the others' values up.
            float2 thin;
            // 0 for the face of a cut.
            float lit;
        };

        vertex Measured thicknessVertex(
            uint id [[vertex_id]],
            const device Vertex *vertices [[buffer(0)]],
            constant Uniforms &uniforms [[buffer(1)]],
            const device float *thin [[buffer(3)]],
            constant Field &field [[buffer(2)]]
        ) {
            Vertex v = vertices[id];
            Measured out;
            out.world = float3(v.position);
            out.position = uniforms.viewProjection * float4(out.world, 1);
            out.normal = (uniforms.view * float4(float3(v.normal), 0)).xyz;
            out.inward = -float3(v.normal);
            // The buffer holds Field.thin.x where the wall is thicker than that.
            out.thin = thin[id] < field.thin.x * 0.999 ? float2(thin[id], 1) : float2(0);
            out.lit = 1;
            return out;
        }

        // Only where the surface is, for counting.
        vertex Measured countVertex(
            uint id [[vertex_id]],
            const device Vertex *vertices [[buffer(0)]],
            constant Uniforms &uniforms [[buffer(1)]]
        ) {
            Measured out = {};
            out.world = float3(vertices[id].position);
            out.position = uniforms.viewProjection * float4(out.world, 1);
            return out;
        }

        vertex Measured capVertex(
            uint id [[vertex_id]],
            const device float4 *corners [[buffer(0)]],
            constant Uniforms &uniforms [[buffer(1)]]
        ) {
            Measured out;
            out.world = corners[id].xyz;
            out.position = uniforms.viewProjection * float4(out.world, 1);
            // Lit like a surface facing the cut away side, so colors compare.
            out.normal = (uniforms.view * float4(-uniforms.section.xyz, 0)).xyz;
            out.inward = float3(0);
            out.thin = float2(0);
            out.lit = 0;
            return out;
        }

        // The most read along a line from `from` until out of the model; -1 if none.
        static float mostAlong(
            float3 from,
            float3 direction,
            constant Field &field,
            texture3d<float> values
        ) {
            constexpr sampler smooth(filter::linear, address::clamp_to_edge);
            float most = -1;
            int steps = int(field.origin.w);
            for (int i = 0; i <= steps; i++) {
                float3 point = from + direction * (float(i) * field.size.w);
                float3 place = (point - field.origin.xyz) / field.size.xyz;
                // Red holds the thickness, green how much of the blend had one.
                float2 found = values.sample(smooth, place, level(0)).rg;
                if (i > 2 && found.g < 0.5) break;
                if (found.g > 0.001) most = max(most, found.r / found.g);
            }
            return most;
        }

        fragment float4 thicknessFragment(
            Measured in [[stage_in]],
            constant Uniforms &uniforms [[buffer(1)]],
            constant Field &field [[buffer(2)]],
            texture3d<float> values [[texture(0)]],
            texture3d<float> acrossWall [[texture(1)]]
        ) {
            if (in.lit != 0 && dot(uniforms.section.xyz, in.world) + uniforms.section.w < 0) {
                discard_fragment();
            }
            constexpr sampler smooth(filter::linear, address::clamp_to_edge);
            // Read along a line until out of the model, taking the most passed, or
            // every sharp edge would read thin. The same as
            // ThicknessGrid.thickness(at:inward:cut:).
            float t;
            if (in.lit != 0) {
                t = mostAlong(in.world, in.inward, field, values);
            } else {
                // A cut face: straight through it, as were it a surface, but no more
                // than across the closest wall, lest the line run along a wall.
                float3 place = (in.world - field.origin.xyz) / field.size.xyz;
                float2 here = values.sample(smooth, place, level(0)).rg;
                float own = here.g > 0.001 ? here.r / here.g : -1;
                float3 face = uniforms.section.xyz;
                t = max(own, max(mostAlong(in.world, face, field, values),
                                 mostAlong(in.world, -face, field, values)));
                // Not blended: between two walls their ways would cancel out.
                constexpr sampler exact(filter::nearest, address::clamp_to_edge);
                float3 across = acrossWall.sample(exact, place, level(0)).xyz;
                if (length(across) > 0.5) {
                    float wall = max(own, max(mostAlong(in.world, across, field, values),
                                              mostAlong(in.world, -across, field, values)));
                    t = min(t, wall);
                }
            }
            // A wall thin enough for the ray is what the ray says.
            if (in.lit != 0 && in.thin.y > 0.5) t = saturate(in.thin.x / in.thin.y * field.thin.y);
            float3 color = t < 0.5
                ? mix(field.low.rgb, field.middle.rgb, t * 2)
                : mix(field.middle.rgb, field.high.rgb, t * 2 - 1);
            // Grey where the wall is too thin for any cube to have landed in it.
            if (t < 0) color = float3(0.6);
            float3 n = normalize(in.normal);
            if (n.z < 0) n = -n;
            // Gentler than the model's lighting, so the colors still read true.
            float light = 0.62 + 0.4 * max(dot(n, normalize(float3(-0.4, 0.55, 0.73))), 0.0);
            if (in.lit == 0) {
                // The cut face: hatched, in lines as fine as the model's edges.
                float3 axis = abs(uniforms.section.xyz);
                float2 plane = axis.x > 0.5 ? in.world.yz : axis.y > 0.5 ? in.world.zx : in.world.xy;
                float diagonal = (plane.x - plane.y) * M_SQRT1_2_F;
                float away = abs(diagonal - round(diagonal / field.hatch.w) * field.hatch.w);
                float pixels = away / max(fwidth(diagonal), 1e-6);
                float cover = saturate(uniforms.lineWidth * 0.5 + 0.5 - pixels);
                return float4(mix(color * light, field.hatch.rgb, cover), 1);
            }
            return float4(color * light, 1);
        }

        fragment float4 countFragment(
            Measured in [[stage_in]],
            constant Uniforms &uniforms [[buffer(1)]]
        ) {
            if (dot(uniforms.section.xyz, in.world) + uniforms.section.w < 0) discard_fragment();
            return float4(0);
        }
        """
}
