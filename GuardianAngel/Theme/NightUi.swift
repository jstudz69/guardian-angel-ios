import MapKit
import SwiftUI
import UIKit

struct NightKicker: View {
    var text: String
    var color: Color = Theme.faint

    var body: some View {
        Text(text)
            .font(TypeScale.kicker)
            .tracking(1.3)
            .textCase(.uppercase)
            .foregroundStyle(color)
    }
}

struct NightButton: View {
    var label: String
    var variant: Variant = .solid
    var enabled: Bool = true
    var action: () -> Void

    enum Variant { case solid, ghost }

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 14, weight: .semibold))
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .frame(maxWidth: variant == .solid ? .infinity : nil)
                .background(variant == .solid ? Theme.lime : Color.clear)
                .foregroundStyle(variant == .solid ? Theme.bg : Theme.lime)
                .overlay {
                    if variant == .ghost {
                        Rectangle().stroke(Theme.hairlineStrong, lineWidth: 1)
                    }
                }
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.4)
    }
}

struct NightChip: View {
    var label: String
    var on: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .tracking(0.8)
                .textCase(.uppercase)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .foregroundStyle(on ? Theme.lime : Theme.muted)
                .background(on ? Theme.lime.opacity(0.12) : Theme.text.opacity(0.05))
                .overlay {
                    RoundedRectangle(cornerRadius: 4)
                        .stroke(on ? Theme.lime : Theme.text.opacity(0.12), lineWidth: 1)
                }
                .clipShape(RoundedRectangle(cornerRadius: 4))
        }
        .buttonStyle(.plain)
    }
}

struct ProtocolSection<Content: View>: View {
    var title: String
    var trailing: String = ""
    var trailingColor: Color = Theme.muted
    var startsOpen: Bool = true
    @ViewBuilder var content: () -> Content

    @State private var open: Bool

    init(title: String, trailing: String = "", trailingColor: Color = Theme.muted, startsOpen: Bool = true, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.trailing = trailing
        self.trailingColor = trailingColor
        self.startsOpen = startsOpen
        self.content = content
        _open = State(initialValue: startsOpen)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                withAnimation(.easeInOut(duration: 0.18)) { open.toggle() }
            } label: {
                HStack(alignment: .center, spacing: 8) {
                    Text(title)
                        .font(TypeScale.kicker)
                        .tracking(1.6)
                        .textCase(.uppercase)
                        .foregroundStyle(Theme.muted)
                    Spacer(minLength: 8)
                    if !trailing.isEmpty {
                        Text(trailing)
                            .font(TypeScale.kicker)
                            .tracking(1.2)
                            .textCase(.uppercase)
                            .foregroundStyle(trailingColor)
                    }
                    Image(systemName: open ? "chevron.up" : "chevron.down")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.muted)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if open {
                content()
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .instrumentCard()
    }
}

struct InstrumentToggle: View {
    var title: String
    var detail: String
    var systemImage: String
    var tint: Color = Theme.lime
    @Binding var isOn: Bool

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 32, height: 32)
                .background(Theme.fill)
                .clipShape(RoundedRectangle(cornerRadius: 6))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Theme.text)
                Text(detail)
                    .font(TypeScale.bodySm)
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Toggle("", isOn: $isOn)
                .labelsHidden()
                .tint(Theme.lime)
        }
        .padding(12)
        .background(Theme.bg.opacity(0.45))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }
}

extension View {
    func instrumentCard() -> some View {
        background(Theme.bgRaised)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay {
                RoundedRectangle(cornerRadius: 8)
                    .stroke(Theme.hairline, lineWidth: 1)
            }
    }
}

struct StatusBadge: View {
    var text: String
    var color: Color

    var body: some View {
        Text(text)
            .font(.system(size: 9, weight: .semibold, design: .monospaced))
            .tracking(0.6)
            .textCase(.uppercase)
            .foregroundStyle(color)
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(color.opacity(0.16))
            .clipShape(RoundedRectangle(cornerRadius: 3))
    }
}

struct Hairline: View {
    var body: some View {
        Rectangle().fill(Theme.hairline).frame(height: 1)
    }
}

struct NightMeter: View {
    var pct: Double
    var color: Color = Theme.lime

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Rectangle().fill(Theme.fillTrack)
                Rectangle()
                    .fill(color)
                    .frame(width: geo.size.width * min(1, max(0, pct / 100)))
            }
        }
        .frame(height: 5)
    }
}

struct NightSegments: View {
    var filled: Int
    var total: Int = 10
    var overflow = false

    var body: some View {
        HStack(spacing: 3) {
            ForEach(0 ..< total, id: \.self) { index in
                Rectangle()
                    .fill(barColor(index))
            }
        }
        .frame(height: 9)
    }

    private func barColor(_ index: Int) -> Color {
        if overflow, index == total - 1 { return Theme.coral }
        if index < filled - 1 { return Theme.lime }
        if index == filled - 1, filled > 0 { return Theme.amber }
        return Theme.text.opacity(0.08)
    }
}

struct NightAction: View {
    var label: String
    var solid = true
    var enabled = true
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(TypeScale.kicker)
                .tracking(0.8)
                .textCase(.uppercase)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(solid ? Theme.lime : Color.clear)
                .foregroundStyle(solid ? Theme.bg : Theme.text.opacity(0.85))
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay {
                    if !solid {
                        RoundedRectangle(cornerRadius: 6).stroke(Theme.hairlineStrong, lineWidth: 1)
                    }
                }
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.4)
    }
}

enum NightUrgency {
    case high, mid, low, alert

    var mark: String {
        switch self {
        case .high, .alert: "▲"
        case .mid: "●"
        case .low: "—"
        }
    }

    var color: Color {
        switch self {
        case .high: Theme.lime
        case .mid: Theme.amber
        case .low: Theme.quiet
        case .alert: Theme.coral
        }
    }
}

struct NightSignalRow: View {
    var urgency: NightUrgency
    var name: String
    var detail: String
    var value: String
    var delta: String
    var highlight = false
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(alignment: .center, spacing: 14) {
                Text(urgency.mark)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(urgency.color)
                    .frame(width: 18)
                VStack(alignment: .leading, spacing: 3) {
                    Text(name)
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(Theme.text)
                    Text(detail)
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.muted)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 3) {
                    Text(value)
                        .font(.system(size: 19, weight: .medium))
                        .foregroundStyle(valueColor)
                    Text(delta)
                        .font(TypeScale.kicker)
                        .foregroundStyle(Theme.dim)
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .background(highlight ? (urgency == .alert ? Theme.coral.opacity(0.08) : Theme.urgentFill) : Color.clear)
            .overlay(alignment: .leading) {
                if highlight {
                    Rectangle().fill(urgency == .alert ? Theme.coral : Theme.lime).frame(width: 3)
                }
            }
            .overlay(alignment: .top) { Rectangle().fill(Theme.hairline).frame(height: 1) }
        }
        .buttonStyle(.plain)
    }

    private var valueColor: Color {
        if urgency == .alert { return Theme.coral }
        if highlight || urgency == .high { return Theme.lime }
        if urgency == .mid { return Theme.amber }
        return Theme.text
    }
}

struct NightField: View {
    var title: String
    @Binding var text: String
    var keyboard: UIKeyboardType = .default
    var secure: Bool = false

    var body: some View {
        Group {
            if secure {
                SecureField(title, text: $text)
            } else {
                TextField(title, text: $text)
                    .keyboardType(keyboard)
                    .textInputAutocapitalization(keyboard == .emailAddress ? .never : .sentences)
            }
        }
        .padding(14)
        .background(Theme.fill)
        .foregroundStyle(Theme.text)
        .tint(Theme.lime)
    }
}

struct AddressField: View {
    var title: String
    @Binding var text: String

    @State private var completer = AddressCompleter()
    @State private var suppress = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            TextField(title, text: $text)
                .padding(14)
                .background(Theme.fill)
                .foregroundStyle(Theme.text)
                .tint(Theme.lime)
                .onChange(of: text) { _, newValue in
                    if suppress {
                        suppress = false
                        return
                    }
                    completer.update(newValue)
                }
            if text.count >= 2 {
                ForEach(completer.results, id: \.line) { result in
                    Button {
                        Task { await choose(result) }
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(result.title)
                                .font(.system(size: 14))
                                .foregroundStyle(Theme.text)
                            if !result.subtitle.isEmpty {
                                Text(result.subtitle)
                                    .font(.system(size: 12))
                                    .foregroundStyle(Theme.muted)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(Theme.fill)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .task {
            if let fix = await TravelOrigin.shared.currentFix() {
                completer.bias(around: fix.coordinate)
            }
        }
    }

    private func choose(_ result: MKLocalSearchCompletion) async {
        let request = MKLocalSearch.Request(completion: result)
        var resolved = result.line
        if let item = try? await MKLocalSearch(request: request).start().mapItems.first {
            let line = AddressField.line(item)
            if !line.isEmpty { resolved = line }
        }
        completer.results = []
        guard text != resolved else { return }
        suppress = true
        text = resolved
    }

    private static func line(_ item: MKMapItem) -> String {
        let place = item.placemark
        let street = [place.subThoroughfare, place.thoroughfare].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ")
        let city = [place.locality, place.administrativeArea, place.postalCode].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ")
        let parts = [street.isEmpty ? place.name : street, city].compactMap { $0 }.filter { !$0.isEmpty }
        if !parts.isEmpty { return parts.joined(separator: ", ") }
        return place.title ?? item.name ?? ""
    }
}

@MainActor
@Observable
final class AddressCompleter: NSObject, MKLocalSearchCompleterDelegate {
    var results: [MKLocalSearchCompletion] = []
    private let completer = MKLocalSearchCompleter()

    override init() {
        super.init()
        completer.delegate = self
        completer.resultTypes = .address
    }

    func update(_ query: String) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else {
            results = []
            completer.queryFragment = ""
            return
        }
        completer.queryFragment = trimmed
    }

    func bias(around coordinate: CLLocationCoordinate2D) {
        completer.region = MKCoordinateRegion(
            center: coordinate,
            latitudinalMeters: 40_000,
            longitudinalMeters: 40_000
        )
    }

    nonisolated func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        let found = Array(completer.results.prefix(5))
        Task { @MainActor in
            self.results = found
        }
    }

    nonisolated func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {
        Task { @MainActor in
            self.results = []
        }
    }
}

private extension MKLocalSearchCompletion {
    var line: String {
        subtitle.isEmpty ? title : "\(title), \(subtitle)"
    }
}

struct NightChipRow<T: Hashable>: View {
    var items: [(T, String)]
    var selected: T?
    var onSelect: (T) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            chipLine(Array(items.prefix(4)))
            if items.count > 4 {
                chipLine(Array(items.suffix(from: 4)))
            }
        }
    }

    private func chipLine(_ line: [(T, String)]) -> some View {
        HStack(spacing: 8) {
            ForEach(Array(line.enumerated()), id: \.offset) { _, item in
                NightChip(label: item.1, on: selected == item.0) { onSelect(item.0) }
            }
        }
    }
}

struct NightWeekdays: View {
    @Binding var selected: Set<Int>
    private let names = ["S", "M", "T", "W", "T", "F", "S"]

    var body: some View {
        HStack(spacing: 4) {
            ForEach(0 ..< 7, id: \.self) { day in
                let on = selected.contains(day)
                Button {
                    if on { selected.remove(day) } else { selected.insert(day) }
                } label: {
                    Text(names[day])
                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                        .foregroundStyle(on ? Theme.bg : Theme.muted)
                        .frame(maxWidth: .infinity)
                        .frame(height: 48)
                        .background(on ? Theme.lime : Theme.fill)
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                }
                .buttonStyle(.plain)
            }
        }
    }
}

struct NightDateField: View {
    var title: String
    @Binding var date: Date
    var displayed: DatePickerComponents = .date
    var enabled: Binding<Bool>? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                NightKicker(text: title, color: Theme.faint)
                Spacer()
                if let enabled {
                    Toggle("", isOn: enabled)
                        .labelsHidden()
                        .tint(Theme.lime)
                }
            }
            if enabled?.wrappedValue != false {
                DatePicker(title, selection: $date, displayedComponents: displayed)
                    .datePickerStyle(.compact)
                    .labelsHidden()
                    .colorScheme(.dark)
                    .tint(Theme.lime)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.fill)
            }
        }
    }
}
