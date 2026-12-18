import SwiftUI

struct LanguageMenu: View {
    @EnvironmentObject var g: Garage
    var compact = true
    var body: some View {
        Menu {
            ForEach(AppLanguage.allCases) { choice in
                Button {
                    if g.language != choice { g.language = choice }
                } label: {
                    if choice == g.language {
                        Label(choice.label, systemImage: "checkmark")
                    } else {
                        Text(choice.label)
                    }
                }
            }
        } label: {
            HStack(spacing: compact ? 7 : 12) {
                Image(systemName: "globe").font(.sf(compact ? 16 : 18, .medium)).foregroundStyle(g.color)
                if !compact {
                    Text(L("Sprache")).font(.sf(16, .medium))
                    Spacer()
                }
                Text(compact ? g.language.language.rawValue.uppercased() : g.language.label)
                    .font(.sf(compact ? 13 : 15, .medium)).foregroundStyle(compact ? Color.white : Color.textSoft)
                    .lineLimit(1).minimumScaleFactor(0.75)
                Image(systemName: "chevron.down").font(.sf(10, .semibold)).foregroundStyle(Color.textSoft)
            }.padding(.horizontal, compact ? 13 : 0).frame(minHeight: 40)
                .background(Color.white.opacity(compact ? 0.075 : 0), in: Capsule())
                .contentShape(Rectangle())
        }
        #if os(macOS)
        .menuStyle(.borderlessButton).menuIndicator(.hidden)
        #else
        .buttonStyle(.plain)
        #endif
        .accessibilityLabel(L("Sprache")).accessibilityValue(g.language.label)
        .accessibilityIdentifier("languageMenu")
    }
}
