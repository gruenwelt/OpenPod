import SwiftUI
import WebKit

/// The demo only talks to the public player. It has no access to the user's server or credentials.
struct DemoTour: View {
    let finish: () -> Void
    @Environment(\.colorScheme) var scheme
    @ViewState private var complete = false
    @ViewState private var failed = false
    @ViewState private var retry = 0
    @ViewState private var ready = false

    var body: some View {
        GeometryReader { geo in
            let inside = min(geo.size.width,geo.size.height) >= 490
            VStack(spacing:6) {
                HStack {
                    Image("WheelLogo")
                        .resizable()
                        .frame(width:28,height:28)
                        .clipShape(RoundedRectangle(cornerRadius:6,style:.continuous))
                        .accessibilityHidden(true)
                    Text("openPod").bold().lineLimit(1).minimumScaleFactor(0.8)
                    Spacer()
                    Button(action:finish) {
                        Text(inside ? LocalizedStringKey("Done") : LocalizedStringKey("Skip"))
                            .fontWeight(.semibold)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .frame(minWidth:44)
                    }
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.capsule)
                    .controlSize(.large)
                }
                .padding(.horizontal,inside ? 48 : 36)
                .padding(.top,10)
                if failed {
                    Spacer()
                    Button("Demo unavailable. Try again.") { complete = false; failed = false; ready = false; retry += 1 }
                    Spacer()
                } else {
                    PlayerPreview(expanded:inside, dark:scheme == .dark, complete:$complete, failed:$failed, ready:$ready)
                        .id(retry)
                        .overlay { if !ready { ProgressView() } }
                        .task(id:retry) {
                            try? await Task.sleep(for:.seconds(35))
                            if !Task.isCancelled && !ready { failed = true }
                        }
                    if complete && !inside {
                        Label("Unfold your iPhone Duo to continue the demo.",systemImage:"rectangle.split.2x1")
                            .font(.headline).multilineTextAlignment(.center).padding(10)
                            .accessibilityAddTraits(.isHeader)
                    }
                }
            }.frame(maxWidth:.infinity,maxHeight:.infinity)
        }.background(Color(.systemBackground))
    }
}
private struct PlayerPreview: UIViewRepresentable {
    let expanded, dark: Bool
    @Binding var complete: Bool
    @Binding var failed: Bool
    @Binding var ready: Bool
    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        var state: PlayerPreview
        init(_ state:PlayerPreview) { self.state = state }
        func userContentController(_ controller:WKUserContentController,didReceive message:WKScriptMessage) {
            guard message.frameInfo.isMainFrame, message.frameInfo.securityOrigin.host == "open-pod.de",
                  let event = message.body as? String else { return }
            if event == "coverFinished" { state.complete = true }
            if event == "unavailable" { state.failed = true }
        }
        func webView(_ view:WKWebView, decidePolicyFor action:WKNavigationAction,decisionHandler:@escaping(WKNavigationActionPolicy)->Void) {
            let url = action.request.url
            decisionHandler(url?.scheme == "https" && url?.host == "open-pod.de" && url?.path == "/tour.html" ? .allow : .cancel)
        }
        func webView(_ view:WKWebView,didFinish navigation:WKNavigation!) {
            state.sync(view)
            view.evaluateJavaScript("typeof window.setDuoDisplay === 'function'") { result,_ in
                if result as? Bool == true { self.state.ready = true } else { self.state.failed = true }
            }
        }
        func webViewWebContentProcessDidTerminate(_ view:WKWebView) { state.failed = true }
        func webView(_ view:WKWebView,didFailProvisionalNavigation navigation:WKNavigation!,withError error:Error) { state.failed=true }
        func webView(_ view:WKWebView,didFail navigation:WKNavigation!,withError error:Error) { state.failed=true }
    }
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIView(context:Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.allowsInlineMediaPlayback = true
        config.userContentController.add(context.coordinator,name:"tour")
        let view = WKWebView(frame:.zero,configuration:config)
        view.isOpaque = false
        view.backgroundColor = .clear
        view.scrollView.backgroundColor = .clear
        view.navigationDelegate = context.coordinator
        view.scrollView.isScrollEnabled = false
        var url = URLComponents(string:"https://open-pod.de/tour.html")!
        url.queryItems = [URLQueryItem(name:"lang",value:Bundle.main.preferredLocalizations.first ?? "en")]
        view.load(URLRequest(url:url.url!,timeoutInterval:15))
        return view
    }
    func sync(_ view:WKWebView) {
        view.evaluateJavaScript("window.setDuoDisplay?.(\(expanded),\(dark))")
    }
    func updateUIView(_ view:WKWebView,context:Context) {
        context.coordinator.state=self
        if !view.isLoading { sync(view) }
    }
    static func dismantleUIView(_ view:WKWebView,coordinator:Coordinator) {
        view.configuration.userContentController.removeScriptMessageHandler(forName:"tour")
        view.stopLoading()
        view.evaluateJavaScript("window.stopTour?.()")
    }
}
