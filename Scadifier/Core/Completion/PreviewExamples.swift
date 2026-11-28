/// A tiny program for each symbol whose effect can be seen, rendered into its
/// documentation. Where something is moved or changed, `%` leaves the original
/// behind as a grey ghost.
nonisolated enum PreviewExamples {
    static func source(for symbol: Symbol) -> String? {
        switch symbol.kind {
        case .module: modules[symbol.name]
        case .variable: resolution[symbol.name]
        // `%` is both a modifier and the remainder operator; only the first draws.
        case .operation:
            BuiltinOperators.modifiers[symbol.name] == symbol ? modifiers[symbol.name] : nil
        case .function: nil
        }
    }

    static let modules: [String: String] = [
        // Solids
        "cube": "cube([14, 10, 8]);",
        "sphere": "$fn = 48; sphere(7);",
        "cylinder": "$fn = 48; cylinder(h = 12, r = 5);",
        "polyhedron": """
        polyhedron(
          points = [[0, 0, 0], [12, 0, 0], [12, 12, 0], [0, 12, 0], [6, 6, 10]],
          faces = [[0, 1, 4], [1, 2, 4], [2, 3, 4], [3, 0, 4], [3, 2, 1, 0]]);
        """,
        // Flat shapes
        "square": "square([14, 10]);",
        "circle": "$fn = 48; circle(7);",
        "polygon": "polygon([[0, 0], [16, 0], [16, 5], [8, 5], [8, 12], [0, 12]]);",
        "text": "text(\"Abc\", size = 10);",
        // Booleans
        "union": """
        $fn = 48;
        union() {
          cube(12, center = true);
          color("steelblue") translate([5, -5, 5]) sphere(6);
        }
        """,
        "difference": """
        $fn = 48;
        difference() {
          cube(12, center = true);
          color("steelblue") sphere(8);
        }
        """,
        "intersection": """
        $fn = 48;
        intersection() {
          cube(12, center = true);
          color("steelblue") sphere(8);
        }
        """,
        "hull": "$fn = 48; hull() { sphere(5); translate([16, 0, 0]) sphere(2); }",
        "minkowski": "$fn = 24; minkowski() { cube([14, 10, 2]); sphere(2); }",
        // Transforms
        "translate": "%cube(8); translate([12, -6, 4]) cube(8);",
        "rotate": "%cube([16, 5, 3]); rotate([0, 0, 55]) cube([16, 5, 3]);",
        "scale": "$fn = 48; %sphere(5); translate([16, 0, 0]) scale([1.6, 1, 0.5]) sphere(5);",
        "resize": "$fn = 48; %sphere(5); translate([16, 0, 0]) resize([14, 8, 5]) sphere(5);",
        "mirror": """
        module wedge() { linear_extrude(3) polygon([[2, 0], [14, 0], [2, 9]]); }
        %wedge();
        mirror([1, 0, 0]) wedge();
        """,
        "multmatrix": """
        %cube(8);
        translate([12, 0, 0]) multmatrix([[1, 0, 0.7, 0], [0, 1, 0, 0], [0, 0, 1, 0]]) cube(8);
        """,
        "color": """
        color("tomato") cube(6);
        color("seagreen") translate([8, 0, 0]) cube(6);
        color("steelblue", 0.5) translate([16, 0, 0]) cube(6);
        """,
        // From flat to solid and back
        "linear_extrude": "linear_extrude(height = 14, twist = 70, slices = 30) square(8, center = true);",
        "rotate_extrude": "$fn = 48; rotate_extrude(angle = 270) translate([8, 0]) circle(3);",
        "offset": "$fn = 48; %square(10); offset(r = 3) square(10);",
        "projection": """
        module tipped() { rotate([35, 30, 0]) cube(8, center = true); }
        %translate([0, 0, 14]) tipped();
        linear_extrude(0.3) projection() tipped();
        """,
        // Repetition
        "for": "for (i = [0:4]) translate([i * 6, 0, 0]) cube([4, 4, 2 + i * 2]);",
        "intersection_for": "intersection_for (a = [0, 60, 120]) rotate(a) cube([20, 9, 4], center = true);",
    ]

    /// Coarse on the left, fine on the right.
    static let resolution: [String: String] = [
        "$fn": "sphere(6, $fn = 8); translate([15, 0, 0]) sphere(6, $fn = 64);",
        "$fa": "sphere(6, $fa = 30, $fs = 0.1); translate([15, 0, 0]) sphere(6, $fa = 4, $fs = 0.1);",
        "$fs": "sphere(6, $fs = 4, $fa = 1); translate([15, 0, 0]) sphere(6, $fs = 0.5, $fa = 1);",
    ]

    static let modifiers: [String: String] = [
        "#": "$fn = 48; difference() { cube([14, 14, 6]); translate([7, 7, -3]) #cylinder(h = 12, r = 4); }",
        "%": "cube(9); %translate([13, 0, 0]) cube(9);",
    ]
}
