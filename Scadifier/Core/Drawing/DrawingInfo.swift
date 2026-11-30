import Foundation

/// What the person filling in a drawing's title block chooses.
nonisolated struct DrawingInfo: Equatable, Sendable {
    /// What one unit of the model stands for.
    enum Units: String, CaseIterable, Identifiable, Sendable {
        case millimeters = "mm"
        case inches = "in"

        var id: Self { self }

        /// Points on paper that one unit takes at full size.
        var points: Double {
            switch self {
            case .millimeters: 72 / 25.4
            case .inches: 72
            }
        }
    }

    var name = ""
    var date = ""
    var part = ""
    var project = ""
    var comments = ""
    var units = Units.millimeters
    var showsDimensions = false
    /// Paper size over real size; `nil` for the largest standard scale that fits.
    var scale: Double?

    static let scales: [Double] = [10, 5, 2, 1, 0.5, 0.2, 0.1, 0.05, 0.02, 0.01]

    /// As "2:1" or "1:5".
    static func ratio(_ scale: Double) -> String {
        scale >= 1 ? "\(format(scale)):1" : "1:\(format(1 / scale))"
    }

    /// The largest scale no larger than `limit` whose ratio has a round number, taking
    /// in-between ones such as 1.5:1 so that a drawing fills its sheet.
    static func fittingScale(within limit: Double) -> Double {
        guard limit > 0, limit.isFinite else { return 1 }
        let steps = [1, 1.25, 1.5, 2, 2.5, 3, 4, 5, 6, 7.5, 10]
        // The number beside the 1: as large as may be to enlarge, as small to reduce.
        let number = max(limit, 1 / limit)
        let power = pow(10, floor(log10(number)))
        if limit >= 1 {
            return (steps.last { $0 * power <= number * 1.000001 } ?? 1) * power
        }
        return 1 / ((steps.first { $0 * power >= number * 0.999999 } ?? 10) * power)
    }

    /// The largest of 1, 2 or 5 times a power of ten that is no larger than `limit`.
    static func roundStep(within limit: Double) -> Double {
        guard limit > 0, limit.isFinite else { return 1 }
        let power = pow(10, floor(log10(limit)))
        let step = [5.0, 2, 1].first { $0 * power <= limit * 1.000001 } ?? 1
        return step * power
    }

    private static func format(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...2)).grouping(.never))
    }
}
