import SwiftUI

struct SpectrumVisualizerView: View {
    let bins: [Float]

    var body: some View {
        Canvas { context, size in
            let count = max(1, bins.count)
            let gap: CGFloat = 3.0
            let totalGap = gap * CGFloat(count - 1)
            let barWidth = max(2.0, (size.width - totalGap) / CGFloat(count))

            for i in 0..<count {
                let norm = CGFloat(min(max(bins[i], 0.02), 1.0))
                let barHeight = norm * size.height
                let x = CGFloat(i) * (barWidth + gap)
                let y = size.height - barHeight
                let rect = CGRect(x: x, y: y, width: barWidth, height: barHeight)
                let path = Path(roundedRect: rect, cornerRadius: barWidth * 0.45)

                let hue = 0.56 - Double(i) / Double(count) * 0.14
                let color = Color(hue: hue, saturation: 0.78, brightness: 0.95)
                context.fill(path, with: .color(color.opacity(0.88)))
            }
        }
    }
}

struct OscilloscopeView: View {
    let left: [Float]
    let right: [Float]

    var body: some View {
        Canvas { context, size in
            let midY = size.height * 0.5
            var guide = Path()
            guide.move(to: CGPoint(x: 0, y: midY))
            guide.addLine(to: CGPoint(x: size.width, y: midY))
            context.stroke(guide, with: .color(.white.opacity(0.12)), lineWidth: 1)

            drawChannel(samples: left, in: &context, size: size, color: Color(red: 0.25, green: 0.78, blue: 1.0))
            drawChannel(samples: right, in: &context, size: size, color: Color(red: 0.55, green: 0.48, blue: 1.0).opacity(0.75))
        }
    }

    private func drawChannel(samples: [Float], in context: inout GraphicsContext, size: CGSize, color: Color) {
        guard samples.count > 1 else { return }
        var path = Path()
        let midY = size.height * 0.5
        for i in 0..<samples.count {
            let x = CGFloat(i) / CGFloat(samples.count - 1) * size.width
            let y = midY - CGFloat(min(max(samples[i], -1.0), 1.0)) * (size.height * 0.44)
            if i == 0 {
                path.move(to: CGPoint(x: x, y: y))
            } else {
                path.addLine(to: CGPoint(x: x, y: y))
            }
        }
        context.stroke(path, with: .color(color), lineWidth: 1.75)
    }
}

struct PolarVectorscopeView: View {
    let left: [Float]
    let right: [Float]

    var body: some View {
        Canvas { context, size in
            let center = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
            let radius = min(size.width, size.height) * 0.44

            let circle = Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
            context.stroke(circle, with: .color(.white.opacity(0.14)), lineWidth: 1)

            var cross = Path()
            cross.move(to: CGPoint(x: center.x - radius, y: center.y))
            cross.addLine(to: CGPoint(x: center.x + radius, y: center.y))
            cross.move(to: CGPoint(x: center.x, y: center.y - radius))
            cross.addLine(to: CGPoint(x: center.x, y: center.y + radius))
            context.stroke(cross, with: .color(.white.opacity(0.08)), lineWidth: 1)

            let n = min(left.count, right.count)
            guard n > 0 else { return }
            for i in 0..<n {
                let l = CGFloat(left[i])
                let r = CGFloat(right[i])
                // M/S rotation by 45 deg
                let x = (l - r) * 0.7071 * radius
                let y = (l + r) * 0.7071 * radius
                let pt = CGRect(x: center.x + x - 1.2, y: center.y - y - 1.2, width: 2.4, height: 2.4)
                context.fill(Path(ellipseIn: pt), with: .color(Color(red: 0.25, green: 0.85, blue: 0.95).opacity(0.65)))
            }
        }
    }
}
