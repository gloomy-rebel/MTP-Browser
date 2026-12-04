import AppKit
import SwiftUI

/// The app's logo (`Resources/logo.svg`), rendered natively by AppKit.
@MainActor
enum Logo {
    static let image: NSImage = {
        // Inside "MTP Browser.app", scripts/make-app.sh puts the SVG in Contents/Resources.
        // Under `swift run`, it comes from the SwiftPM resource bundle.
        if let url = Bundle.main.url(forResource: "logo", withExtension: "svg"),
            let image = NSImage(contentsOf: url)
        {
            return image
        }
        if let url = Bundle.module.url(forResource: "logo", withExtension: "svg"),
            let image = NSImage(contentsOf: url)
        {
            return image
        }
        return NSApplication.shared.applicationIconImage
    }()

    /// Shows the standard About panel with the logo and credits.
    static func showAboutPanel() {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        let credits = NSAttributedString(
            string: "A native Mac file browser for Android phones.\nBuilt on MTPKit, a pure-Swift Media Transfer Protocol implementation.\nMade with Claude.",
            attributes: [
                .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
                .foregroundColor: NSColor.secondaryLabelColor,
                .paragraphStyle: paragraph,
            ])
        NSApplication.shared.orderFrontStandardAboutPanel(options: [
            .applicationIcon: image,
            .applicationName: "MTP Browser",
            .credits: credits,
        ])
        NSApplication.shared.activate()
    }
}

struct LogoView: View {
    var size: CGFloat

    var body: some View {
        Image(nsImage: Logo.image)
            .resizable()
            .interpolation(.high)
            .aspectRatio(contentMode: .fit)
            .frame(width: size, height: size)
            .accessibilityLabel("MTP Browser logo")
    }
}

/// Shown in the detail pane until a device is connected.
struct WelcomeView: View {
    @Environment(BrowserModel.self) private var model

    var body: some View {
        VStack(spacing: 22) {
            LogoView(size: 168)
            VStack(spacing: 6) {
                Text("MTP Browser")
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                Text(model.isConnecting ? "Opening an MTP session…" : "Your Android phone, right on your Mac.")
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }
            if model.isConnecting {
                ProgressView().controlSize(.large)
            } else if model.devices.isEmpty {
                steps
            } else {
                deviceButtons
            }
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// One Connect button per listed phone (e.g. after choosing Disconnect).
    private var deviceButtons: some View {
        VStack(spacing: 10) {
            ForEach(model.devices) { entry in
                Button {
                    model.connect(entryID: entry.id)
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: entry.source == .virtual ? "iphone.gen3.badge.play" : "iphone.gen3")
                            .font(.title2)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Connect to \(entry.title)").font(.headline)
                            if !entry.subtitle.isEmpty {
                                Text(entry.subtitle).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "arrow.right.circle.fill").font(.title2)
                    }
                    .frame(width: 320)
                    .padding(.vertical, 4)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
            }
        }
    }

    private var steps: some View {
        VStack(alignment: .leading, spacing: 14) {
            StepRow(number: 1, symbol: "cable.connector", text: "Connect your phone with a USB data cable")
            StepRow(number: 2, symbol: "lock.open", text: "Unlock the phone")
            StepRow(number: 3, symbol: "hand.tap", text: "Tap the USB notification and choose **File transfer**")
            Divider().padding(.vertical, 2)
            Label("Not showing up? Quit Image Capture and Photos, which can claim the phone first.",
                  systemImage: "info.circle")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(20)
        .frame(maxWidth: 440)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

private struct StepRow: View {
    let number: Int
    let symbol: String
    let text: LocalizedStringKey

    var body: some View {
        HStack(spacing: 12) {
            Text("\(number)")
                .font(.callout.weight(.bold))
                .foregroundStyle(.white)
                .frame(width: 24, height: 24)
                .background(Circle().fill(Color.accentColor))
            Image(systemName: symbol)
                .frame(width: 22)
                .foregroundStyle(.secondary)
            Text(text)
        }
    }
}
