//  动画表情 · macOS 屏保
//  一个 ScreenSaverView，内嵌 WKWebView 加载 bundle 里的 index.html。
//
//  为什么之前完全不播放：屏保宿主进程 legacyScreenSaver 的窗口层级会被 WebKit
//  判定为「被遮挡」，于是整个 web 进程被挂起 —— document.hidden 变 true、
//  requestAnimationFrame 不再回调、setInterval 被压到 1Hz，画面停在第一帧
//  （macOS 26.4 起干脆 3 秒后整块内容消失）。
//
//  对策按可靠性从高到低叠三层：
//    1. 关掉 WKWebView 的窗口遮挡检测（私有 SPI），页面就一直被当成前台；
//    2. document-start 注入，把 visibilityState 钉死在 visible；
//    3. 万一前两层都失效，原生心跳接管逐帧驱动（见 kick()）。
//  另外 build.sh 里那句 -Xlinker -bundle 也是必须的，否则 bundle 根本加载不起来。

import ScreenSaver
import WebKit
import os

/// 屏保跑在 legacyScreenSaver 这个沙盒 appex 里，没有控制台也没法附调试器，
/// 出事只能靠日志。每次启动只有几行，不心疼：
///   log stream --predicate 'subsystem == "io.github.irrwood.animated-face"' --style compact
private let AFLOG = Logger(subsystem: "io.github.irrwood.animated-face", category: "saver")
func aflog(_ s: String) { AFLOG.notice("[AF] \(s, privacy: .public)") }

/// 只负责显示、完全不碰事件的 WKWebView。
///
/// 屏保靠「用户动了鼠标或键盘」来决定退出，所以铺在屏保上的内容视图绝不能吃事件，
/// 而一个铺满整屏的 WKWebView 默认是会吃的（它要处理点击、选中、滚动）。
/// hitTest 返回 nil，命中测试直接穿过去落到 ScreenSaverView 上。
///
/// 说明：没能证明这一条就是「某块屏退不出屏保」的成因 —— 手头没有合成输入事件的
/// 权限，验证不了。但内容视图不该截留输入这件事本身是对的，先按对的做。
private final class PassthroughWebView: WKWebView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override var acceptsFirstResponder: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { false }
}

@objc(AnimatedFaceView)
final class AnimatedFaceView: ScreenSaverView, WKNavigationDelegate {

    private var web: WKWebView?
    private var pump: Timer?
    private var pumpFast = true          // rAF 停摆时由原生逐帧驱动
    private var healthyRuns = 0

    // MARK: 生命周期

    override init?(frame: NSRect, isPreview: Bool) {
        super.init(frame: frame, isPreview: isPreview)
        animationTimeInterval = 1.0 / 30.0
        aflog("init frame=\(frame) isPreview=\(isPreview)")
        build()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        build()
    }

    deinit { teardown() }

    private func build() {
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor

        let conf = WKWebViewConfiguration()
        conf.suppressesIncrementalRendering = true
        // 屏保宿主的沙盒是共用的，别把 localStorage / ServiceWorker 留在里面
        conf.websiteDataStore = .nonPersistent()

        // 预览窗口很小，发呆时间按比例缩短一点，不然预览里几乎看不到表情
        let idle = isPreview ? "1.6" : "4.5"
        conf.userContentController.addUserScript(
            WKUserScript(source: Self.bootJS(idle: idle),
                         injectionTime: .atDocumentStart,
                         forMainFrameOnly: true))

        let v = PassthroughWebView(frame: initialFrame(), configuration: conf)
        // 关键修法：关掉窗口遮挡检测，WebKit 就不会挂起页面
        Self.setWindowOcclusionDetection(v, enabled: false)
        // 不用 autoresizingMask —— 屏保宿主给的 bounds 有时是 0×0、有时是像素而非点，
        // 自动布局会把 webview 拉成奇怪的尺寸。全部自己在 layoutWeb() 里算。
        v.autoresizingMask = []
        v.setValue(false, forKey: "drawsBackground")
        if #available(macOS 13.3, *) { v.isInspectable = false }
        v.navigationDelegate = self
        addSubview(v)
        web = v
        aflog("webview created frame=\(v.frame) selfBounds=\(bounds)")

        // Sonoma 之后 stopAnimation 在正常退出屏保时根本不会被调用，宿主进程也不退，
        // 于是一个关掉了遮挡检测、还在满速渲染的 WKWebView 会一直挂在后台烧 CPU
        // （实测 9%）。系统自己会广播屏保停止，拿这个当收摊信号最稳。
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(screenSaverDidStop),
            name: NSNotification.Name("com.apple.screensaver.didstop"), object: nil)

        let bundle = Bundle(for: AnimatedFaceView.self)
        if let url = bundle.url(forResource: "index", withExtension: "html") {
            aflog("loading \(url.path)")
            v.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        } else {
            aflog("ERROR index.html not found in \(bundle.bundlePath)")
        }
    }

    @objc private func screenSaverDidStop() {
        aflog("收到 com.apple.screensaver.didstop，收摊")
        teardown()
    }

    /// 拆干净。Tahoe 上 ScreenSaverView 实例会一个个堆积不释放，
    /// 不主动停掉 webview 的话，几个小时后是一串还在跑的 web 进程。
    private func teardown() {
        DistributedNotificationCenter.default().removeObserver(self)
        pump?.invalidate(); pump = nil
        web?.stopLoading()
        web?.loadHTMLString("", baseURL: nil)
        web?.removeFromSuperview()
        web = nil
    }

    // MARK: 尺寸

    private func initialFrame() -> NSRect {
        let s = sanitizedSize()
        return NSRect(origin: .zero, size: s)
    }

    /// bounds 在屏保宿主里不可信：可能是 0×0（还没上屏），
    /// 也可能是 backing 像素（Retina 上是点数的 2 倍）。都得挡一道。
    ///
    /// 注意别拿 NSScreen.main 当参照 —— init 时还没有 window，外接屏那个实例
    /// 的 bounds（2304×1296）会比内建屏（1512×982）大，一比就被误判成像素，
    /// webview 于是缩成内建屏的尺寸，外接屏上的脸只占左下角一块。
    /// 只有超过「所有屏幕里最宽的那块」1.5 倍，才可能真的是像素。
    private func sanitizedSize() -> NSSize {
        let s = bounds.size
        if s.width < 2 || s.height < 2 {
            return window?.screen?.frame.size ?? NSScreen.main?.frame.size ?? NSSize(width: 1440, height: 900)
        }
        let reference = window?.screen?.frame.width
            ?? NSScreen.screens.map(\.frame.width).max()
            ?? s.width
        if s.width > reference * 1.5 {
            let scale = window?.backingScaleFactor ?? 2
            return NSSize(width: s.width / scale, height: s.height / scale)
        }
        return s
    }

    private func layoutWeb() {
        guard let web else { return }
        let f = NSRect(origin: .zero, size: sanitizedSize())
        if web.frame != f { aflog("layout \(web.frame) -> \(f)  bounds=\(bounds)"); web.frame = f }
    }

    override func layout() { super.layout(); layoutWeb() }
    override func setFrameSize(_ newSize: NSSize) { super.setFrameSize(newSize); layoutWeb() }
    override func resizeSubviews(withOldSize oldSize: NSSize) { super.resizeSubviews(withOldSize: oldSize); layoutWeb() }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        layoutWeb()
        // Tahoe 上宿主进程经常比 ScreenSaverEngine 活得久，实例一个个堆着不释放
        // （FB19204084）。既然我们主动关掉了遮挡检测，这些孤儿会一直满速渲染。
        // 离开窗口时把遮挡检测还回去，WebKit 自然会挂起页面；回到窗口再关掉。
        let onScreen = window != nil
        if let web { Self.setWindowOcclusionDetection(web, enabled: !onScreen) }
        if onScreen { startPump() } else { pump?.invalidate(); pump = nil }
    }

    override func draw(_ rect: NSRect) {
        NSColor.black.setFill()
        rect.fill()
    }

    // MARK: 动画

    override func startAnimation() {
        super.startAnimation()
        aflog("startAnimation bounds=\(bounds) window=\(String(describing: window))")
        startPump()
    }

    override func stopAnimation() {
        super.stopAnimation()
        aflog("stopAnimation")
        // Sonoma 之后正常退出屏保时这个方法压根不会被调用，所以 teardown 不能只靠它。
        teardown()
    }

    // 画面由网页自己的 rAF 驱动，这里只在 rAF 停摆时兜底。
    override func animateOneFrame() { }

    /// 原生兜底心跳。页面里的 __kick() 会看 rAF 是不是还在跑：
    /// 还在跑就直接返回 false（这一拍什么都不做），停摆了就自己推进一帧并返回 true。
    /// 健康时把心跳降到 2Hz，只当探针用；一旦发现停摆立刻回到 30Hz 接管绘制。
    private func startPump() {
        pump?.invalidate()
        pumpFast = true
        healthyRuns = 0
        schedulePump()
    }

    private func schedulePump() {
        pump?.invalidate()
        let t = Timer(timeInterval: pumpFast ? 1.0 / 30.0 : 0.5,
                      repeats: true) { [weak self] _ in self?.kick() }
        RunLoop.main.add(t, forMode: .common)   // 屏保跑在 modal-ish 的 runloop 里，default 模式会被饿死
        pump = t
    }

    private func kick() {
        guard let web else { return }
        web.evaluateJavaScript("window.__kick?window.__kick():null") { [weak self] result, _ in
            guard let self else { return }
            guard let drove = result as? Bool else { return }   // 页面还没加载完，先不管
            if drove {
                self.healthyRuns = 0
                if !self.pumpFast {
                    self.pumpFast = true
                    aflog("rAF 停摆，改由原生 30Hz 驱动")
                    self.schedulePump()
                }
            } else {
                self.healthyRuns += 1
                if self.pumpFast && self.healthyRuns > 60 {     // 连着 2 秒 rAF 都正常
                    self.pumpFast = false
                    self.healthyRuns = 0
                    aflog("rAF 正常，心跳降到 2Hz")
                    self.schedulePump()
                }
            }
        }
    }

    // MARK: 导航诊断

    func webView(_ w: WKWebView, didFinish n: WKNavigation!) {
        let js = "['ready='+document.readyState,'css='+innerWidth+'x'+innerHeight,"
               + "'canvas='+((document.getElementById('cv')||{}).width||0),"
               + "'vis='+document.visibilityState,'saver='+!!window.__SAVER__,"
               + "'kick='+!!window.__kick].join(' ')"
        w.evaluateJavaScript(js) { r, e in
            aflog("已加载 \(w.frame.width)x\(w.frame.height)pt · \(r as? String ?? "读不到页面状态 \(String(describing: e))")")
        }
    }
    func webView(_ w: WKWebView, didFail n: WKNavigation!, withError e: Error) { aflog("didFail \(e)") }
    func webView(_ w: WKWebView, didFailProvisionalNavigation n: WKNavigation!, withError e: Error) { aflog("didFailProvisional \(e)") }
    func webViewWebContentProcessDidTerminate(_ w: WKWebView) { aflog("WEB CONTENT PROCESS TERMINATED") }

    // MARK: 配置面板

    override var hasConfigureSheet: Bool { false }
    override var configureSheet: NSWindow? { nil }

    // MARK: 私有 API

    /// `-[WKWebView _setWindowOcclusionDetectionEnabled:]`。
    /// 这是整件事的症结：屏保宿主的窗口在 WebKit 眼里是被遮挡的，
    /// 于是页面被判定为不可见并挂起。关掉这个检测，页面就一直当自己在前台。
    /// 私有 SPI，所以先 responds(to:) 探一下，没有就退回到下面的 JS 补丁。
    /// 反过来打开它，是为了让离屏的孤儿实例被 WebKit 自己挂起，见 viewDidMoveToWindow()。
    private static func setWindowOcclusionDetection(_ v: WKWebView, enabled: Bool) {
        let sel = NSSelectorFromString("_setWindowOcclusionDetectionEnabled:")
        guard v.responds(to: sel), let imp = v.method(for: sel) else { return }
        typealias Fn = @convention(c) (AnyObject, Selector, ObjCBool) -> Void
        unsafeBitCast(imp, to: Fn.self)(v, sel, ObjCBool(enabled))
    }

    /// document-start 注入。第二道保险：即使 WebKit 仍然认为窗口不可见，
    /// 页面里读到的 visibilityState 也永远是 visible，CSS 动画和依赖
    /// document.hidden 的逻辑不会自己停下来。
    private static func bootJS(idle: String) -> String {
        """
        window.__SAVER__ = true;
        window.__SAVER_IDLE__ = \(idle);
        (function(){
          var d = Document.prototype;
          try {
            Object.defineProperty(d, 'visibilityState', { get: function(){ return 'visible'; }, configurable: true });
            Object.defineProperty(d, 'hidden',          { get: function(){ return false;     }, configurable: true });
            Object.defineProperty(d, 'webkitVisibilityState', { get: function(){ return 'visible'; }, configurable: true });
            Object.defineProperty(d, 'webkitHidden',    { get: function(){ return false;     }, configurable: true });
          } catch (e) {}
          // 宿主仍会派发 visibilitychange，别让页面听见
          ['visibilitychange','webkitvisibilitychange'].forEach(function(n){
            document.addEventListener(n, function(e){ e.stopImmediatePropagation(); }, true);
          });
        })();
        """
    }
}
