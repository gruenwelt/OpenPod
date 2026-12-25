import SwiftUI

/// The two edges of the convex bezel catch light on opposite sides.
struct WheelFace: View {
    private func pearl(_ value: Double) -> Color {
        Color(red:value, green:value + 0.003, blue:value + 0.016)
    }

    var body: some View {
        Canvas { context, size in
            let d = min(size.width,size.height)
            let center = CGPoint(x:d/2,y:d/2)
            func disk(_ radius: CGFloat, _ shading: GraphicsContext.Shading) {
                let r = d * radius
                context.fill(Path(ellipseIn:CGRect(x:center.x-r,y:center.y-r,width:2*r,height:2*r)),with:shading)
            }
            func bevel(_ radius:CGFloat,_ width:CGFloat,_ colors:[Color]) {
                let r = d * radius
                context.stroke(Path(ellipseIn:CGRect(x:center.x-r,y:center.y-r,width:2*r,height:2*r)),
                    with:.linearGradient(Gradient(colors:colors),startPoint:CGPoint(x:d*0.25,y:0),endPoint:CGPoint(x:d*0.75,y:d)),lineWidth:d*width)
            }
            disk(0.498,.linearGradient(Gradient(colors:[pearl(0.67),.white,pearl(0.93),pearl(0.75)]),
                startPoint:CGPoint(x:d*0.22,y:0),endPoint:CGPoint(x:d*0.78,y:d)))
            disk(0.498,.radialGradient(Gradient(colors:[pearl(0.43),pearl(0.75),pearl(0.90),pearl(0.97),.white,.white]),
                center:center,startRadius:d*0.388,endRadius:d*0.504))
            // A slightly offset highlight gives the ring its rounded profile.
            disk(0.498,.radialGradient(Gradient(colors:[.clear,.white.opacity(0.7),.white.opacity(0.95),.clear,pearl(0.36).opacity(0.56)]),
                center:CGPoint(x:d*0.525,y:d*0.44),startRadius:d*0.405,endRadius:d*0.558))
            bevel(0.498,0.004,[pearl(0.58),.white,pearl(0.54)])
            bevel(0.494,0.004,[.white,.white.opacity(0.1)])
            for i in 0..<4 {
                let a = Double.pi * (0.25 + Double(i)/2)
                var seam = Path()
                for r in [0.39,0.496] {
                    let p = CGPoint(x:center.x+d*r*cos(a),y:center.y+d*r*sin(a))
                    if seam.isEmpty { seam.move(to:p) } else { seam.addLine(to:p) }
                }
                context.stroke(seam,with:.color(.white),lineWidth:d*0.009)
                context.stroke(seam,with:.color(pearl(0.25)),lineWidth:d*0.004)
            }
            disk(0.393,.radialGradient(Gradient(colors:[pearl(0.93),pearl(0.91),pearl(0.934),pearl(0.915),pearl(0.94),pearl(0.91),pearl(0.935)]),
                center:center,startRadius:d*0.14,endRadius:d*0.395))
            bevel(0.389,0.006,[.white,pearl(0.96),.white])
            bevel(0.394,0.006,[pearl(0.13),pearl(0.35),pearl(0.11),pearl(0.38)])
        }.shadow(color:.black.opacity(0.17),radius:3,x:-1.5,y:2)
    }
}

struct WheelMark: View {
    enum Kind { case menu, previous, next, playPause }
    let kind: Kind
    var body: some View {
        Canvas { context, size in
            context.translateBy(x:size.width/2, y:size.height/2)
            let ink = Color(red:0.636,green:0.643,blue:0.666)
            if kind == .menu {
                // Place each glyph tangent to the top of the bezel.
                let label = Text("menu").font(.system(size:13.6,weight:.bold,design:.rounded)).foregroundColor(ink)
                let width = context.resolve(label).measure(in:size).width
                var x = -width/2
                for c in "menu" {
                    let glyph = context.resolve(Text(String(c)).font(.system(size:13.6,weight:.bold,design:.rounded)).foregroundColor(ink))
                    let w = glyph.measure(in:size).width
                    var pen = context
                    pen.translateBy(x:0,y:121)
                    pen.rotate(by:.radians((x+w/2)/121))
                    pen.draw(glyph,at:CGPoint(x:0,y:-121.5))
                    x += w
                }
                return
            }
            if kind == .previous { context.scaleBy(x:-1,y:1) }
            var shape = Path()
            func arrow(_ x:CGFloat) {
                shape.move(to:CGPoint(x:x,y:-4.7))
                shape.addLine(to:CGPoint(x:x+8.1,y:0))
                shape.addLine(to:CGPoint(x:x,y:4.7))
                shape.closeSubpath()
            }
            if kind == .playPause {
                arrow(-10.5)
                for x in [2,7] { shape.addRect(CGRect(x:CGFloat(x),y:-4.7,width:3,height:9.4)) }
            } else {
                arrow(-8.8)
                arrow(-1.3)
                shape.addRect(CGRect(x:6.4,y:-4.7,width:2.5,height:9.4))
            }
            context.fill(shape,with:.color(ink))
        }.frame(width:44,height:44).contentShape(Rectangle())
    }
}
