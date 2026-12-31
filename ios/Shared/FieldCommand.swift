import Foundation

/// Words dictated into a field that already has text may be a command about that text (owner, 2026-12-31:
/// «перепиши простіше, додай емодзі»). Only the spoken words are sent to decide which it is.
/// Слова, продиктовані в поле, де вже є текст, можуть бути командою щодо цього тексту. Щоб це вирішити,
/// надсилаються лише сказані слова.
enum FieldCommand {
    /// Commands are short; longer speech is dictation and is not asked about.
    /// Команди короткі; довше мовлення — це диктування, про нього не питаємо.
    static let maximumWords = 40

    static func isCandidate(_ words: String) -> Bool {
        let count = words.split(whereSeparator: \.isWhitespace).count
        return count > 0 && count <= maximumWords
    }

    static let prompt = """
    A person uses voice typing in a phone app. The text field already contains some text. Decide whether the
    spoken words are a request to you, the typing assistant, to change that existing text, or words to be typed.

    Answer with exactly one word: COMMAND or DICTATION.

    COMMAND: a short instruction to edit the text that is already there: translate it, fix mistakes or
    punctuation, rewrite it, make it simpler, shorter, longer, politer or more formal, format it, add emojis,
    add, remove or replace something in it. It names no recipient: it speaks of "this", "it", "the text" or has
    no object at all. Examples: "переклади на російську", "перепиши простіше, зроби лаконічніше, додай емодзі",
    "прибери друге речення", "додай в кінці привітання", "fix the mistakes", "make it shorter",
    "сделай вежливее", "а тепер англійською".

    A COMMAND speaks only about the text itself and its parts: words, sentences, paragraphs, tone, language,
    length, format, greeting, signature, emojis. If the words mention anything from real life that is not a part
    of a text (a report, an invoice, a budget, wheels, cheese, a delivery, a room, a person's name, a time when
    somebody should do something), they are DICTATION even when they are an order.

    DICTATION: everything else. A message meant for another person is DICTATION even when it asks for something
    or uses words such as translate, fix, rewrite, delete, add or shorten: "Переклади мені цей документ,
    будь ласка, до п'ятниці", "Виправ рахунок і надішли мені", "Додай мене в чат", "Перепиши мені свій номер",
    "Can you send it shorter next time?".

    If in doubt, answer DICTATION.
    """

    static func isCommandAnswer(_ answer: String) -> Bool {
        answer.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters))
            .uppercased() == "COMMAND"
    }

    /// Any failure means dictation. / Будь-який збій означає диктування.
    static func isCommand(_ words: String, configuration: CleanupConfiguration,
                          session: URLSession = SharedSession.cloud) async -> Bool {
        guard let spec = ProviderCatalog.spec(configuration.provider),
              let url = spec.endpoint("chat/completions", baseURL: spec.baseURL) else { return false }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 6
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        spec.setHeaders(on: &request, key: ProviderCatalog.key(for: spec))
        let body: [String: Any] = [
            "model": configuration.model, "temperature": 0,
            "max_tokens": SelectionEditLimits.standardEditOutputTokens(for: words.utf8.count),
            "messages": [["role": "system", "content": prompt], ["role": "user", "content": "SPOKEN:\n\(words)"]],
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: body) else { return false }
        request.httpBody = data
        do {
            let (reply, response) = try await ProviderHealth.data(for: request, provider: configuration.provider,
                                                                  model: configuration.model, capability: .chat,
                                                                  session: session)
            guard let status = (response as? HTTPURLResponse)?.statusCode else { return false }
            return isCommandAnswer(try SelectionEditor.parseReply(reply, status: status,
                                                                  usesGateway: EngineID.isGateway(configuration.provider),
                                                                  expanded: false))
        } catch { return false }
    }
}
