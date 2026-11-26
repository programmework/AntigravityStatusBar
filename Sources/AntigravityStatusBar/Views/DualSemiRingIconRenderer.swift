import AntigravityStatusBarCore
import AppKit

/// Apple HIG 原生风格透明底单色模板图标（18x18pt，isTemplate = true）
/// 自动跟随 macOS 菜单栏外观（深色/彩色壁纸呈纯净白色，浅色壁纸呈纯净黑色）。
/// - Pro / Ultra（含 5h + 周双限额）：左右双半圆进度环（左 = 5h 剩余，右 = 一周剩余）
/// - Free / Plus（仅一周限额）：完整单圆环（整圈代表一周剩余）
/// - 中央：Antigravity 悬浮尖角「A」翼剪影
enum DualSemiRingIconRenderer {
    static func render(presentation: StatusBarPresentation) -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size, flipped: false) { rect in
            let center = NSPoint(x: rect.midX, y: rect.midY)
            let radius: CGFloat = 7.45
            let trackWidth: CGFloat = 1.35
            let fillWidth: CGFloat = 2.05

            let solidInk = NSColor.black
            let trackInk = NSColor.black.withAlphaComponent(0.28)

            let isWeeklyOnly = (presentation.fiveHourPercent == nil && presentation.weeklyPercent != nil)

            if isWeeklyOnly {
                // MARK: Free / Plus 单圆环模式（整圈表示本周剩余额度，从正上方 90° 顺时针展开）
                drawArc(
                    center: center,
                    radius: radius,
                    startAngle: 90,
                    endAngle: -270,
                    clockwise: true,
                    lineWidth: trackWidth,
                    color: trackInk
                )
                if let weekly = presentation.weeklyPercent {
                    let fraction = CGFloat(min(max(weekly / 100.0, 0), 1))
                    if fraction > 0.01 {
                        let fillEnd = 90.0 - 360.0 * fraction
                        drawArc(
                            center: center,
                            radius: radius,
                            startAngle: 90,
                            endAngle: fillEnd,
                            clockwise: true,
                            lineWidth: fillWidth,
                            color: solidInk
                        )
                    }
                }
            } else {
                // MARK: Pro / Ultra 双半圆模式（左 = 5h 剩余，右 = 一周剩余）
                let gapHalf: CGFloat = 14.0
                let arcSpan: CGFloat = 180.0 - gapHalf * 2.0 // 152°

                let leftStart: CGFloat = 270.0 - gapHalf
                let leftEnd: CGFloat = 90.0 + gapHalf
                drawArc(
                    center: center,
                    radius: radius,
                    startAngle: leftStart,
                    endAngle: leftEnd,
                    clockwise: true,
                    lineWidth: trackWidth,
                    color: trackInk
                )
                if let fiveHour = presentation.fiveHourPercent {
                    let fraction = CGFloat(min(max(fiveHour / 100.0, 0), 1))
                    if fraction > 0.01 {
                        let fillEnd = leftStart - arcSpan * fraction
                        drawArc(
                            center: center,
                            radius: radius,
                            startAngle: leftStart,
                            endAngle: fillEnd,
                            clockwise: true,
                            lineWidth: fillWidth,
                            color: solidInk
                        )
                    }
                }

                let rightStart: CGFloat = 270.0 + gapHalf
                let rightEnd: CGFloat = 90.0 - gapHalf
                drawArc(
                    center: center,
                    radius: radius,
                    startAngle: rightStart,
                    endAngle: rightEnd,
                    clockwise: false,
                    lineWidth: trackWidth,
                    color: trackInk
                )
                if let weekly = presentation.weeklyPercent {
                    let fraction = CGFloat(min(max(weekly / 100.0, 0), 1))
                    if fraction > 0.01 {
                        let fillEnd = rightStart + arcSpan * fraction
                        drawArc(
                            center: center,
                            radius: radius,
                            startAngle: rightStart,
                            endAngle: fillEnd,
                            clockwise: false,
                            lineWidth: fillWidth,
                            color: solidInk
                        )
                    }
                }
            }

            // 中央悬浮 Antigravity「A」反重力尖角翼
            drawAntigravityChevronA(center: NSPoint(x: rect.midX, y: rect.midY + 0.15), scale: 1.04)

            return true
        }
        image.isTemplate = true
        return image
    }

    private static func drawAntigravityChevronA(center: NSPoint, scale: CGFloat) {
        let cx = center.x
        let cy = center.y

        func pt(_ dx: CGFloat, _ dy: CGFloat) -> NSPoint {
            NSPoint(x: cx + dx * scale, y: cy + dy * scale)
        }

        let outer = NSBezierPath()
        outer.move(to: pt(-3.55, -2.65))
        outer.curve(to: pt(-0.78, 3.15), controlPoint1: pt(-2.65, -0.40), controlPoint2: pt(-1.60, 2.10))
        outer.curve(to: pt(0.78, 3.15), controlPoint1: pt(-0.35, 3.70), controlPoint2: pt(0.35, 3.70))
        outer.curve(to: pt(3.55, -2.65), controlPoint1: pt(1.60, 2.10), controlPoint2: pt(2.65, -0.40))
        outer.curve(to: pt(2.85, -2.95), controlPoint1: pt(3.75, -3.05), controlPoint2: pt(3.25, -3.20))
        outer.curve(to: pt(-2.85, -2.95), controlPoint1: pt(1.15, -1.25), controlPoint2: pt(-1.15, -1.25))
        outer.curve(to: pt(-3.55, -2.65), controlPoint1: pt(-3.25, -3.20), controlPoint2: pt(-3.75, -3.05))
        outer.close()

        let hole = NSBezierPath()
        hole.move(to: pt(-1.25, -0.55))
        hole.line(to: pt(0.0, 1.85))
        hole.line(to: pt(1.25, -0.55))
        hole.curve(to: pt(-1.25, -0.55), controlPoint1: pt(0.45, -0.20), controlPoint2: pt(-0.45, -0.20))
        hole.close()

        outer.append(hole)
        outer.windingRule = .evenOdd

        NSColor.black.setFill()
        outer.fill()
    }

    private static func drawArc(
        center: NSPoint,
        radius: CGFloat,
        startAngle: CGFloat,
        endAngle: CGFloat,
        clockwise: Bool,
        lineWidth: CGFloat,
        color: NSColor
    ) {
        let path = NSBezierPath()
        path.lineWidth = lineWidth
        path.lineCapStyle = .round
        path.appendArc(
            withCenter: center,
            radius: radius,
            startAngle: startAngle,
            endAngle: endAngle,
            clockwise: clockwise
        )
        color.setStroke()
        path.stroke()
    }
}
