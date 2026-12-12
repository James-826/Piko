import SwiftUI
@main struct Icon {
    @MainActor static func main() throws {
        let view = ZStack {
            RoundedRectangle(cornerRadius: 185,style: .continuous).fill(LinearGradient(colors: [
                Color(red: 0.55,green: 0.5,blue: 1), violet, Color(red: 0.30,green: 0.22,blue: 0.79)
            ],startPoint: .topLeading,endPoint: .bottomTrailing))
            .frame(width: 830,height: 830).shadow(color: .black.opacity(0.2), radius: 15,y: 12)
            Image(systemName: "square.stack.3d.up.fill").resizable().scaledToFit().foregroundStyle(.white)
                .frame(width: 530,height: 530).shadow(color: .black.opacity(0.1), radius: 4, y: 7)
        }.frame(width: 1024,height: 1024)
        let renderer = ImageRenderer(content: view)
        for side in [16,32,128,256,512] {
            for scale in [1,2] {
                renderer.scale = CGFloat(side * scale) / 1024
                let img = NSBitmapImageRep(cgImage: renderer.cgImage!)
                let name = "icon_\(side)x\(side)" + (scale == 2 ? "@2x" : "")
                try img.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: ".build/Piko.iconset/\(name).png"))
            }
        }
    }
}
