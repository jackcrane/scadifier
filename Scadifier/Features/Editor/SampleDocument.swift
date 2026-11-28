/// Shown in a new window until the app can open files.
enum SampleDocument {
    static let text = """
        $fn = 32;

        difference() {
          cube([0.75, 1.5, 0.5]);
          translate([0.75/2, 1.5/2, 0])
            cylinder(1, 0.25, 0.25);
        }

        """
}
