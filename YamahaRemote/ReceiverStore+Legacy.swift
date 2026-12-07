import Foundation

/// Support for receivers that only speak the older Yamaha Network Control
/// XML API (YNC), such as an RX-A3040 without MusicCast firmware.
///
/// The app's state uses YXC conventions, so values are converted here:
///  - volume: index where dB = -80.5 + index × 0.5  (YNC sends tenths of dB)
///  - tone:   half-dB steps, -12…12                   (YNC sends tenths of dB)
///  - inputs: YNC input names, e.g. "HDMI1", "NET RADIO", "TUNER"
extension ReceiverStore {

    static let legacyPrograms = [
        "Hall in Munich", "Hall in Vienna", "Hall in Amsterdam", "Church in Freiburg", "Church in Royaumont",
        "Chamber", "Village Vanguard", "Warehouse Loft", "Cellar Club", "The Roxy Theatre", "The Bottom Line",
        "Sports", "Action Game", "Roleplaying Game", "Music Video", "Recital/Opera",
        "Standard", "Spectacle", "Sci-Fi", "Adventure", "Drama", "Mono Movie",
        "2ch Stereo", "7ch Stereo", "9ch Stereo", "Surround Decoder", "Straight",
    ]

    private func tag(_ zone: String) -> String { YNCClient.zoneTag(zone) }

    // MARK: Connect

    func legacyConnect() async throws {
        let config = try await ync.query("<System><Config>GetParam</Config></System>")
        model = config.string("Model_Name") ?? "Yamaha receiver"
        deviceName = model
        let features = config.at("Feature_Existence")

        var zoneIDs = ["main"]
        for (id, key) in [("zone2", "Zone_2"), ("zone3", "Zone_3"), ("zone4", "Zone_4")]
        where features?.string(key) == "1" {
            zoneIDs.append(id)
        }

        let programs = await legacyProgramList()
        var parsedInputs: [String: InputSource] = [:]
        var newNames: [String: String] = [:]
        var newZones: [ZoneInfo] = []

        for id in zoneIDs {
            let t = tag(id)
            var inputIDs: [String] = []
            if let list = try? await ync.query("<\(t)><Input><Input_Sel_Item>GetParam</Input_Sel_Item></Input></\(t)>"),
               let items = list.at("Input/Input_Sel_Item") {
                for item in items.children {
                    guard let param = item.string("Param"), !param.isEmpty else { continue }
                    inputIDs.append(param)
                    let title = item.string("Title") ?? ""
                    if !title.isEmpty { newNames[param] = title }
                    let src = item.string("Src_Name") ?? ""
                    let type: String
                    if src.isEmpty { type = "none" }
                    else if src.lowercased() == "tuner" { type = "tuner" }
                    else { type = "netusb" }
                    parsedInputs[param] = InputSource(id: param, playInfoType: type)
                    if !src.isEmpty { legacySources[param] = src }
                }
            }
            var funcs: Set<String> = ["power", "volume", "mute", "sleep"]
            var info = ZoneInfo(id: id, name: Self.prettify(id), inputs: inputIDs,
                                soundPrograms: [], functions: funcs)
            if id == "main" {
                funcs.formUnion(["sound_program", "pure_direct", "enhancer", "surround_3d", "adaptive_drc",
                                 "tone_control", "dialogue_level", "dialogue_lift", "scene"])
                info.functions = funcs
                info.soundPrograms = programs
                info.sceneCount = 4
                info.dialogue = NumericRange(min: 0, max: 3, step: 1)
                info.dialogueLift = NumericRange(min: 0, max: 5, step: 1)
            } else {
                info.sceneCount = 0
            }
            info.volume = NumericRange(min: 0, max: 194, step: 1)   // -80.5 … +16.5 dB
            info.tone = NumericRange(min: -12, max: 12, step: 1)    // -6 … +6 dB
            newZones.append(info)
        }

        inputs = parsedInputs
        names = newNames
        zones = newZones
        tunerBands = ["fm", "am"]
        tunerPresetType = "common"
        systemFuncs = ["hdmi_out_1", "hdmi_out_2"]
        legacy = true
    }

    /// Reads the sound program names from the receiver's own description file,
    /// falling back to the RX-A3040's list.
    private func legacyProgramList() async -> [String] {
        guard let url = URL(string: "http://\(host)/YamahaRemoteControl/desc.xml"),
              let download = try? await URLSession.shared.data(from: url) else { return Self.legacyPrograms }
        let text = String(decoding: download.0, as: UTF8.self)
        guard let anchor = text.range(of: ">Hall in Munich<") else { return Self.legacyPrograms }
        // Walk back to the start of the enclosing parameter list and forward to its end.
        let before = text[..<anchor.lowerBound]
        let start = before.range(of: "<Param_1", options: .backwards)?.lowerBound ?? anchor.lowerBound
        let end = text.range(of: "</Param_1>", range: anchor.upperBound..<text.endIndex)?.upperBound ?? text.endIndex
        let block = String(text[start..<end])
        var result: [String] = []
        var search = block.startIndex..<block.endIndex
        while let open = block.range(of: "<Direct", range: search),
              let gt = block.range(of: ">", range: open.upperBound..<block.endIndex),
              let close = block.range(of: "</Direct>", range: gt.upperBound..<block.endIndex) {
            let value = String(block[gt.upperBound..<close.lowerBound])
                .replacingOccurrences(of: "&amp;", with: "&")
                .trimmingCharacters(in: .whitespaces)
            if !value.isEmpty && !result.contains(value) { result.append(value) }
            search = close.upperBound..<block.endIndex
        }
        if result.count < 5 { return Self.legacyPrograms }
        if !result.contains("Straight") { result.append("Straight") }
        return result
    }

    // MARK: Status

    func legacyRefreshStatus(_ id: String) async {
        let t = tag(id)
        guard let z = try? await ync.query("<\(t)><Basic_Status>GetParam</Basic_Status></\(t)>"),
              let b = z.child("Basic_Status") else { return }
        var st = status[id] ?? ZoneStatus()
        st.power = b.string("Power_Control/Power") == "On"
        let sleep = b.string("Power_Control/Sleep") ?? "Off"
        st.sleep = Int(sleep.split(separator: " ").first ?? "") ?? 0
        if let tenths = b.int("Volume/Lvl/Val") {
            st.volume = (tenths + 805) / 5
            st.actualVolume = Double(tenths) / 10
            st.actualUnit = "dB"
        }
        st.mute = b.string("Volume/Mute") == "On"
        st.input = b.string("Input/Input_Sel") ?? st.input
        if b.string("Surround/Program_Sel/Current/Straight") == "On" {
            st.soundProgram = "Straight"
        } else if let p = b.string("Surround/Program_Sel/Current/Sound_Program") {
            st.soundProgram = p
        }
        if let e = b.string("Surround/Program_Sel/Current/Enhancer") { st.flags["enhancer"] = e == "On" }
        if let d = b.string("Surround/_3D_Cinema_DSP") { st.flags["surround_3d"] = d != "Off" }
        if let p = b.string("Sound_Video/Pure_Direct/Mode") { st.flags["pure_direct"] = p == "On" }
        if let a = b.string("Sound_Video/Adaptive_DRC") { st.flags["adaptive_drc"] = a != "Off" }
        if let bass = b.int("Sound_Video/Tone/Bass/Val") { st.bass = bass / 5 }
        if let treble = b.int("Sound_Video/Tone/Treble/Val") { st.treble = treble / 5 }
        if let l = b.int("Sound_Video/Dialogue_Adjust/Dialogue_Lvl") { st.dialogue = l }
        if let l = b.int("Sound_Video/Dialogue_Adjust/Dialogue_Lift") { st.dialogueLift = l }
        if status[id] != st { status[id] = st }
    }

    func legacyRefreshSystem() async {
        if let s = try? await ync.query("<System><Sound_Video><HDMI><Output>GetParam</Output></HDMI></Sound_Video></System>") {
            var st = system
            if let o = s.string("Sound_Video/HDMI/Output/OUT_1") { st.flags["hdmi_out_1"] = o == "On" }
            if let o = s.string("Sound_Video/HDMI/Output/OUT_2") { st.flags["hdmi_out_2"] = o == "On" }
            system = st
        }
        if let on = try? await ync.partyModeIsOn() { partyMode = on }
    }

    // MARK: Zone actions

    func legacyZonePut(_ inner: String) {
        let t = tag(zoneID)
        run { try await self.ync.put(t, inner) }
    }

    func legacyPower(_ on: Bool) { legacyZonePut("<Power_Control><Power>\(on ? "On" : "Standby")</Power></Power_Control>") }

    func legacyAllOff() {
        let tags = zones.map { tag($0.id) }
        run {
            for t in tags { try? await self.ync.put(t, "<Power_Control><Power>Standby</Power></Power_Control>") }
            for z in self.zones { await self.legacyRefreshStatus(z.id) }
        }
    }

    func legacySetVolume(index: Int, refresh: Bool) {
        let tenths = index * 5 - 805
        let t = tag(zoneID)
        run({ try await self.ync.put(t, "<Volume><Lvl><Val>\(tenths)</Val><Exp>1</Exp><Unit>dB</Unit></Lvl></Volume>") },
            refresh: refresh)
    }

    func legacyMute(_ on: Bool) { legacyZonePut("<Volume><Mute>\(on ? "On" : "Off")</Mute></Volume>") }

    func legacyInput(_ id: String) {
        legacyZonePut("<Input><Input_Sel>\(YNCClient.xmlEscape(id))</Input_Sel></Input>")
    }

    func legacyProgram(_ p: String) {
        if p == "Straight" {
            legacyZonePut("<Surround><Program_Sel><Current><Straight>On</Straight></Current></Program_Sel></Surround>")
        } else {
            let t = tag(zoneID)
            run {
                try? await self.ync.put(t, "<Surround><Program_Sel><Current><Straight>Off</Straight></Current></Program_Sel></Surround>")
                try await self.ync.put(t, "<Surround><Program_Sel><Current><Sound_Program>\(YNCClient.xmlEscape(p))</Sound_Program></Current></Program_Sel></Surround>")
            }
        }
    }

    func legacyFlag(_ id: String, _ on: Bool) {
        switch id {
        case "pure_direct": legacyZonePut("<Sound_Video><Pure_Direct><Mode>\(on ? "On" : "Off")</Mode></Pure_Direct></Sound_Video>")
        case "enhancer": legacyZonePut("<Surround><Program_Sel><Current><Enhancer>\(on ? "On" : "Off")</Enhancer></Current></Program_Sel></Surround>")
        case "surround_3d": legacyZonePut("<Surround><_3D_Cinema_DSP>\(on ? "Auto" : "Off")</_3D_Cinema_DSP></Surround>")
        case "adaptive_drc": legacyZonePut("<Sound_Video><Adaptive_DRC>\(on ? "Auto" : "Off")</Adaptive_DRC></Sound_Video>")
        default: errorMessage = "That setting isn't available on this receiver."
        }
    }

    func legacyTone(bass: Int, treble: Int) {
        legacyZonePut("<Sound_Video><Tone><Bass><Val>\(bass * 5)</Val><Exp>1</Exp><Unit>dB</Unit></Bass><Treble><Val>\(treble * 5)</Val><Exp>1</Exp><Unit>dB</Unit></Treble></Tone></Sound_Video>")
    }

    func legacyDialogue(level: Int? = nil, lift: Int? = nil) {
        if let level { legacyZonePut("<Sound_Video><Dialogue_Adjust><Dialogue_Lvl>\(level)</Dialogue_Lvl></Dialogue_Adjust></Sound_Video>") }
        if let lift { legacyZonePut("<Sound_Video><Dialogue_Adjust><Dialogue_Lift>\(lift)</Dialogue_Lift></Dialogue_Adjust></Sound_Video>") }
    }

    func legacySleep(_ minutes: Int) {
        legacyZonePut("<Power_Control><Sleep>\(minutes == 0 ? "Off" : "\(minutes) min")</Sleep></Power_Control>")
    }

    func legacyHdmiOut(_ id: String, _ on: Bool) {
        let out = id == "hdmi_out_2" ? "OUT_2" : "OUT_1"
        run({
            try await self.ync.send("<System><Sound_Video><HDMI><Output><\(out)>\(on ? "On" : "Off")</\(out)></Output></HDMI></Sound_Video></System>")
            await self.legacyRefreshSystem()
        }, refresh: false)
    }

    // MARK: Tuner

    func legacyRefreshTuner() async {
        guard let t = try? await ync.query("<Tuner><Play_Info>GetParam</Play_Info></Tuner>"),
              let p = t.child("Play_Info") else { return }
        var ts = tuner
        ts.band = (p.string("Tuning/Band") ?? "FM").lowercased()
        if let val = p.int("Tuning/Freq/Current/Val") {
            if ts.band == "fm" { ts.fmKHz = val * 10 } else { ts.amKHz = val }
        }
        ts.presetNumber = p.int("Preset/Preset_Sel") ?? 0
        ts.rdsName = p.string("Meta_Info/Program_Service") ?? ""
        ts.rdsText = p.string("Meta_Info/Radio_Text_A") ?? ""
        if tuner != ts { tuner = ts }
    }

    func legacyLoadTunerPresets() async {
        guard let t = try? await ync.query("<Tuner><Play_Control><Preset><Data>GetParam</Data></Preset></Play_Control></Tuner>"),
              let data = t.at("Play_Control/Preset/Data") else { return }
        tunerPresets = data.children.compactMap { item -> Preset? in
            guard let num = item.int("Param") ?? Int(item.name.replacingOccurrences(of: "Item_", with: "")),
                  let title = item.string("Title"), !title.isEmpty else { return nil }
            return Preset(id: num, title: title, subtitle: "")
        }
    }

    private func tunerPut(_ inner: String) {
        run { try await self.ync.put("Tuner", "<Play_Control>\(inner)</Play_Control>") }
    }

    func legacyTunerBand(_ band: String) { tunerPut("<Tuning><Band>\(band.uppercased())</Band></Tuning>") }

    func legacyTunerTune(_ dir: String) {
        let word = ["up": "Up", "down": "Down", "auto_up": "Auto Up", "auto_down": "Auto Down"][dir] ?? "Up"
        let band = tuner.band.uppercased()
        tunerPut("<Tuning><Freq><\(band)><Val>\(word)</Val><Exp></Exp><Unit></Unit></\(band)></Freq></Tuning>")
    }

    func legacyTunerFrequency(_ khz: Int) {
        if tuner.band == "fm" {
            tunerPut("<Tuning><Freq><FM><Val>\(khz / 10)</Val><Exp>2</Exp><Unit>MHz</Unit></FM></Freq></Tuning>")
        } else {
            tunerPut("<Tuning><Freq><AM><Val>\(khz)</Val><Exp>0</Exp><Unit>kHz</Unit></AM></Freq></Tuning>")
        }
    }

    func legacyTunerPreset(_ n: Int) { tunerPut("<Preset><Preset_Sel>\(n)</Preset_Sel></Preset>") }
    func legacyTunerStepPreset(next: Bool) { tunerPut("<Preset><Preset_Sel>\(next ? "Up" : "Down")</Preset_Sel></Preset>") }

    // MARK: Network / USB sources

    var legacySource: String? { legacySources[current.input] }

    func legacyRefreshNet() async {
        guard let src = legacySource,
              let r = try? await ync.query("<\(src)><Play_Info>GetParam</Play_Info></\(src)>"),
              let p = r.child("Play_Info") else { return }
        var np = NowPlaying()
        np.input = current.input
        np.playback = (p.string("Playback_Info") ?? "Stop").lowercased()
        np.repeatMode = (p.string("Play_Mode/Repeat") ?? "Off").lowercased()
        np.shuffle = (p.string("Play_Mode/Shuffle") ?? "Off").lowercased()
        np.artist = p.string("Meta_Info/Artist") ?? p.string("Meta_Info/Station") ?? ""
        np.album = p.string("Meta_Info/Album") ?? ""
        np.track = p.string("Meta_Info/Song") ?? p.string("Meta_Info/Track") ?? ""
        if let art = p.string("Album_ART/URL"), !art.isEmpty, !art.hasSuffix(".ymf") {
            np.artURL = yxc.absoluteURL(art)
        }
        if nowPlaying != np { nowPlaying = np }
    }

    func legacyPlayback(_ action: String) {
        guard let src = legacySource else { return }
        let word = ["play": "Play", "pause": "Pause", "stop": "Stop", "next": "Skip Fwd", "previous": "Skip Rev"][action] ?? "Play"
        run { try await self.ync.put(src, "<Play_Control><Playback>\(word)</Playback></Play_Control>") }
    }

    func legacyToggleRepeat() {
        guard let src = legacySource else { return }
        let next = ["off": "One", "one": "All", "all": "Off"][nowPlaying.repeatMode] ?? "Off"
        run { try await self.ync.put(src, "<Play_Control><Play_Mode><Repeat>\(next)</Repeat></Play_Mode></Play_Control>") }
    }

    func legacyToggleShuffle() {
        guard let src = legacySource else { return }
        let next = nowPlaying.shuffle == "off" ? "On" : "Off"
        run { try await self.ync.put(src, "<Play_Control><Play_Mode><Shuffle>\(next)</Shuffle></Play_Mode></Play_Control>") }
    }

    // MARK: Browsing (8 lines per page)

    private func legacyListInfo(_ src: String) async throws -> XMLNode? {
        for _ in 0..<10 {
            let r = try await ync.query("<\(src)><List_Info>GetParam</List_Info></\(src)>")
            if let info = r.child("List_Info"), info.string("Menu_Status") != "Busy" { return info }
            try? await Task.sleep(nanoseconds: 300_000_000)
        }
        return nil
    }

    func legacyLoadList(index: Int) async {
        guard let src = legacySource else {
            errorMessage = "This input can't be browsed."
            return
        }
        do {
            if index > 0 {
                try await ync.put(src, "<List_Control><Jump_Line>\(index + 1)</Jump_Line></List_Control>")
            }
            guard let info = try await legacyListInfo(src) else { return }
            var b = (browse.input == current.input && index > 0) ? browse : BrowseState()
            b.input = current.input
            b.title = info.string("Menu_Name") ?? name(current.input)
            b.layer = max((info.int("Menu_Layer") ?? 1) - 1, 0)
            b.total = info.int("Cursor_Position/Max_Line") ?? 0
            let currentLine = info.int("Cursor_Position/Current_Line") ?? (index + 1)
            let pageStart = ((currentLine - 1) / 8) * 8
            var newItems: [ListItem] = []
            for n in 1...8 {
                guard let line = info.at("Current_List/Line_\(n)"),
                      let text = line.string("Txt"), !text.isEmpty else { continue }
                let attr = line.string("Attribute") ?? ""
                let bits = attr == "Container" ? 0x2 : (attr.hasPrefix("Unplayable") ? 0 : 0x4)
                newItems.append(ListItem(id: pageStart + n - 1, text: text, attribute: bits))
            }
            if index == 0 { b.items = newItems } else {
                b.items.append(contentsOf: newItems.filter { n in !b.items.contains { $0.id == n.id } })
            }
            browse = b
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func legacyOpenListItem(_ item: ListItem) async {
        guard let src = legacySource else { return }
        do {
            try await ync.put(src, "<List_Control><Jump_Line>\(item.id + 1)</Jump_Line></List_Control>")
            try await ync.put(src, "<List_Control><Direct_Sel>Line_\(item.id % 8 + 1)</Direct_Sel></List_Control>")
            try? await Task.sleep(nanoseconds: 400_000_000)
            if item.canSelect { await legacyLoadList(index: 0) } else { await legacyRefreshNet() }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func legacyListBack() async {
        guard let src = legacySource else { return }
        do {
            try await ync.put(src, "<List_Control><Cursor>Back</Cursor></List_Control>")
            try? await Task.sleep(nanoseconds: 300_000_000)
            await legacyLoadList(index: 0)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
