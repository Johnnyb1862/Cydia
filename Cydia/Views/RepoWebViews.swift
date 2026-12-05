//
//  RepoWebViews.swift
//  Cydia
//

import SwiftUI
import WebKit

/// Loads a repository's own sign-in page, so an account can be made without
/// the repository answering an account API.
struct WebSignInView: View {
    let source: RepoSource
    var onSignedIn: ([String: String]) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var isLoading = true
    @State private var errorMessage: String?

    private var signInURL: URL? {
        guard let base = source.baseURL else { return nil }
        return URL(string: "account/", relativeTo: base)?.absoluteURL
    }

    var body: some View {
        CompatNavigationStack {
            ZStack(alignment: .top) {
                if let signInURL {
                    SignInWebView(url: signInURL, isLoading: $isLoading)
                } else {
                    EmptyStateView(
                        symbol: "wifi.exclamationmark",
                        title: "No sign-in page",
                        message: "That repository has no address Cydia can open."
                    )
                }

                if isLoading {
                    ProgressView(value: 0.35)
                        .progressViewStyle(.linear)
                }

                if let errorMessage {
                    VStack(spacing: 10) {
                        Label(errorMessage, systemImage: "exclamationmark.triangle")
                            .font(.footnote)
                            .foregroundStyle(Theme.warning)
                            .multilineTextAlignment(.center)
                        Button("Dismiss") { self.errorMessage = nil }
                            .buttonStyle(.bordered)
                    }
                    .padding(20)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.regularMaterial)
                }
            }
            .navigationTitle("Sign In")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") { capture() }
                        .font(.body.weight(.medium))
                }
            }
        }
    }

    private func capture() {
        let host = source.baseURL?.hostName ?? ""
        WKWebsiteDataStore.default().httpCookieStore.getAllCookies { cookies in
            var found: [String: String] = [:]
            for cookie in cookies where cookie.domain.hasSuffix(host) || host.hasSuffix(cookie.domain) {
                found[cookie.name] = cookie.value
            }
            if found.isEmpty {
                errorMessage = "No account was found on \(host). Sign in on its page and then tap Done."
            } else {
                onSignedIn(found)
                dismiss()
            }
        }
    }
}

/// A web page to buy from, with the repository's sign-in cookies sent along.
/// A download it starts is handed back instead of being left to Safari.
struct WebPurchaseView: View {
    let url: URL
    let cookies: [String: String]
    var onDownload: (URL) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var isLoading = true
    @State private var isReady = false
    @State private var webViewID = UUID()

    var body: some View {
        CompatNavigationStack {
            ZStack(alignment: .top) {
                if isReady {
                    DownloadingWebView(
                        url: url,
                        cookies: cookies,
                        isLoading: $isLoading,
                        onDownload: { remote in
                            onDownload(remote)
                            dismiss()
                        }
                    )
                    .id(webViewID)
                }

                if isLoading || !isReady {
                    ProgressView(value: 0.25)
                        .progressViewStyle(.linear)
                }
            }
            .navigationTitle(url.hostName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Close") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
            .task {
                await sendCookies()
            }
        }
    }

    private func sendCookies() async {
        let host = url.hostName
        let store = WKWebsiteDataStore.default().httpCookieStore
        for (name, value) in cookies {
            guard let cookie = HTTPCookie(properties: [
                .domain: host,
                .path: "/",
                .name: name,
                .value: value,
                .secure: "TRUE",
                .expires: Date().addingTimeInterval(60 * 60 * 24 * 30)
            ]) else {
                continue
            }
            await store.setCookie(cookie)
        }
        isReady = true
    }
}

private struct SignInWebView: UIViewRepresentable {
    let url: URL
    @Binding var isLoading: Bool

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        configuration.allowsInlineMediaPlayback = true

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        webView.load(URLRequest(url: url))
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(isLoading: $isLoading)
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        let isLoading: Binding<Bool>

        init(isLoading: Binding<Bool>) {
            self.isLoading = isLoading
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            isLoading.wrappedValue = true
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            isLoading.wrappedValue = false
        }
    }
}

private struct DownloadingWebView: UIViewRepresentable {
    let url: URL
    let cookies: [String: String]
    @Binding var isLoading: Bool
    let onDownload: (URL) -> Void

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        configuration.allowsInlineMediaPlayback = true

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        webView.load(URLRequest(url: url))
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(isLoading: $isLoading, onDownload: onDownload)
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        let isLoading: Binding<Bool>
        let onDownload: (URL) -> Void

        init(isLoading: Binding<Bool>, onDownload: @escaping (URL) -> Void) {
            self.isLoading = isLoading
            self.onDownload = onDownload
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            isLoading.wrappedValue = true
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            isLoading.wrappedValue = false
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
        ) {
            if let target = navigationAction.request.url, target.pathExtension.lowercased() == "deb" {
                onDownload(target)
                decisionHandler(.cancel)
                return
            }
            decisionHandler(.allow)
        }
    }
}
