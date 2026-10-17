import SwiftUI
import AppKit
import Combine

/// Fixed-size display surfaces update through AppKit drawing, without publishing
/// 30-Hz meter changes into the SwiftUI layout graph. UI-thread ownership only.
enum NativeMeterKind: Equatable { case master, rackMaster, mini, compressor }
@MainActor struct NativeLiveMeter: NSViewRepresentable {
    let meter: VUMeterState
    let kind: NativeMeterKind
    var enabled=true
    var scale: Float=1
    func makeNSView(context:Context)->NativeMeterView { NativeMeterView() }
    func updateNSView(_ view:NativeMeterView,context:Context) {
        view.configure(kind:kind,enabled:enabled,scale:scale)
        view.bind(to:meter)
    }
}
@MainActor final class NativeMeterView: NSView {
    private var modelID:ObjectIdentifier?
    private var subscription:AnyCancellable?
    private var kind:NativeMeterKind = .master
    private var enabled=true, scale:Float=1
    private var left:Float=0,right:Float=0,clipL=false,clipR=false
    private(set) var visibleMask:UInt32=0
    private(set) var displayRevision:UInt64=0
    override var isFlipped:Bool { true }
    override init(frame:NSRect) {
        super.init(frame:frame)
        wantsLayer=true
        setAccessibilityElement(false)
    }
    required init?(coder:NSCoder) { fatalError("init(coder:) is not used") }
    func configure(kind:NativeMeterKind,enabled:Bool,scale:Float) {
        let changed=self.kind != kind
        self.kind=kind;self.enabled=enabled;self.scale=scale
        refresh(force:changed)
    }
    func bind(to meter:VUMeterState) {
        guard modelID != ObjectIdentifier(meter) else { return }
        modelID=ObjectIdentifier(meter)
        subscription=meter.$levelL.combineLatest(meter.$levelR)
            .combineLatest(meter.$clipL.combineLatest(meter.$clipR))
            .sink { [weak self] levels,clips in
                guard let self else { return }
                self.left=levels.0;self.right=levels.1
                self.clipL=clips.0;self.clipR=clips.1
                self.refresh()
            }
    }
    private func refresh(force:Bool=false) {
        var mask:UInt32=0
        if enabled {
            switch kind {
            case .master:
                for i in 0..<12 {
                    if left >= Float(i)/12 { mask |= 1 << i }
                    if right >= Float(i)/12 { mask |= 1 << (i+12) }
                }
                if clipL { mask |= 1 << 24 };if clipR { mask |= 1 << 25 }
            case .rackMaster:
                for segment in 0..<12 {
                    let threshold = pow(Float(10), (-36 + Float(segment) * 36 / 11) / 20)
                    if left >= threshold { mask |= 1 << segment }
                    if right >= threshold { mask |= 1 << (segment + 12) }
                }
                if clipL { mask |= 1 << 24 }; if clipR { mask |= 1 << 25 }
            case .mini:
                for (i,threshold) in [Float(0.1),0.5,0.85].enumerated() {
                    if left*scale>threshold { mask |= 1 << i }
                }
            case .compressor:
                for i in 0..<6 { if left>Float(i)*0.15+0.2 { mask |= 1 << i } }
            }
        }
        guard force || mask != visibleMask else { return }
        visibleMask=mask;displayRevision &+= 1;needsDisplay=true
    }
    override func draw(_ dirtyRect:NSRect) {
        guard let ctx=NSGraphicsContext.current?.cgContext else { return }
        let drawingSize: CGSize
        switch kind {
        case .master: drawingSize = CGSize(width: 16, height: 63)
        case .rackMaster: drawingSize = CGSize(width: 86, height: 145)
        case .mini: drawingSize = CGSize(width: 14, height: 7)
        case .compressor: drawingSize = CGSize(width: 37, height: 4.5)
        }
        ctx.saveGState()
        ctx.scaleBy(x: bounds.width / drawingSize.width, y: bounds.height / drawingSize.height)
        defer { ctx.restoreGState() }
        func color(_ r:CGFloat,_ g:CGFloat,_ b:CGFloat,_ lit:Bool)->CGColor {
            CGColor(red:r,green:g,blue:b,alpha:lit ? 1 : 0.2)
        }
        func led(x:CGFloat,y:CGFloat,diameter:CGFloat,lit:Bool,r:CGFloat,g:CGFloat,b:CGFloat) {
            ctx.setFillColor(CGColor(gray:0.25,alpha:1))
            ctx.fillEllipse(in:CGRect(x:x-0.75,y:y-0.75,width:diameter+1.5,height:diameter+1.5))
            ctx.setFillColor(color(r,g,b,lit))
            ctx.fillEllipse(in:CGRect(x:x,y:y,width:diameter,height:diameter))
            ctx.setFillColor(CGColor(gray:1,alpha:lit ? 0.8 : 0.2))
            ctx.fillEllipse(in:CGRect(x:x+diameter*0.16,y:y+diameter*0.16,width:diameter*0.35,height:diameter*0.25))
        }
        switch kind {
        case .master:
            ctx.setFillColor(CGColor(gray:0,alpha:0.8))
            ctx.fill(CGRect(x:0,y:6.5,width:16,height:56.5))
            led(x:2,y:0.75,diameter:4,lit:visibleMask & (1 << 24) != 0,r:1,g:0.18,b:0.18)
            led(x:10,y:0.75,diameter:4,lit:visibleMask & (1 << 25) != 0,r:1,g:0.18,b:0.18)
            for channel in 0..<2 {
                for row in 0..<12 {
                    let index=11-row,lit=visibleMask & (1 << (index+channel*12)) != 0
                    let c=index>=10 ? color(1,0.2,0.2,lit) : index>=7 ? color(1,0.8,0.1,lit) : color(0.2,0.9,0.2,lit)
                    ctx.setFillColor(c)
                    ctx.fill(CGRect(x:CGFloat(2+channel*7),y:8.5+CGFloat(row)*4.5,width:5,height:3))
                }
            }
        case .rackMaster:
            for channel in 0..<2 {
                let origin = CGFloat(channel * 66)
                ctx.setFillColor(CGColor(gray: 0.025, alpha: 1))
                ctx.fill(CGRect(x: origin, y: 0, width: 20, height: 145))
                for row in 0..<36 {
                    let segment = 11 - row / 3
                    let clipped = visibleMask & (1 << (24 + channel)) != 0
                    let lit = visibleMask & (1 << (segment + channel * 12)) != 0 || (row < 3 && clipped)
                    ctx.setFillColor(segment >= 10 ? color(1, 0.24, 0.16, lit) : segment >= 7 ? color(0.95, 0.8, 0.13, lit) : color(0.15, 0.86, 0.18, lit))
                    ctx.fill(CGRect(x: origin + 3, y: CGFloat(row) * 4 + 1, width: 14, height: 2.6))
                }
            }
        case .mini:
            ctx.setFillColor(CGColor(gray:0,alpha:0.6));ctx.fill(bounds)
            for i in 0..<3 {
                let lit=visibleMask & (1 << i) != 0
                ctx.setFillColor(i==0 ? color(0,1,0,lit) : i==1 ? color(1,1,0,lit) : color(1,0,0,lit))
                ctx.fill(CGRect(x:1+CGFloat(i)*4.5,y:1,width:3,height:5))
            }
        case .compressor:
            for i in 0..<6 { led(x:0.75+CGFloat(i)*6.5,y:0.75,diameter:3,lit:visibleMask & (1 << i) != 0,r:1,g:0.88,b:0.15) }
        }
    }
}
