//  动画表情 · macOS 屏保
//  一个 ScreenSaverView，内嵌 WKWebView 加载 bundle 里的 index.html。
//  注入 window.__SAVER__ 让页面进入屏保模式：无界面、自然播放、发呆间隔拉长。

import ScreenSaver
import WebKit

@objc(AnimatedFaceView)
final class AnimatedFaceView: ScreenSaverView {

    private var web: WKWebView?

    override init?(frame: NSRect, isPreview: Bool) {
        super.init(frame: frame, isPreview: isPreview)
        animationTimeInterval = 1.0 / 30.0
        build()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        build()
    }

    private func build() {
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor

        let conf = WKWebViewConfiguration()
        conf.suppressesIncrementalRendering = true
        // 预览窗口很小，发呆时间按比例缩短一点，不然预览里几乎看不到表情
        let idle = isPreview ? "1.6" : "4.5"
        let js = "window.__SAVER__=true;window.__SAVER_IDLE__=\(idle);"
        conf.userContentController.addUserScript(
            WKUserScript(source: js, injectionTime: .atDocumentStart, forMainFrameOnly: true))

        let v = WKWebView(frame: bounds, configuration: conf)
        v.autoresizingMask = [.width, .height]
        v.setValue(false, forKey: "drawsBackground")
        if #available(macOS 13.3, *) { v.isInspectable = false }
        addSubview(v)
        web = v

        let bundle = Bundle(for: AnimatedFaceView.self)
        if let url = bundle.url(forResource: "index", withExtension: "html") {
            v.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        }
    }

    override func draw(_ rect: NSRect) {
        NSColor.black.setFill()
        rect.fill()
    }

    override func startAnimation() { super.startAnimation() }
    override func stopAnimation() { super.stopAnimation() }
    override func animateOneFrame() { }          // 动画由网页自己的 rAF 驱动

    override var hasConfigureSheet: Bool { false }
    override var configureSheet: NSWindow? { nil }
}
