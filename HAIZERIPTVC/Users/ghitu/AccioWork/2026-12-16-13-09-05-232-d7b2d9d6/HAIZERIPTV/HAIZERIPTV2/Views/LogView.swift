import SwiftUI

/// JOURNAL TECHNIQUE — 80 dernières entrées (comme sur Android).
struct LogView: View {

    @ObservedObject var log: LogStore

    var body: some View {
        ZStack {
            Palette.background.ignoresSafeArea()

            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("JOURNAL TECHNIQUE")
                            .font(.system(size: 30, weight: .black))
                            .foregroundStyle(Palette.textPrimary)
                        Text("\(log.entries.count) entrée(s) · conservé après un plantage")
                            .font(.system(size: 14))
                            .foregroundStyle(Palette.textMuted)
                    }
                    Spacer()
                    Button {
                        log.clear()
                    } label: {
                        HStack(spacing: 7) {
                            Image(systemName: "trash").font(.system(size: 13, weight: .bold))
                            Text("VIDER").font(.system(size: 14, weight: .heavy))
                        }
                        .foregroundStyle(Palette.rose)
                        .padding(.horizontal, 16).padding(.vertical, 10)
                        .glassPanel(radius: 18)
                    }
                    .buttonStyle(.card)
                }

                if log.entries.isEmpty {
                    MessageState(symbol: "doc.text.magnifyingglass", title: "Journal vide",
                                 message: "Les événements de synchronisation apparaîtront ici.")
                } else {
                    ScrollView {
                        VStack(spacing: 6) {
                            ForEach(log.entries) { entry in
                                HStack(alignment: .top, spacing: 12) {
                                    Text(entry.timeText)
                                        .font(.system(size: 13, weight: .semibold, design: .monospaced))
                                        .foregroundStyle(Palette.textMuted)
                                    Text(entry.level.rawValue)
                                        .font(.system(size: 11, weight: .heavy))
                                        .foregroundStyle(Palette.midnight)
                                        .padding(.horizontal, 7).padding(.vertical, 2)
                                        .background(entry.level.color, in: Capsule())
                                    Text(entry.tag)
                                        .font(.system(size: 12, weight: .heavy))
                                        .foregroundStyle(Palette.focusCyan)
                                        .frame(width: 92, alignment: .leading)
                                    Text(entry.message)
                                        .font(.system(size: 14))
                                        .foregroundStyle(Palette.textSecondary)
                                        .lineLimit(3)
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 14).padding(.vertical, 9)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .glassPanel(radius: 12)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
            .padding(.horizontal, 54)
            .padding(.top, 34)
            .padding(.bottom, 26)
        }
        .navigationTitle("")
    }
}
