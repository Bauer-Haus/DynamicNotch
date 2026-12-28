//
//  NotchShape.swift
//  DynamicNotch
//
//  The notch's outline: rounded top corners that meet the screen edge and larger rounded
//  bottom corners.
//
// Original source: https://github.com/MrKai77/DynamicNotchKit
//

import SwiftUI

struct NotchShape: Shape {
    private var topCornerRadius: CGFloat
    private var bottomCornerRadius: CGFloat
    /// The floating island: every corner rounded by `bottomCornerRadius` (a capsule when that
    /// is half the height), nothing meeting the top edge.
    private var island: Bool

    init(
        topCornerRadius: CGFloat? = nil,
        bottomCornerRadius: CGFloat? = nil,
        island: Bool = false
    ) {
        self.topCornerRadius = topCornerRadius ?? 6
        self.bottomCornerRadius = bottomCornerRadius ?? 14
        self.island = island
    }

    func path(in rect: CGRect) -> Path {
        if island {
            let radius = min(bottomCornerRadius, rect.height / 2, rect.width / 2)
            return RoundedRectangle(cornerRadius: max(0, radius), style: .continuous).path(in: rect)
        }

        // Never more corner than there is notch (it shrinks to nothing behind a full-screen app).
        let topCornerRadius = max(0, min(topCornerRadius, rect.height / 2, rect.width / 4))
        let bottomCornerRadius = max(0, min(bottomCornerRadius, rect.height - topCornerRadius, rect.width / 2 - topCornerRadius))

        var path = Path()

        path.move(
            to: CGPoint(
                x: rect.minX,
                y: rect.minY
            )
        )

        // Top corners are true quarter circles (cubic, k = 0.5523), like the hardware notch's
        // rounded corners; a quadratic curve only approximated one.
        let k: CGFloat = 0.5523
        path.addCurve(
            to: CGPoint(
                x: rect.minX + topCornerRadius,
                y: rect.minY + topCornerRadius
            ),
            control1: CGPoint(
                x: rect.minX + topCornerRadius * k,
                y: rect.minY
            ),
            control2: CGPoint(
                x: rect.minX + topCornerRadius,
                y: rect.minY + topCornerRadius * (1 - k)
            )
        )

        path.addLine(
            to: CGPoint(
                x: rect.minX + topCornerRadius,
                y: rect.maxY - bottomCornerRadius
            )
        )

        path.addQuadCurve(
            to: CGPoint(
                x: rect.minX + topCornerRadius + bottomCornerRadius,
                y: rect.maxY
            ),
            control: CGPoint(
                x: rect.minX + topCornerRadius,
                y: rect.maxY
            )
        )

        path.addLine(
            to: CGPoint(
                x: rect.maxX - topCornerRadius - bottomCornerRadius,
                y: rect.maxY
            )
        )

        path.addQuadCurve(
            to: CGPoint(
                x: rect.maxX - topCornerRadius,
                y: rect.maxY - bottomCornerRadius
            ),
            control: CGPoint(
                x: rect.maxX - topCornerRadius,
                y: rect.maxY
            )
        )

        path.addLine(
            to: CGPoint(
                x: rect.maxX - topCornerRadius,
                y: rect.minY + topCornerRadius
            )
        )

        path.addCurve(
            to: CGPoint(
                x: rect.maxX,
                y: rect.minY
            ),
            control1: CGPoint(
                x: rect.maxX - topCornerRadius,
                y: rect.minY + topCornerRadius * (1 - k)
            ),
            control2: CGPoint(
                x: rect.maxX - topCornerRadius * k,
                y: rect.minY
            )
        )

        path.addLine(
            to: CGPoint(
                x: rect.minX,
                y: rect.minY
            )
        )

        return path
    }
}

#Preview {
    NotchShape(topCornerRadius: 6, bottomCornerRadius: 14)
        .frame(width: 200, height: 32)
        .padding(10)
}

