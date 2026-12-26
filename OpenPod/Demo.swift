import SwiftUI
import WebKit

enum DuoLayout {
    // Rotating the cover changes its orientation, not its display role.
    static func showsLibrary(_ size: CGSize) -> Bool {
        min(size.width, size.height) >= 490
    }
}

/// The demo only talks to the public player. It has no access to the user's server or credentials.
struct DemoTour: View {
    let finish: () -> Void
    @Environment(\.colorScheme) var scheme
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @ViewState private var complete = false
    @ViewState private var failed = false
    @ViewState private var retry = 0
    @ViewState private var ready = false
    @ViewState private var step: Int?
    @ViewState private var paused = false
    @ViewState private var emphasis = false

    // The first steps point at actual controls in the public player. The native
    // Settings preview follows, without creating an account or writing preferences.
    private static let controls: [(action:String, label:String)] = [
        ("play","Play or pause"), ("next","Next"), ("previous","Previous"),
        ("holdNext","Next"), ("holdPrevious","Previous"),
        ("volume","Volume"), ("position","Playback position"), ("search","Search library"),
        ("browse","Browse"), ("air","Tap the AirPlay icon to choose a speaker."),
        ("artist","Artist"), ("holdArtist","Artist"), ("album","Album"), ("holdAlbum","Album"),
        ("sort","Song"), ("reverse","Song"),
        ("heart","Add to favorites"), ("favorite","Favorites"), ("new","New playlist"),
        ("added","Recently Added"), ("played","Recently Played"), ("most","Most Played"),
        ("downloads","Downloads"), ("radio","Radio"), ("station","Radio stations"),
        ("stationHeart","Favorite radio station"), ("radioFavorites","Favorites"),
        ("refresh","Refresh"), ("shuffle","Shuffle"), ("repeat","Repeat queue"),
        ("history","Recently played"), ("queue","Play Queue"), ("settings","Settings")
    ]

    private var settingsStart: Int { Self.controls.count }
    private var end: Int { settingsStart + DemoSettings.count }
    private var finished: Bool { step == end }
    private var action: String {
        guard let step else { return "intro" }
        if finished { return "free" }
        return step < settingsStart ? Self.controls[step].action : "settings"
    }

    private func header(inside:Bool) -> some View {
        let highlight = finished && !failed
        return HStack {
            Image("WheelLogo")
                .resizable()
                .scaledToFit()
                .frame(width:24,height:31)
                .foregroundStyle(.primary)
                .accessibilityHidden(true)
            Text("openPod").bold().lineLimit(1).minimumScaleFactor(0.8)
            Spacer()
            Button(action:finish) {
                HStack(spacing:6) {
                    if highlight { Image(systemName:"checkmark").accessibilityHidden(true) }
                    Text(inside || highlight ? LocalizedStringKey("Done") : LocalizedStringKey("Skip"))
                        .fontWeight(.semibold).lineLimit(1).minimumScaleFactor(0.8).frame(minWidth:44)
                }
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .controlSize(.large)
            .tint(highlight ? Color(red:0.06,green:0.45,blue:0.26) : .accentColor)
            .overlay {
                if highlight {
                    Capsule().stroke(.green,lineWidth:2.5).padding(-5)
                        .scaleEffect(emphasis ? 1.10 : 1)
                        .allowsHitTesting(false)
                }
            }
            .task(id:highlight) {
                emphasis = false
                guard highlight else { return }
                if voiceOver {
                    UIAccessibility.post(notification:.announcement,argument:NSLocalizedString("Demo complete",comment:""))
                }
                guard !reduceMotion else { return }
                withAnimation(.easeInOut(duration:0.55).repeatCount(5,autoreverses:true)) { emphasis = true }
            }
        }
        .padding(.horizontal,inside ? 48 : 36)
        .padding(.top,10)
    }

    private func stepButton(_ label:String,_ icon:String,_ run:@escaping () -> Void) -> some View {
        Button(action:run) {
            Image(systemName:icon).frame(width:44,height:44).contentShape(Rectangle())
        }.accessibilityLabel(Text(NSLocalizedString(label,comment:"")))
    }

    private func navigation(_ index: Int) -> some View {
        let inSettings = index >= settingsStart
        let title = inSettings ? "Settings" : Self.controls[index].label
        let seeking = action == "holdNext" || action == "holdPrevious"
        let detail = inSettings ? "Demo" : seeking ? "Playback position" : nil
        return VStack(spacing:3) {
            ProgressView(value:Double(index+1),total:Double(end)).accessibilityHidden(true)
            HStack(spacing:4) {
                VStack(alignment:.leading,spacing:1) {
                    HStack(spacing:4) {
                        if action.hasPrefix("hold") { Image(systemName:"hand.tap.fill") }
                        Text(NSLocalizedString(title,comment:""))
                        if action == "sort" || action == "reverse" {
                            Image(systemName: action == "sort" ? "arrow.up" : "arrow.down")
                        }
                        if let detail { Text("·"); Text(NSLocalizedString(detail,comment:"")) }
                    }.font(.headline).lineLimit(2).minimumScaleFactor(0.75)
                    Text(verbatim:"\(index+1) / \(end)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }.accessibilityElement(children:.combine)
                Spacer(minLength:4)
                if !inSettings {
                    stepButton("Settings","gearshape") { step = settingsStart }
                }
                stepButton("Previous","chevron.backward") { step = max(0,index-1) }
                    .disabled(index == 0)
                stepButton(paused ? "Play" : "Pause",paused ? "play.fill" : "pause.fill") { paused.toggle() }
                stepButton("Next","chevron.forward") { step = min(end,index+1) }
            }
        }
        .padding(.horizontal,32).padding(.bottom,5)
    }

    var body: some View {
        GeometryReader { geo in
            let inside = DuoLayout.showsLibrary(geo.size)
            let showingSettings = inside && !finished && (step ?? -1) >= settingsStart
            let advancing = ready && !failed && inside && !paused && !finished && scenePhase == .active
            VStack(spacing:6) {
                header(inside:inside)
                if failed {
                    Spacer()
                    Button("Demo unavailable. Try again.") {
                        complete = false; failed = false; ready = false
                        step = nil; paused = false; retry += 1
                    }
                    Spacer()
                } else {
                    PlayerPreview(expanded:inside, dark:scheme == .dark, lesson:action,
                                  complete:$complete, failed:$failed, ready:$ready,
                                  startLessons:{
                                      if step == nil {
                                          paused = voiceOver
                                          step = 0
                                      }
                                  })
                        .id(retry)
                        .allowsHitTesting(finished)
                        .accessibilityHidden(showingSettings)
                        .opacity(showingSettings ? 0 : 1)
                        .overlay {
                            if !ready { ProgressView() }
                            else if showingSettings,let step {
                                DemoSettings(step:step-settingsStart)
                                    .clipShape(RoundedRectangle(cornerRadius:18,style:.continuous))
                                    .padding(.horizontal,18)
                                    .simultaneousGesture(DragGesture(minimumDistance:8).onChanged { _ in paused = true })
                            } else if inside && (action == "holdArtist" || action == "holdAlbum") {
                                CollectionMenuPreview(artist:action == "holdArtist").id(action)
                            }
                        }
                        .task(id:retry) {
                            try? await Task.sleep(for:.seconds(35))
                            if !Task.isCancelled && !ready { failed = true }
                        }
                    if finished {
                        Label("Demo complete",systemImage:"checkmark.circle.fill")
                            .font(.headline).foregroundStyle(.green).padding(.vertical,8)
                    } else if inside,let step {
                        navigation(step)
                    } else if !inside && (complete || step != nil) {
                        Label("Unfold your iPhone Duo to continue the demo.",systemImage:"rectangle.split.2x1")
                            .font(.headline).multilineTextAlignment(.center).padding(10)
                            .accessibilityAddTraits(.isHeader)
                    }
                }
            }
            .frame(maxWidth:.infinity,maxHeight:.infinity)
            // Cancelling the task on navigation, fold or backgrounding prevents stale steps.
            .task(id:advancing ? step : nil) {
                guard advancing,let step else { return }
                let longer = action == "air" || action.hasPrefix("hold")
                let seconds = step < settingsStart ? (longer ? 3.8 : 2.2) : DemoSettings.duration(step-settingsStart)
                do { try await Task.sleep(for:.seconds(seconds)) } catch { return }
                guard !Task.isCancelled, self.step == step else { return }
                self.step = step + 1
            }
        }.background(Color(.systemBackground))
    }
}
private struct CollectionMenuPreview: View {
    let artist: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewState private var visible = false

    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            Label(artist ? LocalizedStringKey("Add artist to playlist") : LocalizedStringKey("Add album to playlist"),
                  systemImage:"text.badge.plus")
            Divider()
            Label(artist ? LocalizedStringKey("Download artist locally") : LocalizedStringKey("Download album locally"),
                  systemImage:"arrow.down.circle")
        }
        .frame(maxWidth:310,alignment:.leading).padding(18)
        .background(.regularMaterial,in:RoundedRectangle(cornerRadius:20))
        .shadow(color:.black.opacity(0.18),radius:12,y:4)
        .opacity(visible ? 1 : 0)
        .task {
            if !reduceMotion {
                do { try await Task.sleep(for:.milliseconds(850)) } catch { return }
            }
            withAnimation(reduceMotion ? nil : .easeIn(duration:0.18)) { visible = true }
        }
    }
}

private struct PlayerPreview: UIViewRepresentable {
    let expanded, dark: Bool
    let lesson: String
    @Binding var complete: Bool
    @Binding var failed: Bool
    @Binding var ready: Bool
    let startLessons: () -> Void
    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        var state: PlayerPreview
        init(_ state:PlayerPreview) { self.state = state }
        func userContentController(_ controller:WKUserContentController,didReceive message:WKScriptMessage) {
            guard message.frameInfo.isMainFrame, message.frameInfo.securityOrigin.host == "open-pod.de",
                  let event = message.body as? String else { return }
            if event == "coverFinished" { state.complete = true }
            if event == "insideReady" { state.startLessons() }
            if event == "unavailable" { state.failed = true }
        }
        func webView(_ view:WKWebView, decidePolicyFor action:WKNavigationAction,decisionHandler:@escaping(WKNavigationActionPolicy)->Void) {
            let url = action.request.url
            decisionHandler(url?.scheme == "https" && url?.host == "open-pod.de" && url?.path == "/tour.html" ? .allow : .cancel)
        }
        func webView(_ view:WKWebView,didFinish navigation:WKNavigation!) {
            state.sync(view)
            view.evaluateJavaScript("typeof window.setDuoDisplay === 'function' && window.openPodGuideVersion === 2") { result,_ in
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
        url.queryItems = [URLQueryItem(name:"lang",value:Bundle.main.preferredLocalizations.first ?? "en"), URLQueryItem(name:"guide",value:"2")]
        view.load(URLRequest(url:url.url!,timeoutInterval:15))
        return view
    }
    func sync(_ view:WKWebView) {
        view.callAsyncJavaScript(
            "window.setDuoDisplay?.(open, dark, step)",
            arguments:["open":expanded,"dark":dark,"step":lesson],
            in:nil, in:.page, completionHandler:nil
        )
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
