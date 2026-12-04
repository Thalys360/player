import Foundation
import AVFoundation
import Accelerate
import MediaPlayer
import UIKit

enum RepeatMode { case off, all, one }

struct EQPreset: Identifiable {
    let name: String
    let gains: [Double]
    var id: String { name }
}

final class Meters: ObservableObject {
    @Published var left: Float = -80
    @Published var right: Float = -80
    @Published var bands: [Float] = Array(repeating: 0, count: 32)
}

// MARK: - Analisador de espectro (FFT)

final class SpectrumAnalyzer {
    private let n = 1024
    private let log2n = vDSP_Length(10)
    private let setup: FFTSetup
    private var window = [Float](repeating: 0, count: 1024)
    private var windowed = [Float](repeating: 0, count: 1024)
    private var real = [Float](repeating: 0, count: 512)
    private var imag = [Float](repeating: 0, count: 512)
    private var mags = [Float](repeating: 0, count: 512)
    let bandCount = 32

    init() {
        setup = vDSP_create_fftsetup(vDSP_Length(10), FFTRadix(kFFTRadix2))!
        vDSP_hann_window(&window, vDSP_Length(1024), Int32(vDSP_HANN_NORM))
    }

    deinit {
        vDSP_destroy_fftsetup(setup)
    }

    func analyze(_ samples: UnsafePointer<Float>, count: Int) -> [Float] {
        let c = min(count, n)
        for i in 0..<n { windowed[i] = 0 }
        vDSP_vmul(samples, 1, window, 1, &windowed, 1, vDSP_Length(c))

        windowed.withUnsafeBufferPointer { wp in
            wp.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: n / 2) { cp in
                real.withUnsafeMutableBufferPointer { rp in
                    imag.withUnsafeMutableBufferPointer { ip in
                        var split = DSPSplitComplex(realp: rp.baseAddress!, imagp: ip.baseAddress!)
                        vDSP_ctoz(cp, 2, &split, 1, vDSP_Length(n / 2))
                        vDSP_fft_zrip(setup, &split, 1, log2n, FFTDirection(FFT_FORWARD))
                        vDSP_zvmags(&split, 1, &mags, 1, vDSP_Length(n / 2))
                    }
                }
            }
        }

        var out = [Float](repeating: 0, count: bandCount)
        let maxBin = 511.0
        for b in 0..<bandCount {
            let lo = max(1, Int(pow(maxBin, Double(b) / Double(bandCount))))
            let hi = min(512, max(lo + 1, Int(pow(maxBin, Double(b + 1) / Double(bandCount)))))
            var sum: Float = 0
            for k in lo..<hi { sum += mags[k] }
            let avg = sum / Float(max(1, hi - lo))
            let amp = sqrt(avg) / Float(n)
            let db = 20 * log10(amp + 1e-7)
            out[b] = min(1, max(0, (db + 80) / 65))
        }
        return out
    }
}

// MARK: - Motor de áudio

final class PlayerEngine: ObservableObject {
    static let presets: [EQPreset] = [
        EQPreset(name: "Flat", gains: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]),
        EQPreset(name: "Graves+", gains: [6, 5, 4, 2, 0, 0, 0, 0, 0, 0]),
        EQPreset(name: "Agudos+", gains: [0, 0, 0, 0, 0, 1, 2, 4, 5, 6]),
        EQPreset(name: "Vocal", gains: [-2, -1, 0, 2, 4, 4, 3, 1, 0, -1]),
        EQPreset(name: "Rock", gains: [5, 4, 2, -1, -2, -1, 2, 4, 5, 5]),
        EQPreset(name: "Pop", gains: [-1, 1, 3, 4, 3, 0, -1, -1, 1, 2]),
        EQPreset(name: "Eletrônico", gains: [5, 4, 1, 0, -2, 2, 1, 2, 4, 5]),
        EQPreset(name: "Loudness", gains: [6, 4, 0, -1, -2, -2, 0, 3, 5, 6])
    ]
    static let bandFrequencies: [Float] = [31, 62, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]

    // Estado visível na interface
    @Published var current: Track?
    @Published var isPlaying = false
    @Published var currentTime: Double = 0
    @Published var duration: Double = 0
    @Published var artwork: UIImage?
    @Published var shuffle = false
    @Published var repeatMode: RepeatMode = .off
    @Published var online = true
    @Published var errorMessage: String?

    // Configurações (salvas)
    @Published var masterDB: Double = 0 { didSet { applyAudioSettings(); saveSettings() } }
    @Published var eqEnabled = true { didSet { applyAudioSettings(); saveSettings() } }
    @Published var eqGains: [Double] = Array(repeating: 0, count: 10) { didSet { applyAudioSettings(); saveSettings() } }
    @Published var presetName = "Flat" { didSet { saveSettings() } }
    @Published var fadeSeconds: Double = 0.8 { didSet { saveSettings() } }
    @Published var crossfadeSeconds: Double = 0 { didSet { saveSettings() } }
    @Published var keepAwake = true {
        didSet {
            UIApplication.shared.isIdleTimerDisabled = keepAwake
            saveSettings()
        }
    }

    let meters = Meters()

    // Internos
    private let engine = AVAudioEngine()
    private let players = [AVAudioPlayerNode(), AVAudioPlayerNode()]
    private let blend = AVAudioMixerNode()
    private let eq = AVAudioUnitEQ(numberOfBands: 10)
    private let analyzer = SpectrumAnalyzer()
    private var files: [AVAudioFile?] = [nil, nil]
    private var offsets: [Double] = [0, 0]
    private var tokens: [Int] = [0, 0]
    private var scoped: [URL?] = [nil, nil]
    private var connectedFormat: [AVAudioFormat?] = [nil, nil]
    private var active = 0
    private var crossfading = false
    private var needsReload = false
    private var queue: [Track] = []
    private var originalQueue: [Track] = []
    private var qIndex = 0
    private var rampTimer: Timer?

    // MARK: Inicialização

    init() {
        loadSettings()
        setupBands()
        setupGraph()
        setupSession()
        setupRemote()
        setupObservers()
        applyAudioSettings()
        UIApplication.shared.isIdleTimerDisabled = keepAwake

        let timer = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in
            self?.tick()
        }
        RunLoop.main.add(timer, forMode: .common)
    }

    private func loadSettings() {
        let d = UserDefaults.standard
        if d.object(forKey: "masterDB") != nil { masterDB = d.double(forKey: "masterDB") }
        if let g = d.array(forKey: "eqGains") as? [Double], g.count == 10 { eqGains = g }
        if d.object(forKey: "eqEnabled") != nil { eqEnabled = d.bool(forKey: "eqEnabled") }
        if let p = d.string(forKey: "presetName") { presetName = p }
        if d.object(forKey: "fadeSeconds") != nil { fadeSeconds = d.double(forKey: "fadeSeconds") }
        if d.object(forKey: "crossfadeSeconds") != nil { crossfadeSeconds = d.double(forKey: "crossfadeSeconds") }
        if d.object(forKey: "keepAwake") != nil { keepAwake = d.bool(forKey: "keepAwake") }
    }

    private func saveSettings() {
        let d = UserDefaults.standard
        d.set(masterDB, forKey: "masterDB")
        d.set(eqGains, forKey: "eqGains")
        d.set(eqEnabled, forKey: "eqEnabled")
        d.set(presetName, forKey: "presetName")
        d.set(fadeSeconds, forKey: "fadeSeconds")
        d.set(crossfadeSeconds, forKey: "crossfadeSeconds")
        d.set(keepAwake, forKey: "keepAwake")
    }

    private func setupBands() {
        for (i, band) in eq.bands.enumerated() {
            band.filterType = .parametric
            band.frequency = Self.bandFrequencies[i]
            band.bandwidth = 1.0
            band.gain = 0
            band.bypass = false
        }
    }

    private func setupGraph() {
        engine.attach(players[0])
        engine.attach(players[1])
        engine.attach(blend)
        engine.attach(eq)
        let std = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2)
        engine.connect(players[0], to: blend, format: std)
        engine.connect(players[1], to: blend, format: std)
        connectedFormat = [std, std]
        engine.connect(blend, to: eq, format: nil)
        engine.connect(eq, to: engine.mainMixerNode, format: nil)
        engine.mainMixerNode.installTap(onBus: 0, bufferSize: 1024, format: nil) { [weak self] buffer, _ in
            self?.process(buffer)
        }
        engine.prepare()
    }

    private func setupSession() {
        let s = AVAudioSession.sharedInstance()
        try? s.setCategory(.playback, mode: .default, options: [])
        try? s.setActive(true)
    }

    private func setupRemote() {
        let rc = MPRemoteCommandCenter.shared()
        rc.playCommand.addTarget { [weak self] _ in
            DispatchQueue.main.async { self?.resume() }
            return .success
        }
        rc.pauseCommand.addTarget { [weak self] _ in
            DispatchQueue.main.async { self?.pause() }
            return .success
        }
        rc.togglePlayPauseCommand.addTarget { [weak self] _ in
            DispatchQueue.main.async { self?.togglePlay() }
            return .success
        }
        rc.nextTrackCommand.addTarget { [weak self] _ in
            DispatchQueue.main.async { self?.next() }
            return .success
        }
        rc.previousTrackCommand.addTarget { [weak self] _ in
            DispatchQueue.main.async { self?.previous() }
            return .success
        }
        rc.changePlaybackPositionCommand.addTarget { [weak self] event in
            if let e = event as? MPChangePlaybackPositionCommandEvent {
                let pos = e.positionTime
                DispatchQueue.main.async { self?.seek(to: pos) }
            }
            return .success
        }
    }

    private func setupObservers() {
        let nc = NotificationCenter.default
        nc.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            self?.recover()
        }
        nc.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] n in
            self?.handleInterruption(n)
        }
        nc.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] n in
            self?.handleRouteChange(n)
        }
    }

    // MARK: Ajustes de áudio

    private func applyAudioSettings() {
        for (i, band) in eq.bands.enumerated() where i < eqGains.count {
            band.gain = Float(eqGains[i])
            band.bypass = !eqEnabled
        }
        eq.globalGain = masterDB <= -50 ? -96 : Float(masterDB)
    }

    func apply(preset: EQPreset) {
        eqGains = preset.gains
        presetName = preset.name
    }

    func setBand(_ i: Int, _ value: Double) {
        guard i >= 0, i < eqGains.count else { return }
        eqGains[i] = value
        presetName = "Personalizado"
    }

    // MARK: Fila e controles

    func play(tracks: [Track], at index: Int) {
        guard tracks.indices.contains(index) else { return }
        originalQueue = tracks
        if shuffle {
            let cur = tracks[index]
            var rest = tracks
            rest.remove(at: index)
            rest.shuffle()
            queue = [cur] + rest
            start(index: 0)
        } else {
            queue = tracks
            start(index: index)
        }
    }

    func playShuffled(_ tracks: [Track]) {
        guard !tracks.isEmpty else { return }
        shuffle = true
        play(tracks: tracks, at: Int.random(in: 0..<tracks.count))
    }

    func toggleShuffle() {
        shuffle.toggle()
        guard let cur = current, !queue.isEmpty else { return }
        if shuffle {
            var rest = originalQueue.filter { $0.id != cur.id }
            rest.shuffle()
            queue = [cur] + rest
            qIndex = 0
        } else {
            queue = originalQueue
            qIndex = queue.firstIndex(where: { $0.id == cur.id }) ?? 0
        }
    }

    func toggleRepeat() {
        switch repeatMode {
        case .off: repeatMode = .all
        case .all: repeatMode = .one
        case .one: repeatMode = .off
        }
    }

    func togglePlay() {
        if isPlaying { pause() } else { resume() }
    }

    func next() {
        guard let n = nextIndex(auto: false) else { return }
        start(index: n)
    }

    func previous() {
        guard !queue.isEmpty else { return }
        if currentTime > 3 {
            seek(to: 0)
        } else {
            let p = qIndex > 0 ? qIndex - 1 : (repeatMode == .all ? queue.count - 1 : 0)
            start(index: p)
        }
    }

    private func nextIndex(auto: Bool) -> Int? {
        guard !queue.isEmpty else { return nil }
        if auto && repeatMode == .one { return qIndex }
        if qIndex + 1 < queue.count { return qIndex + 1 }
        if auto { return repeatMode == .all ? 0 : nil }
        return 0
    }

    func start(index: Int, fadeIn: Bool = true, attempts: Int = 0) {
        guard queue.indices.contains(index) else { return }
        rampTimer?.invalidate()
        rampTimer = nil
        crossfading = false
        stopSlot(1 - active)
        qIndex = index
        let t = queue[index]
        current = t
        artwork = nil
        currentTime = 0
        do {
            let r = try load(t, on: active, at: 0)
            duration = r.duration
            online = true
            errorMessage = nil
            needsReload = false
            ensureEngine()
            let useFade = fadeIn && fadeSeconds > 0
            players[active].volume = useFade ? 0 : 1
            players[active].play()
            isPlaying = true
            if useFade {
                ramp([(active, 0, 1)], duration: min(fadeSeconds, 3)) { }
            }
            loadArtwork(for: t, url: r.url)
        } catch {
            online = false
            isPlaying = false
            needsReload = true
            errorMessage = "Não consegui abrir: \(t.title)"
            if attempts < 3, let n = nextIndex(auto: false), n != index {
                start(index: n, fadeIn: fadeIn, attempts: attempts + 1)
                return
            }
        }
        updateNowPlaying()
    }

    func resume() {
        if needsReload || current == nil {
            if !queue.isEmpty { start(index: min(qIndex, queue.count - 1)) }
            return
        }
        guard !isPlaying else { return }
        try? AVAudioSession.sharedInstance().setActive(true)
        ensureEngine()
        let p = players[active]
        let useFade = fadeSeconds > 0
        p.volume = useFade ? 0 : 1
        p.play()
        isPlaying = true
        if useFade {
            ramp([(active, 0, 1)], duration: min(fadeSeconds, 1.5)) { }
        } else {
            rampTimer?.invalidate()
            rampTimer = nil
        }
        updateNowPlaying()
    }

    func pause() {
        guard isPlaying else { return }
        if crossfading { finishCrossfade() }
        isPlaying = false
        let p = players[active]
        if fadeSeconds > 0 {
            ramp([(active, p.volume, 0)], duration: min(fadeSeconds, 1.5)) { [weak self] in
                p.pause()
                p.volume = 1
                self?.updateNowPlaying()
            }
        } else {
            p.pause()
        }
        updateNowPlaying()
    }

    func seek(to seconds: Double) {
        guard current != nil else { return }
        let target = min(max(0, seconds), max(0, duration - 0.3))
        reload(at: target, play: isPlaying)
        currentTime = target
        updateNowPlaying()
    }

    // MARK: Carregamento

    @discardableResult
    private func load(_ t: Track, on i: Int, at start: Double) throws -> (url: URL, duration: Double) {
        let p = players[i]
        p.stop()
        tokens[i] += 1
        let token = tokens[i]

        var stale = false
        let url = try URL(resolvingBookmarkData: t.bookmark, options: [], relativeTo: nil, bookmarkDataIsStale: &stale)
        scoped[i]?.stopAccessingSecurityScopedResource()
        scoped[i] = url.startAccessingSecurityScopedResource() ? url : nil

        let file = try AVAudioFile(forReading: url)
        let fmt = file.processingFormat
        if connectedFormat[i] != fmt {
            engine.disconnectNodeOutput(p)
            engine.connect(p, to: blend, format: fmt)
            connectedFormat[i] = fmt
        }
        files[i] = file
        offsets[i] = start

        let sr = fmt.sampleRate
        let startFrame = AVAudioFramePosition(start * sr)
        let frames = AVAudioFrameCount(max(0, file.length - startFrame))
        guard frames > 0 else { throw NSError(domain: "TharlyanPlayer", code: 1) }

        p.scheduleSegment(file, startingFrame: startFrame, frameCount: frames, at: nil, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            DispatchQueue.main.async { self?.segmentFinished(slot: i, token: token) }
        }
        return (url, Double(file.length) / sr)
    }

    private func reload(at t: Double, play shouldPlay: Bool) {
        guard let c = current else { return }
        rampTimer?.invalidate()
        rampTimer = nil
        crossfading = false
        stopSlot(1 - active)
        do {
            let r = try load(c, on: active, at: t)
            duration = r.duration
            ensureEngine()
            players[active].volume = 1
            if shouldPlay { players[active].play() }
            isPlaying = shouldPlay
            online = true
        } catch {
            online = false
            isPlaying = false
            needsReload = true
        }
    }

    private func stopSlot(_ i: Int) {
        players[i].stop()
        tokens[i] += 1
        scoped[i]?.stopAccessingSecurityScopedResource()
        scoped[i] = nil
        files[i] = nil
    }

    private func ensureEngine() {
        if !engine.isRunning {
            engine.prepare()
            try? engine.start()
        }
    }

    private func segmentFinished(slot: Int, token: Int) {
        guard slot == active, token == tokens[slot], isPlaying else { return }
        if let n = nextIndex(auto: true) {
            start(index: n, fadeIn: false)
        } else {
            isPlaying = false
            players[active].stop()
            tokens[active] += 1
            currentTime = 0
            needsReload = true
            updateNowPlaying()
        }
    }

    // MARK: Fade e crossfade

    private func ramp(_ items: [(Int, Float, Float)], duration: Double, completion: @escaping () -> Void) {
        rampTimer?.invalidate()
        let startTime = Date()
        for (i, from, _) in items { players[i].volume = from }
        let d = max(0.05, duration)
        rampTimer = Timer.scheduledTimer(withTimeInterval: 0.02, repeats: true) { [weak self] t in
            guard let self = self else { t.invalidate(); return }
            let p = Float(min(1, Date().timeIntervalSince(startTime) / d))
            for (i, from, to) in items {
                self.players[i].volume = from + (to - from) * p
            }
            if p >= 1 {
                t.invalidate()
                self.rampTimer = nil
                completion()
            }
        }
    }

    private func beginCrossfade(to n: Int) {
        let old = active
        let new = 1 - active
        let t = queue[n]
        stopSlot(new)
        do {
            let r = try load(t, on: new, at: 0)
            qIndex = n
            current = t
            artwork = nil
            duration = r.duration
            currentTime = 0
            active = new
            crossfading = true
            ensureEngine()
            players[new].volume = 0
            players[new].play()
            ramp([(old, 1, 0), (new, 0, 1)], duration: crossfadeSeconds) { [weak self] in
                self?.finishCrossfade()
            }
            loadArtwork(for: t, url: r.url)
            updateNowPlaying()
        } catch {
            // se falhar, o fim normal da faixa avança para a próxima
        }
    }

    private func finishCrossfade() {
        rampTimer?.invalidate()
        rampTimer = nil
        if crossfading {
            stopSlot(1 - active)
            crossfading = false
        }
        players[active].volume = 1
    }

    // MARK: Tempo

    private func playbackTime() -> Double? {
        let p = players[active]
        guard let nt = p.lastRenderTime, let pt = p.playerTime(forNodeTime: nt) else { return nil }
        return Double(pt.sampleTime) / pt.sampleRate + offsets[active]
    }

    private func tick() {
        guard isPlaying, current != nil else { return }
        if let t = playbackTime() {
            currentTime = min(max(t, 0), duration)
        }
        if crossfadeSeconds > 0, !crossfading,
           duration > crossfadeSeconds * 2,
           duration - currentTime <= crossfadeSeconds,
           let n = nextIndex(auto: true) {
            beginCrossfade(to: n)
        }
    }

    // MARK: Recuperação (interrupções, troca de saída)

    private func recover() {
        guard current != nil else {
            ensureEngine()
            return
        }
        reload(at: currentTime, play: isPlaying)
    }

    private func handleInterruption(_ n: Notification) {
        guard let v = n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: v) else { return }
        if type == .began {
            if isPlaying {
                isPlaying = false
                players[active].pause()
                updateNowPlaying()
            }
        } else {
            let raw = n.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
            if AVAudioSession.InterruptionOptions(rawValue: raw).contains(.shouldResume), current != nil {
                try? AVAudioSession.sharedInstance().setActive(true)
                reload(at: currentTime, play: true)
                updateNowPlaying()
            }
        }
    }

    private func handleRouteChange(_ n: Notification) {
        guard let v = n.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
              let reason = AVAudioSession.RouteChangeReason(rawValue: v) else { return }
        if reason == .oldDeviceUnavailable {
            DispatchQueue.main.async { [weak self] in self?.pause() }
        }
    }

    // MARK: Medidores

    private func process(_ buffer: AVAudioPCMBuffer) {
        guard let ch = buffer.floatChannelData else { return }
        let n = Int(buffer.frameLength)
        guard n > 0 else { return }
        var pl: Float = 0
        var pr: Float = 0
        vDSP_maxmgv(ch[0], 1, &pl, vDSP_Length(n))
        if buffer.format.channelCount > 1 {
            vDSP_maxmgv(ch[1], 1, &pr, vDSP_Length(n))
        } else {
            pr = pl
        }
        let bands = analyzer.analyze(ch[0], count: n)
        let dl = max(-80, 20 * log10(max(pl, 1e-6)))
        let dr = max(-80, 20 * log10(max(pr, 1e-6)))
        DispatchQueue.main.async { [weak self] in
            self?.updateMeters(left: dl, right: dr, bands: bands)
        }
    }

    private func updateMeters(left: Float, right: Float, bands: [Float]) {
        guard UIApplication.shared.applicationState != .background else { return }
        meters.left = max(left, meters.left - 2.0)
        meters.right = max(right, meters.right - 2.0)
        var b = meters.bands
        for i in 0..<min(b.count, bands.count) {
            b[i] = max(bands[i], b[i] - 0.04)
        }
        meters.bands = b
    }

    // MARK: Capa e tela de bloqueio

    private func loadArtwork(for track: Track, url: URL) {
        Task { [weak self] in
            let img = await MetadataReader.artwork(url)
            await MainActor.run {
                guard let self = self, self.current?.id == track.id else { return }
                self.artwork = img
                self.updateNowPlaying()
            }
        }
    }

    private func updateNowPlaying() {
        guard let t = current else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: t.title,
            MPMediaItemPropertyArtist: t.artist.isEmpty ? "Tharlyan Player" : t.artist,
            MPMediaItemPropertyAlbumTitle: t.album,
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0
        ]
        if let img = artwork {
            info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: img.size) { _ in img }
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }
}
