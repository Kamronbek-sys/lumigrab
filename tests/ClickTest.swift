// Clicks the app's real window, outside the screen: where the sidebar leads, how videos are chosen and ticked with
// Shift and Command, that settings open their small panels, that pages fit without scrolling, that the times of
// a part can be typed, and what happens to a pasted link. Nothing is downloaded: the app is told it has no tools.
// Usage: lumigrab-clicktest [group …]   (list, videos, fit, settings, paste, offers, channel, titles, news, others, endless, topics, makers, links, account; all without one)
// The groups "first", "player", "above", "extras", "stopped" and "online" have to be named and need WATCH_FILE=<an mp4 of 20 s with sound> and WATCH_FOLDER=<folder of scripts/teststream.py>.
import AppKit
import SwiftUI

@main
struct ClickTest {
    @MainActor static var failed = 0
    @MainActor static var window: NSWindow!
    @MainActor static var m: AppModel { AppModel.shared }

    @MainActor static func ok(_ name: String, _ good: Bool, _ more: String = "") {
        if !good { failed += 1 }
        print("\(good ? "✓" : "✗") \(name)\(good || more.isEmpty ? "" : ": " + more)")
    }

    @MainActor static func wait(_ s: Double) async { try? await Task.sleep(nanoseconds: UInt64(s * 1_000_000_000)) }

    /// A window that stays beside every screen. An ordinary one is brought back by the system, and then the user's mouse gets into the test.
    final class Outside: NSWindow { override func constrainFrameRect(_ r: NSRect, to screen: NSScreen?) -> NSRect { r } }

    /// The whole window of the app at this size.
    @MainActor static func show(_ w: CGFloat, _ h: CGFloat) async {
        window?.orderOut(nil)
        window = Outside(contentRect: NSRect(x: 0, y: 0, width: w, height: h), styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        let host = NSHostingView(rootView: MainView().environment(m))
        host.safeAreaRegions = []
        window.contentView = host
        window.setFrameOrigin(NSPoint(x: -20000, y: -20000))
        window.orderFrontRegardless()
        await wait(0.8)
    }

    // MARK: Finding things the way VoiceOver does

    struct Thing { let label: String; let role: NSAccessibility.Role?; let frame: NSRect; let chosen: Bool; var value = "" }

    @MainActor static func things(_ w: NSWindow? = nil) -> [Thing] {
        let w = w ?? window!
        var out: [Thing] = []
        // A menu names itself with styled text, not with a plain string.
        func words(_ e: AnyObject, _ question: String) -> String? {
            let s = NSSelectorFromString(question)
            guard let o = e as? NSObject, o.responds(to: s), let answer = o.perform(s)?.takeUnretainedValue() else { return nil }
            return ((answer as? NSAttributedString)?.string ?? answer as? String)?.nonEmpty
        }
        // SwiftUI's own elements answer these questions without declaring the protocol.
        func walk(_ e: AnyObject, _ depth: Int) {
            guard depth < 60 else { return }
            let label = words(e, "accessibilityLabel") ?? words(e, "accessibilityTitle") ?? words(e, "accessibilityValue") ?? ""   // plain text is a value
            out.append(Thing(label: label, role: e.accessibilityRole?(), frame: w.convertFromScreen(e.accessibilityFrame?() ?? .zero), chosen: e.isAccessibilitySelected?() ?? false, value: words(e, "accessibilityValue") ?? ""))
            (e.accessibilityChildren?() ?? []).forEach { walk($0 as AnyObject, depth + 1) }
        }
        if let v = w.contentView { walk(v, 0) }
        return out
    }

    @MainActor static func find(_ label: String, _ role: NSAccessibility.Role? = nil) -> Thing? {
        things().first { $0.label == label && $0.frame.width > 0 && (role == nil || $0.role == role) }
    }

    // MARK: The mouse

    /// A mouse click that goes through the app's own event queue, like a real one.
    @MainActor static func click(_ p: NSPoint, _ keys: NSEvent.ModifierFlags = []) async {
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let e = NSEvent.mouseEvent(with: type, location: p, modifierFlags: keys, timestamp: ProcessInfo.processInfo.systemUptime,
                                       windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1,
                                       pressure: type == .leftMouseDown ? 1 : 0)!
            NSApp.postEvent(e, atStart: false)
            // A finger doesn't leave the button at once either.
            if type == .leftMouseDown { await wait(0.06) }
        }
        await wait(0.35)
    }

    /// What VoiceOver does when it is told to press something.
    @MainActor static func pressByVoice(_ label: String) {
        func walk(_ e: AnyObject) -> Bool {
            if e.accessibilityLabel?() == label, e.accessibilityPerformPress?() == true { return true }
            return (e.accessibilityChildren?() ?? []).contains { walk($0 as AnyObject) }
        }
        if let v = window.contentView { _ = walk(v) }
    }

    @MainActor static func press(_ label: String) async {
        guard let t = find(label, .button) ?? find(label) else { ok("“\(label)” is there", false, "only " + things().filter { $0.role == .button }.map(\.label).joined(separator: " | ")); return }
        await click(NSPoint(x: t.frame.midX, y: t.frame.midY))
    }

    // MARK: Ticking the videos of a playlist

    static let count = 12

    @MainActor static func list() async {
        let entries = (1...count).map { ["id": "video\($0)", "title": "Video \($0)", "duration": 60, "url": "https://example.com/\($0)"] as [String: Any] }
        let info = VideoInfo(json: ["_type": "playlist", "id": "p", "title": "List", "entries": entries])
        m.go(.home)
        m.urlText = "https://example.com/list"
        m.info = info; m.analyzedURL = m.normalizedURL
        m.listing = .init(kind: .playlist, videos: info.entries.map(FoundVideo.init))
        m.playlistChoice = PlaylistChoice(count: count)
        await show(1240, 1000)
        func check(_ name: String, _ expected: [Int]) {
            let ticked = m.playlistChoice.chosen.map { $0 + 1 }
            ok(name, ticked == expected, "ticked \(ticked), expected \(expected)")
        }
        // A picture of the grid: its middle is not the round tick.
        let cards = things().filter { $0.role == .button && $0.label.hasPrefix("Video ") }
        guard cards.count == count else { ok("\(count) videos are in sight", false, "\(cards.map(\.label))"); return }
        func spot(_ n: Int) -> NSPoint {
            let f = cards.first { $0.label.hasPrefix("Video \(n),") || $0.label == "Video \(n)" }!.frame
            return NSPoint(x: f.midX, y: f.midY)
        }
        check("everything is ticked at first", Array(1...count))
        await click(spot(3))
        check("a click unticks one video", [1, 2] + Array(4...count))
        await press("None")
        check("“None” unticks everything", [])
        await click(spot(9), .shift)
        check("Shift right after “None” ticks only that video", [9])
        await click(spot(6), .shift)
        check("the next Shift-click ticks what is between", [6, 7, 8, 9])
        await press("None")
        await click(spot(2), .command)
        await click(spot(5), .command)
        await click(spot(11), .command)
        check("Command ticks videos one by one", [2, 5, 11])
        await click(spot(5), .command)
        check("Command on a ticked video unticks it", [2, 11])
        let card = cards.first { $0.label.hasPrefix("Video 8") }!.frame
        await click(NSPoint(x: card.minX + 18, y: card.maxY - 18), .command)
        check("Command works on the round tick too", [2, 8, 11])
        await click(spot(4), [.command, .shift])
        check("Command with Shift: one video", [2, 4, 8, 11])
        await press("All")
        check("“All” ticks everything", Array(1...count))
        clear()
    }

    // MARK: Choosing among found videos, and the sidebar

    static func found(_ n: Int) -> FoundVideo {
        var v = FoundVideo(link: "https://www.youtube.com/watch?v=clicktest0\(n)")
        v.title = "Found \(n)"; v.duration = 60; v.cover = nil
        return v
    }

    @MainActor static func videos() async {
        let all = (1...9).map(found)
        m.go(.home)
        m.urlText = "something"
        m.listing = .init(kind: .search("something"), videos: all)
        await show(1240, 1000)
        func spot(_ n: Int) -> NSPoint {
            let f = things().first { $0.role == .button && $0.label.hasPrefix("Found \(n)") }?.frame ?? .zero
            return NSPoint(x: f.midX, y: f.midY)
        }
        func picked() -> [String] { m.picks.map { $0.title.replacingOccurrences(of: "Found ", with: "") }.sorted() }
        await click(spot(2))
        ok("a click opens the video in the side panel", m.subject?.title == "Found 2" && m.picks.isEmpty, "\(m.subject?.title ?? "nothing"), \(picked())")
        ok("the side panel offers the devices", ["Computer", "iPhone", "Telegram", "Music"].allSatisfy { d in things().contains { $0.role == .button && $0.label.contains(d) && $0.frame.minX > 900 } })
        await click(spot(4), .command)
        ok("Command ticks another one", picked().contains("4"), "\(picked())")
        await click(spot(6))
        ok("while some are ticked, a click ticks too", picked().contains("6"), "\(picked())")
        await click(spot(6))
        ok("and unticks", !picked().contains("6"), "\(picked())")
        await click(spot(8), .shift)
        ok("Shift ticks everything between", Set(picked()).isSuperset(of: ["6", "7", "8"]), "\(picked())")
        await press("Cancel")
        ok("“Cancel” forgets the ticks", m.picks.isEmpty, "\(picked())")
        await press("Select all")
        ok("“Select all” ticks all of them", m.picks.count == 9, "\(m.picks.count)")
        await press("None")
        ok("“None” takes them back", m.picks.isEmpty, "\(m.picks.count)")
        await press("Customize")
        ok("the second tab shows the settings", m.tab == .custom && find("Exact format: Automatic") != nil)
        await press("One click")
        ok("and the first one the devices again", m.tab == .fast)
        for (name, place) in [("Downloads", AppModel.Place.downloads), ("Library", .library), ("Settings", .settings), ("Home", .home)] {
            await press(name)
            ok("the sidebar leads to “\(name)”", m.place == place, "\(m.place)")
        }
        ok("what was found is still there", m.listing?.videos.count == 9)

        // A narrow window: the panel comes only when it is called.
        m.panelOpen = false
        await show(680, 600)
        ok("narrow: the panel is hidden at first", find("Computer") == nil && !m.panelOpen)
        await click(spot(1))
        ok("narrow: a click on a video brings it", m.panelOpen, "")
        await press("Close")
        ok("narrow: and its button puts it away", !m.panelOpen)
        clear()
    }

    // MARK: Fitting

    static func video(dubbed: Bool) -> VideoInfo {
        var formats: [[String: Any]] = []
        for (i, h) in [2160, 1440, 1080, 720, 480, 360, 240, 144].enumerated() {
            formats.append(["format_id": "\(315 - i)", "ext": "webm", "width": h * 16 / 9, "height": h, "fps": 60, "vcodec": "vp9", "acodec": "none",
                            "dynamic_range": "HDR10", "tbr": h, "filesize": h * 100_000])
        }
        for (i, lang) in (dubbed ? ["en", "ru", "uz"] : ["en"]).enumerated() {
            formats.append(["format_id": "251-\(i)", "ext": "webm", "vcodec": "none", "acodec": "opus", "abr": 135, "tbr": 135, "filesize": 9_000_000, "language": lang])
        }
        return VideoInfo(json: ["id": "clicktest01", "title": "A video with a rather long title that takes two lines of the card", "uploader": "Somebody",
                                "duration": 635, "view_count": 21_400_000, "upload_date": "20141110", "formats": formats, "subtitles": ["en": [], "ru": []]])
    }

    @MainActor static func open(dubbed: Bool, _ tab: AppModel.Tab) {
        var v = found(1)
        v.title = "A video with a rather long title that takes two lines of the card"
        m.go(.home)
        m.urlText = v.link
        m.listing = .init(kind: .link, videos: [v])
        m.subject = v
        m.info = video(dubbed: dubbed); m.analyzedURL = m.targetURL; m.analyzeError = nil
        m.tab = tab
        m.panelOpen = true
    }

    /// The highest scrolling area whose left edge is right of `x`: how high its content is, and how high it is itself.
    @MainActor static func scroll(from x: CGFloat) -> (need: CGFloat, have: CGFloat)? {
        var all: [NSScrollView] = []
        func walk(_ v: NSView) { if let s = v as? NSScrollView { all.append(s) }; v.subviews.forEach(walk) }
        walk(window.contentView!)
        return all.filter { $0.convert($0.bounds, to: nil).minX >= x && $0.frame.height > 100 }.max { $0.frame.height < $1.frame.height }
            .map { ($0.documentView?.frame.height ?? 0, $0.contentView.bounds.height) }
    }

    @MainActor static func fit() async {
        for (w, h, panel) in [(1240, 820, 900), (900, 700, 560), (860, 768, 520), (680, 600, 330)] as [(CGFloat, CGFloat, CGFloat)] {
            m.options = DownloadOptions()
            open(dubbed: true, .fast)
            await show(w, h)
            func check(_ name: String, from x: CGFloat) {
                let s = scroll(from: x)
                ok("\(Int(w))×\(Int(h)), \(name): no scrolling", s != nil && s!.need <= s!.have + 1, s.map { "it is \(Int($0.need)) high, the window has \(Int($0.have))" } ?? "no such area")
            }
            check("one click", from: panel)
            // In the smallest window eight settings, the film strip and the button have no room at once.
            if h > 600 {
                for (name, mode, more) in [("video + audio", DownloadMode.videoAudio, false), ("everything on", .videoAudio, true), ("audio only", .audioOnly, false)] {
                    m.options = DownloadOptions(); m.options.mode = mode
                    if more { m.options.subtitles = true; m.options.reencode = true }
                    open(dubbed: more, .custom)
                    await wait(0.5)
                    check(name, from: panel)
                    shot("fit-\(Localizer.shared.code)-\(Int(w))-\(name)")
                }
            }
            m.options = DownloadOptions()
            m.go(.settings)
            // Saved videos open in the Mac's player (longer words) or in the app itself.
            for here in [false, true] {
                m.playsHere = here
                await wait(0.5)
                let name = "Settings" + (here ? "" : ", the Mac's player")
                check(name, from: 60)
                // No word is broken in the middle: every text is at least as wide as its longest word (some languages don't put spaces between words).
                let broken = things().filter { $0.role == .staticText }.compactMap { t -> String? in
                    let size: CGFloat = Int(t.frame.height.rounded()) % 13 == 0 ? 10 : 13
                    let words = (t.value.isEmpty ? t.label : t.value).split(whereSeparator: { " -/".contains($0) }).map(String.init)
                    guard t.frame.height > 20, words.count > 1, !["th", "ja", "zh-Hans", "zh-Hant"].contains(Localizer.shared.code), let long = words.map({ ($0 as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: size)]).width }).max() else { return nil }
                    return long > t.frame.width + 1 ? words.joined(separator: " ") + " (\(Int(t.frame.width)))" : nil
                }
                ok("\(Int(w))×\(Int(h)), \(name): no word is broken", broken.isEmpty, broken.joined(separator: "; "))
            }
            // What the app's window takes as its smallest size.
            let real = window.contentView!.frame.size, least = NSHostingController(rootView: MainView().environment(m)).sizeThatFits(in: .zero)
            ok("\(Int(w))×\(Int(h)): the content doesn't push the window", real == NSSize(width: w, height: h) && least.width <= 680 && least.height <= 600, "\(real), needs \(least)")
        }
        clear()
    }

    // MARK: Words that don't fit their place

    /// The app's own words, cut with "…" or pressed smaller than they may be: said to be wider than where they stand.
    @MainActor static func words() async {
        let code = Localizer.shared.code
        let own = (try? JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: "Resources/Localization/\(code).json")))) as? [String: String] ?? [:]
        let texts = Set(own.values)
        ok("the words of “\(code)” are there", texts.count > 300)
        func width(_ s: String, _ size: CGFloat) -> CGFloat { (s as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: size)]).width }
        func look(_ name: String) {
            var cut: [String] = []
            for t in things() where t.frame.width > 0 {
                let s = t.value.isEmpty ? t.label : t.value
                guard texts.contains(s) else { continue }
                if t.role == .staticText, t.frame.height < 24 {
                    // One line: its height tells the size of the letters.
                    let size = [13: 10, 14: 11, 15: 12, 16: 13, 18: 15, 19: 15, 20: 17, 21: 17][Int(t.frame.height.rounded())] ?? 10
                    if width(s, CGFloat(size)) * 0.8 > t.frame.width + 2 { cut.append("\(s) (\(Int(t.frame.width)) of \(Int(width(s, CGFloat(size)))))") }
                } else if t.role == .button || t.role == .radioButton, t.frame.width > 50, t.frame.height < 34, width(s, 12) * 0.75 > t.frame.width - 16 {
                    cut.append("[\(s)] (\(Int(t.frame.width)) of \(Int(width(s, 12)) + 16))")
                }
            }
            ok("\(name): every word is whole", cut.isEmpty, Set(cut).sorted().joined(separator: "; "))
        }
        for (w, h) in [(1240, 820), (900, 700), (680, 600)] as [(CGFloat, CGFloat)] {
            clear()
            m.options = DownloadOptions(); m.options.subtitles = true; m.options.reencode = true
            m.go(.home); await show(w, h); look("\(Int(w)), the first page")
            open(dubbed: true, .fast); await wait(0.4); look("\(Int(w)), one click")
            open(dubbed: true, .custom); await wait(0.4); look("\(Int(w)), own settings")
            for page in [AppModel.Place.downloads, .library, .settings] { m.go(page); await wait(0.4); look("\(Int(w)), \(page)") }
        }
        m.options = DownloadOptions(); clear()
    }

    // MARK: The settings of a video

    @MainActor static func settings() async {
        m.options = DownloadOptions()
        open(dubbed: false, .custom)
        await show(1240, 820)
        func panels() -> Int { NSApp.windows.filter { $0.isVisible && String(describing: type(of: $0)).contains("Popover") }.count }
        for name in ["HDR", "Format", "Convert", "Subtitles"] {
            let before = scroll(from: 900)?.need
            guard let t = things().filter({ $0.role == .button && $0.label.hasPrefix(name) && $0.frame.minX > 900 }).first else { ok("“\(name)” is there", false, things().filter { $0.role == .button && $0.frame.minX > 900 }.map(\.label).joined(separator: " | ")); continue }
            let p = NSPoint(x: t.frame.maxX - 20, y: t.frame.midY)
            await click(p)
            for _ in 0..<10 where panels() == 0 { await wait(0.1) }
            ok("“\(name)”: a click opens its panel", panels() == 1, "\(panels()) panels")
            ok("“\(name)”: the page stays as it was", scroll(from: 900)?.need == before)
            await click(p)
            for _ in 0..<15 where panels() > 0 { await wait(0.1) }
            ok("“\(name)”: the next click closes it", panels() == 0)
        }
        await press("No sponsors")
        ok("a chip switches on", m.options.sponsorBlock)
        await press("No sponsors")
        ok("and off", !m.options.sponsorBlock)

        // The part of the video (635 s long). Made-up drags don't reach SwiftUI here, not even a plain circle:
        // the strip's arithmetic is checked instead, and dragging by hand in the app itself.
        let points: [CGFloat] = [0, 10, 107, 204, 394, 500], times = points.map { ClipSlider.time(at: $0, width: 394, total: 600) }
        ok("a point on the strip is a time", times == [0, 0, 156, 311, 600, 600], "\(times)")
        func fields() -> [NSTextField] {
            var out: [NSTextField] = []
            func walk(_ v: NSView) { if let f = v as? NSTextField, f.isEditable, f.convert(f.bounds, to: nil).minX > 900 { out.append(f) }; v.subviews.forEach(walk) }
            walk(window.contentView!)
            return out.sorted { $0.convert($0.bounds, to: nil).minX < $1.convert($1.bounds, to: nil).minX }
        }
        guard fields().count == 2 else { ok("two times to type", false, "\(fields().count)"); return }
        // Typing: the way the keyboard does it, letter by letter.
        func enter(_ i: Int, _ text: String) async {
            let f = fields()[i]
            window.makeFirstResponder(f)
            (f.currentEditor() as? NSTextView)?.selectAll(nil)
            for ch in text { (f.currentEditor() as? NSTextView)?.insertText(String(ch), replacementRange: NSRange(location: NSNotFound, length: 0)); await wait(0.03) }
            await wait(0.2)
        }
        await enter(0, "1:30"); await enter(1, "2.10")
        ok("typed times count: 1:30 and 2.10", m.options.clip == ClipRange(start: 90, end: 130), "\(String(describing: m.options.clip))")
        ok("both fields show them", fields().map(\.stringValue) == ["1:30", "2.10"], "\(fields().map(\.stringValue))")
        await enter(1, "99:99")
        ok("an impossible time never leaves the video", m.options.clip?.start == 90 && (m.options.clip?.end ?? 0) <= 635, "\(String(describing: m.options.clip))")
        window.makeFirstResponder(nil)
        await press("Whole video")
        ok("“Whole video” forgets the part", m.options.clip == nil)
        clear()
    }

    // MARK: Pasting

    /// A link that comes from the clipboard, through the field itself. A clipboard of our own: the user's stays as it is.
    @MainActor static func paste() async {
        m.go(.home)
        await show(860, 768)
        let board = NSPasteboard(name: NSPasteboard.Name("lumigrab-clicktest-\(ProcessInfo.processInfo.processIdentifier)"))
        func paste(_ text: String, all: Bool = true) async {
            var field: NSTextField?
            func walk(_ v: NSView) { if field == nil, let f = v as? NSTextField, f.isEditable { field = f }; v.subviews.forEach(walk) }
            walk(window.contentView!)
            guard let field else { return }
            window.makeFirstResponder(field)
            guard let editor = field.currentEditor() as? NSTextView else { return }
            if all { editor.selectAll(nil) } else { editor.setSelectedRange(NSRange(location: editor.string.utf16.count, length: 0)) }
            board.clearContents(); board.setString(text, forType: .string)
            editor.readSelection(from: board)
            await wait(0.4)
        }
        let a = "https://youtu.be/aaaaaaaaaaa", b = "https://youtu.be/bbbbbbbbbbb", c = "https://vimeo.com/123456"
        await paste("Look at this: \(a)")
        ok("only the link stays of a pasted message", m.urlText == a, m.urlText)
        await paste(b, all: false)
        ok("a link pasted behind the old one takes its place", m.urlText == b, m.urlText)
        await paste("\(a)\n\(b)\n\(c)\n")
        ok("three pasted lines are three links", m.links == [a, b, c], "\(m.links) from \(m.urlText)")
        await paste("mountains of Uzbekistan")
        ok("words stay words", m.urlText == "mountains of Uzbekistan", m.urlText)
        board.releaseGlobally()
        clear()
    }

    // MARK: Suggestions below the search field

    /// A key that goes through the app's own event queue.
    @MainActor static func key(_ code: UInt16, _ character: Int) async {
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            let c = String(UnicodeScalar(character)!)
            NSApp.postEvent(NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                             context: nil, characters: c, charactersIgnoringModifiers: c, isARepeat: false, keyCode: code)!, atStart: false)
        }
        await wait(0.25)
    }

    @MainActor static func offers() async {
        var asked: [String] = []
        let singer = Channel(link: "https://www.youtube.com/channel/UCsinger", name: "Shakira", followers: 54_800_000)
        m.suggest.ask = { w in
            asked.append(w)
            if w == "zzz" { return [] }
            return [Suggestion(words: w + "akira", name: "Shakira", about: "Singer")] + (1...20).map { Suggestion(words: "\(w) \($0)") }
        }
        m.suggest.findChannels = { _ in [singer] }
        m.go(.home)
        await show(1240, 820)
        window.makeKeyAndOrderFront(nil)
        var field: NSTextField? {
            var found: NSTextField?
            func walk(_ v: NSView) { if found == nil, let f = v as? NSTextField, f.isEditable { found = f }; v.subviews.forEach(walk) }
            walk(window.contentView!)
            return found
        }
        func type(_ text: String, all: Bool = true) async {
            guard let f = field else { ok("the field is there", false); return }
            if f.currentEditor() == nil { window.makeFirstResponder(f) }
            guard let e = f.currentEditor() as? NSTextView else { ok("the field can be typed into", false); return }
            if all { e.selectAll(nil); e.insertText("", replacementRange: e.selectedRange()) }
            for ch in text { e.insertText(String(ch), replacementRange: NSRange(location: NSNotFound, length: 0)); await wait(0.03) }
            await wait(0.35)
        }
        func lines() -> [String] { m.suggest.shown.map { if case .words(let s) = $0 { s.words } else { "channel" } } }

        await type("sh")
        ok("typing opens the list", m.suggest.isOpen && lines().first == "shakira" && find("Shakira, Singer", .button) != nil, "\(lines()), \(things().filter { $0.role == .button }.map(\.label))")
        if let first = find("Shakira, Singer", .button), let f = field {
            let gap = f.convert(f.bounds, to: nil).minY - first.frame.maxY
            ok("the list hangs right below the field", gap > 5 && gap < 40, "\(gap)")
        }
        ok("not every letter is asked about", asked == ["sh"], "\(asked)")
        ok("two letters are too few for channels", !lines().contains("channel"))
        await type("a", all: false)
        await wait(0.8)
        ok("a channel follows after a rest", lines().last == "channel", "\(lines())")
        ok("the list fits the window", things().filter { $0.role == .button && $0.label.hasPrefix("sha ") }.allSatisfy { $0.frame.minY > 0 } && lines().count <= 13, "\(lines().count)")

        await key(125, NSDownArrowFunctionKey)
        ok("arrow down goes to the first line", m.urlText == "shaakira" && m.suggest.isOpen, m.urlText)
        await key(125, NSDownArrowFunctionKey)
        ok("and to the next", m.urlText == "sha 1", m.urlText)
        await key(126, NSUpArrowFunctionKey); await key(126, NSUpArrowFunctionKey)
        ok("up again: back to what was typed", m.urlText == "sha" && m.suggest.marked == nil && m.suggest.isOpen, m.urlText)
        await key(126, NSUpArrowFunctionKey)
        ok("up from the field: the last line, a channel", m.suggest.marked == .channel(singer) && m.urlText == "sha", "\(String(describing: m.suggest.marked)) \(m.urlText)")
        await key(53, 27)
        ok("Escape closes the list, the words stay", !m.suggest.isOpen && m.urlText == "sha", m.urlText)

        await type("mo")
        await key(125, NSDownArrowFunctionKey); await key(125, NSDownArrowFunctionKey)
        await key(36, 13)
        ok("Return searches for the marked line", m.listing?.kind == .search("mo 1") && !m.suggest.isOpen, "\(String(describing: m.listing?.kind))")
        await wait(0.3)
        ok("the list doesn't come back by itself", !m.suggest.isOpen)
        await type("ri")
        await press("ri 3")
        ok("a click on a line searches for it", m.listing?.kind == .search("ri 3") && m.urlText == "ri 3" && !m.suggest.isOpen, "\(String(describing: m.listing?.kind)) \(m.urlText)")
        await type("fo")
        await click(NSPoint(x: 260, y: 20))
        ok("a click beside the list only closes it", !m.suggest.isOpen && m.listing?.kind == .search("ri 3") && m.urlText == "fo", "\(m.suggest.isOpen) \(m.urlText)")
        await type("sha"); await wait(0.8)
        if let t = things().first(where: { $0.role == .button && $0.label.hasPrefix("Shakira, Subscribers") }) { await click(NSPoint(x: t.frame.midX, y: t.frame.midY)) }
        ok("a click on a channel shows that channel", m.listing?.kind == .channel(singer) && m.urlText == "Shakira", "\(String(describing: m.listing?.kind))")
        asked = []
        await type("https://youtu.be/aaaaaaaaaaa?x")
        ok("no address is sent to be completed", !asked.contains { $0.contains("youtu") } && !m.suggest.isOpen, "\(asked)")
        await type("zzz")
        ok("nothing to offer: no list", find("Suggestions") == nil)
        m.suggest.isOn = false; asked = []
        await type("moun")
        ok("switched off: nothing is asked, nothing opens", asked.isEmpty && !m.suggest.isOpen)
        m.suggest.isOn = true
        await show(680, 600); m.clearInfo(); m.urlText = ""; await wait(0.4)
        await type("sh")
        let low = things().filter { $0.role == .button && ($0.label.hasPrefix("sh ") || $0.label == "Shakira, Singer") }
        ok("in the smallest window the list fits too", low.count == m.suggest.shown.count && low.count > 5 && low.allSatisfy { $0.frame.minY > 0 && $0.frame.maxX <= 680 }, "\(low.count) \(lines().count) \(low.map(\.frame.minY).min() ?? -1)")
        UserDefaults.standard.removeObject(forKey: Suggester.key)
        clear()
    }

    // MARK: The window where a channel is added

    @MainActor static func channel() async {
        func made(_ name: String, _ n: Int?) -> Channel { Channel(link: "https://www.youtube.com/channel/UC\(name.filter(\.isLetter))", name: name, followers: n) }
        var asked: [String] = [], broken = false, slow = 0.1
        let p = m.picker
        p.find = { text in
            asked.append(text)
            try? await Task.sleep(nanoseconds: UInt64(slow * 1_000_000_000))
            if broken { throw AppModel.EngineError(text: L("yt.net")) }
            if text.hasPrefix("http") { return [made("Linked", 5)] }
            if text == "qqq" { return [] }
            return (1...8).map { made("\(text) " + String(UnicodeScalar(64 + $0)!), $0 * 1000) }
        }
        window = Outside(contentRect: NSRect(x: 0, y: 0, width: 500, height: 470), styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
        let host = NSHostingView(rootView: AddChannelSheet().environment(m))
        host.safeAreaRegions = []
        window.contentView = host
        window.setFrameOrigin(NSPoint(x: -20000, y: -20000))
        window.makeKeyAndOrderFront(nil)
        await wait(0.6)
        var field: NSTextField? {
            var found: NSTextField?
            func walk(_ v: NSView) { if found == nil, let f = v as? NSTextField, f.isEditable { found = f }; v.subviews.forEach(walk) }
            walk(window.contentView!)
            return found
        }
        func type(_ text: String, all: Bool = true, atOnce: Bool = false, then rest: Double = 0.7) async {
            guard let f = field else { ok("the field is there", false); return }
            if f.currentEditor() == nil { window.makeFirstResponder(f) }
            guard let e = f.currentEditor() as? NSTextView else { ok("the field can be typed into", false); return }
            if all { e.selectAll(nil); e.insertText("", replacementRange: e.selectedRange()); await wait(0.05) }
            for part in atOnce ? [text] : text.map(String.init) { e.insertText(part, replacementRange: NSRange(location: NSNotFound, length: 0)); await wait(0.04) }
            await wait(rest)
        }
        func names() -> [String] { (p.found ?? []).map(\.name) }

        ok("at first nothing is asked", asked.isEmpty && p.found == nil && find(L("ch.addText")) != nil)
        await type("s")
        ok("one letter is too few", asked.isEmpty && p.found == nil, "\(asked)")
        await type("hak", all: false)
        ok("channels come while the name is typed, without Return", names().first == "shak A" && names().count == 8, "\(names())")
        ok("not every letter is asked about", asked == ["shak"], "\(asked)")
        ok("name, subscribers and Follow are on the line", find("shak A, Subscribers: 1K, Follow", .button) != nil, "\(things().filter { $0.role == .button }.map(\.label))")
        slow = 0.5
        await type("i", all: false, then: 0.5)
        ok("the old lines stay until the new ones come", names().first == "shak A" && p.isAsking)
        await wait(0.7)
        ok("then the new ones are there", names().first == "shaki A" && !p.isAsking, "\(names())")
        slow = 0.1
        await key(51, 127)
        await wait(0.5)
        ok("back at the old name: from memory", names().first == "shak A" && asked == ["shak", "shaki"], "\(asked) \(names())")

        await key(125, NSDownArrowFunctionKey); await key(125, NSDownArrowFunctionKey)
        ok("arrow down goes along the lines", p.marked?.name == "shak B", "\(String(describing: p.marked?.name))")
        await key(126, NSUpArrowFunctionKey)
        ok("and up", p.marked?.name == "shak A")
        for _ in 0..<7 { await key(125, NSDownArrowFunctionKey) }
        let last = find("shak H, Subscribers: 8K, Follow", .button)
        ok("the marked line comes into view", p.marked?.name == "shak H" && (last?.frame.minY ?? -1) >= 0 && (last?.frame.maxY ?? 999) < 360, "\(String(describing: last?.frame))")
        await key(36, 13)
        ok("Return follows the marked channel", m.channels.all.contains { $0.name == "shak H" } && find("shak H, Subscribers: 8K, Following", .button) != nil)
        let before = m.channels.all.count
        await key(36, 13)
        ok("once is enough", m.channels.all.count == before)

        await type("moun")
        await press("moun C, Subscribers: 3K, Follow")
        ok("a click on a line follows it", m.channels.all.contains { $0.name == "moun C" })
        asked = []
        await type("https://www.youtube.com/@linked", atOnce: true, then: 0.4)
        ok("a pasted link is looked at right away", asked == ["https://www.youtube.com/@linked"] && p.marked?.name == "Linked", "\(asked)")
        await key(36, 13)
        ok("and Return follows it", m.channels.all.contains { $0.name == "Linked" })
        asked = []
        await type("youtube.com/@li")
        ok("a link written by hand waits for Return", !asked.contains { $0.contains("/") }, "\(asked)")
        await key(36, 13); await wait(0.3)
        ok("Return looks at it", asked.last == "youtube.com/@li", "\(asked)")

        await type("qqq")
        ok("nothing found is said", names().isEmpty && p.found != nil && !p.isAsking && find(L("ch.addText")) == nil)
        broken = true
        await type("no net")
        ok("a problem is said", p.problem == L("yt.net"), "\(String(describing: p.problem))")
        broken = false
        await press(L("retry"))
        await wait(0.3)
        ok("trying again helps", p.problem == nil && names().first == "no net A", "\(names())")
        await type("")
        ok("an empty field starts over", p.found == nil && find(L("ch.addText")) != nil)

        m.suggest.isOn = false; asked = []
        await type("quiet")
        ok("suggestions switched off: nothing goes out while typing", asked.isEmpty)
        await press(L("find.go")); await wait(0.3)
        ok("the button still searches", asked == ["quiet"] && names().first == "quiet A", "\(asked)")
        UserDefaults.standard.removeObject(forKey: Suggester.key)
        m.suggest.isOn = true
        UserDefaults.standard.removeObject(forKey: Suggester.key)
        for c in m.channels.all where ["shak H", "moun C", "Linked"].contains(c.name) { m.channels.unfollow(c.link) }
    }

    // MARK: The player

    /// SHOTS=<folder>: what the window looks like now, to be looked at.
    @MainActor static func shot(_ name: String) {
        guard let folder = ProcessInfo.processInfo.environment["SHOTS"], let v = window.contentView, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
        v.cacheDisplay(in: v.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: folder + "/" + name + ".png"))
    }

    // MARK: Names in the language of the Mac

    @MainActor static func titles() async {
        clear()
        defer { MacLanguages.told = []; Titles.shared.forget(); Titles.shared.ask = nil; clear() }
        MacLanguages.told = ["ru-UZ", "uz"]
        Titles.shared.forget()
        var asks: [(Int, String)] = [], fails = false
        // Every third video has a Russian name; the others come back as they are.
        func id(_ n: Int) -> String { "vid" + String(format: "%08d", n) }
        Titles.shared.ask = { ids, l in
            asks.append((ids.count, l))
            try await Task.sleep(for: .milliseconds(150))
            if fails { throw URLError(.timedOut) }
            return Dictionary(uniqueKeysWithValues: ids.map { i in let n = Int(i.suffix(8))!; return (i, n % 3 == 0 ? "Видео \(n)" : "Video \(n)") })
        }
        func film(_ n: Int) -> FoundVideo { var v = FoundVideo(link: "https://www.youtube.com/watch?v=\(id(n))"); v.title = "Video \(n)"; v.channel = "Somebody"; v.duration = 100; v.cover = nil; return v }
        let all = (1...60).map(film)
        m.go(.home)
        m.urlText = "films"
        m.listing = .init(kind: .search("films"), videos: Array(all.prefix(20)))
        m.subject = all[2]
        await show(1240, 820)
        func names() -> [String] { things().map(\.label) }
        ok("the names come a moment later", await until(3) { names().contains { $0.hasPrefix("Видео 3, Somebody") } } && names().contains { $0.hasPrefix("Video 4, Somebody") }, "\(names().filter { $0.contains("Somebody") }.prefix(5))")
        ok("the panel says the same name", things().contains { $0.label == "Видео 3" }, "\(names())")
        ok("20 videos were asked about at once", asks.count == 1 && asks.first?.0 == 20 && asks.first?.1 == "ru", "\(asks)")
        shot("titles")
        m.listing?.videos = Array(all.prefix(60))
        await wait(0.5)
        // How many rows are drawn before anybody scrolls depends on their height.
        for n in 1...20 where asks.count < 2 { await down(CGFloat(n) * 0.03); await wait(0.2) }
        await wait(0.3)
        ok("then only the new ones around those in sight", asks.map(\.0) == [20, 20], "\(asks)")
        await down(); await wait(0.5)
        ok("and the rest once somebody is there", asks.map(\.0) == [20, 20, 20] && all[56].name == "Видео 57", "\(asks)")
        await down(0); await wait(0.3)
        // Looked at closely: 3 can be heard in two languages, 6 only in one.
        func look(_ n: Int, _ langs: [String]) {
            let formats = langs.map { ["format_id": "140-" + $0, "ext": "m4a", "acodec": "mp4a.40.2", "vcodec": "none", "language": $0, "protocol": "https"] as [String: Any] }
            Titles.shared.looked(VideoInfo(json: ["id": id(n), "extractor_key": "Youtube", "extractor": "youtube", "title": "Own name \(n)", "webpage_url": film(n).link, "formats": formats]))
        }
        look(3, ["en-US", "ru"]); look(6, ["en", "en-US"])
        await wait(0.3)
        ok("a video with several sounds keeps the Russian name", film(3).name == "Видео 3" && names().contains { $0.hasPrefix("Видео 3, Somebody") }, film(3).name)
        ok("a video with one sound has its own", film(6).name == "Own name 6" && names().contains { $0.hasPrefix("Own name 6, Somebody") }, film(6).name)
        ok("the player too", Watch.Item.video(film(3)).title == "Видео 3" && Watch.Item.video(film(6)).title == "Own name 6")
        // YouTube doesn't answer: the lists stay as they are, and it isn't asked again and again.
        fails = true
        m.listing?.videos = (101...110).map(film)
        await wait(0.8)
        m.listing?.videos = (111...120).map(film)
        await wait(0.8)
        ok("no answer: the names stay, asked once", asks.count == 4 && names().contains { $0.hasPrefix("Video 111, Somebody") }, "\(asks)")
        fails = false
        Titles.shared.forget()
        MacLanguages.told = ["en-US"]
        m.listing?.videos = Array(all.prefix(10))
        await wait(0.6)
        ok("a Mac in English asks for nothing", asks.count == 4 && film(3).name == "Video 3", "\(asks)")
    }

    // MARK: Lists without an end

    /// A folder with the made-up engine in it (tests/fakeengine.py), which the app uses until `close`.
    @MainActor final class Site {
        let here = FileManager.default.temporaryDirectory.appending(path: "lumigrab-endless-\(ProcessInfo.processInfo.processIdentifier)")
        var engine: URL { here.appending(path: "engine") }
        private let real = m.tools

        init?() {
            do {
                try FileManager.default.createDirectory(at: here, withIntermediateDirectories: true)
                try FileManager.default.copyItem(at: URL(fileURLWithPath: FileManager.default.currentDirectoryPath + "/tests/fakeengine.py"), to: engine)
                try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: engine.path)
            } catch { ok("the made-up engine is there", false, error.localizedDescription); return nil }
            m.tools.ytdlp = engine
        }
        func close() { m.tools = real; clear(); try? FileManager.default.removeItem(at: here) }

        /// The pages the site was asked for, by which engine, and of what.
        func pages() -> [(engine: String, page: Int, what: String)] {
            ((try? String(contentsOf: here.appending(path: "pages.txt"), encoding: .utf8)) ?? "").split(separator: "\n").map { $0.split(separator: " ").map(String.init) }
                .compactMap { l in Int(l[1]).map { (l[0], $0, l[2]) } }
        }
        func forget() { try? FileManager.default.removeItem(at: here.appending(path: "pages.txt")) }
        func say(_ file: String) { FileManager.default.createFile(atPath: here.appending(path: file).path, contents: nil) }
        func engines() -> Int {
            let p = Process(), out = Pipe()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep"); p.arguments = ["-f", here.lastPathComponent]; p.standardOutput = out
            try? p.run()
            return String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).split(separator: "\n").count
        }
    }

    /// The scrolling area under this point of the window, moved to its end.
    @MainActor static func down(_ part: CGFloat = 1, below: CGFloat = .infinity) async {
        var all: [NSScrollView] = []
        func walk(_ v: NSView) { if let s = v as? NSScrollView { all.append(s) }; v.subviews.forEach(walk) }
        walk(window.contentView!)
        let middle = all.filter { let f = $0.convert($0.bounds, to: nil); return (f.minX > 60 || window.frame.width < 600) && f.minX < 500 && f.maxY <= below }
        guard let s = middle.max(by: { $0.bounds.height * $0.bounds.width < $1.bounds.height * $1.bounds.width }), let d = s.documentView else {
            // The list isn't drawn yet.
            await wait(0.12)
            return
        }
        let far = max(d.frame.height - s.contentView.bounds.height, 0)
        s.contentView.scroll(to: NSPoint(x: 0, y: d.isFlipped ? far * part : far * (1 - part)))
        s.reflectScrolledClipView(s.contentView)
        await wait(0.12)
    }

    /// Pictures that come slowly, and how many are on their way at once.
    final class Painter: URLProtocol {
        nonisolated(unsafe) static var delay = 0.1, asked: [String] = [], now = 0, most = 0, broken = 0
        static let lock = NSLock()
        static let png: Data = {
            let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 64, pixelsHigh: 36, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            return rep.representation(using: .png, properties: [:])!
        }()
        private var work: DispatchWorkItem?, out = false
        override class func canInit(with request: URLRequest) -> Bool { true }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
        private func left() { Self.lock.withLock { if !out { out = true; Self.now -= 1 } } }
        override func stopLoading() { work?.cancel(); left() }
        override func startLoading() {
            let url = request.url!
            let lost = Self.lock.withLock { () -> Bool in
                Self.asked.append(url.path); Self.now += 1; Self.most = max(Self.most, Self.now)
                if Self.broken > 0 { Self.broken -= 1; return true }
                return false
            }
            let w = DispatchWorkItem { [self] in
                left()
                if lost { client?.urlProtocol(self, didFailWithError: URLError(.networkConnectionLost)); return }
                let code = url.path.contains("none") && url.lastPathComponent == "hq720.jpg" ? 404 : 200
                client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: code, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
                client?.urlProtocol(self, didLoad: code == 200 ? Self.png : Data())
                client?.urlProtocolDidFinishLoading(self)
            }
            work = w
            DispatchQueue.global().asyncAfter(deadline: .now() + Self.delay, execute: w)
        }
    }

    @MainActor static func pictures() async {
        let was = Pictures.session, c = URLSessionConfiguration.ephemeral
        c.protocolClasses = [Painter.self]
        Pictures.session = URLSession(configuration: c)
        defer { Pictures.session = was; Pace.shared.forget() }
        func cover(_ id: String, _ name: String = "hq720.jpg") -> URL { URL(string: "https://i.ytimg.com/vi/\(id)/\(name)")! }
        func forget() { Painter.lock.withLock { Painter.asked = []; Painter.most = 0 } }
        let store = ThumbnailStore()

        ok("a small place gets a small picture", ThumbnailStore.fitting(cover("a"), 320).lastPathComponent == "mqdefault.jpg" && ThumbnailStore.fitting(cover("a"), 560) == cover("a")
           && ThumbnailStore.fitting(URL(string: "https://yt3.googleusercontent.com/x=s900-c-k")!, 160).absoluteString.hasSuffix("=s176-c-k") && ThumbnailStore.fitting(URL(string: "https://e.x/hq720.jpg")!, 100).host == "e.x")

        let same = (0..<12).map { _ in Task { await store.load(cover("same"), maxPixel: 560) } }
        var got = 0
        for t in same where await t.value != nil { got += 1 }
        ok("twelve cards, one question", got == 12 && Painter.asked.count == 1, "\(got) \(Painter.asked.count)")
        _ = await store.load(cover("same"), maxPixel: 560)
        ok("and none for the same one later", Painter.asked.count == 1)

        forget(); Pace.shared.forget(); Pace.shared.learn(30_000)
        let many = (0..<16).map { n in Task { await store.load(cover("slow\(n)"), maxPixel: 560) } }
        got = 0
        for t in many where await t.value != nil { got += 1 }
        ok("on a poor connection four at once, and all of them come", got == 16 && Painter.most == 4, "\(got) \(Painter.most)")
        forget(); Pace.shared.forget(); Pace.shared.learn(5_000_000)
        let quick = (0..<30).map { n in Task { await store.load(cover("fast\(n)"), maxPixel: 560) } }
        got = 0
        for t in quick where await t.value != nil { got += 1 }
        ok("on a good one twelve", got == 30 && Painter.most > 4 && Painter.most <= 12, "\(got) \(Painter.most)")

        // Scrolled past: nobody waits for them any more.
        forget(); Pace.shared.forget(); Pace.shared.learn(30_000)
        let past = (0..<20).map { n in Task { await store.load(cover("past\(n)"), maxPixel: 560) } }
        await wait(0.03)
        past.forEach { $0.cancel() }
        let here = Date(), seen = await store.load(cover("here"), maxPixel: 560)
        ok("what has been scrolled past holds nobody up", seen != nil && Date().timeIntervalSince(here) < 0.35 && Painter.asked.count <= 5, "\(Date().timeIntervalSince(here)) s, \(Painter.asked.count) asked")

        // Two cards want it, one of them goes.
        forget()
        let one = Task { await store.load(cover("both"), maxPixel: 560) }, two = Task { await store.load(cover("both"), maxPixel: 560) }
        await wait(0.02); one.cancel()
        ok("the other card still gets its picture", await two.value != nil)

        ok("no large cover: the small one", await store.load(cover("none"), maxPixel: 560) != nil && Painter.asked.contains("/vi/none/mqdefault.jpg"))
        Painter.broken = 1
        ok("lost on the way: once more", await store.load(cover("lost"), maxPixel: 560) != nil)

        // In the window: first something, then the sharp one.
        forget()
        window = Outside(contentRect: NSRect(x: -9000, y: -9000, width: 300, height: 200), styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = NSHostingView(rootView: Thumbnail(url: cover("card"), maxPixel: 560).frame(width: 300, height: 200))
        window.orderFrontRegardless()
        _ = await until(3) { Painter.asked.count == 2 }
        ok("the small one comes before the sharp one", Painter.asked == ["/vi/card/mqdefault.jpg", "/vi/card/hq720.jpg"], "\(Painter.asked)")
        window.orderOut(nil)
    }

    /// YouTube on a poor connection, or without any. Nothing leaves the Mac.
    final class Poor: URLProtocol {
        nonisolated(unsafe) static var delay = 0.0, lost = false, edition = "a", asked = 0
        private var work: DispatchWorkItem?
        override class func canInit(with request: URLRequest) -> Bool { true }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
        override func stopLoading() { work?.cancel() }
        override func startLoading() {
            var body = Data()
            if let s = request.httpBodyStream { s.open(); var b = [UInt8](repeating: 0, count: 4096); while case let n = s.read(&b, maxLength: 4096), n > 0 { body.append(contentsOf: b[0..<n]) }; s.close() }
            let q = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any] ?? [:], more = q["continuation"] as? String
            let words = q["query"] as? String ?? more ?? "", from = more == nil ? 1 : 21, e = Self.edition
            let items = (from..<from + 20).map { n in
                "{\"videoRenderer\":{\"videoId\":\"\(words.prefix(4))\(String(format: "%07d", n))\",\"title\":{\"runs\":[{\"text\":\"\(words) \(n) \(e)\"}]},\"ownerText\":{\"runs\":[{\"text\":\"Somebody\"}]},\"lengthText\":{\"simpleText\":\"1:0\(n % 10)\"},\"publishedTimeText\":{\"simpleText\":\"2 days ago\"}}}"
            }.joined(separator: ",")
            let parts = "[{\"itemSectionRenderer\":{\"contents\":[\(items)]}}" + (more == nil ? ",{\"continuationItemRenderer\":{\"continuationEndpoint\":{\"continuationCommand\":{\"token\":\"\(words)\"}}}}" : "") + "]"
            let text = more == nil ? "{\"contents\":{\"twoColumnSearchResultsRenderer\":{\"primaryContents\":{\"sectionListRenderer\":{\"contents\":\(parts)}}}}}"
                : "{\"onResponseReceivedCommands\":[{\"appendContinuationItemsAction\":{\"continuationItems\":\(parts)}}]}"
            let w = DispatchWorkItem { [self] in
                Self.asked += 1
                if Self.lost { client?.urlProtocol(self, didFailWithError: URLError(.networkConnectionLost)); return }
                client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
                client?.urlProtocol(self, didLoad: Data(text.utf8))
                client?.urlProtocolDidFinishLoading(self)
            }
            work = w
            DispatchQueue.global().asyncAfter(deadline: .now() + Self.delay, execute: w)
        }
    }

    @MainActor static func weak() async {
        guard let site = Site() else { return }
        let line = YouTubeLine.session, pauses = YouTubeLine.pauses, kept = m.kept
        YouTubeLine.session = YouTubeLine.make { $0.protocolClasses = [Poor.self] }
        YouTubeLine.pauses = [0.05, 0.05]
        YouTubeLine.isOn = true
        m.kept = KeptLists(folder: site.here.appending(path: "kept"))
        defer { YouTubeLine.isOn = false; YouTubeLine.session = line; YouTubeLine.pauses = pauses; m.kept = kept; site.close() }
        var names: [String] { (m.listing?.videos ?? []).map(\.title) }
        func search(_ words: String) async { m.urlText = words; m.find() }
        func twice() -> Int { let k = (m.listing?.videos ?? []).map(\.key); return k.count - Set(k).count }

        m.go(.home)
        await show(1240, 820)
        await search("cats")
        ok("for the first time there is nothing to show yet", m.isSearching && names.isEmpty)
        ok("the answer comes without the engine", await until(3) { !m.isSearching } && names.count >= 20 && names.first == "cats 1 a" && site.pages().isEmpty, "\(names.count) \(site.pages().count)")
        ok("the first one is in the side panel, and nothing is fetched for it", m.subject?.title == "cats 1 a" && !m.isAnalyzing && m.info == nil)
        let had = m.tools, any = URL(fileURLWithPath: "/usr/bin/true")
        m.tools.ffmpeg = any; m.tools.ffprobe = any; m.tools.deno = any
        ok("it can be downloaded all the same", m.canDownload && m.targetURL == m.subject?.link, "\(m.targetURL)")
        await wait(0.2)
        shot("weak-first")
        m.tools = had
        await search("dogs")
        _ = await until(3) { !m.isSearching }
        m.kept.settle()

        // A poor connection: 2 seconds for an answer.
        Poor.delay = 2; Poor.edition = "b"
        await search("cats")
        ok("what was there the last time is there at once", names.count >= 20 && names.first == "cats 1 a" && !m.isSearching && m.isRenewing, "\(names.count)")
        await wait(0.4)
        ok("a sign says that it is being renewed", things().contains { $0.label == L("find.searching") })
        shot("weak-old")
        ok("and the new ones take its place", await until(4) { names.first == "cats 1 b" } && !m.isRenewing && twice() == 0, "\(names.first ?? "-")")
        await wait(0.3)
        shot("weak-new")
        ok("the sign is gone", !things().contains { $0.label == L("find.searching") } || m.tail?.isBusy == true)
        Poor.delay = 0
        _ = await until(3) { m.tail?.isBusy == false }
        await search("dogs"); _ = await until(3) { !m.isRenewing && !m.isSearching }
        m.kept.settle()

        // Somebody has already begun to read.
        Poor.delay = 1; Poor.edition = "c"
        await search("cats")
        await wait(0.2)
        await down(0.5)
        ok("scrolling is noticed", m.touched)
        _ = await until(4) { !m.isRenewing }
        ok("nothing moves under the eyes of somebody who reads", names.first == "cats 1 b" && twice() == 0, "\(names.first ?? "-") \(twice())")
        Poor.delay = 0
        _ = await until(3) { m.tail?.isBusy == false }
        await search("dogs"); _ = await until(3) { !m.isRenewing && !m.isSearching }
        m.kept.settle()

        // No connection at all.
        Poor.lost = true
        await search("cats")
        ok("without a connection the list is there as well", names.count >= 20 && m.searchError == nil)
        ok("its end says what is wrong", await until(4) { m.tail?.error?.hasPrefix(L("yt.net")) == true } && names.count >= 20 && m.searchError == nil, m.tail?.error ?? "-")
        await wait(0.2); await down(); await down(); await wait(0.3)
        shot("weak-lost")
        ok("with a button", find("Try Again") != nil)
        await search("never seen")
        ok("what nobody has seen yet says so in the middle", await until(4) { m.searchError?.hasPrefix(L("yt.net")) == true } && names.isEmpty, m.searchError ?? "-")
        await search("cats"); _ = await until(4) { m.tail?.error != nil }
        Poor.lost = false; Poor.edition = "d"
        await wait(0.2); await down(); await down(); await wait(0.3)
        m.touched = false
        await press("Try Again")
        ok("the connection is back: the list is renewed", await until(4) { names.first == "cats 1 d" } && twice() == 0, "\(names.first ?? "-")")
        ok("all that without the engine", site.pages().isEmpty)
        Poor.delay = 0; Poor.edition = "a"
    }

    // MARK: What is cut off must not take the clicks

    /// The flowers reach past the edge of the page. They aren't seen there, and mustn't be felt there either:
    /// in a wide window they lay over the whole upper part of the left column.
    @MainActor static func edges() async {
        m.go(.home); clear()
        for (w, h) in [(680.0, 600.0), (900, 700), (1000, 760), (1100, 900), (1240, 820), (1400, 860), (1512, 900), (1637, 932), (1920, 1080), (2408, 1400)] {
            await show(w, h)
            var deaf: [String] = []
            for (name, place) in [("Downloads", AppModel.Place.downloads), ("Library", .library), ("Settings", .settings)] {
                m.go(.home); await wait(0.15)
                // Near both ends and in the middle of the line.
                guard let t = things().first(where: { $0.role == .button && $0.label.hasPrefix(name) && $0.frame.minX < 210 }) else { deaf.append(name + " isn't there"); continue }
                for part in [0.1, 0.5, 0.93] {
                    m.go(.home); await wait(0.1)
                    await click(NSPoint(x: t.frame.minX + t.frame.width * part, y: t.frame.midY))
                    if m.place != place { deaf.append("\(name) at \(Int(part * 100))%") }
                }
            }
            m.go(.home); await wait(0.1)
            if let plus = find("Add a channel", .button) {
                await click(NSPoint(x: plus.frame.midX, y: plus.frame.midY))
                if !m.addingChannel { deaf.append("Add a channel") }
                m.addingChannel = false; await wait(0.3)
            }
            ok("\(Int(w))×\(Int(h)): the left column hears every click", deaf.isEmpty, deaf.joined(separator: ", "))
        }
    }

    /// What is new in the channels goes on as well, through all of them at once and in the right order.
    @MainActor static func news() async {
        guard let site = Site() else { return }
        for c in m.channels.all { m.unfollow(c) }
        defer { for c in m.channels.all { m.unfollow(c) }; site.close() }
        func link(_ step: Int, _ count: Int) -> String { "https://example.com/dated/\(step)/\(count)" }
        /// The channel as it was at the last look, the same as the made-up engine tells it.
        func follow(_ step: Int, _ count: Int, _ word: String = "dated") async -> String {
            let l = "https://example.com/\(word)/\(step)/\(count)"
            m.channels.follow(Channel(link: l, name: "Every \(step)"))
            await m.lookAt(l, olderThan: 0)
            return l
        }
        func shown() -> [String] { m.news.videos.map(\.link) }
        func rest(_ l: String) -> [Int] { m.news.videos.filter { $0.link.hasPrefix(l + "/") }.compactMap { $0.link.split(separator: "/").last.flatMap { Int($0) } } }
        func end() async {
            // Whatever is shown must stay where it is.
            for _ in 0..<60 where !m.newsTail.hasEnded && m.newsTail.error == nil {
                let was = shown()
                await down(0.6); await down()
                if !shown().starts(with: was) { moved += 1 }
                longest = max(longest, site.engines())
            }
        }
        var moved = 0, longest = 0

        m.go(.home)
        let a = await follow(1, 70), b = await follow(3, 50), c = await follow(10, 7)
        site.forget()
        await show(1240, 820)
        let first = m.news.videos
        ok("the news begin with the newest", first.first?.link == a + "/1" && first.count >= 24, "\(first.count) \(first.first?.link ?? "-")")
        ok("they end where a channel isn't known any further", rest(a) == Array(1...24) && !rest(b).contains(24), "\(rest(a).count) \(rest(b))")
        ok("nobody scrolls: nothing is asked for", site.pages().isEmpty, "\(site.pages())")
        shot("news")
        await end()
        shot("news-end")
        ok("scrolled to the end: every video of every channel", rest(a) == Array(1...70) && rest(b) == Array(1...50) && rest(c) == Array(1...7), "\(rest(a).count) \(rest(b).count) \(rest(c).count) \(m.newsTail)")
        ok("newest first over all channels", zip(m.news.videos, m.news.videos.dropFirst()).allSatisfy { ($0.date ?? .distantPast) >= ($1.date ?? .distantPast) })
        ok("nothing moved while more came", moved == 0, "\(moved)")
        ok("none twice", Set(shown()).count == 127 && shown().count == 127, "\(shown().count)")
        let p = site.pages()
        ok("every page was asked for once", Set(p.map { "\($0.what) \($0.page)" }).count == p.count, "\(p.map { "\($0.what.suffix(5)) \($0.page)" })")
        ok("a channel without older videos isn't asked", !p.contains { $0.what.hasPrefix(c) })

        // A new video pushes the last one out of the latest; it must not be lost.
        site.say("new")
        await m.lookAt(a, olderThan: 0)
        ok("a new video comes first, and none is lost", rest(a) == Array(0...70), "\(rest(a).count) \(Set(0...70).subtracting(rest(a)))")
        ok("on the channel's page too", m.channels[a].map(m.videos)?.count == 71)

        // Scrolled to the end while the channel is being looked at.
        for c in m.channels.all { m.unfollow(c) }
        let d = await follow(2, 60)
        let look = Task { await m.lookAt(d, olderThan: 0) }
        await Task.yield()
        ok("the channel is being looked at", m.channels.busy.contains(d))
        m.moreNews()
        ok("it isn't asked twice at once", m.older[d] == nil)
        await look.value
        ok("the older ones come afterwards by themselves", await until(4) { rest(d).count > 24 }, "\(rest(d).count)")

        // The player goes on through the news.
        let watch = m.watch.look
        m.watch.look = { _, _ in throw AppModel.EngineError(text: "not here") }
        let some = m.news.videos
        m.watch(some[1], in: some)
        await wait(0.8)
        for _ in 0..<30 where !m.newsTail.hasEnded { await down(below: picture.minY) }
        ok("the list below the player goes on too", m.watch.list.compactMap(\.video?.link) == shown() && rest(d).count == 60, "\(some.count) → \(m.watch.list.count), \(rest(d).count)")
        m.watch.close(); m.watch.look = watch
        m.go(.home)

        // One channel breaks off.
        for c in m.channels.all { m.unfollow(c) }
        let e = await follow(1, 45, "broken/dated"), f = await follow(2, 60)
        await wait(0.5)
        await end()
        ok("what went wrong stands at the end", await until(3) { m.newsTail.error != nil && find("Try Again") != nil } && rest(e).count == 45, "\(rest(e).count) \(m.newsTail)")
        site.forget()
        await down(0.3); await down(); await wait(0.3)
        ok("scrolling alone doesn't ask again", site.pages().isEmpty, "\(site.pages())")
        await press("Try Again")
        _ = await until(4) { !m.newsTail.isBusy }
        await end()
        ok("a channel that is gone doesn't hold up the others", await until(4) { m.newsTail.hasEnded } && rest(f).count == 60 && rest(e).count == 45, "\(rest(e).count) \(rest(f).count) \(m.newsTail)")

        // Many channels: few engines wait at a time.
        for c in m.channels.all { m.unfollow(c) }
        for n in 1...9 { _ = await follow(2, 100 + n) }
        await wait(0.5)
        longest = 0
        for _ in 0..<14 { await down(0.6); await down(); longest = max(longest, site.engines()) }
        ok("many channels, few engines", m.news.videos.count > 250 && longest <= 5, "\(m.news.videos.count) videos, \(longest) engines")
    }

    /// The other places where a list used to break off: the videos beside a link, and the channels that were found.
    @MainActor static func others() async {
        guard let site = Site() else { return }
        for c in m.channels.all { m.unfollow(c) }
        defer { for c in m.channels.all { m.unfollow(c) }; site.close() }
        var numbers: [Int] { (m.listing?.others ?? []).compactMap { Int($0.title.dropFirst(6)) } }
        let page = "https://www.youtube.com/channel/UCfake50"
        m.go(.home)
        await show(1240, 820)
        m.urlText = "https://www.youtube.com/watch?v=vid00000007"; m.find()
        ok("a link brings the channel's other videos", await until(5) { numbers.count >= 12 } && m.listing?.kind == .link, "\(numbers.count) \(m.analyzeError ?? "")")
        shot("link")
        for _ in 0..<30 where m.tail?.hasEnded != true { await down(0.6); await down() }
        ok("all of them, and the video itself once", numbers == Array(1...50).filter { $0 != 7 }, "\(numbers.count) \(m.tail?.error ?? "")")
        ok("they know whose they are", m.listing?.others.last?.channel == "Somebody")
        let watch = m.watch.look
        m.watch.look = { _, _ in throw AppModel.EngineError(text: "not here") }

        // The same with a channel that is followed: its latest are there at once.
        clear()
        m.follow(Channel(link: page, name: "Fake"))
        _ = await until(5) { m.channels[page]?.videos.count == 24 && m.channels.busy.isEmpty }
        site.forget()
        m.urlText = "https://www.youtube.com/watch?v=vid00000007"; m.find()
        ok("a followed channel's latest are there at once", await until(5) { numbers.count == 23 } && site.pages().isEmpty, "\(numbers.count) \(site.pages())")
        let some = m.listing?.all ?? []
        m.watch(some[1], in: some)
        await wait(0.8)
        for _ in 0..<30 where m.tail?.hasEnded != true { await down(below: picture.minY) }
        ok("and the player goes on through the older ones", numbers == Array(1...50).filter { $0 != 7 } && m.watch.list.count == 50, "\(numbers.count) \(m.watch.list.count) \(m.tail?.error ?? "")")
        m.watch.close(); m.watch.look = watch
        m.go(.home); clear()

        // Channels that were found by name.
        let p = m.picker
        window.orderOut(nil)
        window = Outside(contentRect: NSRect(x: 0, y: 0, width: 500, height: 470), styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
        let host = NSHostingView(rootView: AddChannelSheet().environment(m))
        host.safeAreaRegions = []
        window.contentView = host
        window.setFrameOrigin(NSPoint(x: -20000, y: -20000))
        window.orderFrontRegardless()
        await wait(0.5)
        site.forget()
        p.now("people 65")
        ok("20 channels at first", await until(5) { p.found?.count == 20 }, "\(p.found?.count ?? 0) \(p.problem ?? "")")
        await wait(0.8)
        ok("nobody scrolls: no more are asked for", p.found?.count == 20 && p.tail == nil, "\(p.found?.count ?? 0)")
        for _ in 0..<30 where p.tail?.hasEnded != true { await down(0.5); await down() }
        shot("channels")
        ok("scrolled to the end: all 65, none twice", p.found?.map(\.name) == (1...65).map { "Person \($0)" }, "\(p.found?.count ?? 0) \(p.tail?.error ?? "")")
        p.now("people 9")
        _ = await until(5) { p.found?.count == 9 }
        p.now("people 65")
        ok("back at the first words: all from memory", await until(1) { p.found?.count == 65 }, "\(p.found?.count ?? 0)")
        p.stop()
        ok("the engine is gone", await until(3) { site.engines() == 0 }, "\(site.engines())")
    }

    /// A search goes on while it is scrolled; the engine is played by tests/fakeengine.py.
    @MainActor static func endless() async {
        guard let site = Site() else { return }
        let here = site.here, engine = site.engine
        defer { site.close() }
        func pages() -> (all: [Int], engines: Int) { let p = site.pages(); return (p.map(\.page), Set(p.map(\.engine)).count) }
        func forget() { site.forget() }
        func engines() -> Int { site.engines() }
        var numbers: [Int] { (m.listing?.videos ?? []).compactMap { Int($0.title.dropFirst(6)) } }

        m.go(.home)
        await show(1240, 820)
        m.urlText = "many 130"
        let begin = Date()
        m.find()
        ok("the search begins", m.isSearching && m.listing?.kind == .search("many 130"))
        _ = await until(5) { !m.isSearching }
        ok("the first page is shown at once, without waiting for the second", numbers.count >= 20 && Date().timeIntervalSince(begin) < 1.5, "\(numbers.count) after \(Date().timeIntervalSince(begin)) s")
        ok("the first video is in the side panel", m.subject?.title == "Video 1")
        shot("search")
        await wait(1.5)
        let calm = numbers.count, ahead = pages().all.count
        await wait(1)
        ok("nobody scrolls: nothing more is asked for", numbers.count == calm && pages().all.count == ahead && calm < 80, "\(calm) videos, \(ahead) pages")
        ok("the head says that there are more", things().contains { $0.label == L("n.videos", "\(calm)+") }, "\(things().map(\.label).filter { $0.hasPrefix("Videos") })")
        await down(0.5)
        for _ in 0..<40 where m.tail?.hasEnded != true { await down() }
        ok("scrolled to the end: all 130, in order, none twice", numbers == Array(1...130), "\(numbers.count) \(m.tail?.error ?? "")")
        ok("every page was asked for once, by one engine", pages().all == Array(1...7) && pages().engines == 1, "\(pages())")
        shot("search-end")
        ok("at the end the number is the whole number", await until(2) { things().contains { $0.label == L("n.videos", "130") } })
        ok("the engine is gone", await until(2) { engines() == 0 }, "\(engines())")

        // Shift still ticks from one to another, over what has come since.
        let all = m.listing?.videos ?? []
        if all.count == 130 {
            m.click(all[2], in: all, .command); m.click(all[119], in: all, .shift)
            ok("Shift ticks over all pages", m.picks.count == 118, "\(m.picks.count)")
        }
        m.picks = []

        // A video that is watched takes the list along.
        forget()
        m.urlText = "many 90"; m.find()
        _ = await until(5) { !m.isSearching }
        let some = m.listing?.videos ?? []
        let look = m.watch.look
        m.watch.look = { _, _ in throw AppModel.EngineError(text: "not here") }
        m.watch(some[1], in: some)
        await wait(0.8)
        let was = m.watch.list.count
        for _ in 0..<30 where m.tail?.hasEnded != true { await down(below: picture.minY) }
        shot("watch-end")
        ok("the list below the player goes on too", was < 90 && m.watch.list.count == 90 && m.listing?.videos.count == 90, "\(was) → \(m.watch.list.count), \(m.listing?.videos.count ?? 0)")
        m.watch.close(); m.watch.look = look
        m.go(.home)

        // Few, none, and a site that breaks off.
        m.urlText = "few 7"; m.find()
        ok("a search with seven videos has seven", await until(4) { m.tail?.hasEnded == true } && numbers.count == 7, "\(numbers.count)")
        m.urlText = "nothing 0"; m.find()
        ok("a search without any says so", await until(4) { !m.isSearching } && numbers.isEmpty && m.searchError == nil)
        m.urlText = "broken 0"; m.find()
        ok("a search that fails says why", await until(4) { m.searchError != nil } && !m.isSearching, m.searchError ?? "-")
        await wait(0.3)
        ok("and can be repeated", find("Try Again") != nil)
        m.urlText = "broken 45"; m.find()
        _ = await until(5) { !m.isSearching }
        for _ in 0..<20 where m.tail?.error == nil { await down() }
        ok("broken off: what has come stays", numbers.count == 45 && m.searchError == nil && m.tail?.error != nil, "\(numbers.count) \(m.tail?.error ?? "-")")
        forget()
        await down(0.3); await down(); await wait(0.3)
        shot("broken")
        ok("scrolling alone doesn't ask again", pages().all.isEmpty && find("Try Again") != nil, "\(pages())")
        FileManager.default.createFile(atPath: here.appending(path: "whole").path, contents: nil)
        await press("Try Again")
        ok("the button does, and nothing is there twice", await until(4) { m.tail?.hasEnded == true } && numbers == Array(1...45), "\(numbers.count)")

        // Another search ends the first engine.
        m.urlText = "many 900"; m.find()
        _ = await until(5) { !m.isSearching }
        ok("the engine waits for the next page", engines() == 1, "\(engines())")
        m.urlText = "few 7"; m.find()
        _ = await until(5) { m.tail?.hasEnded == true }
        ok("another search ends it", await until(2) { engines() == 0 } && numbers.count == 7, "\(engines())")

        // Nobody has scrolled for a long time.
        PageReader.patience = 0.5
        m.urlText = "many 100"; m.find()
        _ = await until(5) { !m.isSearching }
        await wait(0.3)
        ok("left alone, the engine ends by itself", await until(4) { engines() == 0 })
        PageReader.patience = 180
        for _ in 0..<40 where m.tail?.hasEnded != true { await down() }
        ok("and goes on at the same place later", numbers == Array(1...100), "\(numbers.count)")

        // A followed channel: its older videos are only looked at.
        let link = "https://example.com/channel/60"
        var c = Channel(link: link, name: "Followed for a long time")
        c.videos = (1...24).map { n in var v = FoundVideo(link: "https://example.com/60/\(n)"); v.title = "Video \(n)"; v.historyKey = "fake v60-\(n)"; return v }
        m.channels.follow(c)
        m.channels.setAuto(link, true)
        m.tools.ytdlp = nil   // the look at what is new isn't meant here
        m.go(.channel(link))
        await wait(0.5)
        m.tools.ytdlp = engine
        for _ in 0..<30 where m.older[link]?.hasEnded != true { await down(0.4); await down(); if m.older[link]?.error != nil { m.more(of: c, again: true) } }
        let old = m.channels[link].map(m.videos) ?? []
        ok("a channel goes back to its first video", old.compactMap { Int($0.title.dropFirst(6)) } == Array(1...60), "\(old.count) \(m.older[link]?.error ?? "")")
        ok("the older ones aren't kept, aren't new and aren't downloaded", m.channels[link]?.videos.count == 24 && m.channels[link]?.fresh.isEmpty == true && m.downloads.tasks.isEmpty, "\(m.channels[link]?.videos.count ?? 0) \(m.channels[link]?.fresh.count ?? 0) \(m.downloads.tasks.count)")
        ok("they know whose they are", old.last?.channel == "Somebody" && old.last?.channelLink == link, "\(old.last?.channelLink ?? "-")")
        for (w, h) in [(1637.0, 994.0), (1240, 820), (900, 700), (680, 600)] {
            await show(w, h)
            shot("channel-\(Int(w))")
            ok("\(Int(w))×\(Int(h)): the page of a followed channel opens", things().contains { $0.label == "Followed for a long time" } && things().contains { $0.label == L("ch.auto") })
        }
        m.channels.unfollow(link)
        m.go(.home)
    }

    // MARK: Groups of topics, channels of a video, links, and the account

    /// What the made-up engine was asked, and whether it got the cookies of the account.
    @MainActor static func asked(_ site: Site) -> [(cookies: Bool, what: String)] {
        ((try? String(contentsOf: site.here.appending(path: "asked.txt"), encoding: .utf8)) ?? "").split(separator: "\n").map { ($0.hasPrefix("cookies"), String($0.dropFirst(8))) }
    }

    @MainActor static func topics() async {
        guard let site = Site() else { return }
        defer { site.close() }
        m.go(.home)
        await show(1240, 820)
        ok("the groups go from what one needs every day to what one enjoys", Topic.all.map(\.id) == ["news", "life", "science", "sport", "music", "film", "games"])
        ok("every group has many parts, each with a name of its own", Topic.all.allSatisfy { t in t.parts.count >= 12 && Set(t.parts.map(\.name)).count == t.parts.count && !t.parts.contains { $0.name.contains("tp.") || $0.name.contains("topic.") } },
           "\(Topic.all.map { "\($0.name) \($0.parts.count)" })")
        let chips = Topic.all.compactMap { find($0.name, .button) }
        ok("they stand in one row on the card", chips.count == 7 && Set(chips.map { $0.frame.midY.rounded() }).count == 1, "\(chips.map(\.frame))")
        let news = Topic.all[0], science = Topic.all[2], space = science.parts[1]
        func videos() -> [FoundVideo] { m.listing?.videos ?? [] }
        func age(_ v: FoundVideo) -> Double { v.date.map { -$0.timeIntervalSinceNow / 86400 } ?? 99999 }
        func inOrder(_ all: [FoundVideo]) -> Bool { zip(all, all.dropFirst()).allSatisfy { age($0) <= age($1) + (age($1) < 1 ? 0.05 : 1) } }
        func searched(_ from: Int = 0) -> [(cookies: Bool, what: String)] { asked(site).dropFirst(from).filter { $0.what.contains("/results?") } }

        await press("Science")
        ok("a group is searched for", await until(6) { !m.isSearching && videos().count > 50 } && m.listing?.kind == .topic(science, science.parts[0]), "\(videos().count) \(m.searchError ?? "")")
        ok("the field stays empty, the group and “All” are marked", m.urlText.isEmpty && find("Science", .button)?.chosen == true && find("All", .button)?.chosen == true)
        ok("all languages are asked at once, for what is new this week", searched().count == TopicWords.languages.count && searched().allSatisfy { $0.what.contains("sp=EgQIAxAB") }, "\(searched().count)")
        ok("nobody's account is needed", searched().allSatisfy { !$0.cookies })

        func parts(_ width: CGFloat) -> (rows: Int, inside: Bool) {
            let all = science.parts.enumerated().compactMap { n, p in find(n == 0 ? "All" : p.name, .button) }
            return (Set(all.map { $0.frame.midY.rounded() }).count, all.count == science.parts.count && all.allSatisfy { $0.frame.minX > 0 && $0.frame.maxX < width } && Set(all.map { "\($0.frame)" }).count == all.count)
        }
        ok("all its parts are in sight, in two rows at most", parts(1240).inside && parts(1240).rows <= 2, "\(parts(1240))")
        var before = asked(site).count
        await press("Space")
        ok("a part of it as well", await until(6) { !m.isSearching && videos().count > 50 } && m.listing?.kind == .topic(science, space) && find("Space", .button)?.chosen == true)
        guard videos().count > 50 else { ok("there are videos", false, "\(videos().count) \(m.searchError ?? "") \(searched(before))"); return }
        let said = searched(before).compactMap { URLComponents(string: String($0.what.split(separator: " ")[1]))?.queryItems?.first { $0.name == "search_query" }?.value }
        ok("in other languages too, the user's own first", said.count == 12 && Set(said) == Set(space.words) && space.searches.first == "space universe", "\(said)")
        ok("the newest stand on top, from every language", inOrder(videos()) && age(videos()[0]) < 1 && Set(videos().prefix(24).map { $0.title.split(separator: " ").first ?? "" }).count > 8, "\(videos().prefix(6).map(\.title))")
        ok("a video that is found in several languages is there once", Set(videos().map(\.key)).count == videos().count)
        shot("topics")
        let top = videos().map(\.key)
        for _ in 0..<80 where videos().count < 450 { await down(); await wait(0.1) }
        ok("older ones follow: this month's, this year's", inOrder(Array(videos().prefix(450))) && age(videos()[449]) > 31 && videos().prefix(top.count).map(\.key) == top, "\(videos().count) \(videos().map { Int(age($0)) }.suffix(3))")
        for _ in 0..<80 where m.tail?.hasEnded != true { await down(); await wait(0.1) }
        ok("and at the end everything there is", videos().count == 12 * 69 + 1 && Set(videos().map(\.key)).count == videos().count, "\(videos().count) \(String(describing: m.tail?.tail))")

        before = asked(site).count
        await press("Science"); await wait(0.5)
        await press("Space"); await wait(0.5)
        ok("going to and fro asks for nothing again, and begins at the top", searched(before).isEmpty && videos().count > 800 && things().contains { $0.label.hasPrefix(videos()[0].title + ",") && $0.frame.minY > 0 && $0.frame.maxY < 820 }, "\(searched(before).count) \(videos().count)")
        m.urlText = "something"; await wait(0.2); m.urlText = ""; await wait(0.2)
        ok("words typed and taken away again don't empty the page", videos().count > 800)
        m.reload()
        ok("⌘R does", m.isSearching && m.listing?.kind == .topic(science, space) && videos().isEmpty)
        ok("and brings the newest again", await until(6) { !m.isSearching && videos().count > 50 } && searched(before).count == 12, "\(searched(before).count)")

        before = asked(site).count
        await press("News")
        _ = await until(6) { !m.isSearching }
        ok("news begin with today's", searched(before).count == 12 && searched(before).allSatisfy { $0.what.contains("sp=EgQIAhAB") } && videos().allSatisfy { age($0) < 1 } && !videos().isEmpty && m.listing?.kind == .topic(news, news.parts[0]))
        let country = Country.name(in: "en")
        before = asked(site).count
        await press(country)
        _ = await until(6) { !m.isSearching }
        ok("the part behind “All” is the country of the language, asked for in every language", news.parts[1].id == "country" && ["United States", "United Kingdom"].contains(country) && searched(before).count == 12 && searched(before).contains { $0.what.contains(country.replacingOccurrences(of: " ", with: "%20") + "%20news") }, "\(country) \(searched(before).first?.what ?? "")")

        // Somebody who can't decide: only the last one counts, and no engine is left behind.
        await press("World"); await press("Politics"); await press("Economy")
        ok("what was clicked last is shown", await until(6) { !m.isSearching && videos().count > 20 } && m.listing?.kind == .topic(news, news.parts[5]) && videos().allSatisfy { v in v.key.hasSuffix("tshared0005") || news.parts[5].words.contains { v.title.hasPrefix($0) } }, "\(videos().prefix(4).map(\.title))")
        ok("no engine is left behind", await until(6) { site.engines() == 0 }, "\(site.engines())")
        site.say("onebad")
        await press("Science"); m.reload()
        _ = await until(6) { !m.isSearching }
        await press("Space"); m.reload()
        ok("one language that can't be read doesn't spoil the others", await until(6) { !m.isSearching } && videos().count > 50 && !videos().contains { $0.title.hasPrefix("space") } && m.searchError == nil, "\(videos().count) \(m.searchError ?? "")")
        site.say("allbad"); m.reload()
        ok("none at all: it says so", await until(6) { !m.isSearching && m.searchError != nil } && find("Try Again", .button) != nil, m.searchError ?? "-")
        for f in ["allbad", "onebad"] { try? FileManager.default.removeItem(at: site.here.appending(path: f)) }
        await press("Try Again")
        ok("and again is enough", await until(6) { !m.isSearching && videos().count > 50 } && m.searchError == nil)

        m.urlText = "few 7"; m.find()
        _ = await until(4) { !m.isSearching }
        ok("above found videos the groups are there too, none of them marked", Topic.all.allSatisfy { find($0.name, .button)?.chosen == false })
        await press("Home")
        ok("“Home” leads back", m.listing == nil)
        await show(680, 600)
        ok("in the smallest window all seven are in sight", Topic.all.allSatisfy { (find($0.name, .button)?.frame.maxX ?? 999) < 670 }, "\(Topic.all.map { find($0.name, .button)?.frame.maxX ?? -1 })")
        await press("Science"); await wait(0.5)
        ok("and all the parts", parts(680).inside && parts(680).rows <= 3, "\(parts(680))")
        shot("topics-680")
    }

    /// The app's card, in a window like its own.
    @MainActor static func about() async {
        window?.orderOut(nil)
        window = Outside(contentRect: NSRect(x: 0, y: 0, width: 440, height: 300), styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        let host = NSHostingView(rootView: AboutView())
        window.contentView = host
        func fit() async { await wait(0.3); window.setContentSize(host.fittingSize); window.setFrameOrigin(NSPoint(x: -20000, y: -20000)); await wait(0.3) }
        window.orderFrontRegardless()
        await fit(); await wait(1)
        let plist = NSDictionary(contentsOfFile: "Resources/Info.plist")
        let version = plist?["CFBundleShortVersionString"] as? String ?? "-"
        ok("the version is the one in Info.plist", things().contains { ($0.label + $0.value).contains("Version " + version) } && Int(plist?["CFBundleVersion"] as? String ?? "") != nil, version)
        ok("the author's name can be clicked", find("kdsaidov", .button) != nil)
        ok("the window is no higher than it has to be", host.fittingSize.width == 440 && host.fittingSize.height < 460, "\(host.fittingSize)")
        shot("about")
        let low = host.fittingSize.height
        await press("Acknowledgements"); await fit()
        ok("a click anywhere on the line opens the licences, and the window grows", host.fittingSize.height > low + 80 && ["yt-dlp", "FFmpeg", "Deno"].allSatisfy { n in things().contains { ($0.label + $0.value).contains(n) } }, "\(low) → \(host.fittingSize.height)")
        shot("about-open")
        await press("Acknowledgements"); await fit()
        ok("and closes them", host.fittingSize.height == low)
        guard let icon = find("Click the icon") else { ok("the icon is there", false); return }
        // It is back on the hem within half a second, so it is watched while the finger is still at it.
        var up = icon.frame, drawn = false
        let finger = Task { await click(NSPoint(x: icon.frame.midX - 30, y: icon.frame.midY)) }
        for _ in 0..<60 {
            await wait(0.01)
            if let f = find("Click the icon")?.frame, f.midY > up.midY { up = f }
            if !drawn, up.midY > icon.frame.midY + 50 { drawn = true; shot("about-jump") }
        }
        await finger.value
        ok("the icon jumps when it is clicked, and stays in the window", up.midY > icon.frame.midY + 40 && up.maxY < window.frame.height, "\(icon.frame) → \(up)")
        ok("and comes to rest where it was", await until(6) { abs((find("Click the icon")?.frame.midY ?? 0) - icon.frame.midY) < 0.5 && abs((find("Click the icon")?.frame.midX ?? 0) - icon.frame.midX) < 0.5 })
        pressByVoice("Click the icon")
        ok("VoiceOver can press it too", await until(1) { (find("Click the icon")?.frame.midY ?? 0) > icon.frame.midY + 20 })
        await wait(1.5)
        let ball = BounceModel()
        var high = 0.0
        for n in 0..<160 { if n % 9 == 0 { ball.kick(dx: 0) }; await wait(0.01); high = max(high, ball.y) }
        ok("many clicks don't throw it out of the window", high > 60 && high < 95, "\(high)")
        window.orderOut(nil); window = nil
    }

    /// YouTube's answer about a video, as far as it is read.
    static func answer(_ all: [(name: String, id: String, many: String)]) -> Data {
        let face: [String: Any] = ["sources": [["url": "https://example.com/face.jpg", "width": 88]]]
        let owner: [String: Any] = all.count == 1
            ? ["title": ["runs": [["text": all[0].name]]], "thumbnail": ["thumbnails": face["sources"]!], "subscriberCountText": ["simpleText": all[0].many + " subscribers"], "navigationEndpoint": ["browseEndpoint": ["browseId": all[0].id]]]
            : ["navigationEndpoint": ["listItems": all.map { ["listItemViewModel": ["title": ["content": $0.name, "browseId": $0.id], "subtitle": ["content": "@x • \($0.many) subscribers"], "leadingAccessory": ["image": face]]] }]]
        return try! JSONSerialization.data(withJSONObject: ["videoOwnerRenderer": owner])
    }

    @MainActor static func makers() async {
        guard let site = Site() else { return }
        defer { site.close(); Makers.shared.forget() }
        var questions: [String] = []
        Makers.shared.ask = { id in
            questions.append(id)
            await wait(0.2)
            if id == "clicktest03" { throw URLError(.notConnectedToInternet) }
            return answer(id == "clicktest02" ? [("Sauce", "UCsauce", "6.78M"), ("William Osman 2", "UCosman", "246K")] : [("Alone", "UCalone", "1,234")])
        }
        let find = Makers.shared.find
        Makers.shared.find = { _ in [] }
        defer { Makers.shared.find = find }
        var all = (1...3).map(found)
        all[0].channel = "Alone"; all[0].channelLink = "https://www.youtube.com/channel/UCalone"
        all[1].channel = "Sauce and William Osman 2"
        all[2].channel = "Lost and 2 more"
        m.go(.home)
        m.urlText = "films"
        m.listing = .init(kind: .search("films"), videos: all)
        await show(1240, 820)
        func panel() -> NSWindow? { NSApp.windows.last { $0.isVisible && String(describing: type(of: $0)).contains("Popover") } }
        func labels() -> [String] { panel().map { things($0).map(\.label) } ?? [] }
        func pressIn(_ label: String, _ n: Int = 0) async {
            guard let p = panel(), case let hits = things(p).filter({ $0.label == label && $0.role == .button }), hits.count > n else { ok("“\(label)” is on the card", false, "\(labels())"); return }
            await mouse(NSPoint(x: hits[n].frame.midX, y: hits[n].frame.midY), in: p)
            await wait(0.4)
        }
        func open(_ label: String) async { await press(label); _ = await until(3) { panel() != nil } }
        func shut() async { panel()?.close(); await wait(0.5) }

        let two = things().filter { $0.role == .button && $0.label == "Sauce, William Osman 2" }
        ok("both channels stand below the video, one below the other", two.contains { $0.frame.height > 24 && $0.frame.height < 40 }, "\(two.map(\.frame))")
        ok("nobody is asked before somebody wants to know", questions.isEmpty)
        await open("Sauce, William Osman 2")
        ok("a click asks about that video, once", await until(3) { Makers.shared.isWhole(all[1]) } && questions == ["clicktest02"], "\(questions)")
        await wait(0.3)
        ok("the card has both, with their subscribers", ["Sauce", "William Osman 2", "Subscribers: 6.8M", "Subscribers: 246K"].allSatisfy(labels().contains) && labels().filter { $0 == "Follow" }.count >= 2, "\(labels())")
        await pressIn("Follow", 1)
        ok("the second one is followed", m.channels["https://www.youtube.com/channel/UCosman"]?.name == "William Osman 2" && m.channels["https://www.youtube.com/channel/UCsauce"] == nil && labels().contains("Following"))
        await pressIn("Go to channel")
        ok("the first one's page opens, with its picture and its subscribers", await until(3) { if case .channel(let c) = m.listing?.kind { c.name == "Sauce" && c.followers == 6_780_000 && c.picture != nil } else { false } }, "\(String(describing: m.listing?.kind))")
        ok("the card is gone", await until(2) { panel() == nil })
        m.channels.unfollow("https://www.youtube.com/channel/UCosman")

        m.urlText = "films"
        m.listing = .init(kind: .search("films"), videos: all)
        await wait(0.5)
        await open("Sauce, William Osman 2")
        ok("the second time nobody is asked", questions == ["clicktest02"] && labels().contains("Subscribers: 246K"), "\(questions)")
        await shut()
        await open("Alone")
        ok("one channel: a card with one", await until(3) { labels().contains("Subscribers: 1.2K") } && labels().filter { $0 == "Go to channel" }.count == 1, "\(labels())")
        await shut()
        await open("Lost, and 2 more")
        ok("no answer: the card says so, and the channel can still be searched for", await until(3) { labels().contains { $0.contains(L("mk.failed")) } } && labels().contains("Go to channel"), "\(labels())")
        await shut()

        // Below the player and in its list.
        let look = m.watch.look
        m.watch.look = { _, _ in throw AppModel.EngineError(text: "not here") }
        m.watch(all[1], in: all)
        await wait(0.8)
        ok("the field above the player holds what was searched for", m.watchWords == "films", m.watchWords)
        ok("on the player's page: below the picture, in the list and in the side panel", things().filter { $0.role == .button && $0.label == "Sauce, William Osman 2" }.count >= 3, "\(things().filter { $0.role == .button }.map(\.label))")
        let row = things().first { $0.role == .button && $0.label.hasPrefix("Found 1,") }
        if let row { await click(NSPoint(x: row.frame.maxX + 40, y: row.frame.maxY - 8)) }
        ok("beside the names a click on the row opens the video", m.watch.item?.title == "Found 1", m.watch.item?.title ?? "-")
        m.watch.close(); m.watch.look = look
    }

    @MainActor static func links() async {
        guard let site = Site() else { return }
        let was = m.downloads.tasks
        defer { m.downloads.tasks = was; site.close() }
        let states: [DownloadTask.Status] = [.done, .failed, .cancelled, .paused, .waiting]
        m.downloads.tasks = states.enumerated().map { n, s in
            let t = DownloadTask(url: found(n + 1).link, title: "Job \(n + 1)", thumbnail: nil, summary: "", options: m.options, manualSpec: nil, isPlaylist: false, formatKinds: [:])
            t.status = s; if s == .failed { t.errorMessage = "Broken" }; t.indeterminate = false
            return t
        }
        m.go(.downloads)
        await show(1240, 820)
        let here = things().filter { $0.role == .button && $0.label.hasPrefix("Open in Lumigrab, youtu.be/clicktest0") }
        ok("every download shows its link, whatever has become of it", here.count == states.count, "\(here.map(\.label))")
        ok("and can be opened on YouTube", things().filter { $0.role == .button && $0.label == "Open on YouTube" }.count == states.count)
        await press("Open in Lumigrab, youtu.be/clicktest02")
        ok("the link of a failed one opens the video here", await until(4) { m.place == .home && m.listing?.kind == .link && m.subject?.link.contains("clicktest02") == true }, "\(m.place) \(String(describing: m.listing?.kind))")
        _ = await until(4) { !m.isAnalyzing }
        clear()

        let name = "Song [clicktest07] [1080p H.264].mp4", file = site.here.appending(path: name)
        FileManager.default.createFile(atPath: file.path, contents: Data(count: 100))
        m.go(.library)
        await wait(0.3)
        m.library.reload([(path: file.path, key: nil)])
        _ = await until(3) { !m.library.files.isEmpty }
        m.fileID = file.path
        await wait(0.6)
        ok("in the library: below the file and in its panel", things().filter { $0.role == .button && $0.label == "Open in Lumigrab, youtu.be/clicktest07" }.count == 2, "\(things().filter { $0.role == .button }.map(\.label))")
        ok("a file from another site is known as long as its download is in the list", {
            let t = DownloadTask(url: "https://vimeo.com/123", title: "", thumbnail: nil, summary: "", options: m.options, manualSpec: nil, isPlaylist: false, formatKinds: [:])
            t.outputFiles = [URL(fileURLWithPath: "/tmp/Other.mp4")]; m.downloads.tasks.append(t)
            return SavedFile(path: "/tmp/Other.mp4", key: nil).map { m.link(of: $0) == "https://vimeo.com/123" } ?? (Fmt.link("https://vimeo.com/123") == "vimeo.com/123")
        }())

        // “Play” on a saved video means the Mac's player, unless the user wants the app's own.
        var given: [URL] = []
        let hand = m.handOver
        m.handOver = { given.append($0); return true }
        m.playsHere = false
        defer { m.playsHere = true; m.handOver = hand }
        let movie = m.library.files[0], hasPlayer = m.player(for: movie) != nil
        ok("this Mac has a player for it", hasPlayer)
        func plays() -> [Thing] { things().filter { $0.role == .button && $0.label == "Play" } }
        for p in plays().indices { let all = plays(); await click(NSPoint(x: all[p].frame.midX, y: all[p].frame.midY)) }
        ok("“Play” on the card and in the panel: the Mac's player gets the file", given.count == 2 && given.allSatisfy { $0.path == file.path } && m.place == .library && m.watch.item == nil, "\(given.count) \(m.place)")
        m.play(file)
        ok("from a notice too", given.count == 3)
        m.downloads.tasks[0].outputFiles = [file]
        m.go(.downloads); await wait(0.4)
        await press("Open")
        ok("and from the downloads", given.count == 4 && m.place == .downloads, "\(given.count)")
        m.go(.library); await wait(0.4)
        await press("Play in Lumigrab")
        ok("the button beside it opens the app's own player", given.count == 4 && m.place == .watch && m.watch.item?.file?.path == file.path, "\(m.place)")
        m.watch.close(); m.go(.library); await wait(0.3)
        m.playsHere = true; await wait(0.3)
        ok("chosen in Settings: then it is the other way round", find("Open in another app", .button) != nil && find("Play in Lumigrab", .button) == nil)
        await press("Open in another app")
        ok("and the Mac's player is beside it", given.count == 5)
        m.play(movie)
        ok("“Play” is the app's own then", given.count == 5 && m.place == .watch)
        m.watch.close(); m.playsHere = false
        let song = site.here.appending(path: "Song.mp3"); FileManager.default.createFile(atPath: song.path, contents: Data(count: 10))
        if let f = SavedFile(path: song.path, key: nil) { m.play(f) }
        ok("a song stays in the app", given.count == 5 && m.place == .watch)
        m.watch.close()
        try? FileManager.default.removeItem(at: file)
        m.play(file)
        ok("a file that is gone: it says so", given.count == 5 && m.alert != nil)
        m.alert = nil
        m.library.reload([])
    }

    /// The search field above the player.
    @MainActor static func above() async {
        guard let site = Site() else { return }
        defer { site.close() }
        let w = m.watch
        guard let path = ProcessInfo.processInfo.environment["WATCH_FILE"], let file = SavedFile(path: path, key: nil) else { ok("WATCH_FILE", false); return }
        w.habits.muted = true
        m.suggest.ask = { w in w == "zzz" ? [] : (1...20).map { Suggestion(words: "\(w) \($0)") } }
        m.suggest.findChannels = { _ in [] }
        for (width, height) in [(1240.0, 820.0), (680, 600)] {
            m.go(.library)
            await show(width, height)
            window.makeKeyAndOrderFront(nil)
            m.play(file)
            _ = await until(8) { w.phase == .ready && w.time > 0.2 }
            await wait(0.4)
            var field: NSTextField? {
                var hit: NSTextField?
                func walk(_ v: NSView) { if hit == nil, let f = v as? NSTextField, f.isEditable { hit = f }; v.subviews.forEach(walk) }
                walk(window.contentView!)
                return hit
            }
            guard let f = field else { ok("the field is above the picture", false); return }
            let place = f.convert(f.bounds, to: nil)
            ok("\(Int(width)): the field is above the picture and wide enough", place.minY > picture.maxY && place.width > 120, "\(place) \(picture)")
            await keys(49, " ")
            ok("the keys are the player's as long as nobody types", !w.wants && m.watchWords.isEmpty)
            await keys(49, " ")
            await click(NSPoint(x: place.midX, y: place.midY))
            ok("a click puts the cursor into the field", f.currentEditor() != nil)
            for c in ["m", "o"] { (f.currentEditor() as? NSTextView)?.insertText(c, replacementRange: NSRange(location: NSNotFound, length: 0)); await wait(0.05) }
            await wait(0.5)
            let lines = things().filter { $0.role == .button && $0.label.hasPrefix("mo ") }
            ok("offers hang below it, over the picture, inside the window", lines.count > 3 && lines.allSatisfy { $0.frame.minY > 0 && $0.frame.maxX < width } && (lines.first?.frame.maxY ?? 0) < place.minY && (lines.map(\.frame.minY).min() ?? 0) < picture.maxY, "\(lines.count) \(lines.first?.frame ?? .zero)")
            shot("above-\(Int(width))")
            ok("the letters don't reach the player", w.habits.muted && w.wants)
            await click(NSPoint(x: picture.minX + 8, y: picture.midY))
            ok("a click beside the list closes it and nothing else", !m.suggest.isOpen && w.wants && m.place == .watch)
            await wait(0.4)
            await click(NSPoint(x: picture.midX, y: picture.midY + 40))
            ok("a click on the picture stops the video and takes the keys back", !w.wants && f.currentEditor() == nil)
            await keys(49, " ")
            ok("so the space bar is the player's again", w.wants && m.watchWords == "mo", m.watchWords)
            await click(NSPoint(x: place.midX, y: place.midY))
            (f.currentEditor() as? NSTextView)?.insertText("n", replacementRange: NSRange(location: 3, length: 0))
            await wait(0.5)
            if width > 1000 { await key(125, NSDownArrowFunctionKey); await key(36, 13) } else { await press("mon 2") }
            ok("the search begins, the video goes on in the corner", m.place == .home && w.item != nil && w.wants && m.urlText.hasPrefix("mon "), "\(m.place) \(m.urlText)")
            _ = await until(3) { !m.isSearching }
            w.close()
            clear()
        }
        m.play(file)
        _ = await until(8) { w.phase == .ready }
        await wait(0.3)
        m.watchWords = "https://www.youtube.com/watch?v=clicktest05"
        ok("a pasted link opens at once", await until(4) { m.place == .home && m.listing?.kind == .link && m.subject?.link.contains("clicktest05") == true }, "\(m.place) \(m.urlText)")
        _ = await until(4) { !m.isAnalyzing }
        w.close()
    }

    /// A made-up account: its cookies lie in a file of the test's own, and only the made-up engine gets them.
    @MainActor static func account() async {
        guard let site = Site() else { return }
        defer { m.signOut(); site.close() }
        func cookie(_ name: String) -> HTTPCookie { HTTPCookie(properties: [.name: name, .value: "test", .domain: ".youtube.com", .path: "/"])! }
        // Only the engine is ever started here; the rest just has to be there.
        for part in [\Tools.ffmpeg, \Tools.ffprobe, \Tools.deno] { m.tools[keyPath: part] = site.engine }
        ok("the test doesn't know the user's own account", !m.account.signedIn && m.subscriptions.channels.isEmpty)
        m.go(.home)
        await show(1240, 820)
        ok("not signed in: the way in is in the sidebar, no lists", find("Sign in to YouTube", .button) != nil && find("Watch later") == nil && find("For you") == nil)
        m.account.signIn([cookie("LOGIN_INFO"), cookie("SAPISID")])
        m.signInFinished()
        ok("signed in: the channels of the account come", await until(6) { m.subscriptions.channels.count == 30 && !m.news.videos.isEmpty }, "\(m.subscriptions.channels.count) \(m.news.videos.count)")
        await wait(0.4)
        ok("they are in the sidebar with the account's lists", ["Watch later", "Liked videos", "History", "Playlists", "Person 1", "Person 5"].allSatisfy { find($0, .button) != nil }, "\(things().filter { $0.role == .button }.map(\.label))")
        shot("account")
        for _ in 0..<30 where m.newsTail.hasEnded != true { await down(); await wait(0.1) }
        let ids = m.news.videos.compactMap { Int($0.key.suffix(8)) }
        ok("their new videos are on the home page: all, in order, without shorts", ids == (1...50).filter { $0 % 10 != 7 }, "\(ids) \(m.newsTail)")
        site.say("new")
        await m.syncAccount(olderThan: 0)
        ok("a newer one goes on top, the rest stays", await until(4) { m.news.videos.first?.key.hasSuffix("00000000") == true } && m.news.videos.count == 46, "\(m.news.videos.count)")

        await press("Watch later")
        ok("“Watch later” opens", await until(4) { !m.isSearching && m.listing?.kind == .shelf(.later) } && find("Watch later", .button)?.chosen == true && find("Home", .button)?.chosen == false)
        let begun = Date()
        for _ in 0..<50 where m.tail?.hasEnded != true { await down() }
        let took = Date().timeIntervalSince(begun)
        ok("and is whole", m.listing?.videos.count == 22, "\(m.listing?.videos.count ?? 0) \(m.tail?.isBusy == true ? "busy" : "at rest") \(m.tail?.error ?? "no error") after \(took) s")
        await press("Playlists")
        ok("the playlists are there", await until(4) { (m.lists?.items.count ?? 0) >= 20 } && find("List 1") != nil)
        await press("List 3")
        ok("one of them opens like a pasted link", await until(3) { m.place == .home && m.urlText == "https://www.youtube.com/playlist?list=PL3" }, m.urlText)
        clear()
        await wait(0.3)
        await press("Person 3")
        ok("a channel of the account opens", await until(3) { if case .channel(let c) = m.listing?.kind { c.link.hasSuffix("UCperson3") } else { false } } && find("Person 3", .button)?.chosen == true)
        ok("nothing was followed by itself", m.channels.all.isEmpty)
        clear()
        await wait(0.3)
        await press("For you")
        ok("“For you” stands with the topics", await until(4) { !m.isSearching && (m.listing?.videos.count ?? 0) >= 20 } && find("For you", .button)?.chosen == true)
        m.urlText = "few 7"; m.find()
        _ = await until(4) { !m.isSearching }
        let own = asked(site).filter { $0.what.contains("/feed/") || $0.what.contains("list=WL") }, rest = asked(site).filter { !$0.what.contains("youtube.com") }
        ok("only the account's own pages get its cookies", !own.isEmpty && own.allSatisfy(\.cookies) && !rest.isEmpty && rest.allSatisfy { !$0.cookies }, "\(asked(site))")
        let left = ((try? FileManager.default.contentsOfDirectory(atPath: FileManager.default.temporaryDirectory.path)) ?? []).filter { $0.hasPrefix("lumigrab-session-\(ProcessInfo.processInfo.processIdentifier)-") }
        clear()
        await wait(0.6)

        // YouTube doesn't know the sign-in any more.
        site.say("expired")
        func signs() -> [String] { things().filter { $0.role == .button && $0.label == "Sign in to YouTube" }.map { "\($0.frame)" } }
        ok("as long as all is well nobody is asked to sign in", signs().isEmpty && !m.accountIsLost)
        await press("Watch later")
        ok("a sign-in that has run out: a list that “doesn't exist” says so and leads to a new one", await until(4) { m.searchError?.hasPrefix(L("acc.again")) == true } && signs().count == 1, "\(m.searchError ?? "-") \(signs())")
        await m.syncAccount(olderThan: 0)
        ok("an empty answer means the same, and the sidebar has a way to a new one", await until(4) { m.accountIsLost && signs().count == 2 }, "\(signs())")
        ok("what was there stays", m.subscriptions.channels.count == 30 && m.news.videos.count == 46)
        await press("History")
        ok("an empty list says why it is empty", await until(4) { !m.isSearching && m.searchError == nil && things().contains { $0.label.hasPrefix(L("acc.again")) } }, "\(things().map(\.label))")
        shot("account-lost")
        try? FileManager.default.removeItem(at: site.here.appending(path: "expired"))
        m.signInFinished()
        ok("signed in again: the open list comes by itself, the warning goes", await until(6) { (m.listing?.videos.count ?? 0) >= 20 && m.shelf == .history && !m.accountIsLost && signs().isEmpty }, "\(m.listing?.videos.count ?? 0) \(signs())")
        m.signOut()
        await wait(0.4)
        ok("signed out: nothing of the account is left on the page", m.listing == nil && m.news.videos.isEmpty && m.subscriptions.channels.isEmpty && find("Watch later") == nil && find("Person 1") == nil)
        ok("no copy of the cookies is left behind", await until(5) { left.allSatisfy { !FileManager.default.fileExists(atPath: FileManager.default.temporaryDirectory.appending(path: $0).path) } }, "\(left)")
    }

    @MainActor static func until(_ s: Double, _ done: () -> Bool) async -> Bool {
        let from = Date()
        while Date().timeIntervalSince(from) < s { if done() { return true }; await wait(0.05) }
        return false
    }

    @MainActor static func keys(_ code: UInt16, _ c: String, _ held: NSEvent.ModifierFlags = []) async {
        NSApp.postEvent(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: held, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                         context: nil, characters: c, charactersIgnoringModifiers: c, isARepeat: false, keyCode: code)!, atStart: false)
        await wait(0.2)
    }

    /// The mouse in any window: held for a while, or with the other button.
    @MainActor static func mouse(_ p: NSPoint, in w: NSWindow, held: Double = 0.06, twice: Bool = false) async {
        for n in 1...(twice ? 2 : 1) {
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                NSApp.postEvent(NSEvent.mouseEvent(with: type, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil,
                                                   eventNumber: 0, clickCount: n, pressure: type == .leftMouseDown ? 1 : 0)!, atStart: false)
                if type == .leftMouseDown { await wait(held) }
            }
        }
        await wait(0.35)
    }

    /// Where the picture is, in the window's own measure.
    @MainActor static var picture: NSRect { m.watch.screen.convert(m.watch.screen.bounds, to: nil) }

    /// The first video after the app was opened, again and again: there was no room for a picture yet.
    /// macOS once left out the second of two sizes in one frame, and all lines of the menu lay on one another.
    @MainActor static func first() async {
        let w = m.watch, look = w.look
        guard let folder = ProcessInfo.processInfo.environment["WATCH_FOLDER"] else { ok("WATCH_FOLDER", false); return }
        w.look = { _, _ in try Data(contentsOf: URL(fileURLWithPath: folder + "/bunny.json")) }
        defer { w.look = look; clear() }
        let films = (1...9).map { n in var v = FoundVideo(link: "https://example.com/film\(n)"); v.title = "Film \(n)"; v.channel = "Somebody"; v.duration = 60; return v }
        w.habits.muted = true
        var bad: [String] = []
        let sizes: [(CGFloat, CGFloat)] = [(1240, 820), (1637, 994), (900, 700), (680, 600)]
        for n in 0..<(Int(ProcessInfo.processInfo.environment["TIMES"] ?? "") ?? 12) {
            let (a, b) = sizes[n % sizes.count]
            clear()
            m.urlText = "films"
            m.listing = .init(kind: .search("films"), videos: films)
            m.go(.home)
            await show(a, b)
            // By turns with the panel already there, and without it.
            if n % 2 == 1 { m.subject = films[n % 9]; await wait(0.3) }
            m.watch(films[n % 9], in: films)
            _ = await until(8) { w.phase == .ready && w.time > 0.1 }
            await wait(0.3)
            w.show("gearshape")
            await wait(0.2)
            await press("Player settings")
            // On a busy Mac the menu needs a moment; how it looks once it is there is what counts.
            func menu() -> [NSRect] { things().filter { ["Even loudness", "Clearer voices", "Subtitles", "Sleep timer", "Speed", "Quality"].contains($0.label) && $0.role == .button && $0.frame.width > 150 }
                .map(\.frame).sorted { $0.minY < $1.minY } }
            _ = await until(3) { menu().count >= 6 }
            await wait(0.2)
            let lines = menu()
            let apart = zip(lines, lines.dropFirst()).allSatisfy { $1.minY >= $0.maxY - 0.5 }
            if lines.count != 6 || !apart || lines.contains(where: { $0.height < 18 || !picture.contains($0) }) {
                bad.append("\(Int(a))×\(Int(b)): \(lines.count) lines, \(lines.first.map { String(format: "%.1f high", $0.height) } ?? "")")
            }
            w.close()
            m.leaveWatch()
        }
        ok("the menu is whole at the very first video, again and again", bad.isEmpty, bad.joined(separator: "; "))
    }

    @MainActor static func player() async {
        let w = m.watch
        guard let path = ProcessInfo.processInfo.environment["WATCH_FILE"], let file = SavedFile(path: path, key: nil) else { ok("WATCH_FILE", false); return }
        w.habits.muted = true
        m.go(.library)
        await show(1240, 820)
        window.makeKeyAndOrderFront(nil)
        m.play(file)
        ok("a file opens the player's page and plays", await until(8) { w.phase == .ready && w.time > 0.2 } && m.place == .watch)
        await wait(0.4)
        ok("the picture is 16:9, whole and in the middle column", abs(picture.width / picture.height - 16 / 9) < 0.02 && picture.minX > 208 && picture.maxX < 1240 - 336, "\(picture)")
        ok("the panel is about the file", things().contains { $0.label == "Finder" && $0.frame.minX > 900 })

        await click(NSPoint(x: picture.midX, y: picture.midY + 40))
        ok("a click on the picture stops", !w.wants)
        await wait(0.6)
        await click(NSPoint(x: picture.midX, y: picture.midY + 40))
        ok("another one goes on", w.wants)
        await keys(49, " ")
        ok("the space bar stops", !w.wants)
        await keys(40, "k")
        ok("K goes on", w.wants)
        await keys(23, "5")
        ok("5 jumps to the middle", abs(w.time - w.length / 2) < 1.5, "\(w.time) of \(w.length)")
        await keys(123, "\u{F702}")
        ok("the left arrow goes five seconds back", abs(w.time - (w.length / 2 - 5)) < 1.8, "\(w.time)")
        await keys(46, "m")
        ok("M gives the sound back", !w.habits.muted)
        await keys(46, "m")
        let loud = w.habits.volume
        await keys(125, "\u{F701}")
        ok("the down arrow makes it quieter", w.habits.volume < loud)
        w.habits.muted = true
        await keys(47, ">", .shift)
        ok("Shift and > make it faster", w.speed == 1.25, "\(w.speed)")
        await keys(47, ".")
        ok("without Shift nothing happens", w.speed == 1.25)

        w.show("gearshape")   // the buttons come back, as when the mouse moves
        await wait(0.3)
        await press("Player settings")
        func rows() -> [String] { things().filter { $0.role == .button && picture.contains($0.frame) }.map(\.label) }
        ok("the gear opens the menu", ["Even loudness", "Clearer voices", "Subtitles", "Sleep timer", "Speed", "Quality"].allSatisfy(rows().contains), "\(rows())")
        await press("Even loudness")
        ok("even loudness is on", w.habits.work.steady)
        ok("and heard on its own way, in step", await until(5) { w.soundGap.map { abs($0) < 0.05 } ?? false }, "\(w.soundGap ?? -1)")
        await press("Speed")
        ok("“Speed” opens its list", rows().contains("Normal") && rows().contains("2×"), "\(rows())")
        await press("2×")
        ok("twice as fast, and the menu is closed", w.speed == 2 && !rows().contains("Normal"), "\(w.speed)")
        w.show("gearshape")   // the buttons come back, as when the mouse moves
        await wait(0.3)
        await press("Player settings")
        await press("Sleep timer")
        await press("30 min")
        ok("the sleep timer is set", { if case .at(let d, 30) = w.sleep { abs(d.timeIntervalSinceNow - 1800) < 5 } else { false } }())
        w.show("gearshape")   // the buttons come back, as when the mouse moves
        await wait(0.3)
        await press("Player settings")
        await keys(53, "\u{1B}")
        ok("Esc closes the menu, not the player", !rows().contains("Speed") && w.item != nil)

        await keys(17, "t")
        await wait(0.5)
        ok("T: as wide as there is room, without the side panel", w.habits.wide && picture.width > 780 && !things().contains { $0.label == "Finder" && $0.frame.minX > 900 }, "\(picture)")
        await press("About the file")
        ok("the panel can still be called", things().contains { $0.label == "Finder" && $0.frame.minX > 900 })
        m.panelOpen = false
        await keys(17, "t")
        await wait(0.5)

        await press("Back")
        ok("back in the library, the video goes on in the corner", m.place == .library && w.item != nil && w.wants && picture.width < 280 && picture.minY < 40 && picture.maxX <= 1240 - 16, "\(m.place) \(picture)")
        await keys(49, " ")
        ok("the space bar isn't the player's there", w.wants)
        await click(NSPoint(x: picture.midX - 60, y: picture.midY - 40))
        ok("a click on the corner leads back", m.place == .watch && picture.width > 500, "\(m.place) \(picture)")
        w.jump(to: 1)
        w.setSpeed(2)
        await keys(25, "9")
        ok("at the end it stops", await until(6) { w.ended } && w.nextIn == nil)
        await click(NSPoint(x: picture.midX, y: picture.midY + 40))
        ok("a click begins from the start", await until(3) { w.time > 0.1 && w.time < 3 && !w.ended }, "\(w.time)")
        w.jump(to: w.length - 0.4)
        _ = await until(4) { w.ended }
        await keys(23, "5")
        ok("a jump after the end goes on from there", w.wants && !w.ended && abs(w.time - w.length / 2) < 1.5, "\(w.time)")
        await press("Close the player")
        ok("closed: back in the library, nothing plays", m.place == .library && w.item == nil && !things().contains { $0.label == "Back to the video" })

        for (width, height) in [(680.0, 600.0), (900, 700), (1240, 820), (1728, 1000)] {
            await show(width, height)
            m.play(file)
            for wide in [false, true] {
                w.habits.wide = wide
                _ = await until(8) { w.phase == .ready }
                await wait(0.4)
                w.show("gearshape")   // the buttons hide by themselves after a while
                await wait(0.2)
                let all = things().filter { $0.role == .button && picture.intersects($0.frame) && $0.frame.height < 60 }
                ok("\(Int(width))×\(Int(height))\(wide ? ", wide" : ""): the picture and its buttons are whole", picture.minY >= 0 && picture.maxY <= height && picture.maxX <= width && picture.height > 200
                    && all.count >= 5 && all.allSatisfy { picture.insetBy(dx: -1, dy: -1).contains($0.frame) }, "\(m.place) \(w.phase) \(picture) \(all.map { ($0.label, $0.frame) })")
            }
            w.habits.wide = false
            w.close()
            m.leaveWatch()
        }
        // Opened wide at once, and then a narrower window.
        w.habits.wide = true
        for start in [680.0, 1500] {
            await show(start, 700)
            m.play(file)
            await wait(0.6)
            window.setContentSize(NSSize(width: 680, height: 600))
            await wait(0.6)
            ok("wide, from \(Int(start)) to 680: beside the sidebar and no wider than the window", picture.minX >= 60 && picture.maxX <= 681 && picture.width > 500, "\(picture)")
            w.close()
            m.leaveWatch()
        }
        w.habits.wide = false
        clear()
    }

    /// The small window, saved files one after another, going on where it was left, and the small things.
    @MainActor static func extras() async {
        let w = m.watch, fm = FileManager.default
        guard let path = ProcessInfo.processInfo.environment["WATCH_FILE"], path.hasSuffix("mp4") else { ok("WATCH_FILE has to be an mp4 here", false); return }
        SmallWindow.spot = NSPoint(x: -20000, y: -18000)
        let dir = NSTemporaryDirectory() + "lumigrab-extras-\(ProcessInfo.processInfo.processIdentifier)"
        try? fm.createDirectory(atPath: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(atPath: dir) }
        // Two of a playlist, and one on its own that is newer.
        let names = ["001 - One [aaaaaaaaaaa] [1080p H.264].mp4", "002 - Two [bbbbbbbbbbb] [1080p H.264].mp4", "Alone [ccccccccccc] [1080p H.264].mp4"]
        for n in names { try? fm.copyItem(atPath: path, toPath: dir + "/" + n); await wait(0.02) }
        try? "1\n00:00:00,000 --> 00:00:19,000\nSalom\n".write(toFile: dir + "/001 - One [aaaaaaaaaaa] [1080p H.264].en.srt", atomically: true, encoding: .utf8)
        // Going to the library reads it anew, and the app itself hasn't saved anything here.
        func fill() async {
            m.library.reload(names.map { (path: dir + "/" + $0, key: nil) })
            _ = await until(4) { m.library.files.count == 3 }
            await wait(0.3)
        }
        m.go(.library)
        await wait(0.3)
        await fill()
        guard let one = m.library.files.first(where: { $0.title == "One" }) else { ok("the files are in the library", false, "\(m.library.files.map(\.title))"); return }
        w.habits = .init()
        w.habits.muted = true
        await show(1240, 820)
        window.makeKeyAndOrderFront(nil)

        m.play(one)
        ok("a file of a playlist plays", await until(8) { w.phase == .ready && w.time > 0.2 } && w.item?.file == one)
        ok("the playlist comes with it, in its order", w.list.map(\.title) == ["One", "Two"], "\(w.list.map(\.title))")
        ok("and stands below the picture", things().contains { $0.role == .button && $0.label.hasPrefix("Two, 1080p H.264") })
        ok("subtitles that lie beside the file are found", w.tracks.map(\.language) == ["en"], "\(w.tracks.map(\.name))")
        await keys(8, "c")
        ok("and read", await until(3) { w.line == "Salom" }, w.line ?? "-")
        await keys(24, "=")
        ok("= makes them larger", w.habits.letters == 1.25)
        await keys(27, "-")
        ok("- smaller again", w.habits.letters == 1)
        await keys(8, "c")
        ok("little pictures are ready to be made", w.peeks != nil)
        w.peeks?.look(at: 10)
        ok("one is made quickly", await until(2) { w.peeks?.picture != nil })

        // Held down
        w.jump(to: 2)
        await wait(0.3)
        let at = NSPoint(x: picture.midX, y: picture.midY + 60)
        async let hold: Void = mouse(at, in: window, held: 1.4)
        await wait(0.9)
        ok("held down: twice as fast", w.hurries && w.speed == 1)
        await hold
        ok("let go: as before, and it hasn't stopped", !w.hurries && w.wants)
        await click(at)
        ok("a short click still stops", !w.wants)

        // Frame by frame
        await wait(0.4)
        let stood = w.time
        await keys(47, "."); await keys(47, "."); await keys(47, ".")
        ok(". goes on by single pictures", !w.wants && w.time > stood && w.time - stood < 0.35, "\(w.time - stood)")
        let far = w.time
        await keys(43, ",")
        await wait(0.3)
        ok(", goes back", w.time < far && far - w.time < 0.2, "\(w.time - far)")

        // The list of keys
        await keys(44, "?", .shift)
        ok("? shows the keys", things().contains { $0.label.contains("Frame by frame") }, "\(things().filter { picture.contains($0.frame) }.map(\.label))")
        let list = things().first { $0.label == "Keys" && $0.frame.width > 300 }
        ok("and they fit into the picture", list.map { picture.insetBy(dx: -1, dy: -1).contains($0.frame) } ?? false, "\(String(describing: list?.frame)) in \(picture)")
        await keys(53, "\u{1B}")
        ok("Esc puts them away", !things().contains { $0.label.contains("Frame by frame") })

        // The clock
        w.show("gearshape")
        await wait(0.2)
        if let c = things().first(where: { $0.label.hasSuffix(" / 0:20") }) { await click(NSPoint(x: c.frame.midX, y: c.frame.midY)) }
        ok("a click on the clock: what is left", w.habits.left && things().contains { $0.label.hasPrefix("−0:") }, "\(things().filter { $0.label.contains(" / ") }.map(\.label))")
        w.habits.left = false

        // The small window
        w.play()
        await keys(34, "i")
        let panel = SmallWindow.shared.panel
        ok("I: a small window over all others", w.out && panel?.isVisible == true && panel?.level == .floating && w.screen.window === panel, "\(String(describing: panel))")
        ok("as wide and high as the video", panel.map { abs($0.frame.width / $0.frame.height - (w.shape ?? 0)) < 0.02 } ?? false, "\(String(describing: panel?.frame)) \(w.shape ?? 0)")
        ok("the page says where the picture is", things().contains { $0.label == "The video is in the small window." })
        let before = w.time
        ok("it goes on there", await until(2) { w.time > before + 0.4 })
        m.go(.home)
        await wait(0.4)
        ok("on another page there is no second one in the corner", w.out && !things().contains { $0.label == "Back to the video" })
        if let panel {
            w.show("play")
            await wait(0.3)
            let there = things(panel).filter { $0.role == .button && $0.frame.width > 0 }
            ok("its buttons: close, back, 10 seconds, pause", ["Close the player", "Back to the video (I)", "10 seconds back (J)", "Pause (K)", "10 seconds on (L)"].allSatisfy { l in there.contains { $0.label == l } }, "\(there.map(\.label))")
            if let p = there.first(where: { $0.label == "Pause (K)" }) { await mouse(NSPoint(x: p.frame.midX, y: p.frame.midY), in: panel) }
            ok("its pause stops", !w.wants)
            NSApp.postEvent(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber, context: nil,
                                             characters: " ", charactersIgnoringModifiers: " ", isARepeat: false, keyCode: 49)!, atStart: false)
            await wait(0.3)
            ok("the space bar works in it", w.wants)
            await mouse(NSPoint(x: panel.frame.width / 2 + 90, y: panel.frame.height * 0.75), in: panel, twice: true)
            ok("two clicks lead back to the page", !w.out && m.place == .watch && SmallWindow.shared.panel == nil && w.screen.window === window, "\(w.out) \(m.place)")
            await wait(0.4)
            ok("and the picture is there again", picture.width > 500 && w.wants, "\(picture)")
        }
        w.out = true
        await wait(0.4)
        await keys(3, "f")
        ok("F out of the small window: the whole screen instead", w.full && !w.out)
        w.full = false
        await wait(1.5)

        // One after another
        w.jump(to: w.length - 0.6)
        ok("at the end the next file is announced", await until(4) { w.nextIn != nil } && w.next?.title == "Two")
        ok("and begins by itself", await until(9) { w.item?.title == "Two" && w.phase == .ready && w.time > 0.1 })
        ok("the page is still the player's, and the panel is about the new file", m.place == .watch)
        w.loops = true
        w.jump(to: w.length - 0.5)
        ok("“Repeat” begins again", await until(4) { w.time > 0.1 && w.time < 3 && w.wants } && w.item?.title == "Two" && w.nextIn == nil, "\(w.time)")
        w.loops = false

        // Where it was left
        w.jump(to: 12)
        await wait(0.5)
        w.close()
        m.go(.library)
        await wait(0.3)
        await fill()
        ok("what was seen is marked in the library", find("One")?.value == "Watched" && find("Two")?.value.hasPrefix("Watched: 6") == true, "\(things().filter { !$0.value.isEmpty }.map { [$0.label, $0.value] })")
        guard let two = m.library.files.first(where: { $0.title == "Two" }) else { return }
        m.play(two)
        ok("opened again, it goes on from there", await until(6) { w.phase == .ready && w.time > 11.5 } && w.time < 15, "\(w.time)")
        w.close()
        w.places.drop(Watch.Item.file(two).place)
        m.play(two)
        ok("forgotten: from the beginning", await until(6) { w.phase == .ready && w.time > 0.1 } && w.time < 3, "\(w.time)")

        // The picture as a file
        w.pause()
        await m.savePicture()
        let shot = ((try? fm.contentsOfDirectory(atPath: dir)) ?? []).first { $0.hasSuffix(".png") }
        let size = shot.flatMap { NSImageRep(contentsOf: URL(fileURLWithPath: dir + "/" + $0)) }
        ok("a picture is saved in its whole size beside the file", size?.pixelsHigh == w.res && w.res > 0, "\(shot ?? "-") \(size?.pixelsHigh ?? 0) of \(w.res)")
        w.close()
        m.leaveWatch()

        // The site refuses, but the file is here.
        await wait(0.3)
        await fill()
        let look = w.look
        w.look = { _, _ in throw AppModel.EngineError(text: YTDLP.friendlyError("ERROR: [youtube] x: Sign in to confirm you\u{2019}re not a bot.")) }
        var v = FoundVideo(link: "https://www.youtube.com/watch?v=ccccccccccc"); v.title = "Alone"
        w.open(.video(v)); m.go(.watch)
        _ = await until(4) { if case .failed = w.phase { true } else { false } }
        await wait(0.4)
        await press("Play the saved file")
        ok("where the site refuses, the saved file plays instead", await until(6) { w.phase == .ready && w.time > 0.1 } && w.item?.file?.title == "Alone")
        w.close()
        m.leaveWatch()
        w.look = look

        // The app's own window is closed while the small one is open.
        var asked = 0, over = 0
        m.front = { asked += 1 }
        SmallWindow.shared.allClosed = { over += 1 }
        await fill()
        m.play(two)
        _ = await until(6) { w.phase == .ready }
        w.out = true
        await wait(0.4)
        window.orderOut(nil)
        await wait(0.3)
        let seen = w.time
        ok("without the large window it goes on in the small one", await until(3) { w.time > seen + 0.4 } && SmallWindow.shared.panel?.isVisible == true)
        w.comeBack()
        await wait(0.3)
        ok("the way back asks for the large window", asked == 1 && !w.out && over == 0)
        w.out = true
        await wait(0.4)
        w.close()
        await wait(0.3)
        ok("closed as the last one: the app may end", over == 1 && SmallWindow.shared.panel == nil, "\(over)")
        m.front = {}
        SmallWindow.shared.allClosed = {}
        window.orderFrontRegardless()
        m.leaveWatch()
        m.library.reload([])
        SmallWindow.spot = nil
        clear()
    }

    /// YouTube wants to know who is watching: the player says so, and goes on by itself after the sign-in.
    @MainActor static func stopped() async {
        let w = m.watch, look = w.look
        guard let path = ProcessInfo.processInfo.environment["WATCH_FILE"], path.hasSuffix("mp4") else { ok("WATCH_FILE has to be an mp4 here", false); return }
        w.habits.muted = true
        var open = false, asked = 0
        w.look = { _, _ in
            asked += 1
            guard open else { throw AppModel.EngineError(text: YTDLP.friendlyError("ERROR: [youtube] x: Sign in to confirm you\u{2019}re not a bot.")) }
            return try JSONSerialization.data(withJSONObject: ["duration": 20, "formats": [["protocol": "https", "ext": "mp4", "vcodec": "avc1", "acodec": "mp4a.40.2", "height": 720, "url": URL(fileURLWithPath: path).absoluteString]]])
        }
        var v = FoundVideo(link: "https://example.com/a"); v.title = "Film"
        m.go(.library)
        await show(900, 700)
        w.open(.video(v)); m.go(.watch)
        let said = await until(4) { if case .failed = w.phase { true } else { false } }
        await wait(0.3)
        ok("the player says that YouTube asks for a sign-in", said && things().contains { $0.label == L("acc.signIn") } && things().contains { $0.label == L("retry") })
        await wait(1.5)
        ok("and doesn't keep asking YouTube", asked == 1, "\(asked)")
        open = true
        m.signInFinished()
        ok("after the sign-in the video begins by itself", await until(6) { w.phase == .ready && w.time > 0.2 }, "\(w.phase)")
        w.close()
        m.leaveWatch()
        w.look = look
        clear()
    }

    /// The same with real videos from YouTube: languages, sizes, subtitles, the next one.
    @MainActor static func online() async {
        let w = m.watch
        guard let folder = ProcessInfo.processInfo.environment["WATCH_FOLDER"] else { ok("WATCH_FOLDER", false); return }
        w.habits.muted = true
        w.look = { v, _ in try Data(contentsOf: URL(fileURLWithPath: folder + "/" + v.link)) }
        let all = [("dubbed", 420.0), ("bunny", 120), ("hdr", 150)].map { n, d in var v = FoundVideo(link: n + ".json"); v.title = "Film \(n)"; v.channel = "Somebody"; v.duration = d; return v }
        m.go(.home)
        m.urlText = "films"
        m.listing = .init(kind: .search("films"), videos: all)
        m.subject = all[0]
        await show(1240, 820)
        window.makeKeyAndOrderFront(nil)
        await press("Watch")
        ok("the sign on the panel's picture begins the video", await until(12) { w.phase == .ready && w.time > 0.2 } && m.place == .watch && w.list.count == 3)
        ok("the panel is about it, with a small picture", m.subject?.key == all[0].key)
        func rows() -> [String] { things().filter { $0.role == .button && picture.contains($0.frame) }.map(\.label) }
        w.show("gearshape")   // the buttons come back, as when the mouse moves
        await wait(0.3)
        await press("Player settings")
        ok("with several languages there is a line for them", rows().contains("Audio language"), "\(rows())")
        await press("Audio language")
        ok("the video's own language is the first", rows().contains { $0.hasSuffix(", Original") } && w.voices.count > 10, "\(rows())")
        shot("menu-voice")
        let other = w.voices[1]
        await press(other.name)
        ok("another language is on: \(other.name)", w.voice == other.id && w.habits.voice == other.language)
        w.show("gearshape")   // the buttons come back, as when the mouse moves
        await wait(0.3)
        await press("Player settings")
        await press("Quality")
        ok("sizes up to the largest", rows().contains { $0.hasPrefix("1080p") } && rows().contains { $0.hasPrefix("Automatic") }, "\(rows())")
        await press(rows().first { $0.hasPrefix("480p") } ?? "480p")
        ok("480p comes without a break", await until(12) { w.res == 480 && !w.changingQuality } && w.wants)
        await keys(8, "c")
        ok("C brings subtitles", await until(10) { w.line != nil }, w.words?.name ?? "none")
        await keys(8, "c")
        ok("and takes them away", w.words == nil)
        // In the language of the Mac.
        MacLanguages.told = ["ru-UZ"]
        for (page, name) in [("Audio language", "voice"), ("Subtitles", "words")] {
            w.show("gearshape")
            await wait(0.3)
            await press("Player settings")
            await press(rows().last { $0.hasPrefix(page) } ?? page)
            shot("menu-\(name)-mac")
            ok("\(page): Automatic says which one", rows().contains("Automatic, Russian"), "\(rows())")
            await press("Automatic, Russian")
        }
        ok("both are Russian now", w.voices.first { $0.id == w.voice }?.language == "ru" && w.words?.language == "ru" && w.habits.voice == nil && w.habits.words == nil)
        ok("and are read", await until(8) { w.line?.contains("Russian") == true }, w.line ?? "-")
        shot("words-mac")
        MacLanguages.told = []
        w.setWords(nil)
        ok("what is watched most is known", w.source?.heat.count == 100)

        // The part to download, while watching. The side panel has to know the video.
        m.info = VideoInfo(json: (try? JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: folder + "/dubbed.json")))) as? [String: Any] ?? [:])
        m.analyzedURL = m.targetURL
        w.jump(to: 60)
        await wait(0.4)
        ok("the player and the panel are about one video", m.marksParts, "\(m.targetURL) \(String(describing: m.clipLimit))")
        await keys(33, "[")
        ok("[: the part begins here", m.options.clip.map { abs($0.start - 60) < 2 && $0.end == m.clipLimit } ?? false && m.tab == .custom, "\(String(describing: m.options.clip))")
        w.jump(to: 90)
        await wait(0.4)
        await press("The part to download ends here")
        ok("the button in the panel: it ends here", m.options.clip.map { abs($0.start - 60) < 2 && abs($0.end - 91) < 2 } ?? false, "\(String(describing: m.options.clip))")
        m.options.clip = nil
        m.tab = .fast
        await press("Film bunny, Somebody, 2:00")
        ok("another one from the list begins", await until(12) { w.item?.key == all[1].key && w.phase == .ready && w.time > 0.1 } && m.subject?.key == all[1].key)
        await keys(45, "N", .shift)
        ok("Shift and N: the next", w.item?.key == all[2].key)
        _ = await until(12) { w.phase == .ready }
        w.open(.video(all[1]), list: all.map(Watch.Item.video))
        _ = await until(12) { w.phase == .ready && w.length > 1 }
        w.jump(to: w.length - 1.5)
        ok("at the end it counts down to the next one", await until(12) { w.nextIn != nil } && things().contains { $0.label == "Play now" })
        await press("Cancel")
        ok("“Cancel” stops that", w.nextIn == nil && w.item?.key == all[1].key)
        await press("Back")
        ok("back among the found videos, everything as it was", m.place == .home && m.listing?.videos.count == 3 && m.urlText == "films")
        w.close()
        clear()
    }

    @MainActor static func clear() {
        m.clearInfo(); m.listing = nil; m.subject = nil; m.picks = []; m.urlText = ""; m.tab = .fast; m.panelOpen = false
        m.options = DownloadOptions()
    }

    @MainActor static func main() {
        setvbuf(stdout, nil, _IONBF, 0)   // what was found out before a crash is not lost
        NSSetUncaughtExceptionHandler { print("✗ \($0.name.rawValue): \($0.reason ?? "")") }
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        Localizer.savesChoice = false
        Localizer.shared.override = ProcessInfo.processInfo.environment["CLICK_LANG"] ?? "en"   // another language only for "fit" and "words": the other groups look for English words
        MacLanguages.told = []   // nor may the languages of this Mac
        m.handOver = { _ in true }   // no other app opens
        m.playsHere = true
        Titles.shared.ask = nil   // and nobody is asked for translated names
        // SwiftUI names its elements only when somebody like VoiceOver is there to listen.
        app.perform(NSSelectorFromString("accessibilitySetValue:forAttribute:"), with: true as NSNumber, with: "AXEnhancedUserInterface" as NSString)
        Task { @MainActor in
            let groups: [(String, @MainActor () async -> Void)] = [("list", list), ("videos", videos), ("fit", fit), ("settings", settings), ("paste", paste), ("offers", offers), ("channel", channel), ("titles", titles), ("news", news), ("edges", edges), ("others", others), ("endless", endless), ("weak", weak), ("pictures", pictures),
                                                                           ("topics", topics), ("makers", makers), ("links", links), ("account", account), ("about", about)]
            let wanted = CommandLine.arguments.dropFirst()
            for (name, run) in groups where wanted.isEmpty || wanted.contains(name) { await run() }
            if wanted.contains("words") { await words() }   // in the language of CLICK_LANG
            if wanted.contains("first") { await first() }
            if wanted.contains("player") { await player() }
            if wanted.contains("extras") { await extras() }
            if wanted.contains("above") { await above() }
            if wanted.contains("stopped") { await stopped() }
            if wanted.contains("online") { await online() }
            print(failed == 0 ? "ALL OK" : "\(failed) FAILED")
            exit(failed == 0 ? 0 : 1)
        }
        app.run()
    }
}
