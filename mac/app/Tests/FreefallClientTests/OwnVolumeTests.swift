import AVFoundation
import Foundation
import Testing
@testable import FreefallClient

/// 米洛自己的音量：记得住、静音能回来、正在放的跟着变（不出声）。
@MainActor @Suite(.serialized) struct OwnVolumeTests {
    @Test func whatIsPlayingFollowsTheSlider() throws {
        let old = UserDefaults.standard.object(forKey: OwnVolume.key)
        defer { UserDefaults.standard.set(old, forKey: OwnVolume.key) }
        UserDefaults.standard.removeObject(forKey: OwnVolume.key)
        let v = OwnVolume()
        #expect(v.level == 1 && OwnVolume.gain == 1)
        let voice = VoicePlayer()
        #expect(voice.node.volume == 1)
        v.level = 0.5
        #expect(voice.node.volume == 0.25 && VoicePlayer().node.volume == 0.25)
        #expect(SystemSpeech().utterance("好")?.volume == 0.25)
        // 接上混音器以后还是这么响。
        voice.engine.attach(voice.node)
        voice.engine.connect(voice.node, to: voice.engine.mainMixerNode, format: voice.format)
        #expect(voice.node.volume == 0.25)
        v.toggle()
        #expect(v.level == 0 && voice.node.volume == 0 && v.icon == "speaker.slash.fill")
        v.toggle()
        #expect(v.level == 0.5 && voice.node.volume == 0.25 && OwnVolume().level == 0.5)
    }

    @Test func theFullNumberIsShown() {
        #expect(TokenText.full(1_234_567).filter(\.isNumber) == "1234567" && TokenText.full(1_234_567).count == 9)
    }
}
