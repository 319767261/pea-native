import AVFoundation
import AudioToolbox

/// 扫码成功的提示音：一声 0.27 秒的「叮咚」，不振动。
///
/// 声音没有沿用原来的 `AudioServicesPlaySystemSound(1104)`，原因有两个：
/// 一是系统音的响度跟着「设置 → 声音与触感 → 铃声和提示音」走，店里通常调得很低，
/// 听起来就像没响；二是它没法单独调大。换成自带的音频后可以把音量拉到 100%。
///
/// 播放前把音频会话临时抬到 `.playback`，这样即使手机开了静音键也能听见。
/// 只占用这 0.27 秒，播完立刻恢复，不会一直压着用户正在听的音乐。
final class ScanFeedback: NSObject, AVAudioPlayerDelegate {

    static let shared = ScanFeedback()

    private var player: AVAudioPlayer?
    private var sessionRaised = false

    private override init() {
        super.init()
        if let url = Bundle.main.url(forResource: "scan_success", withExtension: "wav") {
            player = try? AVAudioPlayer(contentsOf: url)
            player?.volume = 1.0
            player?.delegate = self
            player?.prepareToPlay()
        }
    }

    /// 进扫码页时调一次，把音频解码缓冲准备好，响的时候不用再等
    func prepare() {
        player?.prepareToPlay()
    }

    func success() {
        playSound()
    }

    private func playSound() {
        guard let player else {
            // 音效文件万一没打进包，退回系统音，至少还有响
            AudioServicesPlaySystemSound(1104)
            return
        }
        raiseSession()
        player.currentTime = 0
        if !player.play() {
            restoreSession()
        }
    }

    private func raiseSession() {
        guard !sessionRaised else { return }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, options: [.duckOthers])
            try session.setActive(true)
            sessionRaised = true
        } catch {
            // 抬不起来就照常播，最坏是静音键开着时听不见
        }
    }

    private func restoreSession() {
        guard sessionRaised else { return }
        sessionRaised = false
        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
    }

    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        restoreSession()
    }
}
