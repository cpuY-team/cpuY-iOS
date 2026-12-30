import SwiftUI
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Answers questions about this device and the encyclopedia with Apple's on-device model.
/// Nothing is sent anywhere. Devices without the model get an explanation instead.
struct AskView: View {
    var body: some View {
        content
            .navigationTitle("Ask cpuY")
            .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private var content: some View {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            AskAvailabilityView()
        } else {
            AskUnavailableView(reason: "Ask cpuY needs iOS 26 or later.")
        }
        #else
        AskUnavailableView(reason: "This build of cpuY doesn't include Ask cpuY.")
        #endif
    }
}

private struct AskUnavailableView: View {
    let reason: String

    var body: some View {
        ContentUnavailableView("Ask cpuY Unavailable", systemImage: "sparkles", description: Text(reason))
    }
}

#if canImport(FoundationModels)
@available(iOS 26.0, *)
private struct AskAvailabilityView: View {
    private let model = SystemLanguageModel.default

    var body: some View {
        switch model.availability {
        case .available:
            AskConversationView()
        case .unavailable(.deviceNotEligible):
            AskUnavailableView(reason: "This device doesn't support Apple Intelligence.")
        case .unavailable(.appleIntelligenceNotEnabled):
            AskUnavailableView(reason: "Turn on Apple Intelligence in Settings to use Ask cpuY.")
        case .unavailable(.modelNotReady):
            AskUnavailableView(reason: "Apple Intelligence is still getting ready. Try again later.")
        case .unavailable:
            AskUnavailableView(reason: "The on-device model isn't available right now.")
        }
    }
}

private struct AskExchange: Identifiable {
    let id = UUID()
    let question: String
    var answer = ""
    var note: String?
}

@available(iOS 26.0, *)
private struct AskConversationView: View {
    private static let suggestions = [
        "What is my main camera?",
        "How much storage do I have left?",
        "Compare my device with the iPhone 17 Pro"
    ]

    @State private var exchanges: [AskExchange] = []
    @State private var draft = ""
    @State private var task: Task<Void, Never>?

    private var question: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        ScrollViewReader { proxy in
            List {
                if exchanges.isEmpty {
                    Section("Try Asking") {
                        ForEach(Self.suggestions, id: \.self) { suggestion in
                            Button(suggestion) { ask(suggestion) }
                        }
                    }
                }
                ForEach(exchanges) { exchange in
                    Section {
                        Text(exchange.question).font(.headline)
                        if !exchange.answer.isEmpty {
                            Text(exchange.answer).textSelection(.enabled)
                        } else if exchange.note == nil {
                            ProgressView()
                        }
                        if let note = exchange.note {
                            Text(note).font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    .id(exchange.id)
                }
                Section {} footer: {
                    Text("Answers are written on this device by Apple's language model and can be wrong. Check important values in the other tabs.")
                }
            }
            .onChange(of: exchanges.count) {
                if let last = exchanges.last { withAnimation { proxy.scrollTo(last.id, anchor: .top) } }
            }
        }
        .safeAreaInset(edge: .bottom) { inputBar }
        .onDisappear { task?.cancel() }
    }

    private var inputBar: some View {
        HStack(spacing: 12) {
            TextField("Ask about your device", text: $draft, axis: .vertical)
                .lineLimit(1...4)
                .accessibilityIdentifier("askField")
            if let task {
                Button("Stop", systemImage: "stop.circle.fill") { task.cancel() }
                    .labelStyle(.iconOnly)
                    .font(.title2)
            } else {
                Button("Ask", systemImage: "arrow.up.circle.fill") { ask(question) }
                    .labelStyle(.iconOnly)
                    .font(.title2)
                    .disabled(question.isEmpty)
            }
        }
        .padding(12)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .padding(.horizontal)
        .padding(.bottom, 8)
    }

    private func ask(_ question: String) {
        guard task == nil, !question.isEmpty else { return }
        // The model's context is small, so only the last answer is carried over for follow-ups.
        let previous = exchanges.last { !$0.answer.isEmpty }
        let exchange = AskExchange(question: question)
        exchanges.append(exchange)
        draft = ""
        task = Task {
            await answer(question, after: previous, id: exchange.id)
            task = nil
        }
    }

    private func answer(_ question: String, after previous: AskExchange?, id: UUID) async {
        do {
            let session = LanguageModelSession(instructions: Self.instructions)
            let prompt = Self.prompt(for: question, after: previous)
            for try await partial in session.streamResponse(to: prompt, options: GenerationOptions(temperature: 0.2)) {
                update(id) { $0.answer = partial.content }
            }
            if Task.isCancelled { update(id) { $0.note = "Stopped." } }
        } catch {
            let stopped = Task.isCancelled || error is CancellationError
            update(id) { $0.note = stopped ? "Stopped." : "cpuY couldn't answer: \(error.localizedDescription)" }
        }
    }

    private func update(_ id: UUID, _ change: (inout AskExchange) -> Void) {
        guard let index = exchanges.firstIndex(where: { $0.id == id }) else { return }
        change(&exchanges[index])
    }

    private static var instructions: String {
        """
        You answer questions about the user's device and other Apple devices inside the app cpuY.
        Use only the facts in the prompt. Copy numbers and names exactly and never guess.
        If the facts don't contain the answer, say that cpuY doesn't have that information.
        Answer in the language of the question, in one to three short sentences.
        The person's locale is \(Locale.current.identifier).
        """
    }

    private static func prompt(for question: String, after previous: AskExchange?) -> String {
        let catalog = (try? Device.loadCatalog()) ?? []
        var mentioned = DeviceSearch.devices(mentionedIn: question, catalog: catalog)
        if mentioned.isEmpty, let previous {
            mentioned = DeviceSearch.devices(mentionedIn: previous.question, catalog: catalog)
        }
        var parts = ["Facts about the user's device:\n\(DeviceFacts.currentDevice(catalog: catalog))"]
        if !mentioned.isEmpty {
            parts.append("Facts about devices mentioned:\n" + mentioned.map(DeviceFacts.describe).joined(separator: "\n"))
        }
        if let previous {
            parts.append("Previous question: \(previous.question.prefix(300))\nPrevious answer: \(previous.answer.prefix(500))")
        }
        parts.append("Question: \(question.prefix(500))")
        return parts.joined(separator: "\n\n")
    }
}
#endif
