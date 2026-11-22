import CoreGraphics
@main struct KeyboardGeometryTests {
    static func main() {
        let safe = CGRect(x: 0, y: 59, width: 390, height: 751)
        func actual(_ frame: CGRect) -> CGRect { ProductionGeometry.keyboardViewportBounds(safeBounds: safe, keyboardFrame: frame) }
        precondition(actual(.zero) == safe) // Guide not laid out yet.
        precondition(actual(CGRect(x: 0, y: 810, width: 390, height: 34)) == safe) // Hidden keyboard, bottom safe inset.
        precondition(actual(CGRect(x: 0, y: 510, width: 390, height: 334)) == CGRect(x: 0,y: 59,width: 390,height: 451))
        precondition(actual(CGRect(x: 500,y: 200,width: 390,height: 300)) == safe) // No horizontal overlap.
        precondition(actual(CGRect(x: 0,y: 0,width: 390,height: 844)).height == 1) // Never negative/zero layout.
        let landscape = ProductionGeometry.keyboardViewportBounds(safeBounds: CGRect(x: 44,y: 0,width: 756,height: 369),keyboardFrame: CGRect(x: 0,y: 181,width: 844,height: 209))
        precondition(landscape == CGRect(x: 44,y: 0,width: 756,height: 181))
        print("Production keyboard geometry: unlaid-out/hidden guide, docked portrait/landscape, nonoverlap and full-cover bounds passed; no UI/watchdog recovery claim")
    }
}
