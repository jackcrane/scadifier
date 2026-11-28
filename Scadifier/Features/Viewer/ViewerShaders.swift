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
        };

        struct Fragment {
            float4 position [[position]];
            float3 normal;
            float4 color;
        };

        vertex Fragment meshVertex(
            uint id [[vertex_id]],
            const device Vertex *vertices [[buffer(0)]],
            constant Uniforms &uniforms [[buffer(1)]]
        ) {
            Vertex v = vertices[id];
            Fragment out;
            out.position = uniforms.viewProjection * float4(float3(v.position), 1);
            out.normal = (uniforms.view * float4(float3(v.normal), 0)).xyz;
            out.color = unpack_unorm4x8_to_float(v.color);
            return out;
        }

        // Lit from over the viewer's left shoulder, so every view is readable.
        fragment float4 meshFragment(Fragment in [[stage_in]]) {
            float3 n = normalize(in.normal);
            if (n.z < 0) n = -n;
            float key = max(dot(n, normalize(float3(-0.4, 0.55, 0.73))), 0.0);
            float fill = max(dot(n, normalize(float3(0.7, -0.2, 0.68))), 0.0);
            float light = 0.34 + 0.56 * key + 0.18 * fill;
            return float4(in.color.rgb * light, in.color.a);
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
            return out;
        }

        fragment float4 lineFragment(Fragment in [[stage_in]]) {
            return in.color;
        }
        """
}
