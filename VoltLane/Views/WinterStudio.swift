import SwiftUI

struct WinterStudio: View {
    @EnvironmentObject private var g: Garage
    var body: some View {
        VStack(alignment:.leading,spacing:9) {
            HStack(spacing:11) {
                Image(systemName:"snowflake")
                    .font(.sf(19,.medium)).foregroundStyle(Color(hex:"AAE8FC"))
                    .frame(width:38,height:38).background(.white.opacity(0.065),in:Circle())
                Text(L("Santa-Modus")).font(.sf(16,.semibold))
                Spacer()
                if g.observedWinter == true {
                    Label(L("Aktiv im Auto"),systemImage:"checkmark.circle.fill")
                        .foregroundStyle(g.color).font(.sf(12,.medium))
                }
            }
            Picker(L("Santa-Modus"),selection:$g.winterPreference) {
                ForEach(WinterMode.allCases,id:\.self) { mode in Text(mode.title).tag(mode) }
            }
            .labelsHidden().pickerStyle(.segmented).accessibilityIdentifier("winter.mode")
            Text(g.winterPreference == .preview
                 ? L("Tippe auf den Schlitten für einen Sternenregen. Die Vorschau verändert nur VoltLane.")
                 : L("Der Schlitten erscheint, wenn Tesla den Santa-Modus meldet. Bei fehlendem Signal bleibt das Auto sichtbar."))
                .font(.sf(12,.medium)).foregroundStyle(Color.textSoft)
                .fixedSize(horizontal:false,vertical:true)
        }
        .padding(14).background(.white.opacity(0.045),in:RoundedRectangle(cornerRadius:20,style:.continuous))
    }
}
