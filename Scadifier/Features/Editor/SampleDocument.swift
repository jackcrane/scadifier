/// Shown in a new window until the app can open files.
enum SampleDocument {
    static let text = """
        // A parametric rounded box with a lid.
        /* [Dimensions] */
        width = 60;
        depth = 40;
        height = 25;
        wall = 2;
        radius = 4;

        $fn = 48;

        function inner(size) = size - 2 * wall;

        module rounded_box(size, r) {
            hull() {
                for (x = [r, size.x - r], y = [r, size.y - r]) {
                    translate([x, y, 0])
                        cylinder(h = size.z, r = r);
                }
            }
        }

        module body() {
            difference() {
                rounded_box([width, depth, height], radius);
                translate([wall, wall, wall])
                    rounded_box([inner(width), inner(depth), height], radius - wall / 2);
            }
        }

        module lid(clearance = 0.3) {
            rounded_box([width, depth, wall], radius);
            translate([wall + clearance, wall + clearance, wall])
                cube([inner(width) - 2 * clearance, inner(depth) - 2 * clearance, 3]);
        }

        body();
        translate([0, depth + 10, 0])
            color("steelblue") lid();

        echo(str("Inner volume: ", inner(width) * inner(depth) * (height - wall)));

        """
}
