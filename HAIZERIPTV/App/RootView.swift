import SwiftUI

enum AppRoute: Hashable {
    case channels
    case sources
    case remote
    case settings
}

struct RootView: View {
    var body: some View {
        NavigationStack {
            HomeView()
                .navigationDestination(for: AppRoute.self) { route in
                    switch route {
                    case .channels:
                        ChannelBrowserView()
                    case .sources:
                        SourcesView()
                    case .remote:
                        RemoteSettingsView()
                    case .settings:
                        GeneralSettingsView()
                    }
                }
        }
    }
}

// MARK: - Composants partagés

struct TileLabel: View {
    let icon: String
    let title: String
    let subtitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 32))
                .foregroundStyle(.green)
            Spacer(minLength: 0)
            Text(title)
                .font(.headline)
            Text(subtitle)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
        .frame(width: 280, height: 170, alignment: .leading)
        .padding(24)
    }
}

struct SectionTitle: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.title3.bold())
            .foregroundStyle(.secondary)
    }
}
