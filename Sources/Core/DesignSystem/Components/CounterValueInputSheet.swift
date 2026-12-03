import SwiftUI

/// Компактный лист точного ввода значения для привычки-счётчика.
@MainActor
struct CounterValueInputSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @FocusState private var isInputFocused: Bool

    @State private var textValue: String

    let title: String
    let subtitle: String
    let currentValue: Int
    let targetValue: Int
    let unit: String
    let accentColor: Color
    let onCommit: (Int) -> Void

    private static let minValue = 0
    private static let maxValue = 9_999

    init(
        title: String,
        subtitle: String,
        currentValue: Int,
        targetValue: Int,
        unit: String,
        accentColor: Color,
        onCommit: @escaping (Int) -> Void
    ) {
        let clampedInitial = Self.clamp(currentValue)
        self.title = title
        self.subtitle = subtitle
        self.currentValue = clampedInitial
        self.targetValue = max(1, Self.clamp(targetValue))
        self.unit = unit
        self.accentColor = accentColor
        self.onCommit = onCommit
        _textValue = State(initialValue: String(clampedInitial))
    }

    private var surface: AppSurfacePalette {
        AppSurfacePalette.resolve(colorScheme: colorScheme)
    }

    private var parsedValue: Int {
        let digitsOnly = textValue.filter(\.isNumber)
        guard !digitsOnly.isEmpty, let numeric = Int(digitsOnly) else {
            return Self.minValue
        }
        return Self.clamp(numeric)
    }

    private var goalCaption: String {
        let trimmedUnit = unit.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedUnit.isEmpty {
            return "Цель: \(targetValue)"
        }
        return "\(trimmedUnit) · цель \(targetValue)"
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                headerRow
                numericInputCard
                quickDeltaRow
                quickActionRow
                saveButton
            }
            .padding(.horizontal, 20)
            .padding(.top, 20)
            .padding(.bottom, 16)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(surface.canvas.ignoresSafeArea())
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Готово") {
                    isInputFocused = false
                }
                .font(.system(.body, design: .rounded, weight: .semibold))
                .foregroundStyle(accentColor)
            }
        }
        .onChange(of: textValue) { _, newValue in
            sanitizeInput(newValue)
        }
        .task {
            try? await Task.sleep(for: .milliseconds(150))
            isInputFocused = true
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(surface.canvas)
        .presentationCornerRadius(28)
    }

    // MARK: - Subviews

    private var headerRow: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(.headline, design: .rounded, weight: .bold))
                    .foregroundStyle(surface.primaryText)
                    .lineLimit(1)

                if !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(.footnote, design: .rounded, weight: .medium))
                        .foregroundStyle(surface.secondaryText)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 8)

            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(surface.secondaryText)
                    .frame(width: 30, height: 30)
                    .background(
                        Circle()
                            .fill(surface.secondarySurface)
                    )
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Закрыть")
        }
    }

    private var numericInputCard: some View {
        VStack(spacing: 6) {
            TextField("0", text: $textValue)
                .keyboardType(.numberPad)
                .focused($isInputFocused)
                .multilineTextAlignment(.center)
                .font(.system(size: 38, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(surface.primaryText)
                .tint(accentColor)
                .accessibilityLabel("Значение счётчика")

            Text(goalCaption)
                .font(.system(.footnote, design: .rounded, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(surface.secondaryText)
        }
        .padding(.vertical, 18)
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(surface.surface)
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .stroke(
                            isInputFocused ? accentColor.opacity(0.45) : surface.divider,
                            lineWidth: isInputFocused ? 1.5 : 1
                        )
                )
        )
        .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .onTapGesture {
            isInputFocused = true
        }
    }

    private var quickDeltaRow: some View {
        HStack(spacing: 8) {
            deltaButton(delta: -1, label: "−1", isDisabled: parsedValue <= Self.minValue)
            deltaButton(delta: 1, label: "+1", isDisabled: parsedValue >= Self.maxValue)
            deltaButton(delta: 5, label: "+5", isDisabled: parsedValue >= Self.maxValue)
            deltaButton(delta: 10, label: "+10", isDisabled: parsedValue >= Self.maxValue)
        }
    }

    private func deltaButton(delta: Int, label: String, isDisabled: Bool) -> some View {
        Button {
            applyValue(parsedValue + delta)
        } label: {
            Text(label)
                .font(.system(.subheadline, design: .rounded, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(isDisabled ? surface.secondaryText.opacity(0.45) : surface.primaryText)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .background(
                    Capsule()
                        .fill(surface.secondarySurface)
                        .overlay(
                            Capsule()
                                .stroke(surface.divider, lineWidth: 1)
                        )
                )
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
    }

    private var quickActionRow: some View {
        HStack(spacing: 10) {
            Button {
                applyValue(targetValue)
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 14, weight: .semibold))
                    Text("Выполнить цель")
                        .font(.system(.subheadline, design: .rounded, weight: .semibold))
                }
                .foregroundStyle(accentColor)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 11)
                .background(
                    Capsule()
                        .fill(accentColor.opacity(colorScheme == .dark ? 0.18 : 0.12))
                )
            }
            .buttonStyle(.plain)

            Button {
                applyValue(Self.minValue)
            } label: {
                Text("Сбросить")
                    .font(.system(.subheadline, design: .rounded, weight: .medium))
                    .foregroundStyle(
                        parsedValue == Self.minValue
                            ? surface.secondaryText.opacity(0.45)
                            : surface.secondaryText
                    )
                    .padding(.horizontal, 18)
                    .padding(.vertical, 11)
                    .background(
                        Capsule()
                            .fill(surface.secondarySurface)
                            .overlay(
                                Capsule()
                                    .stroke(surface.divider, lineWidth: 1)
                            )
                    )
            }
            .buttonStyle(.plain)
            .disabled(parsedValue == Self.minValue)
        }
    }

    private var saveButton: some View {
        Button {
            commitAndDismiss()
        } label: {
            Text("Сохранить")
                .font(.system(.headline, design: .rounded, weight: .semibold))
                .foregroundStyle(Color.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(
                    Capsule()
                        .fill(accentColor)
                )
        }
        .buttonStyle(.plain)
        .padding(.top, 2)
    }

    // MARK: - Helpers

    private static func clamp(_ value: Int) -> Int {
        min(maxValue, max(minValue, value))
    }

    private func applyValue(_ value: Int) {
        textValue = String(Self.clamp(value))
    }

    private func sanitizeInput(_ raw: String) {
        let digitsOnly = raw.filter(\.isNumber)
        if digitsOnly.isEmpty {
            if !raw.isEmpty {
                textValue = ""
            }
            return
        }
        let trimmedZeros = digitsOnly.drop(while: { $0 == "0" })
        let clamped: Int
        if trimmedZeros.isEmpty {
            clamped = Self.minValue
        } else if let numeric = Int(trimmedZeros) {
            clamped = Self.clamp(numeric)
        } else {
            clamped = Self.maxValue
        }
        let normalized = String(clamped)
        if normalized != raw {
            textValue = normalized
        }
    }

    private func commitAndDismiss() {
        isInputFocused = false
        onCommit(parsedValue)
        dismiss()
    }
}

private struct CounterValueInputPreviewWrapper: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = HabitPalette.resolve(.blue, colorScheme: colorScheme)

        CounterValueInputSheet(
            title: "📖 Чтение",
            subtitle: "Сегодня · цель 20 стр",
            currentValue: 12,
            targetValue: 20,
            unit: "стр",
            accentColor: palette.accent,
            onCommit: { _ in }
        )
    }
}

#Preview("Светлая тема") {
    CounterValueInputPreviewWrapper()
        .preferredColorScheme(.light)
}

#Preview("Тёмная тема") {
    CounterValueInputPreviewWrapper()
        .preferredColorScheme(.dark)
}
