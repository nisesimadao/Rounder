//
//  CornerGeometry.swift
//  Rounder
//
//  Shared corner-path and placement math.
//  This file intentionally contains geometry only: no windows, persistence,
//  menu state, or drawing side effects. The functions mirror the existing
//  AppDelegate / CornerOverlayView calculations so overlay rendering and future
//  preview icons can use the same source of truth.
//

import Cocoa
import CoreGraphics

enum ScreenCorner: CaseIterable, Hashable {
    case topLeft
    case topRight
    case bottomLeft
    case bottomRight

    /// CornerOverlayView uses an unflipped AppKit coordinate system, so the
    /// physical screen corner maps to the opposite vertical CornerType.
    var drawingCorner: CornerType {
        switch self {
        case .topLeft: return .bottomLeft
        case .topRight: return .bottomRight
        case .bottomLeft: return .topLeft
        case .bottomRight: return .topRight
        }
    }

    /// Position on the clockwise gaming-color loop.
    var gamingBaseHue: Double {
        switch self {
        case .topLeft: return 0.0
        case .topRight: return 0.25
        case .bottomRight: return 0.5
        case .bottomLeft: return 0.75
        }
    }
}

extension CornerType {
    /// Inverse of ScreenCorner.drawingCorner. This lets an existing
    /// CornerOverlayWindow recover its physical screen anchor without changing
    /// the initializer contract used by AppDelegate.
    var screenCorner: ScreenCorner {
        switch self {
        case .bottomLeft: return .topLeft
        case .bottomRight: return .topRight
        case .topLeft: return .bottomLeft
        case .topRight: return .bottomRight
        }
    }
}

enum CornerGeometry {
    /// Only the top inset belongs to the menu bar. Height differences also
    /// include a bottom Dock; visibleFrame's horizontal insets include side Docks.
    static func overlayFrame(
        screenFrame: NSRect,
        visibleFrame: NSRect,
        excludeMenuBar: Bool
    ) -> NSRect {
        guard excludeMenuBar else { return screenFrame }
        let topInset = min(max(screenFrame.maxY - visibleFrame.maxY, 0), screenFrame.height)
        return NSRect(
            x: screenFrame.minX, y: screenFrame.minY,
            width: screenFrame.width, height: screenFrame.height - topInset
        )
    }

    /// The top reserved strip only; bottom and side Dock insets are unrelated.
    /// Auto-hidden menu bars have no reserved strip and need no black overlay.
    static func menuBarFrame(screenFrame: NSRect, visibleFrame: NSRect) -> NSRect? {
        let height = min(max(screenFrame.maxY - visibleFrame.maxY, 0), screenFrame.height)
        guard height > 0 else { return nil }
        return NSRect(x: screenFrame.minX, y: screenFrame.maxY - height,
                      width: screenFrame.width, height: height)
    }

    /// Squircle uses a larger backing window so its diagonal depth visually
    /// matches the rounded style. This preserves the existing 1.8x rule.
    static func styleFactor(for style: CornerCutoutStyle) -> CGFloat {
        style == .squircle ? 1.8 : 1.0
    }

    /// Backing-window size for one corner. Nonzero sizes must be integral
    /// points: a fractional 0.01pt pad gets rounded differently by AppKit
    /// when an existing NSWindow is resized, shifting its screen-edge anchor
    /// by a pixel during live menu-bar adjustments. Keep a tiny nonzero frame
    /// only for radius zero so an invisible overlay still has a valid size.
    static func cornerSize(
        radius: CGFloat,
        style: CornerCutoutStyle,
        padding: CGFloat = RounderAppConstants.cornerSizePadding
    ) -> CGFloat {
        let roundedSize = (radius * styleFactor(for: style)).rounded()
        return roundedSize == 0 ? padding : roundedSize
    }

    /// Origin for a corner window while keeping the selected physical screen
    /// corner anchored as the window size changes.
    static func windowOrigin(
        in screenFrame: NSRect,
        corner: ScreenCorner,
        cornerSize: CGFloat
    ) -> CGPoint {
        switch corner {
        case .topLeft:
            return CGPoint(x: screenFrame.minX, y: screenFrame.maxY - cornerSize)
        case .topRight:
            return CGPoint(x: screenFrame.maxX - cornerSize, y: screenFrame.maxY - cornerSize)
        case .bottomLeft:
            return CGPoint(x: screenFrame.minX, y: screenFrame.minY)
        case .bottomRight:
            return CGPoint(x: screenFrame.maxX - cornerSize, y: screenFrame.minY)
        }
    }

    /// Physical corner point represented by an existing corner-window frame.
    /// Capturing this once lets live radius/style changes resize the same window
    /// around a stable screen-edge anchor without consulting window.screen.
    static func anchorPoint(
        for windowFrame: NSRect,
        corner: ScreenCorner
    ) -> CGPoint {
        switch corner {
        case .topLeft:
            return CGPoint(x: windowFrame.minX, y: windowFrame.maxY)
        case .topRight:
            return CGPoint(x: windowFrame.maxX, y: windowFrame.maxY)
        case .bottomLeft:
            return CGPoint(x: windowFrame.minX, y: windowFrame.minY)
        case .bottomRight:
            return CGPoint(x: windowFrame.maxX, y: windowFrame.minY)
        }
    }

    /// Origin for a resized corner window around a previously captured physical
    /// corner point. The formulas are the same as windowOrigin(in:corner:size:),
    /// but no NSScreen lookup is required during a slider drag.
    static func windowOrigin(
        anchoredAt anchor: CGPoint,
        corner: ScreenCorner,
        cornerSize: CGFloat
    ) -> CGPoint {
        switch corner {
        case .topLeft:
            return CGPoint(x: anchor.x, y: anchor.y - cornerSize)
        case .topRight:
            return CGPoint(x: anchor.x - cornerSize, y: anchor.y - cornerSize)
        case .bottomLeft:
            return anchor
        case .bottomRight:
            return CGPoint(x: anchor.x - cornerSize, y: anchor.y)
        }
    }

    /// The filled quadrant used by the gaming corner layer for a rounded cutout.
    /// This is intentionally the same construction previously used by
    /// CornerOverlayView.createRoundedQuadrantPath.
    static func roundedQuadrantPath(
        in bounds: NSRect,
        radius: CGFloat,
        cornerType: CornerType
    ) -> CGPath {
        let center: CGPoint
        let startAngle: CGFloat

        switch cornerType {
        case .topLeft:
            center = CGPoint(x: bounds.maxX, y: bounds.maxY)
            startAngle = .pi
        case .topRight:
            center = CGPoint(x: bounds.minX, y: bounds.maxY)
            startAngle = .pi * 1.5
        case .bottomLeft:
            center = CGPoint(x: bounds.maxX, y: bounds.minY)
            startAngle = .pi * 0.5
        case .bottomRight:
            center = CGPoint(x: bounds.minX, y: bounds.minY)
            startAngle = 0
        }

        let path = CGMutablePath()
        path.move(to: center)
        path.addArc(
            center: center,
            radius: radius,
            startAngle: startAngle,
            endAngle: startAngle + .pi * 0.5,
            clockwise: false
        )
        path.closeSubpath()
        return path
    }

    /// Superellipse quadrant used by the squircle cutout.
    /// `bounds` is intentionally used as rx/ry exactly as the current overlay
    /// implementation does; the caller owns the 1.8x squircle window sizing.
    static func squircleCutoutPath(
        in bounds: NSRect,
        cornerType: CornerType
    ) -> CGPath {
        let n = 4.0
        let sx: CGFloat
        let sy: CGFloat
        let center: CGPoint

        switch cornerType {
        case .topLeft:
            center = CGPoint(x: bounds.maxX, y: bounds.maxY)
            sx = -1
            sy = -1
        case .topRight:
            center = CGPoint(x: bounds.minX, y: bounds.maxY)
            sx = 1
            sy = -1
        case .bottomLeft:
            center = CGPoint(x: bounds.maxX, y: bounds.minY)
            sx = -1
            sy = 1
        case .bottomRight:
            center = CGPoint(x: bounds.minX, y: bounds.minY)
            sx = 1
            sy = 1
        }

        let rx = bounds.width
        let ry = bounds.height
        let path = CGMutablePath()
        path.move(to: center)

        let steps = 72
        for i in 0...steps {
            let theta = Double(i) / Double(steps) * .pi / 2.0
            let x = Double(rx) * pow(cos(theta), 2.0 / n)
            let y = Double(ry) * pow(sin(theta), 2.0 / n)
            path.addLine(
                to: CGPoint(
                    x: center.x + sx * CGFloat(x),
                    y: center.y + sy * CGFloat(y)
                )
            )
        }

        path.closeSubpath()
        return path
    }

    /// Circular cutout path used by the normal (non-gaming) CGContext route.
    /// The circle deliberately extends outside `bounds`; clipping the clear fill
    /// to the view leaves the same visible quarter-circle as before.
    static func roundedCutoutPath(
        in bounds: NSRect,
        radius: CGFloat,
        cornerType: CornerType
    ) -> CGPath {
        let path = CGMutablePath()

        switch cornerType {
        case .topLeft:
            path.addEllipse(in: CGRect(
                x: bounds.maxX - radius,
                y: bounds.maxY - radius,
                width: radius * 2,
                height: radius * 2
            ))
        case .topRight:
            path.addEllipse(in: CGRect(
                x: bounds.minX - radius,
                y: bounds.maxY - radius,
                width: radius * 2,
                height: radius * 2
            ))
        case .bottomLeft:
            path.addEllipse(in: CGRect(
                x: bounds.maxX - radius,
                y: bounds.minY - radius,
                width: radius * 2,
                height: radius * 2
            ))
        case .bottomRight:
            path.addEllipse(in: CGRect(
                x: bounds.minX - radius,
                y: bounds.minY - radius,
                width: radius * 2,
                height: radius * 2
            ))
        }

        return path
    }

    /// Triangular mask used by the polygon style.
    static func polygonMaskPath(
        in bounds: NSRect,
        radius: CGFloat,
        cornerType: CornerType
    ) -> CGPath {
        let path = CGMutablePath()
        let inset = min(radius, min(bounds.width, bounds.height))

        guard inset > 0 else {
            return path
        }

        let points: [CGPoint]
        switch cornerType {
        case .topLeft:
            points = [
                CGPoint(x: bounds.minX, y: bounds.minY),
                CGPoint(x: bounds.minX + inset, y: bounds.minY),
                CGPoint(x: bounds.minX, y: bounds.minY + inset)
            ]
        case .topRight:
            points = [
                CGPoint(x: bounds.maxX, y: bounds.minY),
                CGPoint(x: bounds.maxX - inset, y: bounds.minY),
                CGPoint(x: bounds.maxX, y: bounds.minY + inset)
            ]
        case .bottomLeft:
            points = [
                CGPoint(x: bounds.minX, y: bounds.maxY),
                CGPoint(x: bounds.minX + inset, y: bounds.maxY),
                CGPoint(x: bounds.minX, y: bounds.maxY - inset)
            ]
        case .bottomRight:
            points = [
                CGPoint(x: bounds.maxX, y: bounds.maxY),
                CGPoint(x: bounds.maxX - inset, y: bounds.maxY),
                CGPoint(x: bounds.maxX, y: bounds.maxY - inset)
            ]
        }

        path.addLines(between: points)
        path.closeSubpath()
        return path
    }
}
