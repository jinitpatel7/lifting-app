import SwiftUI

// Form pieces shared by the routine, schedule, library and progression sheets.

/// A sheet page: cards on the panel background instead of a grouped list.
struct RoutinePage<Content: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12, content: content)
                .padding(16).frame(maxWidth: 590).frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Palette.background.ignoresSafeArea())
        .foregroundStyle(Palette.text).tint(Palette.accent).font(.body)
        .disclosureGroupStyle(RoutineDisclosure())
        .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
    }
}

/// A full-width header that opens in place.
struct RoutineDisclosure: DisclosureGroupStyle {
    @Environment(\.accessibilityReduceMotion) private var calm

    func makeBody(configuration: Configuration) -> some View {
        let open = configuration.isExpanded
        return VStack(alignment: .leading, spacing: 10) {
            Button { withAnimation(calm ? nil : .easeOut(duration: 0.2)) { configuration.isExpanded.toggle() } } label: {
                HStack(spacing: 8) {
                    configuration.label.multilineTextAlignment(.leading)
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.down").font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.muted)
                        .rotationEffect(.degrees(open ? 180 : 0)).accessibilityHidden(true)
                }
                .font(.subheadline.weight(.semibold)).foregroundStyle(Palette.text)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityValue(open ? "Expanded" : "Collapsed")
            if open { configuration.content.disclosureGroupStyle(RoutineDisclosure()) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct RoutineFieldBox: ViewModifier {
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: panelRadius)
        content.padding(.horizontal, 10).padding(.vertical, 8).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .background(Palette.soft, in: shape).overlay { shape.strokeBorder(Palette.border).allowsHitTesting(false) }
            .contentShape(Rectangle())
    }
}

private struct RoutineFieldLabel: View {
    let text: String
    var body: some View { Text(text).font(.caption.weight(.semibold)).foregroundStyle(Palette.muted).accessibilityHidden(true) }
}

struct RoutineField: View {
    let label: String
    @Binding var text: String
    var spoken: String? = nil
    var prompt = ""
    var keyboard: UIKeyboardType = .default
    var multiline = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            RoutineFieldLabel(text: label)
            TextField(prompt, text: $text, axis: multiline ? .vertical : .horizontal)
                .keyboardType(keyboard).font(.callout).foregroundStyle(Palette.ink)
                .accessibilityLabel(spoken ?? label).modifier(RoutineFieldBox())
        }
    }
}

/// A labelled menu.
struct RoutineChoice<Value: Hashable>: View {
    let label: String
    @Binding var selection: Value
    let options: [(value: Value, title: String)]

    var body: some View {
        let current = options.first { $0.value == selection }?.title ?? options.first?.title ?? ""
        VStack(alignment: .leading, spacing: 4) {
            RoutineFieldLabel(text: label)
            Menu {
                Picker(label, selection: $selection) { ForEach(options.indices, id: \.self) { Text(options[$0].title).tag(options[$0].value) } }
            } label: {
                HStack(spacing: 6) {
                    Text(current).font(.callout).foregroundStyle(Palette.ink).multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.muted)
                }
                .modifier(RoutineFieldBox())
            }
            .buttonStyle(.plain).accessibilityLabel(label).accessibilityValue(current)
        }
    }
}

struct RoutineDateField: View {
    let label: String
    @Binding var date: Date
    var range: ClosedRange<Date>? = nil

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack { RoutineFieldLabel(text: label); Spacer(minLength: 8); picker }
            VStack(alignment: .leading, spacing: 4) { RoutineFieldLabel(text: label); picker }
        }
        .frame(minHeight: 44)
    }

    @ViewBuilder private var picker: some View {
        if let range { DatePicker(label, selection: $date, in: range, displayedComponents: .date).labelsHidden() }
        else { DatePicker(label, selection: $date, displayedComponents: .date).labelsHidden() }
    }
}

struct RoutineStepper: View {
    let label: String
    let value: Binding<Int>
    let range: ClosedRange<Int>

    var body: some View {
        Stepper(value: value, in: range) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(label).font(.subheadline).foregroundStyle(Palette.text)
                Text("\(value.wrappedValue)").font(.headline).foregroundStyle(Palette.ink).monospacedDigit()
            }
        }
        .frame(minHeight: 44)
    }
}

/// Fields side by side, or stacked at the accessibility text sizes.
struct RoutineColumns<Content: View>: View {
    var count = 2
    @ViewBuilder let content: () -> Content
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 10, alignment: .bottom), count: size.isAccessibilitySize ? 1 : count)
        LazyVGrid(columns: columns, alignment: .leading, spacing: 10, content: content)
    }
}

/// A chip that turns on and off.
struct RoutineChip: View {
    let label: String
    let on: Bool
    var tint = Palette.action
    let toggle: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: panelRadius)
        Button(action: toggle) {
            Text(label).font(.footnote.weight(.semibold)).foregroundStyle(on ? .white : Palette.text)
                .padding(.horizontal, 11).padding(.vertical, 6).frame(minHeight: 44)
                .background(on ? tint : Palette.soft, in: shape)
                .overlay { shape.strokeBorder(on ? .clear : Palette.border).allowsHitTesting(false) }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// A quiet text button for removing or ending something.
struct RoutineQuietButton: ButtonStyle {
    var tint = Palette.red

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.footnote.weight(.semibold)).foregroundStyle(tint.opacity(configuration.isPressed ? 0.6 : 1))
            .frame(minHeight: 44).contentShape(Rectangle())
    }
}

struct RoutineProblem: View {
    let text: String?
    var body: some View {
        if let text { Text(text).font(.footnote.weight(.semibold)).foregroundStyle(Palette.red).fixedSize(horizontal: false, vertical: true) }
    }
}

struct RoutineRule: View {
    var body: some View { Rectangle().fill(Palette.border).frame(height: 1).accessibilityHidden(true) }
}

extension TrainingModel {
    /// The message to show in a sheet when a save fails. Clears it so the app's own alert doesn't repeat it.
    func routineProblem(unless saved: Bool) -> String? {
        if saved { return nil }
        defer { storageError = nil }
        return storageError ?? "Setline couldn’t save your change."
    }
}

extension Binding {
    /// Follows an element by its id, so a field that outlives its row can't read a missing index.
    func routineElement<Element: Identifiable>(_ element: Element) -> Binding<Element> where Value == [Element] {
        Binding<Element>(get: { wrappedValue.first { $0.id == element.id } ?? element }, set: { value in
            if let index = wrappedValue.firstIndex(where: { $0.id == element.id }) { wrappedValue[index] = value }
        })
    }
}
