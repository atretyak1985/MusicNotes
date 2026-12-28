import SwiftUI

/// Тюнер: яка струна звучить і чи підтягнути її. Струну впізнає сам.
struct TunerView: View {
    static let a4Key = "tunerA4"
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @State private var tuner = TunerEngine()
    @AppStorage(a4Key) private var a4 = 440

    private var tuning: Tuning { Tuning(a4: a4) }

    var body: some View {
        let reading = tuner.frequency.flatMap(tuning.reading)
        NavigationStack {
            Group {
                switch tuner.status {
                case .denied:
                    ContentUnavailableView {
                        Label("Немає доступу до мікрофона", systemImage: "mic.slash")
                    } description: {
                        Text("Тюнер слухає струну через мікрофон. Дозволь доступ у налаштуваннях. Звук не записується.")
                    } actions: {
                        Button("Відкрити налаштування") {
                            if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                        }
                        .buttonStyle(.borderedProminent)
                    }
                case .noInput:
                    ContentUnavailableView("Мікрофон недоступний", systemImage: "mic.slash",
                                           description: Text("Можливо, його зайняв дзвінок або інший застосунок. Закрий тюнер і відкрий ще раз."))
                case .starting, .listening:
                    gauge(reading)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.ground)
            .navigationTitle("Тюнер")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Готово", systemImage: "checkmark") { dismiss() } } }
        }
        .onChange(of: phase, initial: true) {
            // Коротке `.inactive` (запит дозволу, шторка) мікрофон не перериває.
            if $1 == .active { Task { await tuner.start() } } else if $1 == .background { tuner.stop() }
        }
        .onDisappear { tuner.stop() }
        .sensoryFeedback(.success, trigger: reading?.inTune ?? false) { !$0 && $1 }
    }

    private func gauge(_ reading: TunerReading?) -> some View {
        ViewThatFits(in: .vertical) {
            content(reading, spacing: 28)
            content(reading, spacing: 12)
            ScrollView { content(reading, spacing: 12) }
        }
        .frame(maxWidth: 520)
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    private func content(_ reading: TunerReading?, spacing: CGFloat) -> some View {
        VStack(spacing: spacing) {
            VStack(spacing: 0) {
                Text(reading?.name ?? "–")
                    .font(Theme.title(96, relativeTo: .largeTitle))
                    .foregroundStyle(reading == nil ? Color.muted : reading?.inTune == true ? .tuned : .ink)
                Text(reading.map { "\($0.string) струна · \($0.frequency.formatted(.number.precision(.fractionLength(1)).locale(Locale(identifier: "uk")))) Гц" }
                     ?? "Заграй одну відкриту струну")
                    .font(.callout).monospacedDigit().foregroundStyle(Color.muted)
            }
            CentsScale(reading: reading).frame(height: 84)
            Text(advice(reading)).font(Theme.name(26)).foregroundStyle(reading?.inTune == true ? Color.tuned : .ink).monospacedDigit()
            HStack(spacing: 8) {
                ForEach((1...6).reversed(), id: \.self) { string in
                    let on = reading?.string == string
                    VStack(spacing: 0) {
                        Text(Tuning.names[string - 1]).font(Theme.name(22)).foregroundStyle(on ? Color.sheet : .ink)
                        Text("\(string)").font(.caption).foregroundStyle(on ? Color.sheet : .muted)
                    }
                    .frame(maxWidth: .infinity, minHeight: 56)
                    .background(on ? Color.ink : .control, in: .rect(cornerRadius: 12))
                    .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(on ? Color.ink : .hairline) }
                }
            }
            .accessibilityHidden(true)
            Stepper(value: $a4, in: Tuning.a4Range) {
                Text("A4 = \(tuning.a4) Гц").font(.body.weight(.semibold)).monospacedDigit().foregroundStyle(Color.ink)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Color.control, in: .rect(cornerRadius: 12))
            Text("Звук аналізується на пристрої й не записується.").font(.footnote).foregroundStyle(Color.muted)
        }
        .multilineTextAlignment(.center)
        .accessibilityElement(children: .contain)
    }

    private func advice(_ reading: TunerReading?) -> String {
        guard let reading else { return "Слухаю…" }
        if reading.inTune { return "Строїть" }
        let cents = Int(abs(reading.cents).rounded())
        return reading.cents < 0 ? "Підтягни · −\(cents)" : "Послаб · +\(cents)"
    }
}

/// Шкала від −50 до +50 центів зі стрілкою; зона посередині — «строїть».
private struct CentsScale: View {
    let reading: TunerReading?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let place = { (cents: Double) in width / 2 + (width / 2 - 8) * min(max(cents, -50), 50) / 50 }
            let tuned = reading?.inTune == true
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 6)
                    .fill(tuned ? Color.tuned.opacity(0.25) : .loopFill)
                    .frame(width: place(Tuning.tolerance) - place(-Tuning.tolerance), height: 56)
                    .offset(x: place(-Tuning.tolerance))
                ForEach(-5...5, id: \.self) { tick in
                    let tall = tick % 5 == 0
                    Rectangle().fill(Color.line).frame(width: tall ? 2 : 1, height: tall ? 32 : 18)
                        .position(x: place(Double(tick * 10)), y: 28)
                }
                ForEach([-50, 0, 50], id: \.self) { value in
                    Text(value == 0 ? "0" : value < 0 ? "−50" : "+50").font(.caption).foregroundStyle(Color.muted)
                        .fixedSize().position(x: min(max(place(Double(value)), 14), width - 14), y: 72)
                }
                if let reading {
                    Capsule().fill(tuned ? Color.tuned : .rust).frame(width: 6, height: 56)
                        .position(x: place(reading.cents), y: 28)
                        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: reading.cents)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Відхилення")
        .accessibilityValue(reading.map { "\($0.string) струна, \($0.name), \(Int($0.cents.rounded())) центів" } ?? "тихо")
        .accessibilityAddTraits(.updatesFrequently)
    }
}
