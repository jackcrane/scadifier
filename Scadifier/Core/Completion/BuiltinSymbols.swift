import Foundation

/// Documentation for OpenSCAD's built-in modules, functions and special variables.
nonisolated enum BuiltinSymbols {
    /// Language statements offered like modules.
    static let keywords: Set<String> = ["for", "intersection_for", "if", "let"]

    static let all: [Symbol] = [
        .builtin(
            .module,
            "cube",
            signature: "cube(size = [x, y, z], center = false)",
            summary: "Creates a box.",
            details:
                "A single number gives a cube with equal sides; a vector sets each side. By default one corner sits at the origin and the box extends into positive space. With center = true it is centered on the origin.",
            page: "Primitive_Solids#cube"
        ),
        .builtin(
            .module,
            "sphere",
            signature: "sphere(r | d)",
            summary: "Creates a sphere centered on the origin.",
            details:
                "Give either the radius r or the diameter d. The surface is approximated by facets, controlled by $fn, $fa and $fs.",
            page: "Primitive_Solids#sphere"
        ),
        .builtin(
            .module,
            "cylinder",
            signature: "cylinder(h, r | d, r1 | d1, r2 | d2, center = false)",
            summary: "Creates a cylinder or cone along the Z axis.",
            details:
                "Use r or d for a straight cylinder, or separate bottom (r1, d1) and top (r2, d2) values for a cone or frustum. A low $fn turns it into a prism.",
            page: "Primitive_Solids#cylinder"
        ),
        .builtin(
            .module,
            "polyhedron",
            signature: "polyhedron(points, faces, convexity = 1)",
            summary: "Creates a solid from points and faces.",
            details:
                "Each face is a list of point indices, ordered clockwise when viewed from outside. The faces must close the volume completely or rendering will fail.",
            page: "Primitive_Solids#polyhedron"
        ),
        .builtin(
            .module,
            "surface",
            signature: "surface(file, center = false, invert = false, convexity = 1)",
            summary: "Creates a surface from a height map file.",
            details: "Reads a text matrix of heights or a PNG image, where brightness sets the height.",
            page: "Importing_Geometry#surface"
        ),
        .builtin(
            .module,
            "import",
            signature: "import(file, convexity = 1, layer, center, dpi)",
            summary: "Imports geometry from a file.",
            details:
                "Supports 3D formats such as STL, OFF, AMF and 3MF, and 2D formats such as DXF and SVG. In recent versions import() can also be used as a function to read JSON.",
            page: "Importing_Geometry#import"
        ),
        .builtin(
            .module,
            "square",
            signature: "square(size = [x, y], center = false)",
            summary: "Creates a 2D rectangle.",
            details: "A single number gives a square. By default one corner sits at the origin.",
            page: "Using_the_2D_Subsystem#square"
        ),
        .builtin(
            .module,
            "circle",
            signature: "circle(r | d)",
            summary: "Creates a 2D circle centered on the origin.",
            details:
                "Give either the radius r or the diameter d. Use $fn to set the number of segments; small values produce regular polygons.",
            page: "Using_the_2D_Subsystem#circle"
        ),
        .builtin(
            .module,
            "polygon",
            signature: "polygon(points, paths, convexity = 1)",
            summary: "Creates a 2D shape from a list of points.",
            details:
                "Without paths the points are joined in order. Additional paths cut holes out of the first one.",
            page: "Using_the_2D_Subsystem#polygon"
        ),
        .builtin(
            .module,
            "text",
            signature: "text(text, size = 10, font, halign, valign, spacing, direction, language, script)",
            summary: "Creates 2D text.",
            details:
                "Draws a string using an installed font, such as font = \"Liberation Sans:style=Bold\". Extrude it to get 3D lettering.",
            page: "Text"
        ),
        .builtin(
            .module,
            "projection",
            signature: "projection(cut = false)",
            summary: "Flattens 3D objects onto the XY plane.",
            details:
                "With cut = false you get the shadow of the object. With cut = true you get the cross-section at z = 0.",
            page: "3D_to_2D_Projection"
        ),
        .builtin(
            .module,
            "linear_extrude",
            signature: "linear_extrude(height, center = false, twist = 0, slices, scale = 1, convexity)",
            summary: "Extrudes a 2D shape along the Z axis.",
            details:
                "The child shapes are pulled upward to the given height. twist rotates them along the way and scale grows or shrinks the top face.",
            page: "2D_to_3D_Extrusion#linear_extrude"
        ),
        .builtin(
            .module,
            "rotate_extrude",
            signature: "rotate_extrude(angle = 360, start, convexity)",
            summary: "Revolves a 2D shape around the Z axis.",
            details:
                "The 2D profile in the XY plane is spun around the axis, with its Y axis becoming Z. The profile must stay entirely on one side of the axis.",
            page: "2D_to_3D_Extrusion#rotate_extrude"
        ),
        .builtin(
            .module,
            "offset",
            signature: "offset(r | delta, chamfer = false)",
            summary: "Grows or shrinks a 2D outline.",
            details:
                "r produces rounded corners, while delta keeps them sharp (or chamfered). Negative values shrink the shape.",
            page: "Transformations#offset"
        ),
        .builtin(
            .module,
            "translate",
            signature: "translate([x, y, z])",
            summary: "Moves child objects.",
            details:
                "Shifts every child by the given vector. It applies to the statement or block that follows.",
            page: "Transformations#translate"
        ),
        .builtin(
            .module,
            "rotate",
            signature: "rotate(a = [x, y, z]) | rotate(a, v)",
            summary: "Rotates child objects.",
            details:
                "A vector rotates around X, then Y, then Z, in degrees. A single angle with v rotates around that axis.",
            page: "Transformations#rotate"
        ),
        .builtin(
            .module,
            "scale",
            signature: "scale([x, y, z])",
            summary: "Scales child objects.",
            details: "Each component multiplies the size along that axis.",
            page: "Transformations#scale"
        ),
        .builtin(
            .module,
            "resize",
            signature: "resize(newsize, auto = false, convexity)",
            summary: "Resizes child objects to exact dimensions.",
            details:
                "A zero component keeps that axis unchanged, or scales it proportionally when auto is true.",
            page: "Transformations#resize"
        ),
        .builtin(
            .module,
            "mirror",
            signature: "mirror([x, y, z])",
            summary: "Mirrors child objects across a plane.",
            details:
                "The vector is the normal of the mirror plane through the origin. The original is not kept.",
            page: "Transformations#mirror"
        ),
        .builtin(
            .module,
            "multmatrix",
            signature: "multmatrix(m)",
            summary: "Applies a transformation matrix to child objects.",
            details:
                "Takes a 4x3 or 4x4 affine matrix, which allows shearing and any combination of other transforms.",
            page: "Transformations#multmatrix"
        ),
        .builtin(
            .module,
            "color",
            signature: "color(c, alpha = 1)",
            summary: "Sets the display color of child objects.",
            details:
                "c may be an [r, g, b] or [r, g, b, a] vector with values from 0 to 1, a color name, or a hex string. Color affects preview and some export formats, not geometry.",
            page: "Transformations#color"
        ),
        .builtin(
            .module,
            "hull",
            signature: "hull()",
            summary: "Wraps child objects in their convex hull.",
            details:
                "The result is the smallest convex shape containing all children, handy for rounded and tapered forms.",
            page: "Transformations#hull",
            arguments: false
        ),
        .builtin(
            .module,
            "minkowski",
            signature: "minkowski(convexity)",
            summary: "Sweeps one child around another.",
            details:
                "The Minkowski sum is often used to round edges, by combining a box with a small sphere. It can be slow on detailed models.",
            page: "Transformations#minkowski",
            arguments: false
        ),
        .builtin(
            .module,
            "union",
            signature: "union()",
            summary: "Merges child objects into one.",
            details:
                "This is the implicit behavior of a block; writing it out is useful inside difference().",
            page: "CSG_Modelling#union",
            arguments: false
        ),
        .builtin(
            .module,
            "difference",
            signature: "difference()",
            summary: "Subtracts later children from the first.",
            details:
                "The first child is the base; every other child is cut away from it. Make cutters slightly larger to avoid coincident faces.",
            page: "CSG_Modelling#difference",
            arguments: false
        ),
        .builtin(
            .module,
            "intersection",
            signature: "intersection()",
            summary: "Keeps only where all children overlap.",
            details: "The result is the volume common to every child.",
            page: "CSG_Modelling#intersection",
            arguments: false
        ),
        .builtin(
            .module,
            "render",
            signature: "render(convexity = 1)",
            summary: "Forces full geometry evaluation of a subtree.",
            details:
                "Computes the mesh during preview, which can fix preview artifacts or speed up complex repeated parts.",
            page: "Other_Language_Features#render"
        ),
        .builtin(
            .module,
            "children",
            signature: "children(index)",
            summary: "Instantiates the objects passed to a module.",
            details:
                "Without an argument every child is created. Pass an index, a vector or a range to select some. $children holds the count.",
            page: "User-Defined_Functions_and_Modules#Children"
        ),
        .builtin(
            .module,
            "roof",
            signature: "roof(method, convexity)",
            summary: "Builds a roof over a 2D shape.",
            details:
                "Experimental: enable the roof feature in OpenSCAD. method is \"voronoi\" or \"straight\".",
            page: "2D_to_3D_Extrusion"
        ),
        .builtin(
            .module,
            "echo",
            signature: "echo(value, ...)",
            summary: "Prints values to the console.",
            details:
                "Accepts any number of values, optionally named. It can also prefix an expression inside functions.",
            page: "Other_Language_Features#Echo_module"
        ),
        .builtin(
            .module,
            "assert",
            signature: "assert(condition, message)",
            summary: "Stops with an error if a condition is false.",
            details:
                "Use it to validate module arguments. It also works as a prefix to an expression inside functions.",
            page: "Other_Language_Features#assert"
        ),
        .builtin(
            .module,
            "for",
            signature: "for (i = [start : step : end])",
            summary: "Repeats child objects for each value.",
            details:
                "Iterates over a range, vector or string. Several variables give nested loops. The results are combined with an implicit union.",
            page: "Conditional_and_Iterator_Functions#For_loop"
        ),
        .builtin(
            .module,
            "intersection_for",
            signature: "intersection_for (i = [start : end])",
            summary: "Intersects the results of a loop.",
            details: "Like for, but the iterations are intersected instead of unioned.",
            page: "Conditional_and_Iterator_Functions#Intersection_For_Loop"
        ),
        .builtin(
            .module,
            "if",
            signature: "if (condition) { ... } else { ... }",
            summary: "Creates objects only when a condition holds.",
            details: "The else branch is optional and may be another if.",
            page: "Conditional_and_Iterator_Functions#If_Statement"
        ),
        .builtin(
            .module,
            "let",
            signature: "let (name = value, ...)",
            summary: "Binds variables for the statement that follows.",
            details:
                "Later assignments may use earlier ones. It also works inside expressions and list comprehensions.",
            page: "Conditional_and_Iterator_Functions#Let_Statement"
        ),
        .builtin(
            .function,
            "abs",
            signature: "abs(x)",
            summary: "Returns the absolute value.",
            details: "Negative numbers become positive.",
            page: "Mathematical_Functions#abs"
        ),
        .builtin(
            .function,
            "sign",
            signature: "sign(x)",
            summary: "Returns the sign of a number.",
            details: "Gives -1, 0 or 1.",
            page: "Mathematical_Functions#sign"
        ),
        .builtin(
            .function,
            "sin",
            signature: "sin(degrees)",
            summary: "Returns the sine of an angle.",
            details: "The angle is in degrees.",
            page: "Mathematical_Functions#sin"
        ),
        .builtin(
            .function,
            "cos",
            signature: "cos(degrees)",
            summary: "Returns the cosine of an angle.",
            details: "The angle is in degrees.",
            page: "Mathematical_Functions#cos"
        ),
        .builtin(
            .function,
            "tan",
            signature: "tan(degrees)",
            summary: "Returns the tangent of an angle.",
            details: "The angle is in degrees.",
            page: "Mathematical_Functions#tan"
        ),
        .builtin(
            .function,
            "asin",
            signature: "asin(x)",
            summary: "Returns the arc sine in degrees.",
            details: "x must be between -1 and 1.",
            page: "Mathematical_Functions#asin"
        ),
        .builtin(
            .function,
            "acos",
            signature: "acos(x)",
            summary: "Returns the arc cosine in degrees.",
            details: "x must be between -1 and 1.",
            page: "Mathematical_Functions#acos"
        ),
        .builtin(
            .function,
            "atan",
            signature: "atan(x)",
            summary: "Returns the arc tangent in degrees.",
            details: "Use atan2 to keep the correct quadrant.",
            page: "Mathematical_Functions#atan"
        ),
        .builtin(
            .function,
            "atan2",
            signature: "atan2(y, x)",
            summary: "Returns the angle of a point in degrees.",
            details: "The result ranges from -180 to 180 and respects the quadrant of (x, y).",
            page: "Mathematical_Functions#atan2"
        ),
        .builtin(
            .function,
            "floor",
            signature: "floor(x)",
            summary: "Rounds down to a whole number.",
            details: "Returns the largest integer not greater than x.",
            page: "Mathematical_Functions#floor"
        ),
        .builtin(
            .function,
            "round",
            signature: "round(x)",
            summary: "Rounds to the nearest whole number.",
            details: "Halves round away from zero.",
            page: "Mathematical_Functions#round"
        ),
        .builtin(
            .function,
            "ceil",
            signature: "ceil(x)",
            summary: "Rounds up to a whole number.",
            details: "Returns the smallest integer not less than x.",
            page: "Mathematical_Functions#ceil"
        ),
        .builtin(
            .function,
            "ln",
            signature: "ln(x)",
            summary: "Returns the natural logarithm.",
            details: "The base is e.",
            page: "Mathematical_Functions#ln"
        ),
        .builtin(
            .function,
            "log",
            signature: "log(x)",
            summary: "Returns the base-10 logarithm.",
            details: "Use ln for the natural logarithm.",
            page: "Mathematical_Functions#log"
        ),
        .builtin(
            .function,
            "pow",
            signature: "pow(base, exponent)",
            summary: "Raises a number to a power.",
            details: "The ^ operator does the same.",
            page: "Mathematical_Functions#pow"
        ),
        .builtin(
            .function,
            "sqrt",
            signature: "sqrt(x)",
            summary: "Returns the square root.",
            details: "Negative input gives nan.",
            page: "Mathematical_Functions#sqrt"
        ),
        .builtin(
            .function,
            "exp",
            signature: "exp(x)",
            summary: "Returns e raised to x.",
            details: "The inverse of ln.",
            page: "Mathematical_Functions#exp"
        ),
        .builtin(
            .function,
            "rands",
            signature: "rands(min, max, count, seed)",
            summary: "Returns a list of random numbers.",
            details: "Values are drawn evenly between min and max. A seed makes the sequence repeatable.",
            page: "Mathematical_Functions#rands"
        ),
        .builtin(
            .function,
            "min",
            signature: "min(a, b, ...) | min(vector)",
            summary: "Returns the smallest value.",
            details: "Accepts several numbers or one vector.",
            page: "Mathematical_Functions#min"
        ),
        .builtin(
            .function,
            "max",
            signature: "max(a, b, ...) | max(vector)",
            summary: "Returns the largest value.",
            details: "Accepts several numbers or one vector.",
            page: "Mathematical_Functions#max"
        ),
        .builtin(
            .function,
            "norm",
            signature: "norm(vector)",
            summary: "Returns the length of a vector.",
            details: "This is the Euclidean norm.",
            page: "Mathematical_Functions#norm"
        ),
        .builtin(
            .function,
            "cross",
            signature: "cross(u, v)",
            summary: "Returns the cross product.",
            details: "For 3D vectors the result is a vector; for 2D vectors it is a number.",
            page: "Mathematical_Functions#cross"
        ),
        .builtin(
            .function,
            "len",
            signature: "len(value)",
            summary: "Returns the length of a vector or string.",
            details: "For other values the result is undef.",
            page: "String_Functions#len"
        ),
        .builtin(
            .function,
            "concat",
            signature: "concat(a, b, ...)",
            summary: "Joins values and vectors into one vector.",
            details: "Vector arguments are flattened one level.",
            page: "Mathematical_Functions#concat"
        ),
        .builtin(
            .function,
            "lookup",
            signature: "lookup(key, table)",
            summary: "Interpolates a value from a table.",
            details: "table is a list of [key, value] pairs; keys between entries are linearly interpolated.",
            page: "Mathematical_Functions#lookup"
        ),
        .builtin(
            .function,
            "str",
            signature: "str(value, ...)",
            summary: "Converts values to a string.",
            details: "Every argument is converted and concatenated.",
            page: "String_Functions#str"
        ),
        .builtin(
            .function,
            "chr",
            signature: "chr(code, ...)",
            summary: "Returns characters for Unicode code points.",
            details: "Accepts numbers, vectors or ranges.",
            page: "String_Functions#chr"
        ),
        .builtin(
            .function,
            "ord",
            signature: "ord(character)",
            summary: "Returns the code point of a character.",
            details: "Only the first character of the string is used.",
            page: "String_Functions#ord"
        ),
        .builtin(
            .function,
            "search",
            signature: "search(match, vector, num_returns = 1, index_col = 0)",
            summary: "Finds values in a string or vector.",
            details:
                "Returns the indices of the matches, which makes it useful for looking things up in tables.",
            page: "Other_Language_Features#Search_usage"
        ),
        .builtin(
            .function,
            "version",
            signature: "version()",
            summary: "Returns the OpenSCAD version as a vector.",
            details: "The elements are year, month and, where present, day.",
            page: "Other_Language_Features#OpenSCAD_version"
        ),
        .builtin(
            .function,
            "version_num",
            signature: "version_num()",
            summary: "Returns the OpenSCAD version as a number.",
            details: "Easier to compare than version().",
            page: "Other_Language_Features#OpenSCAD_version",
            arguments: false
        ),
        .builtin(
            .function,
            "parent_module",
            signature: "parent_module(index = 1)",
            summary: "Returns the name of a calling module.",
            details: "Walks up the module instantiation stack.",
            page: "User-Defined_Functions_and_Modules"
        ),
        .builtin(
            .function,
            "is_undef",
            signature: "is_undef(value)",
            summary: "Tests whether a value is undefined.",
            details:
                "Returns true or false. Unlike comparing with undef, it does not warn about unknown variables.",
            page: "Type_Test_Functions#is_undef"
        ),
        .builtin(
            .function,
            "is_bool",
            signature: "is_bool(value)",
            summary: "Tests whether a value is a boolean.",
            details: "Returns true or false.",
            page: "Type_Test_Functions#is_bool"
        ),
        .builtin(
            .function,
            "is_num",
            signature: "is_num(value)",
            summary: "Tests whether a value is a number.",
            details: "Returns true or false.",
            page: "Type_Test_Functions#is_num"
        ),
        .builtin(
            .function,
            "is_string",
            signature: "is_string(value)",
            summary: "Tests whether a value is a string.",
            details: "Returns true or false.",
            page: "Type_Test_Functions#is_string"
        ),
        .builtin(
            .function,
            "is_list",
            signature: "is_list(value)",
            summary: "Tests whether a value is a list.",
            details: "Returns true or false.",
            page: "Type_Test_Functions#is_list"
        ),
        .builtin(
            .function,
            "is_function",
            signature: "is_function(value)",
            summary: "Tests whether a value is a function value.",
            details: "Returns true or false.",
            page: "Type_Test_Functions#is_function"
        ),
        .builtin(
            .function,
            "textmetrics",
            signature: "textmetrics(text, size, font, halign, valign, spacing)",
            summary: "Measures a piece of text.",
            details:
                "Returns position, size, ascent, descent and advance. Older releases need the textmetrics feature enabled.",
            page: "Text"
        ),
        .builtin(
            .function,
            "fontmetrics",
            signature: "fontmetrics(size, font)",
            summary: "Measures a font.",
            details:
                "Returns nominal and maximum ascent and descent and the line spacing. Older releases need the textmetrics feature enabled.",
            page: "Text"
        ),
        .builtin(
            .variable,
            "$fa",
            signature: "$fa = 12",
            summary: "Sets the minimum angle of a curve fragment.",
            details:
                "Smaller values give smoother curves on large objects. It is ignored when $fn is above zero.",
            page: "Other_Language_Features#Special_variables",
            callable: false
        ),
        .builtin(
            .variable,
            "$fs",
            signature: "$fs = 2",
            summary: "Sets the minimum length of a curve fragment.",
            details:
                "Smaller values give smoother curves on small objects. It is ignored when $fn is above zero.",
            page: "Other_Language_Features#Special_variables",
            callable: false
        ),
        .builtin(
            .variable,
            "$fn",
            signature: "$fn = 0",
            summary: "Sets the number of fragments in a circle.",
            details: "A value above zero overrides $fa and $fs. Large values slow down rendering.",
            page: "Other_Language_Features#Special_variables",
            callable: false
        ),
        .builtin(
            .variable,
            "$t",
            signature: "$t",
            summary: "The current animation time.",
            details: "Runs from 0 up to 1 while animating.",
            page: "Other_Language_Features#Special_variables",
            callable: false
        ),
        .builtin(
            .variable,
            "$vpr",
            signature: "$vpr",
            summary: "The viewport rotation.",
            details: "Setting it at the top level moves the camera.",
            page: "Other_Language_Features#Special_variables",
            callable: false
        ),
        .builtin(
            .variable,
            "$vpt",
            signature: "$vpt",
            summary: "The viewport translation.",
            details: "Setting it at the top level pans the camera.",
            page: "Other_Language_Features#Special_variables",
            callable: false
        ),
        .builtin(
            .variable,
            "$vpd",
            signature: "$vpd",
            summary: "The viewport camera distance.",
            details: "Setting it at the top level zooms the camera.",
            page: "Other_Language_Features#Special_variables",
            callable: false
        ),
        .builtin(
            .variable,
            "$vpf",
            signature: "$vpf",
            summary: "The viewport field of view.",
            details: "Measured in degrees.",
            page: "Other_Language_Features#Special_variables",
            callable: false
        ),
        .builtin(
            .variable,
            "$children",
            signature: "$children",
            summary: "The number of children passed to a module.",
            details: "Often used with for and children(i).",
            page: "User-Defined_Functions_and_Modules#Children",
            callable: false
        ),
        .builtin(
            .variable,
            "$preview",
            signature: "$preview",
            summary: "True during preview, false during render.",
            details: "Use it to lower detail while previewing.",
            page: "Other_Language_Features#Special_variables",
            callable: false
        ),
        .builtin(
            .variable,
            "$parent_modules",
            signature: "$parent_modules",
            summary: "The depth of the module instantiation stack.",
            details: "Used with parent_module().",
            page: "User-Defined_Functions_and_Modules",
            callable: false
        ),
        .builtin(
            .variable,
            "PI",
            signature: "PI",
            summary: "The constant π.",
            details: "Approximately 3.14159.",
            page: "Mathematical_Functions",
            callable: false
        ),
    ]
}

extension Symbol {
    fileprivate nonisolated static func builtin(
        _ kind: SymbolKind,
        _ name: String,
        signature: String,
        summary: String,
        details: String,
        page: String,
        callable: Bool? = nil,
        arguments: Bool = true
    ) -> Symbol {
        Symbol(
            name: name,
            kind: kind,
            signature: signature,
            summary: summary,
            details: details,
            documentationURL: URL(
                string: "https://en.wikibooks.org/wiki/OpenSCAD_User_Manual/" + page
            ),
            isCallable: callable ?? (kind != .variable),
            takesArguments: kind != .variable && arguments
        )
    }
}
