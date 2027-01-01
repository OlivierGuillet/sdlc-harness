import CoreGraphics
import SwiftUI
import Testing
import UIKit

@testable import AppModule

struct RootViewTests {
    @Test("REQ-ios-template-2.1 shows a light or dark screen")
    func followsTheSystemColours() throws {
        // This key of Info.plist would force one style on the whole application.
        #expect(Bundle.main.object(forInfoDictionaryKey: "UIUserInterfaceStyle") == nil)
        #expect(try backgroundLuminance(of: RootView(), in: .light) > 0.5)
        #expect(try backgroundLuminance(of: RootView(), in: .dark) < 0.5)
    }

    /// Shows the view in a window and reads the pixel in the middle of its left edge, from 0 (black) to 1 (white).
    private func backgroundLuminance(of view: some View, in style: UIUserInterfaceStyle) throws -> Double {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.overrideUserInterfaceStyle = style
        window.rootViewController = UIHostingController(rootView: view)
        window.isHidden = false
        defer { window.isHidden = true }
        window.layoutIfNeeded()

        var drawn = false
        let screen = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            drawn = window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        try #require(drawn)

        let image = try #require(screen.cgImage)
        let edge = try #require(image.cropping(to: CGRect(x: 0, y: image.height / 2, width: 1, height: 1)))
        var luminance: UInt8 = 0
        try withUnsafeMutablePointer(to: &luminance) { pixel in
            let context = try #require(
                CGContext(
                    data: pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 1,
                    space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
            context.draw(edge, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        }
        return Double(luminance) / 255
    }
}
