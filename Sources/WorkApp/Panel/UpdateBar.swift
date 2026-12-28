import SwiftUI

struct UpdateBar: View {
    let updates: AppUpdate
    let visit: (URL) -> Void

    var body: some View {
        if let version = updates.toShow, let page = updates.page {
            Divider().padding(.horizontal, 16)
            HStack(spacing: 8) {
                Text(L("Version %@ is available", version.text)).foregroundStyle(.quiet)
                Button(L("See on GitHub")) { visit(page) }.buttonStyle(ReadableLink())
                Spacer(minLength: 0)
                Button(action: updates.dismiss) { Image(systemName: "xmark").font(.system(size: 10, weight: .semibold)) }
                    .buttonStyle(.plain)
                    .foregroundStyle(.quiet)
                    .accessibilityLabel(L("Dismiss"))
            }
            .font(.subheadline)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
    }
}
