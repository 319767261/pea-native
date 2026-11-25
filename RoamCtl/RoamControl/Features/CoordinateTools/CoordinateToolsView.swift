import SwiftUI
import UIKit

extension CoordinateDatum {
    var shortTitle: LocalizedStringKey {
        switch self {
        case .wgs84: "WGS-84"
        case .gcj02: "GCJ-02"
        case .bd09: "BD-09"
        }
    }

    /// Where the user is likely to have copied such a number from.
    var explanation: LocalizedStringKey {
        switch self {
        case .wgs84:
            "Raw GPS, and everything outside mainland China."
        case .gcj02:
            "What Amap, Tencent and Apple Maps draw inside China."
        case .bd09:
            "Baidu's own frame, offset again from GCJ-02."
        }
    }
}

/// Paste a coordinate, see what it becomes in every datum, and send it to the map
/// in the frame MapKit actually draws with.
struct CoordinateToolsView: View {
    enum Mode: String, CaseIterable, Identifiable {
        case convert
        case measure
        case batch

        var id: String { rawValue }

        var title: LocalizedStringKey {
            switch self {
            case .convert: "Convert"
            case .measure: "Measure"
            case .batch: "Import"
            }
        }
    }

    @Environment(AppModel.self) private var appModel

    /// Hands the point back to the map and closes whatever sheet hosts this screen.
    let onShowOnMap: (LocationTarget) -> Void

    @State private var mode: Mode = .convert

    @State private var raw = ""
    @State private var inputDatum: CoordinateDatum = .gcj02
    @State private var copiedDatum: CoordinateDatum?

    @State private var pointA = ""
    @State private var pointB = ""

    @State private var batchRaw = ""
    @State private var batchDatum: CoordinateDatum = .gcj02
    @State private var batchResult: BatchImportResult?

    var body: some View {
        List {
            Section {
                Picker("Mode", selection: $mode) {
                    ForEach(Mode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
            }

            switch mode {
            case .convert:
                convertSections
            case .measure:
                measureSections
            case .batch:
                batchSections
            }
        }
        .onChange(of: raw) { _, newValue in
            guard
                let link = CoordinateToolkit.parseShareLink(newValue),
                let suggested = link.suggestedDatum,
                suggested != inputDatum
            else { return }
            inputDatum = suggested
        }
        .navigationTitle("Coordinate Tools")
        .navigationBarTitleDisplayMode(.inline)
        .alert(
            batchAlertTitle,
            isPresented: Binding(
                get: { batchResult != nil },
                set: { isPresented in
                    if !isPresented { batchResult = nil }
                }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(batchResult?.message ?? "")
        }
    }

    private var batchAlertTitle: LocalizedStringKey {
        (batchResult?.added ?? 0) > 0 ? "Imported" : "Nothing New"
    }

    // MARK: - Convert

    @ViewBuilder
    private var convertSections: some View {
        Section {
            CoordinateTextView(text: $raw, minHeight: 84)

            HStack {
                ClipboardPasteButton(text: $raw)
                Spacer()
                Button("Clear") { raw = "" }
                    .disabled(raw.isEmpty)
            }
            .font(.callout)
        } header: {
            Text("Coordinate")
        } footer: {
            Text("Decimal degrees, degrees/minutes/seconds, or a shared map link. Text around the numbers is ignored.")
        }

        Section {
            Picker("Input datum", selection: $inputDatum) {
                ForEach(CoordinateDatum.allCases) { datum in
                    Text(datum.shortTitle).tag(datum)
                }
            }
            .pickerStyle(.segmented)
        } header: {
            Text("These numbers are")
        } footer: {
            Text(inputDatum.explanation)
        }

        if let parsed = parsedInput {
            Section("Converted") {
                ForEach(CoordinateDatum.allCases) { datum in
                    convertedRow(datum, from: parsed)
                }
            }

            Section {
                Button {
                    showOnMap(parsed)
                } label: {
                    Label("Show on Map", systemImage: "map")
                }

                Button {
                    saveToFavourites(parsed)
                } label: {
                    Label("Save to Favourites", systemImage: "heart")
                }
            } footer: {
                Text("Inside China the map draws GCJ-02, so the point is converted to that frame before it is shown.")
            }
        } else if !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            Section {
                Label(
                    "No coordinate found. Check the order or paste the full share link.",
                    systemImage: "exclamationmark.triangle"
                )
                .font(.callout)
                .foregroundStyle(.secondary)
            }
        }
    }

    private func convertedRow(_ datum: CoordinateDatum, from parsed: ParsedCoordinate) -> some View {
        let converted = CoordinateToolkit.convert(
            latitude: parsed.latitude,
            longitude: parsed.longitude,
            from: inputDatum,
            to: datum
        )
        let offset = CoordinateToolkit.distance(from: parsed.coordinate, to: converted.coordinate)
        let text = CoordinateToolkit.decimalString(converted.latitude, converted.longitude)

        return Button {
            UIPasteboard.general.string = text
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            copiedDatum = datum
            Task {
                try? await Task.sleep(for: .seconds(1.5))
                if copiedDatum == datum { copiedDatum = nil }
            }
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(datum.shortTitle)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    if copiedDatum == datum {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(.green)
                    }
                    Spacer()
                    if offset >= 0.5 {
                        Text(CoordinateToolkit.distanceText(offset))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                Text(text)
                    .font(.system(.footnote, design: .monospaced))
                    .foregroundStyle(.primary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(datum.shortTitle) \(text), copy")
    }

    private var parsedInput: ParsedCoordinate? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let link = CoordinateToolkit.parseShareLink(trimmed) { return link }
        // A paste can carry several lines; this screen speaks for the first one and
        // the import tab handles the rest.
        return CoordinateToolkit.parse(trimmed).first
    }

    private func showOnMap(_ parsed: ParsedCoordinate) {
        let drawn = CoordinateToolkit.convert(
            latitude: parsed.latitude,
            longitude: parsed.longitude,
            from: inputDatum,
            to: .gcj02
        )
        let name = parsed.name ?? String(localized: "Entered Location")
        let subtitle = CoordinateToolkit.decimalString(drawn.latitude, drawn.longitude)
        onShowOnMap(
            LocationTarget(
                name: name,
                subtitle: subtitle,
                latitude: drawn.latitude,
                longitude: drawn.longitude
            )
        )
    }

    private func saveToFavourites(_ parsed: ParsedCoordinate) {
        let drawn = CoordinateToolkit.convert(
            latitude: parsed.latitude,
            longitude: parsed.longitude,
            from: inputDatum,
            to: .gcj02
        )
        guard drawn.latitude.isFinite, drawn.longitude.isFinite else { return }
        let target = LocationTarget(
            name: parsed.name ?? CoordinateToolkit.decimalString(drawn.latitude, drawn.longitude),
            subtitle: String(localized: "Converted from a coordinate"),
            latitude: drawn.latitude,
            longitude: drawn.longitude
        )
        _ = appModel.addFavourites([target])
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    // MARK: - Measure

    @ViewBuilder
    private var measureSections: some View {
        Section {
            CoordinateTextField(placeholder: "31.2304, 121.4737", text: $pointA)
        } header: {
            Text("Point A")
        } footer: {
            Text("Type or paste a coordinate. The current selection on the map can be used as either point.")
        }

        Section {
            CoordinateTextField(placeholder: "39.9087, 116.3975", text: $pointB)
        } header: {
            Text("Point B")
        }

        if let a = measuredPoint(pointA), let b = measuredPoint(pointB) {
            let distance = CoordinateToolkit.distance(from: a.coordinate, to: b.coordinate)
            let bearing = CoordinateToolkit.bearing(from: a.coordinate, to: b.coordinate)
            Section("Result") {
                LabeledContent("Straight line", value: CoordinateToolkit.distanceText(distance))
                LabeledContent("Bearing", value: bearingText(bearing))
                LabeledContent("Midpoint", value: midpointText(a, b))
            }
        } else if !pointA.isEmpty || !pointB.isEmpty {
            Section {
                Text("Both points need a coordinate.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }

        Section {
            Button {
                fillFromSelection()
            } label: {
                Label("Use Current Selection", systemImage: "scope")
            }
            .disabled(appModel.selectedTarget == nil)
        } footer: {
            Text("Fills the first empty point with the place selected on the map.")
        }
    }

    private func measuredPoint(_ text: String) -> ParsedCoordinate? {
        CoordinateToolkit.parseLine(text) ?? CoordinateToolkit.parseShareLink(text)
    }

    private func bearingText(_ bearing: Double) -> String {
        let degrees = String(format: "%.0f°", bearing)
        let compass = bearingCompass(bearing)
        return "\(degrees) · \(compass)"
    }

    private func bearingCompass(_ bearing: Double) -> String {
        switch bearing {
        case 337.5..<360, 0..<22.5: return String(localized: "North")
        case 22.5..<67.5: return String(localized: "North-east")
        case 67.5..<112.5: return String(localized: "East")
        case 112.5..<157.5: return String(localized: "South-east")
        case 157.5..<202.5: return String(localized: "South")
        case 202.5..<247.5: return String(localized: "South-west")
        case 247.5..<292.5: return String(localized: "West")
        default: return String(localized: "North-west")
        }
    }

    private func midpointText(_ a: ParsedCoordinate, _ b: ParsedCoordinate) -> String {
        let latitude = (a.latitude + b.latitude) / 2
        let longitude = (a.longitude + b.longitude) / 2
        return CoordinateToolkit.decimalString(latitude, longitude)
    }

    private func fillFromSelection() {
        guard let target = appModel.selectedTarget else { return }
        let text = CoordinateToolkit.decimalString(target.latitude, target.longitude)
        if pointA.trimmingCharacters(in: .whitespaces).isEmpty {
            pointA = text
        } else if pointB.trimmingCharacters(in: .whitespaces).isEmpty {
            pointB = text
        } else {
            pointA = pointB
            pointB = text
        }
    }

    // MARK: - Batch

    @ViewBuilder
    private var batchSections: some View {
        Section {
            CoordinateTextView(text: $batchRaw, minHeight: 130)

            HStack {
                ClipboardPasteButton(text: $batchRaw)
                Spacer()
                Button("Clear") { batchRaw = "" }
                    .disabled(batchRaw.isEmpty)
            }
            .font(.callout)
        } header: {
            Text("List")
        } footer: {
            Text("One place per line: name, latitude, longitude. The name is optional and tabs work as well as commas.")
        }

        Section {
            Picker("Input datum", selection: $batchDatum) {
                ForEach(CoordinateDatum.allCases) { datum in
                    Text(datum.shortTitle).tag(datum)
                }
            }
            .pickerStyle(.segmented)
        } header: {
            Text("These numbers are")
        } footer: {
            Text(batchDatum.explanation)
        }

        let items = batchItems
        if items.isEmpty {
            if !batchRaw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Section {
                    Text("No coordinate found in this list.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
        } else {
            Section("Preview") {
                // Index-based so the row number and the identity come from one value.
                ForEach(0..<min(20, items.count), id: \.self) { index in
                    let item = items[index]
                    HStack(spacing: 10) {
                        Text(String(index + 1))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .frame(width: 22, alignment: .trailing)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.name ?? String(localized: "Unnamed"))
                                .font(.callout)
                                .lineLimit(1)
                            Text(CoordinateToolkit.decimalString(item.latitude, item.longitude))
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                if items.count > 20 {
                    Text("and \(items.count - 20) more")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section {
                Button {
                    importBatch(items)
                } label: {
                    Label("Import \(items.count) Places", systemImage: "square.and.arrow.down")
                }
            }
        }
    }

    private var batchItems: [ParsedCoordinate] {
        CoordinateToolkit.parse(batchRaw)
    }

    private func importBatch(_ items: [ParsedCoordinate]) {
        let targets = items.compactMap { item -> LocationTarget? in
            let drawn = CoordinateToolkit.convert(
                latitude: item.latitude,
                longitude: item.longitude,
                from: batchDatum,
                to: .gcj02
            )
            guard drawn.latitude.isFinite, drawn.longitude.isFinite else { return nil }
            return LocationTarget(
                name: item.name ?? CoordinateToolkit.decimalString(drawn.latitude, drawn.longitude),
                subtitle: String(localized: "Imported from a coordinate"),
                latitude: drawn.latitude,
                longitude: drawn.longitude
            )
        }

        let added = appModel.addFavourites(targets)
        let skipped = targets.count - added
        let message: String
        if added == 0 {
            message = String(localized: "Every place in this list was already saved.")
        } else if skipped > 0 {
            message = String(
                format: String(localized: "%lld added, %lld already saved."),
                added,
                skipped
            )
        } else {
            message = String(format: String(localized: "%lld added to favourites."), added)
        }
        batchResult = BatchImportResult(added: added, message: message)
        UINotificationFeedbackGenerator().notificationOccurred(added > 0 ? .success : .warning)
    }
}

struct BatchImportResult: Identifiable {
    let added: Int
    let message: String
    let id = UUID()
}

/// A monospaced editor that reads as a field rather than as a page of text.
private struct CoordinateTextView: View {
    @Binding var text: String
    let minHeight: CGFloat

    var body: some View {
        TextEditor(text: $text)
            .font(.system(.callout, design: .monospaced))
            .frame(minHeight: minHeight)
            .scrollContentBackground(.hidden)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .padding(8)
            .background(
                Color(uiColor: .tertiarySystemFill),
                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
            )
    }
}

private struct CoordinateTextField: View {
    /// Example text rather than a label, so it shows the expected shape of input.
    let placeholder: String
    @Binding var text: String

    var body: some View {
        HStack(spacing: 8) {
            TextField(placeholder, text: $text)
                .font(.system(.callout, design: .monospaced))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.numbersAndPunctuation)

            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear")
            }

            Button {
                if let pasted = UIPasteboard.general.string {
                    text = pasted.trimmingCharacters(in: .whitespacesAndNewlines)
                }
            } label: {
                Image(systemName: "doc.on.clipboard")
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Paste")
        }
    }
}

private struct ClipboardPasteButton: View {
    @Binding var text: String

    var body: some View {
        Button {
            if let pasted = UIPasteboard.general.string {
                text = pasted
            }
        } label: {
            Label("Paste", systemImage: "doc.on.clipboard")
        }
    }
}
