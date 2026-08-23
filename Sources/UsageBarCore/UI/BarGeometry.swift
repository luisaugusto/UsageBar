import CoreGraphics

public enum BarGeometry {
    public static func fillWidth(trackWidth: CGFloat, remaining: Double?) -> CGFloat {
        guard let remaining else { return 0 }
        return trackWidth * CGFloat(min(1, max(0, remaining)))
    }
}
