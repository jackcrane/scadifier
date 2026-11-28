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
        };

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
            out.body = unpack_unorm4x8_to_float(e.color).rgb;

            // A soft edge shows only where one of its faces turns away.
            if (e.isSharp == 0) {
                float3 toEye = orthographic ? uniforms.back.xyz : uniforms.eye.xyz - a;
                if (dot(float3(e.m), toEye) * dot(float3(e.n), toEye) > 0) return out;
            }

            // Toward the eye, so the faces an edge borders do not hide it.
            a += orthographic ? uniforms.back.xyz * uniforms.back.w : (uniforms.eye.xyz - a) * 0.001;
            b += orthographic ? uniforms.back.xyz * uniforms.back.w : (uniforms.eye.xyz - b) * 0.001;
            float4 p = uniforms.viewProjection * float4(a, 1);
            float4 q = uniforms.viewProjection * float4(b, 1);
            // Cut at the near plane before dividing by depth.
            if (p.z < 0 && q.z < 0) return out;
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
            return out;
        }

        fragment float4 edgeFragment(
            EdgeFragment in [[stage_in]],
            constant Stroke &stroke [[buffer(0)]]
        ) {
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
        """
}
