#if DEBUG
    import AppKit
    import simd

    /// A made-up conversation with every kind of row in it, for working on the
    /// panel's design without spending anything on the model.
    enum SampleConversation {
        static let id = "00000000-0000-0000-0000-00000000feed"
        private static let picture = "img_sample"

        static func thread(model: String) -> LocalThread {
            var summary = ThreadSummary(id: id, model: model, thinkingLevel: "standard")
            summary.title = "Sample: headphone hook"
            summary.tokens = 86_400
            summary.costMicroUSD = 112_000
            var thread = LocalThread(summary: summary)

            func user(_ text: String) {
                thread.messages.append(AgentMessage(role: .user, content: [ContentBlock.text(text)]))
            }
            var number = 0
            func call(
                _ name: String,
                _ input: JSONValue,
                _ result: String?,
                images: [String] = [],
                failed: Bool = false,
                saying text: String? = nil
            ) {
                number += 1
                let callID = "sample_\(number)"
                var content: [JSONValue] = text.map { [ContentBlock.text($0)] } ?? []
                content.append([
                    "type": "tool_use", "id": .string(callID), "name": .string(name), "input": input,
                ])
                thread.messages.append(AgentMessage(role: .assistant, content: content))
                guard let result else { return }
                let blocks = images.map(ContentBlock.image) + [ContentBlock.text(result)]
                thread.messages.append(
                    AgentMessage(
                        role: .user,
                        content: [ContentBlock.toolResult(callID, blocks, isError: failed)]
                    )
                )
            }

            user("I want a wall-mounted headphone hook, 40 mm wide, that holds 300 g.")
            call(
                "ask_user",
                [
                    "context": "Two choices change the design.",
                    "questions": [
                        ["id": "mount", "question": "How should it mount?", "kind": "single_choice"]
                    ],
                ],
                #"{"answers":{"mount":{"value":"Two countersunk screws","source":"option"}}}"#
            )
            call("list_files", [:], "{}", saying: "I'll start with the back plate, then add the arm.")
            call(
                "update_plan",
                [
                    "items": [
                        ["id": "width", "kind": "requirement", "text": "40 mm wide", "status": "done"],
                        ["id": "load", "kind": "requirement", "text": "Arm holds 300 g", "status": "done"],
                    ]
                ],
                "Plan updated."
            )
            call("write_file", ["path": "main.scad", "content": ""], "ok")
            call(
                "edit_file",
                ["path": "main.scad", "edits": [["old_string": "a", "new_string": "b"]]],
                "`old_string` matches 0 places. No edit was applied.",
                failed: true
            )
            call(
                "edit_file",
                ["path": "main.scad", "edits": [["old_string": "a\nb", "new_string": "c\nd\ne"]]],
                "ok"
            )
            call("compile_model", [:], #"{"status":"ok"}"#)
            call(
                "render_views",
                ["views": [["preset": "front"], ["preset": "iso"]]],
                "front, iso",
                images: [picture]
            )
            call(
                "inspect_geometry",
                [:],
                #"{"checks":[{"label":"size","pass":true},{"label":"shells","pass":true}]}"#
            )
            call(
                "finish_task",
                [
                    "summary":
                        "Made a **40 mm wide** hook with a back plate, two countersunk holes and a 6 mm thick arm with a raised lip.",
                    "requirements": [
                        ["id": "width", "met": true, "evidence": "Bounding box 40.0 × 52.0 × 60.0"],
                        ["id": "load", "met": true, "evidence": "Section shows a solid 6 mm arm"],
                    ],
                    "assumptions": ["Printed in PLA, standing on its back plate", "M4 screws"],
                    "adjustable_parameters": ["width", "arm_length", "arm_thickness", "screw_d"],
                    "limitations": ["The load was not simulated."],
                ],
                #"{"accepted":true,"unverified":false}"#
            )
            user("Make the arm 5 mm longer.")
            call(
                "edit_file",
                ["path": "main.scad", "edits": [["old_string": "45", "new_string": "50"]]],
                "ok",
                saying: "Lengthening `arm_length` from 45 to 50 mm."
            )
            var cut = AgentMessage(role: .assistant, content: [ContentBlock.text("Checking the new length")])
            cut.incomplete = true
            thread.messages.append(cut)
            thread.messages.append(
                AgentMessage(
                    role: .user,
                    content: [ContentBlock.text("Stopped: budget reached.")],
                    kind: .systemNote
                )
            )
            user("Also round the lip.")
            call(
                "ask_user",
                [
                    "questions": [
                        [
                            "id": "radius", "header": "Fillet", "question": "How round should the lip be?",
                            "kind": "single_choice",
                            "options": [
                                ["label": "2 mm (Recommended)", "description": "Soft, prints cleanly"],
                                ["label": "4 mm", "description": "Fully rounded tip"],
                            ],
                        ]
                    ]
                ],
                nil
            )
            return thread
        }

        /// A box seen from two sides, drawn as the assistant's renders are.
        static func images() -> [String: NSImage] {
            let c = (0..<8).map { i in
                SIMD3<Float>(i & 1 == 0 ? 0 : 40, i & 2 == 0 ? 0 : 50, i & 4 == 0 ? 0 : 60)
            }
            let faces = [
                [0, 2, 3, 1], [4, 5, 7, 6], [0, 1, 5, 4], [2, 6, 7, 3], [0, 4, 6, 2], [1, 3, 7, 5],
            ]
            let vertices = faces.flatMap { face -> [Mesh.Vertex] in
                let normal = simd_normalize(simd_cross(c[face[1]] - c[face[0]], c[face[2]] - c[face[0]]))
                return [0, 1, 2, 0, 2, 3].map { corner in
                    let point = c[face[corner]]
                    return Mesh.Vertex(
                        x: point.x,
                        y: point.y,
                        z: point.z,
                        nx: normal.x,
                        ny: normal.y,
                        nz: normal.z,
                        color: OFFParser.defaultColor
                    )
                }
            }
            let mesh = Mesh(opaque: vertices, translucent: [])
            guard let renderer = AgentRenderer() else { return [:] }
            let tiles = ["front", "iso"].compactMap { preset in
                renderer.tile(
                    mesh,
                    view: AgentRenderer.View(preset: preset),
                    framing: (mesh.minimum, mesh.maximum),
                    markers: [],
                    overlays: AgentRenderer.Overlays(),
                    side: 512
                )
            }
            guard let data = AgentRenderer.composite(tiles), let image = NSImage(data: data) else {
                return [:]
            }
            return [picture: image]
        }
    }
#endif
