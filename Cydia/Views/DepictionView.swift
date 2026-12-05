//
//  DepictionView.swift
//  Cydia
//

import SwiftUI
import UIKit
import WebKit

/// The state a depiction page reports while it loads, fails or moves around.
final class WebViewModel: ObservableObject {
    @Published var isLoading = true
    @Published var progress: Double = 0
    @Published var error: String?
    @Published var currentURL: URL?
}

struct WebView: UIViewRepresentable {
    let url: URL
    @ObservedObject var model: WebViewModel

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        webView.isOpaque = false
        webView.backgroundColor = .clear
        context.coordinator.observe(webView)
        webView.load(URLRequest(url: url))
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(model: model)
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        let model: WebViewModel
        private var observation: NSKeyValueObservation?

        init(model: WebViewModel) {
            self.model = model
        }

        deinit {
            observation?.invalidate()
        }

        func observe(_ webView: WKWebView) {
            observation = webView.observe(\.estimatedProgress, options: [.new]) { [weak self] webView, _ in
                self?.model.progress = webView.estimatedProgress
            }
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            model.isLoading = true
            model.progress = 0
            model.error = nil
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            model.isLoading = false
            model.progress = 1
            model.error = nil
            model.currentURL = webView.url
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            record(error)
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            record(error)
        }

        private func record(_ error: Error) {
            let nsError = error as NSError
            // A cancelled load and a redirect the page handled itself are not failures.
            if nsError.code == NSURLErrorCancelled || nsError.code == 102 {
                return
            }
            model.isLoading = false
            model.error = error.localizedDescription
            model.currentURL = nil
        }
    }
}

/// A depiction, opened inside Cydia over the package it belongs to.
struct DepictionView: View {
    let url: URL

    @Environment(\.dismiss) private var dismiss
    @StateObject private var model = WebViewModel()
    @State private var attempt = 0

    private var shownURL: URL {
        model.currentURL ?? url
    }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .top) {
                WebView(url: url, model: model)
                    .id(attempt)

                if model.isLoading {
                    ProgressView(value: max(model.progress, 0.05))
                        .progressViewStyle(.linear)
                }

                if let error = model.error {
                    errorState(error)
                }
            }
            .navigationTitle(shownURL.host() ?? url.host() ?? "Depiction")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Done") { dismiss() }
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    ShareLink(item: shownURL) {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .accessibilityLabel("Share this page")

                    Button {
                        UIApplication.shared.open(shownURL)
                    } label: {
                        Image(systemName: "safari")
                    }
                    .accessibilityLabel("Open in Safari")
                }
            }
        }
    }

    private func errorState(_ message: String) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "wifi.exclamationmark")
                .font(.system(size: 30, weight: .light))
                .foregroundStyle(.secondary)

            Text("This depiction did not load")
                .font(.headline)

            Text(message)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            Button("Try Again") {
                model.isLoading = true
                model.progress = 0
                model.error = nil
                attempt += 1
            }
            .buttonStyle(.bordered)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.regularMaterial)
    }
}
