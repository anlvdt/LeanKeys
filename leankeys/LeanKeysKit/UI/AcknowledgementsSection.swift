import AppKit
import SwiftUI

/// LeanKeys' block on Gõ Nhanh's About page: the engine versions and a credit line per source project.
public struct AcknowledgementsSection: View {
    static let licenseLine = "\(LeanBranding.name) phát hành theo giấy phép \(LeanAcknowledgements.leanKeysLicense) · "
    static let creditsLink = "Xem ghi công"

    public init() {}

    public var body: some View {
        VStack(spacing: 4) {
            Text(LeanVersions.engineLine)
            ForEach(LeanAcknowledgements.credits) { credit in
                Text(Self.line(link: credit.name, url: URL(string: credit.repository),
                               rest: " · \(credit.authors) · \(credit.license)"))
                    .lineLimit(1).minimumScaleFactor(0.8)
            }
            Text(Self.line(text: Self.licenseLine, link: Self.creditsLink,
                           url: URL(string: LeanBranding.repository + "/blob/main/ACKNOWLEDGEMENTS.md")))
                .lineLimit(1).minimumScaleFactor(0.8)
        }
        .font(.subheadline)
        .foregroundStyle(.secondary)
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
    }

    /// One wrapped line: plain text, then `link` as the only clickable part, then more plain text.
    static func line(text: String = "", link: String, url: URL?, rest: String = "") -> AttributedString {
        var linked = AttributedString(link)
        if let url { linked.link = url }
        return AttributedString(text) + linked + AttributedString(rest)
    }
}
