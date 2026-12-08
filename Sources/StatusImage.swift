import AppKit

enum BarState {
    case loading, ok, error
}

private struct Metrics {
    let fontSize: CGFloat
    let labelSize: CGFloat
    let barWidth: CGFloat
    let barHeight: CGFloat
}

private func metrics(for layout: BarLayout) -> Metrics {
    switch layout {
    case .oneRow:
        return Metrics(fontSize: 13, labelSize: 11, barWidth: 48, barHeight: 8)
    case .twoRows:
        return Metrics(fontSize: 11, labelSize: 9.5, barWidth: 56, barHeight: 7)
    }
}

private let labelGap: CGFloat = 4
private let textGap: CGFloat = 5

private func barColor(_ level: Level) -> NSColor {
    switch level {
    case .ok: return NSColor.systemGreen
    case .warn: return NSColor.systemOrange
    case .critical: return NSColor.systemRed
    }
}

private func labelFont(_ m: Metrics) -> NSFont {
    return NSFont.systemFont(ofSize: m.labelSize, weight: .semibold)
}

private func textFont(_ m: Metrics) -> NSFont {
    return NSFont.monospacedDigitSystemFont(ofSize: m.fontSize, weight: .semibold)
}

private func textWidth(_ s: String, font: NSFont) -> CGFloat {
    return (s as NSString).size(withAttributes: [.font: font]).width
}

/// Zeichnet Text so, dass die Ziffernmitte auf `centerY` liegt.
private func drawText(_ s: String, font: NSFont, color: NSColor, x: CGFloat, centerY: CGFloat) {
    let y = centerY - font.capHeight / 2 + font.descender
    (s as NSString).draw(at: NSPoint(x: x, y: y),
                         withAttributes: [.font: font, .foregroundColor: color])
}

private func segmentWidth(text: String, labelWidth: CGFloat, m: Metrics) -> CGFloat {
    return labelWidth + labelGap + m.barWidth + textGap + textWidth(text, font: textFont(m))
}

private func drawSegment(label: String, window: UsageWindow?, text: String, state: BarState,
                         m: Metrics, x: CGFloat, centerY: CGFloat, labelWidth: CGFloat) {
    let color = NSColor.labelColor
    drawText(label, font: labelFont(m), color: color.withAlphaComponent(0.7), x: x, centerY: centerY)

    let barRect = NSRect(x: x + labelWidth + labelGap, y: centerY - m.barHeight / 2,
                         width: m.barWidth, height: m.barHeight)
    let radius = m.barHeight / 2
    color.withAlphaComponent(0.25).setFill()
    NSBezierPath(roundedRect: barRect, xRadius: radius, yRadius: radius).fill()

    if state == .ok, let w = window, w.percent > 0 {
        let width = max(barRect.height, barRect.width * CGFloat(w.percent / 100))
        let fillRect = NSRect(x: barRect.minX, y: barRect.minY, width: width, height: barRect.height)
        barColor(level(for: w.percent)).setFill()
        NSBezierPath(roundedRect: fillRect, xRadius: radius, yRadius: radius).fill()
    }

    drawText(text, font: textFont(m), color: color, x: barRect.maxX + textGap, centerY: centerY)
}

/// Zeichnet 5h- und 7d-Balken samt Text für die Menüleiste, in einer Zeile oder in zwei.
func renderStatusImage(five: UsageWindow?, seven: UsageWindow?, now: Date,
                       state: BarState, layout: BarLayout) -> NSImage {
    let fiveText: String
    let sevenText: String
    switch state {
    case .loading:
        fiveText = "…"
        sevenText = "…"
    case .error:
        fiveText = "!"
        sevenText = "–"
    case .ok:
        var t = percentText(five)
        if let r = five?.resetsAt {
            t += " · " + formatRemainingCompact(until: r, now: now)
        }
        fiveText = t
        sevenText = percentText(seven)
    }

    let m = metrics(for: layout)
    let labelWidth = max(textWidth("5h", font: labelFont(m)), textWidth("7d", font: labelFont(m)))
    let height = NSStatusBar.system.thickness
    let fiveWidth = segmentWidth(text: fiveText, labelWidth: labelWidth, m: m)
    let sevenWidth = segmentWidth(text: sevenText, labelWidth: labelWidth, m: m)
    let columnGap: CGFloat = 14

    let width: CGFloat
    switch layout {
    case .oneRow:
        width = fiveWidth + columnGap + sevenWidth
    case .twoRows:
        width = max(fiveWidth, sevenWidth)
    }
    let size = NSSize(width: ceil(width + 2), height: height)

    let image = NSImage(size: size, flipped: false) { _ in
        switch layout {
        case .oneRow:
            drawSegment(label: "5h", window: five, text: fiveText, state: state, m: m,
                        x: 0, centerY: height / 2, labelWidth: labelWidth)
            drawSegment(label: "7d", window: seven, text: sevenText, state: state, m: m,
                        x: fiveWidth + columnGap, centerY: height / 2, labelWidth: labelWidth)
        case .twoRows:
            drawSegment(label: "5h", window: five, text: fiveText, state: state, m: m,
                        x: 0, centerY: height * 0.75, labelWidth: labelWidth)
            drawSegment(label: "7d", window: seven, text: sevenText, state: state, m: m,
                        x: 0, centerY: height * 0.25, labelWidth: labelWidth)
        }
        return true
    }
    image.isTemplate = false
    return image
}
