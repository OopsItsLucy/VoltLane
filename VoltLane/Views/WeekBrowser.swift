import SwiftUI

struct WeekBrowser: View {
    let history: MileageWeeks
    @Binding var visible: String?
    @ViewState private var selected: String?
    @EnvironmentObject private var g: Garage
    @Environment(\.accessibilityReduceMotion) private var reduce
    private var animation: Animation? { reduce || g.look.reduce ? nil : .snappy(duration: 0.30) }
    private var index: Int { history.index(visible) }
    private var week: MileageWeek { history.weeks[index] }
    private var prefix: String { history.calendarMode ? "week." : "range." }
    private var heading: String {
        switch history.rollingDays {
        case 7: return L("7 T")
        case 14: return L("14 T")
        case 30: return L("30 T")
        default: return L("KW {0}",week.number)
        }
    }
    private var page: Binding<String?> {
        Binding(get: { week.id }, set: { id in
            if let id, history.weeks.contains(where: { $0.id == id }), id != visible { visible = id }
        })
    }

    var body: some View {
        VStack(spacing: 14) {
            navigation
            selectedDay
            // A native, horizontal scroll region leaves vertical swipes with
            // the surrounding journey list. A tap selects just one day.
            ScrollView(.horizontal) {
                LazyHStack(spacing: 0) {
                    ForEach(history.weeks) { entry in
                        Group {
                            if entry.days.count == 7 {
                                WeekBars(week: entry, selected: $selected, prefix: prefix)
                            } else {
                                DistanceBars(entries: entry.days, selection: Binding(
                                    get: { entry.selected(selected)?.id },
                                    set: { selected = $0 }
                                )).padding(.vertical, 4)
                            }
                        }
                        .containerRelativeFrame(.horizontal)
                        .id(entry.id)
                    }
                }.scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .scrollPosition(id: page, anchor: .center)
            .defaultScrollAnchor(.trailing)
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            .frame(height: 158)
            .accessibilityIdentifier(prefix + "pages")
            .accessibilityHint(history.calendarMode ? L("Wische nach rechts für ältere Wochen und nach links für neuere.") : L("Wische nach rechts zum vorherigen Zeitraum und nach links zum nächsten."))
            .accessibilityScrollAction { edge in
                switch edge {
                case .leading: shift(-1)
                case .trailing: shift(1)
                default: break
                }
            }
            if history.weeks.count > 1 { position }
            Figures([
                (history.calendarMode ? L("Wochenbilanz") : L("Im Zeitraum"), amount(week.total, "km", 1)),
                (L("Ø je Eintrag"), amount(week.mean, "km", 1)),
                (L("Größte Strecke"), amount(week.maximum, "km", 1)),
            ])
            if week.distances.count < week.elapsed {
                Hint(L("{0} von {1} Tagen erfasst. Fehlende Tage bleiben offen.", week.distances.count, week.elapsed),
                     "info.circle")
            }
        }
        .onAppear {
            if visible == nil || !history.weeks.contains(where: { $0.id == visible }) { visible = history.latest }
        }
        .onChange(of: history.latest) { old, new in
            if visible == old || !history.weeks.contains(where: { $0.id == visible }) { visible = new }
        }
        .onChange(of: visible) { _, _ in selected = nil }
        #if os(macOS)
        .onMoveCommand { command in
            if command == .left { shift(-1) }
            if command == .right { shift(1) }
        }
        #endif
    }

    private func move(_ target: String) {
        withAnimation(animation) {
            visible = target
            selected = nil
        }
    }
    private func shift(_ step: Int) {
        guard let next = history.adjacent(visible, by: step) else { return }
        move(next)
    }
    private var navigation: some View {
        HStack(spacing: 6) {
            arrow(-1)
            VStack(spacing: 3) {
                Text(heading).font(.sf(12, .semibold)).foregroundStyle(g.color)
                Text(week.rangeLabel(g.language.locale)).font(.sf(16, .semibold))
                    .monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                    .accessibilityIdentifier(prefix + "range")
            }.frame(maxWidth: .infinity)
            arrow(1)
        }
    }
    private func arrow(_ step: Int) -> some View {
        let back = step < 0
        let enabled = history.adjacent(visible, by: step) != nil
        let label = history.calendarMode ? (back ? L("Vorherige Woche") : L("Nächste Woche"))
            : (back ? L("Vorheriger Zeitraum") : L("Nächster Zeitraum"))
        return CircleTool(back ? "chevron.left" : "chevron.right", label, size: 44) {
            shift(step)
        }
        .disabled(!enabled).opacity(enabled ? 1 : 0.27)
        .accessibilityIdentifier(prefix + (back ? "older" : "newer"))
    }
    private var selectedDay: some View {
        let day = week.selected(selected)
        return HStack(alignment: .firstTextBaseline, spacing: 7) {
            Text(day?.date == week.today ? L("Heute") : shortDate(day?.id ?? ""))
                .font(.sf(15, .medium)).foregroundStyle(Color.textSoft)
                .lineLimit(1).minimumScaleFactor(0.74).accessibilityIdentifier(prefix + "date")
            Spacer(minLength: 4)
            Text(day?.km == nil ? L("Kein Eintrag") : amount(day?.km, "km", 1))
                .font(.numerals(22, .medium)).lineLimit(1).minimumScaleFactor(0.72)
                .contentTransition(.numericText()).accessibilityIdentifier(prefix + "distance")
        }
    }
    private var position: some View {
        let n = history.weeks.count
        let left = max(0, min(index - 3, n - 7))
        return HStack(spacing: 8) {
            HStack(spacing: 5) {
                ForEach(left..<min(left + 7, n), id: \.self) { i in
                    Capsule()
                        .fill(i == index ? g.color : Color.white.opacity(0.2))
                        .frame(width: i == index ? 17 : 5, height: 5)
                }
            }
            .animation(animation, value: index)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(history.calendarMode ? L("Woche {0} von {1}", index + 1, n) : L("Zeitraum {0} von {1}", index + 1, n))
            Spacer(minLength: 4)
            Button { move(history.latest) } label: {
                Label(history.calendarMode ? L("Diese Woche") : L("Heute"), systemImage: week.isCurrent ? "calendar" : "arrow.uturn.forward")
                    .font(.sf(13, .medium)).lineLimit(1).minimumScaleFactor(0.72)
                    .foregroundStyle(week.isCurrent ? Color.textSoft : g.color)
                    .frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(week.isCurrent)
            .accessibilityIdentifier(prefix + "today")
        }.padding(.vertical, -6)
    }
}

private struct WeekBars: View {
    let week: MileageWeek
    @Binding var selected: String?
    let prefix: String
    @EnvironmentObject private var g: Garage
    @Environment(\.accessibilityReduceMotion) private var reduce

    var body: some View {
        let active = week.selected(selected)?.id
        let ceiling = max(1, week.maximum ?? 0)
        return ZStack(alignment: .top) {
            VStack(spacing: 0) {
                ForEach(0..<4, id: \.self) { row in
                    Rectangle().fill(.white.opacity(row == 3 ? 0.15 : 0.065)).frame(height: 1)
                    if row != 3 { Spacer(minLength: 0) }
                }
            }.frame(height: 108).allowsHitTesting(false)
            HStack(alignment: .top, spacing: 0) {
                ForEach(week.days) { day in
                    column(day, selected: day.id == active, ceiling: ceiling)
                }
            }
        }
    }
    private func column(_ day: PlotDay, selected active: Bool, ceiling: Double) -> some View {
        let future = day.date > week.today
        let color = active ? g.color : g.color.opacity(0.46)
        return Button {
            withAnimation(reduce || g.look.reduce ? nil : .snappy(duration: 0.20)) {
                selected = day.id
            }
        } label: {
            VStack(spacing: 6) {
                ZStack(alignment: .bottom) {
                    if let km = day.km {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(LinearGradient(colors: [color, color.opacity(0.54)], startPoint: .top, endPoint: .bottom))
                            .frame(width: 23, height: max(3, 108 * km / ceiling))
                    } else if !future {
                        Capsule().fill(Color.textSoft.opacity(0.6)).frame(width: 11, height: 1.5)
                            .offset(y: -5)
                    }
                }.frame(height: 108, alignment: .bottom)
                VStack(spacing: 3) {
                    Text(day.label).font(.sf(11, .medium)).foregroundStyle(Color.textSoft)
                    Text(day.day).font(.numerals(13, .semibold))
                        .foregroundStyle(active ? Color.black : Color.white)
                        .frame(width: 24,height: 24)
                        .background(active ? g.color : .clear, in: Circle())
                }.opacity(future ? 0.35 : 1)
            }.frame(maxWidth: .infinity).contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(future)
        .accessibilityLabel(shortDate(day.id))
        .accessibilityValue(future ? L("Noch ausstehend") : day.km == nil ? L("Keine Daten") : amount(day.km,"km",1))
        .accessibilityAddTraits(active ? .isSelected : [])
        .accessibilityIdentifier(prefix + "day." + day.id)
    }
}
