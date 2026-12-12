import SwiftUI

let violet = Color(red: 0.37, green: 0.32, blue: 0.88)

struct Landscape: View {
    var hue: Double = 0.64
    var body: some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height
            func color(_ delta: Double, _ saturation: Double, _ value: Double) -> Color {
                Color(hue: (1 + hue + delta).truncatingRemainder(dividingBy: 1), saturation: saturation, brightness: value)
            }
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .linearGradient(
                Gradient(colors: [color(0.04,0.64,0.88), color(0.07,0.42,1), Color(red: 1, green: 0.78, blue: 0.67)]),
                startPoint: .zero, endPoint: CGPoint(x: w * 0.1, y: h * 0.82)))
            let sun = CGRect(x: w*0.61, y: h*0.25, width: h*0.32, height: h*0.32)
            ctx.fill(Path(ellipseIn: sun), with: .color(Color(red: 1, green: 0.92, blue: 0.76)))
            for i in 0...23 {
                let x = (i * 71 + 12) % 100, y = (i * i + 7) % 38
                ctx.fill(Path(ellipseIn: CGRect(x: w * CGFloat(x)/100, y: h * CGFloat(y)/100, width: h*0.01, height: h*0.01)), with: .color(.white.opacity(0.8)))
            }
            func hills(_ points: [(CGFloat,CGFloat)], _ fill: Color) {
                var path = Path()
                path.move(to: CGPoint(x: 0,y: h))
                for point in points { path.addLine(to: CGPoint(x: w*point.0, y: h*point.1)) }
                path.addLine(to: CGPoint(x: w,y: h))
                ctx.fill(path, with: .color(fill))
            }
            hills([(0,0.52),(0.15,0.6),(0.4,0.32),(0.58,0.56),(0.64,0.52),(0.73,0.61),(1,0.34)], color(0.03,0.43,0.85))
            hills([(0,0.65),(0.22,0.46),(0.48,0.7),(0.71,0.59),(0.82,0.63),(1,0.5)], color(0,0.56,0.7))
            hills([(0,0.6),(0.28,0.74),(0.63,0.84),(1,0.57)], color(-0.03,0.63,0.51))
            for i in 0...55 {
                let x = CGFloat(i)/55, y = 0.94 - abs(x-0.55)*0.45, t = 0.05 + CGFloat((i * 19)%7)/60
                var tree = Path()
                tree.move(to: CGPoint(x: w*x, y: h*(y-t)))
                tree.addLine(to: CGPoint(x: w*x-h*t*0.29, y: h*y))
                tree.addLine(to: CGPoint(x: w*x+h*t*0.29, y: h*y))
                ctx.fill(tree, with: .color(color(-0.015,0.59,0.32)))
            }
            hills([(0,0.68),(0.55,0.92),(1,0.72)], color(-0.015,0.59,0.32))
        }
    }
}

struct StackArt: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12).fill(Color.orange.opacity(0.44))
                .rotationEffect(.degrees(-15)).offset(x: -18, y: -3)
            RoundedRectangle(cornerRadius: 12).fill(Color(red: 0.74, green: 0.73, blue: 1))
                .rotationEffect(.degrees(12)).offset(x: 14,y: -6)
            Landscape().clipShape(RoundedRectangle(cornerRadius: 7))
                .padding(5).background(.white, in: RoundedRectangle(cornerRadius: 12))
                .shadow(color: violet.opacity(0.18), radius: 10, y: 7)
                .rotationEffect(.degrees(-4)).offset(y: 6)
            Image(systemName: "sparkles").font(.system(size: 23)).foregroundStyle(violet)
                .offset(x: 92,y: -49)
        }.frame(width: 135, height: 94).padding(.bottom, 18)
    }
}
