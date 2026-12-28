import Testing
@testable import FreefallCore

/// Regression: an install left on the Demo model planned and never acted, with
/// one small line to say so, while a Codex CLI signed in with ChatGPT sat unused.
@Suite struct ModelChoiceTests {
    let noKeys: (String) -> Bool = { _ in false }

    @Test func demoSaysPlainlyThatItNeverActs() {
        #expect(ModelChoice.demoNotice.contains("Demo model"))
        #expect(ModelChoice.demoNotice.contains("never clicks or types"))
        #expect(ModelChoice.needsRealModel(provider: "演示", keySaved: { _ in true }))
    }

    @Test func demoWithCodexSignedInOffersTheChatGPTPlan() {
        let offer = ModelChoice.offer(provider: "演示", chatgpt: .chatgpt, keySaved: noKeys)
        #expect(offer?.provider == ChatGPTPlan.providerName)
        #expect(offer?.title == "Use my ChatGPT plan")
        #expect(offer?.note.contains("never clicks or types") == true)
    }

    @Test func chatGPTPlanIsOfferedOnlyWithAChatGPTSignIn() {
        for state in [ChatGPTPlan.SignIn.unchecked, .missing, .apiKey, .signedOut, .unknown] {
            let offer = ModelChoice.offer(provider: "演示", chatgpt: state, keySaved: noKeys)
            #expect(offer != nil, "\(state)")
            #expect(offer?.provider == nil, "\(state)")
            #expect(offer?.title == "Pick a real model", "\(state)")
        }
    }

    @Test func demoWithASavedKeyOffersThatProvider() {
        let offer = ModelChoice.offer(provider: "演示", chatgpt: .missing, keySaved: { $0 == "GEMINI_API_KEY" })
        #expect(offer?.provider == "Gemini")
        #expect(offer?.title == "Use Gemini")
    }

    @Test func missingKeyWithCodexSignedInOffersTheChatGPTPlan() {
        let offer = ModelChoice.offer(provider: "OpenAI", chatgpt: .chatgpt, keySaved: noKeys)
        #expect(offer?.provider == ChatGPTPlan.providerName)
        #expect(offer?.note.contains("OpenAI needs a key") == true)
    }

    @Test func missingKeyWithoutCodexPointsAtSettings() {
        let offer = ModelChoice.offer(provider: "OpenAI", chatgpt: .signedOut, keySaved: noKeys)
        #expect(offer != nil)
        #expect(offer?.provider == nil)
        #expect(offer?.note.contains("Settings > Models") == true)
    }

    @Test func aWorkingModelGetsNoOffer() {
        #expect(ModelChoice.offer(provider: "OpenAI", chatgpt: .chatgpt, keySaved: { $0 == "OPENAI_API_KEY" }) == nil)
        #expect(ModelChoice.offer(provider: ChatGPTPlan.providerName, chatgpt: .chatgpt, keySaved: noKeys) == nil)
        #expect(ModelChoice.offer(provider: "本地", chatgpt: .missing, keySaved: noKeys) == nil)
    }

    @Test func savingAKeyLeavesTheDemoModel() {
        #expect(ModelChoice.providerAfterSavingKey(current: "演示", account: "ANTHROPIC_API_KEY") == "Anthropic")
        #expect(ModelChoice.providerAfterSavingKey(current: "演示", account: "OPENAI_API_KEY") == "OpenAI")
        // A real provider the user picked is kept (the OpenAI key also serves voice).
        #expect(ModelChoice.providerAfterSavingKey(current: "Gemini", account: "OPENAI_API_KEY") == nil)
        #expect(ModelChoice.providerAfterSavingKey(current: "演示", account: "NOT_A_KEY") == nil)
    }

    @Test func turningTheChatGPTPlanOffNeverGoesBackToDemo() {
        #expect(ModelChoice.providerAfterChatGPTOff(previous: "演示") == ModelChoice.defaultProvider)
        #expect(ModelChoice.providerAfterChatGPTOff(previous: nil) == ModelChoice.defaultProvider)
        #expect(ModelChoice.providerAfterChatGPTOff(previous: ChatGPTPlan.providerName) == ModelChoice.defaultProvider)
        #expect(ModelChoice.providerAfterChatGPTOff(previous: "Anthropic") == "Anthropic")
        #expect(ModelChoice.providerAfterChatGPTOff(previous: "gone") == ModelChoice.defaultProvider)
    }
}
