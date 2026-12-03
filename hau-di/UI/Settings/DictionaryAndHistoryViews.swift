import AppKit
import Combine
import SwiftUI
import UniformTypeIdentifiers

struct DictionarySettingsView: View {
    let services: AppServices
    @ObservedObject private var settings: AppSettings
    @ObservedObject private var history: HistoryModel
    @ObservedObject private var transcription: TranscriptionService
    @State private var newTerm = ""
    @State private var trigger = ""
    @State private var expansion = ""
    /// How many terms (from the start of the list) reach Whisper; nil while the model is not loaded.
    @State private var whisperReach: Int?
    /// The term another term is being dragged over right now (the dragged one lands in front of it).
    @State private var dropTarget: String?
    @State private var suggestions: [DictionarySuggestion] = []
    @State private var showAllSuggestions = false

    private static let suggestionsShown = 8

    init(services: AppServices) {
        self.services = services
        _settings = ObservedObject(wrappedValue: services.settings)
        _history = ObservedObject(wrappedValue: services.history)
        _transcription = ObservedObject(wrappedValue: services.transcription)
    }

    var body: some View {
        Form {
            Section("Personal dictionary") {
                Text("Names, technical terms, brands. Claude gets all of them and writes them exactly like this; the first ones (as many as fit in the ~110-token hint) also go to Whisper. New terms go at the start.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                // Bordered full-width field aligned with the button (in a Form, the label would sit apart on the left).
                HStack(alignment: .center, spacing: 8) {
                    TextField("New term", text: $newTerm, prompt: Text("Add terms, separated by commas (e.g. Kubernetes, Ștefănescu, hau-di)"))
                        .labelsHidden()
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: .infinity)
                        .onSubmit(addTerm)
                    Button("Add", action: addTerm)
                        .disabled(newTerm.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                if settings.dictionary.isEmpty {
                    Text("No terms yet.").foregroundStyle(.secondary)
                } else {
                    ChipFlowLayout(spacing: 6, lineSpacing: 6) {
                        ForEach(Array(settings.dictionary.enumerated()), id: \.element) { index, term in
                            DictionaryChip(term: term, reachesWhisper: reachesWhisper(index),
                                           isDropTarget: dropTarget == term) {
                                remove(term)
                            }
                            .draggable(term)
                            .dropDestination(for: String.self) { items, _ in
                                insert(items.first, before: term)
                            } isTargeted: { targeted in
                                if targeted {
                                    dropTarget = term
                                } else if dropTarget == term {
                                    dropTarget = nil
                                }
                            }
                            .contextMenu {
                                Button("Move to start") { move(term, toStart: true) }
                                Button("Move to end") { move(term, toStart: false) }
                                Divider()
                                Button("Delete", role: .destructive) { remove(term) }
                            }
                        }
                    }
                    Text(reachText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Section("Suggestions from your dictations") {
                Text("Words Whisper misheard and Claude corrected, most frequent first. Once they're in the Dictionary, Whisper gets them right on its own. + adds a word at the start, the pencil lets you edit it right there first (Enter adds it), × hides it.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                let visible = visibleSuggestions
                if visible.isEmpty {
                    Text(suggestions.isEmpty ? "They appear after dictations corrected by Claude." : "No new suggestions.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(showAllSuggestions ? visible : Array(visible.prefix(Self.suggestionsShown))) { item in
                        SuggestionRow(item: item) { term in
                            addSuggestion(item, term: term)
                        } onIgnore: {
                            settings.ignoredSuggestions.append(item.suggestion.key)
                        }
                    }
                    if visible.count > Self.suggestionsShown {
                        Button(showAllSuggestions ? "Show fewer" : "\(visible.count - Self.suggestionsShown) more") {
                            showAllSuggestions.toggle()
                        }
                        .buttonStyle(.link)
                    }
                }
                if !settings.ignoredSuggestions.isEmpty {
                    Button("Show hidden suggestions (\(settings.ignoredSuggestions.count))") {
                        settings.ignoredSuggestions = []
                    }
                    .buttonStyle(.link)
                    .font(.caption)
                }
            }

            Section("Voice snippets") {
                Text("Say the trigger phrase and the full text is inserted (requires AI correction). E.g. “my signature” → your email signature.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextField("Phrase", text: $trigger, prompt: Text("When I say… (e.g. my address)"))
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: .infinity)
                Text("…insert this text:").font(.caption).foregroundStyle(.secondary)
                TextEditor(text: $expansion)
                    .font(.body)
                    .frame(height: 60)
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.secondary.opacity(0.3)))
                HStack {
                    Spacer()
                    Button("Add snippet", action: addSnippet)
                        .disabled(trigger.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || expansion.isEmpty)
                }
                ForEach(settings.snippets) { snippet in
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("“\(snippet.trigger)”").fontWeight(.semibold)
                            Text(snippet.expansion)
                                .font(.callout)
                                .foregroundStyle(.secondary)
                                .lineLimit(4)
                        }
                        Spacer()
                        Button {
                            settings.snippets.removeAll { $0.id == snippet.id }
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(HoverIconButtonStyle(destructive: true))
                        .help("Delete snippet")
                    }
                }
            }
        }
        .formStyle(.grouped)
        .task(id: ReachKey(terms: settings.whisperVocabulary, ready: transcription.isReady)) {
            whisperReach = await transcription.vocabularyReach(settings.whisperVocabulary)
        }
        .task(id: history.entries.count) {
            await refreshSuggestions()
        }
    }

    // MARK: - Terms

    private struct ReachKey: Equatable {
        var terms: [String]
        var ready: Bool
    }

    /// true/false = reaches Whisper or not; nil = not known yet (the model is not loaded).
    private func reachesWhisper(_ index: Int) -> Bool? {
        guard settings.whisperDictionaryHint else { return false }
        return whisperReach.map { index < $0 }
    }

    private var reachText: String {
        let count = settings.dictionary.count
        let tip = "Drag a term to move it; right-click for more."
        guard settings.whisperDictionaryHint else {
            return "Whisper doesn't get the dictionary (the option is off in Transcription); Claude gets all of it. " + tip
        }
        guard let reach = whisperReach else {
            return "How many terms also go to Whisper shows once the model is loaded. " + tip
        }
        if reach >= count {
            return "Whisper also gets \(count == 1 ? "the term" : "all \(count) terms") (marked in blue). " + tip
        }
        return "Whisper also gets the first \(reach) of \(count) terms (marked in blue); Claude gets all of them. " + tip
    }

    /// New terms go at the start, in the order typed: that way they reach Whisper (which only sees the first ones).
    private func addTerm() {
        var seen = Set(settings.dictionary)
        var added: [String] = []
        for part in newTerm.split(whereSeparator: { $0 == "," || $0 == "\n" }) {
            let term = part.trimmingCharacters(in: .whitespacesAndNewlines)
            if !term.isEmpty, seen.insert(term).inserted { added.append(term) }
        }
        settings.dictionary.insert(contentsOf: added, at: 0)
        newTerm = ""
    }

    private func remove(_ term: String) {
        settings.dictionary.removeAll { $0 == term }
        if dropTarget == term { dropTarget = nil }
    }

    /// The dragged term lands in front of the one it is dropped on. Text dragged from elsewhere becomes a new term.
    private func insert(_ dragged: String?, before target: String) -> Bool {
        dropTarget = nil
        guard let dragged = dragged?.trimmingCharacters(in: .whitespacesAndNewlines), !dragged.isEmpty,
              dragged != target else { return false }
        var list = settings.dictionary
        if let from = list.firstIndex(of: dragged) {
            list.remove(at: from)
        } else if dragged.count > 40 || dragged.contains(where: \.isNewline) {
            return false
        }
        list.insert(dragged, at: list.firstIndex(of: target) ?? list.count)
        settings.dictionary = list
        return true
    }

    private func move(_ term: String, toStart: Bool) {
        var list = settings.dictionary
        guard let from = list.firstIndex(of: term) else { return }
        list.remove(at: from)
        if toStart {
            list.insert(term, at: 0)
        } else {
            list.append(term)
        }
        settings.dictionary = list
    }

    // MARK: - Suggestions

    /// The suggestions to show: those not in the dictionary, plus those that are but do not reach Whisper.
    private var visibleSuggestions: [VisibleSuggestion] {
        let keys = settings.dictionary.map { DictionarySuggestions.key($0) }
        let ignored = Set(settings.ignoredSuggestions)
        return suggestions.compactMap { suggestion -> VisibleSuggestion? in
            guard !ignored.contains(suggestion.key) else { return nil }
            guard let position = keys.firstIndex(of: suggestion.key) else {
                return VisibleSuggestion(suggestion: suggestion, position: nil)
            }
            guard settings.whisperDictionaryHint, let reach = whisperReach, position >= reach else { return nil }
            return VisibleSuggestion(suggestion: suggestion, position: position)
        }
    }

    /// The proposed or edited term goes at the start of the dictionary. A term already there (but not reaching
    /// Whisper) moves to the start. If it was edited, the original suggestion is hidden: it is resolved.
    private func addSuggestion(_ item: VisibleSuggestion, term: String) {
        if item.position != nil,
           let existing = settings.dictionary.first(where: { DictionarySuggestions.key($0) == item.suggestion.key }) {
            move(existing, toStart: true)
            return
        }
        var list = settings.dictionary.filter { $0 != term }
        list.insert(term, at: 0)
        settings.dictionary = list
        if DictionarySuggestions.key(term) != item.suggestion.key {
            settings.ignoredSuggestions.append(item.suggestion.key)
        }
    }

    /// Recomputed on open and after every new dictation, off the main thread (it covers the whole history).
    private func refreshSuggestions() async {
        let entries = history.entries
        let ignored = Set(settings.ignoredSuggestions)
        suggestions = await Task.detached(priority: .utility) {
            DictionarySuggestions.compute(from: entries, ignoring: ignored, limit: 40)
        }.value
    }

    private func addSnippet() {
        let key = trigger.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, !expansion.isEmpty else { return }
        settings.snippets.append(Snippet(trigger: key, expansion: expansion))
        trigger = ""
        expansion = ""
    }
}

private struct VisibleSuggestion: Identifiable {
    let suggestion: DictionarySuggestion
    /// The position in the dictionary, if the term is already there (but does not reach Whisper).
    let position: Int?
    var id: String { suggestion.id }
}

/// A dictionary term, as a tag: background on hover (so you see what you are deleting), × inside.
/// Blue = also reaches Whisper. The line on the left shows where a term dragged over it will go.
private struct DictionaryChip: View {
    let term: String
    let reachesWhisper: Bool?
    let isDropTarget: Bool
    let onDelete: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 3) {
            if reachesWhisper == true {
                Image(systemName: "waveform")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
            }
            Text(term)
                .font(.callout)
            ChipDeleteButton(term: term, action: onDelete)
        }
        .padding(.leading, 7)
        .padding(.trailing, 2)
        .padding(.vertical, 2)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(fill)
        )
        .overlay(alignment: .leading) {
            if isDropTarget {
                Capsule()
                    .fill(Color.accentColor)
                    .frame(width: 2)
                    .offset(x: -4)
            }
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .help(helpText)
    }

    private var helpText: String {
        switch reachesWhisper {
        case true?: return "Goes to Claude and Whisper"
        case false?: return "Goes to Claude only"
        case nil: return "Goes to Claude; whether it also goes to Whisper shows once the model is loaded"
        }
    }

    private var fill: Color {
        let whisper = reachesWhisper == true
        if hovering { return whisper ? Color.accentColor.opacity(0.28) : Color.primary.opacity(0.14) }
        return whisper ? Color.accentColor.opacity(0.15) : Color.primary.opacity(0.06)
    }
}

/// The × in the tag: red with a round background when the mouse is right on it.
private struct ChipDeleteButton: View {
    let term: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.system(size: 8, weight: .bold))
                .frame(width: 15, height: 15)
                .background(Circle().fill(hovering ? Color.red.opacity(0.18) : Color.clear))
        }
        .buttonStyle(.plain)
        .foregroundStyle(hovering ? Color.red : Color.secondary)
        .onHover { hovering = $0 }
        .help("Delete “\(term)”")
        .accessibilityLabel("Delete \(term)")
    }
}

/// A suggestion: the term, how many times, Whisper's average score and what it heard; + / pencil / ×.
private struct SuggestionRow: View {
    let item: VisibleSuggestion
    /// Adds the term (the proposed or the edited one) at the start of the dictionary.
    let onAdd: (String) -> Void
    let onIgnore: () -> Void
    /// In-place editing, right on the suggestion's row (the top field may be off screen): Enter adds, Esc cancels.
    @State private var editing = false
    @State private var draft = ""
    @FocusState private var fieldFocused: Bool

    var body: some View {
        HStack(alignment: .center, spacing: 6) {
            VStack(alignment: .leading, spacing: 2) {
                if editing {
                    TextField("Term", text: $draft)
                        .labelsHidden()
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 260)
                        .focused($fieldFocused)
                        .onSubmit(commit)
                        .onExitCommand { editing = false }
                        .onAppear { DispatchQueue.main.async { fieldFocused = true } }
                } else {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(item.suggestion.term).fontWeight(.semibold)
                        Text("\(item.suggestion.count)×")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                        if let probability = item.suggestion.averageProbability {
                            Text(verbatim: "average score \(Int((probability * 100).rounded()))%")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                Text("heard: \(heardText)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                if let position = item.position {
                    Text("In the Dictionary at position \(position + 1), but it doesn't go to Whisper.")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }
            Spacer(minLength: 8)
            if editing {
                Button("Add", action: commit)
                    .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Button("Cancel") { editing = false }
            } else {
                if item.position == nil {
                    Button {
                        draft = item.suggestion.term
                        editing = true
                    } label: {
                        Image(systemName: "pencil")
                    }
                    .buttonStyle(HoverIconButtonStyle())
                    .help("Edit it before adding it")
                    Button { onAdd(item.suggestion.term) } label: { Image(systemName: "plus") }
                        .buttonStyle(HoverIconButtonStyle())
                        .help("Add “\(item.suggestion.term)” to the start of the Dictionary")
                } else {
                    Button { onAdd(item.suggestion.term) } label: { Image(systemName: "arrow.up.to.line") }
                        .buttonStyle(HoverIconButtonStyle())
                        .help("Move it to the start of the Dictionary so it goes to Whisper")
                }
                Button(action: onIgnore) { Image(systemName: "xmark") }
                    .buttonStyle(HoverIconButtonStyle())
                    .help("Hide suggestion")
            }
        }
    }

    private func commit() {
        let term = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return }
        editing = false
        onAdd(term)
    }

    private var heardText: String {
        item.suggestion.heard.prefix(4)
            .map { $0.count > 1 ? "\($0.text) (\($0.count)×)" : $0.text }
            .joined(separator: ", ")
    }
}

struct HistoryView: View {
    let services: AppServices
    @ObservedObject private var settings: AppSettings
    @ObservedObject private var history: HistoryModel
    /// As in the menu bar panel: the periods are recomputed even when the window stays open past midnight.
    @State private var now = Date()
    @State private var exportMessage: String?
    @State private var showCalendar = false
    @State private var pendingDeletion: OldDictations?
    /// Gregorian, weeks from Monday: the same calendar for the filter and for the period picker.
    private let calendar = MonthGrid.calendar()
    /// The period field is as wide as the widest of these (computed once).
    private static let widestPeriodTitles = HistoryPeriod.widestTitles(calendar: MonthGrid.calendar())

    init(services: AppServices) {
        self.services = services
        _settings = ObservedObject(wrappedValue: services.settings)
        _history = ObservedObject(wrappedValue: services.history)
    }

    var body: some View {
        // Computed on every render, so that "Today" stays correct after midnight too.
        let entries = history.filter.apply(to: history.entries, now: now, calendar: calendar)
        let summary = HistorySummary(entries: entries)
        VStack(spacing: 0) {
            HStack {
                Toggle("Keep history locally", isOn: $settings.historyEnabled)
                Spacer()
                if let exportMessage {
                    Text(exportMessage).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                // Up here, so that the totals row below keeps room for the typing speed.
                Button("Export CSV...") { export(entries) }
                    .disabled(entries.isEmpty)
                    .help("Saves the dictations shown, with the current filters, as a CSV file")
                Menu("Delete…") {
                    ForEach([1, 3, 6, 12], id: \.self) { months in
                        Button("Older than \(OldDictations.title(months: months))") { askToDelete(months: months) }
                    }
                    Divider()
                    Button("All dictations") { askToDelete(months: nil) }
                }
                .fixedSize()
                .disabled(history.entries.isEmpty)
            }
            .padding(.horizontal, 12)
            .padding(.top, 10)

            filterBar
                .padding(.horizontal, 12)
                .padding(.vertical, 8)

            HStack(spacing: 14) {
                // The rhombus in the state colors: red = dictation (recording), orange = Claude correction.
                Label {
                    Text("\(summary.count) \(summary.count == 1 ? "dictation" : "dictations")")
                } icon: {
                    StatusDiamond(color: BrandTone.red.color(onDark: true))
                        .frame(width: 11, height: 11)
                }
                Label {
                    Text("\(summary.correctedCount) with Claude")
                } icon: {
                    StatusDiamond(color: BrandTone.orange.color(onDark: true))
                        .frame(width: 11, height: 11)
                }
                Label("Cost: \(CostFormat.usd(summary.totalCostUSD))", systemImage: "dollarsign.circle")
                    .fontWeight(.semibold)
                if let average = summary.averageCostUSD {
                    Text("AVG: \(CostFormat.usdAverage(average))")
                        .foregroundStyle(.secondary)
                        .help("The average cost of a Claude correction")
                }
                Spacer(minLength: 0)
                // On the right: the typing speed, then the time it gives: "CPM: [ 200] +1 h 6 min".
                HStack(spacing: 8) {
                    HStack(spacing: 4) {
                        // Only the label is gray; the value has the normal text color.
                        Text("CPM:").foregroundStyle(.secondary)
                        TypingSpeedField(value: typingSpeed, help: Self.typingSpeedHelp)
                    }
                    .help(Self.typingSpeedHelp)
                    SavedChip(seconds: TimeSaved.total(entries, charactersPerMinute: settings.typingSpeed),
                              steadyWidth: true)
                        .help("The time these dictations saved compared with typing them at \(settings.typingSpeed) characters per minute")
                }
                .fixedSize()
            }
            .font(.callout)
            // One line each: if the row ever runs out of room, the texts get "…" instead of breaking into pieces.
            .lineLimit(1)
            .padding(.horizontal, 12)
            .padding(.bottom, 4)
            Text(tokenSummary(summary))
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12)
                .padding(.bottom, 8)
            Divider()

            if entries.isEmpty {
                // Fills the space below the header: otherwise everything (header included) ends up vertically centered.
                ContentUnavailableView(history.entries.isEmpty ? "No dictations yet" : "Nothing matches the filters",
                                       systemImage: "waveform",
                                       description: Text(history.entries.isEmpty
                                                         ? "Hold the hotkey and speak."
                                                         : "Change the period, the app or the search above."))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                // Each dictation is its own card: from the date to the buttons, everything belongs to one entry.
                ScrollView {
                    LazyVStack(spacing: 10) {
                        ForEach(entries) { entry in
                            HistoryRow(entry: entry, typingSpeed: settings.typingSpeed) {
                                history.remove(entry.id)
                            }
                        }
                    }
                    .padding(12)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: RunLoop.main)) { _ in
            now = Date()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            now = Date()
        }
        .alert(deletionTitle, isPresented: Binding(get: { pendingDeletion != nil }, set: { if !$0 { pendingDeletion = nil } }),
               presenting: pendingDeletion) { deletion in
            if deletion.count > 0 {
                Button("Delete", role: .destructive) {
                    if deletion.months == nil { history.clear() } else { history.removeOlder(than: deletion.cutoff) }
                }
            }
            Button(deletion.count > 0 ? "Cancel" : "OK", role: .cancel) {}
        } message: { deletion in
            Text(deletionMessage(deletion))
        }
    }

    /// The period (one field, with a calendar), the app and the search; and a way back to the standard view.
    private var filterBar: some View {
        let apps = history.filter.apps(in: history.entries, now: now, calendar: calendar)
        let allApps = HistoryFilter(period: .preset(.all)).apps(in: history.entries, now: now, calendar: calendar)
        return HStack(spacing: 8) {
            Button { showCalendar.toggle() } label: {
                Label {
                    // Behind the title, hidden: the widest titles it can have, so the field keeps the same width.
                    ZStack(alignment: .leading) {
                        ForEach(Self.widestPeriodTitles, id: \.self) { title in
                            Text(title).hidden().accessibilityHidden(true)
                        }
                        Text(history.filter.period.title(calendar: calendar))
                    }
                    .monospacedDigit()
                } icon: {
                    Image(systemName: "calendar")
                }
            }
            .help("The period: a preset, or the days you pick in the calendar")
            .popover(isPresented: $showCalendar, arrowEdge: .bottom) {
                PeriodPicker(period: $history.filter.period, now: now, calendar: calendar,
                             firstDictation: history.entries.map(\.date).min()) { showCalendar = false }
            }

            // The list changes with the period and the search (other apps, other counts): the twin, with every app
            // and its count over the whole history, keeps the menu at the widest it can get.
            SteadyWidth {
                appMenu(apps, selection: $history.filter.app)
            } twin: {
                appMenu(allApps, selection: .constant(history.filter.app))
            }
            .help("Only the dictations made in one app (the window and tab titles are in the search)")

            // Takes the rest of the row, so it ends where the rows above and below end.
            HistorySearchField(text: $history.filter.query)
        }
    }

    /// "All apps", then the apps with their number of dictations.
    private func appMenu(_ apps: [AppCount], selection: Binding<String?>) -> some View {
        Picker("App", selection: selection) {
            Text("All apps").tag(String?.none)
            Divider()
            ForEach(apps) { app in
                Text("\(app.name) (\(app.count))").tag(Optional(app.name))
            }
            // The chosen app stays in the list even with no dictations in the period or the search.
            if let chosen = history.filter.app, !apps.contains(where: { $0.name == chosen }) {
                Text("\(chosen) (0)").tag(Optional(chosen))
            }
        }
        .labelsHidden()
        .pickerStyle(.menu)
    }

    private static let typingSpeedHelp = "Your typing speed, in characters per minute (a typing test's words per "
        + "minute × 5); ↑ and ↓ change it, by 10 with Shift. The time saved compares each dictation with typing it "
        + "at this speed; measure it by writing freely, as you usually type."

    /// The typing speed, kept within 20–999.
    private var typingSpeed: Binding<Int> {
        Binding(get: { settings.typingSpeed }, set: { settings.typingSpeed = TimeSaved.clampedTypingSpeed($0) })
    }

    private func askToDelete(months: Int?) {
        pendingDeletion = OldDictations(months: months, entries: history.entries, calendar: calendar, now: Date())
    }

    private func deletionMessage(_ deletion: OldDictations) -> String {
        guard let months = deletion.months else { return "They are deleted from this Mac. This can't be undone." }
        guard deletion.count > 0 else { return "There are no dictations older than \(OldDictations.title(months: months))." }
        return "The dictations from before \(OldDictations.day.string(from: deletion.cutoff)) are deleted from this Mac. "
            + "This can't be undone."
    }

    private var deletionTitle: String {
        guard let deletion = pendingDeletion else { return "" }
        guard deletion.count > 0 else { return "Nothing to delete" }
        let dictations = "\(deletion.count) \(deletion.count == 1 ? "dictation" : "dictations")"
        guard let months = deletion.months else { return "Delete all \(dictations)?" }
        return "Delete \(dictations) older than \(OldDictations.title(months: months))?"
    }

    /// The tokens in the selection; "the model's list price" links to the price list used by the app.
    private func tokenSummary(_ summary: HistorySummary) -> AttributedString {
        var text = AttributedString("Tokens in the selection: \(summary.inputTokens.formatted()) input (including cache), "
                                    + "\(summary.outputTokens.formatted()) output. The cost is estimated from tokens × ")
        var link = AttributedString("the model's list price")
        link.link = AppInfo.pricingURL
        text += link
        text += AttributedString(".")
        return text
    }

    private func export(_ entries: [HistoryEntry]) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        let stamp = DateFormatter()
        stamp.dateFormat = "yyyy-MM-dd"
        // Named after the app (if one is chosen) and the first and last exported dictation.
        let first = entries.map(\.date).min() ?? Date()
        let last = entries.map(\.date).max() ?? Date()
        let app = history.filter.app.map { "-" + $0.replacingOccurrences(of: "/", with: "-") } ?? ""
        panel.nameFieldStringValue = "hau-di-history\(app)-\(stamp.string(from: first))_\(stamp.string(from: last)).csv"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            // UTF-8 BOM: so that Excel recognizes the diacritics correctly.
            try ("\u{FEFF}" + HistoryCSV.make(entries)).write(to: url, atomically: true, encoding: .utf8)
            exportMessage = "Exported: \(url.lastPathComponent)"
        } catch {
            exportMessage = "Export failed: \(error.localizedDescription)"
        }
    }
}

private struct HistoryRow: View {
    let entry: HistoryEntry
    /// Characters per minute, for the time saved.
    let typingSpeed: Int
    let onDelete: () -> Void
    @State private var showRaw = false

    /// 2026-11-21 21:15:03, regardless of the system language.
    private static let timestamp: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // The metadata (date, app, model, cost) in a monospaced font.
            HStack(spacing: 10) {
                Text(Self.timestamp.string(from: entry.date))
                    .foregroundStyle(.primary)
                if let app = entry.appName {
                    // The app and the window in which the dictation started.
                    Text([app, entry.windowTitle].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " — "))
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(entry.windowTitle ?? app)
                }
                Spacer(minLength: 8)
                if let usage = entry.usage {
                    Text(ClaudeModels.displayName(for: usage.model) + (usage.fastMode ? " (fast)" : ""))
                    Text(usage.costUSD.map(CostFormat.usd) ?? "—")
                        .fontWeight(.semibold)
                        .foregroundStyle(.primary)
                }
                SavedChip(seconds: TimeSaved.seconds(for: entry, charactersPerMinute: typingSpeed))
                    .help(savedHelp)
            }
            .font(.system(.caption, design: .monospaced))
            .foregroundStyle(.secondary)

            Text(entry.finalText)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)

            // Always there; faded when the final text is the same as Whisper's (nothing was changed).
            // Not a DisclosureGroup: on macOS only its arrow responds to clicks, not the title.
            let unchanged = entry.rawText == entry.finalText
            VStack(alignment: .leading, spacing: 6) {
                DisclosureToggle(title: unchanged ? "Raw transcript · same as the final text" : "Raw transcript",
                                 isExpanded: $showRaw)
                    .font(.caption)
                    .opacity(unchanged ? 0.6 : 1)
                if showRaw {
                    Text(entry.rawText)
                        .font(.callout)
                        .foregroundStyle(unchanged ? HierarchicalShapeStyle.tertiary : HierarchicalShapeStyle.secondary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.leading, DisclosureToggle.indent)
                }
            }

            if let note = entry.note {
                Text(note).font(.caption).foregroundStyle(.orange)
            }

            Divider()

            HStack(alignment: .firstTextBaseline) {
                Text(details)
                    .font(.system(.caption2, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                CopyIconButton(text: entry.finalText)
                Button(role: .destructive, action: onDelete) {
                    Image(systemName: "trash")
                }
                .buttonStyle(HoverIconButtonStyle(destructive: true))
                .help("Delete")
                .accessibilityLabel("Delete")
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.035)))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.primary.opacity(0.16), lineWidth: 1))
    }

    /// How the time saved is computed, on hover over the chip.
    private var savedHelp: String {
        String(format: "Typing these %ld characters at %ld per minute: %.1f s. Dictating them: %.1f s "
               + "(speaking, transcription and Claude).", entry.finalText.count, typingSpeed,
               TimeSaved.typingSeconds(entry, charactersPerMinute: typingSpeed), TimeSaved.dictatingSeconds(entry))
    }

    private var details: String {
        var parts = [String(format: "audio %.1f s", entry.audioDuration),
                     String(format: "transcription %.2f s", entry.transcriptionTime)]
        if let correction = entry.correctionTime {
            parts.append(String(format: "Claude %.1f s", correction))
        }
        if let usage = entry.usage {
            parts.append("\(usage.promptTokens) tokens in (\(usage.cacheReadTokens) from cache) / \(usage.outputTokens) out")
        }
        // There are several Whisper variants (Turbo, compressed, Small): the model stays useful for comparisons.
        parts.append(entry.engine)
        return parts.joined(separator: " · ")
    }
}

/// An arrow and a title that open and close a section below: the whole label is clickable, with a subtle
/// background on hover and on press (like the icon buttons), without taking up more room than the text.
private struct DisclosureToggle: View {
    let title: String
    @Binding var isExpanded: Bool

    /// How far the section's content is indented: the arrow and the space after it.
    static let indent: CGFloat = 14

    var body: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.15)) { isExpanded.toggle() }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .rotationEffect(.degrees(isExpanded ? 90 : 0))
                    .frame(width: Self.indent - 4)
                Text(verbatim: title)
            }
        }
        .buttonStyle(DisclosureToggleStyle())
        .accessibilityValue(isExpanded ? "Expanded" : "Collapsed")
    }
}

private struct DisclosureToggleStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        DisclosureToggleLabel(configuration: configuration)
    }
}

private struct DisclosureToggleLabel: View {
    let configuration: ButtonStyleConfiguration
    @State private var hovering = false

    var body: some View {
        configuration.label
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(Color.primary.opacity(configuration.isPressed ? 0.16 : hovering ? 0.09 : 0))
            )
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
            // The background reaches past the text, but the layout keeps the text's size and position.
            .padding(.horizontal, -5)
            .padding(.vertical, -2)
    }
}

// MARK: - History filters

/// The period picker, in the style of a booking site: presets on the left, two months on the right. The first click
/// picks one end of the range, the second the other (in either order); in between, hovering shows the range. The
/// months scroll sideways and stop on whole months; the years above show where you are and jump between years.
private struct PeriodPicker: View {
    @Binding var period: HistoryPeriod
    let now: Date
    let calendar: Calendar
    /// The oldest dictation in the history: where "All time" starts.
    let firstDictation: Date?
    let close: () -> Void
    /// The months that can be shown (MonthGrid.scrollMonths) and their years.
    private let months: [Date]
    private let years: [Int]
    /// The month on the left: follows the scrolling, and setting it scrolls there.
    @State private var leftMonth: Date?
    @State private var anchor: Date?
    @State private var hovered: Date?

    private static let monthWidth: CGFloat = 210
    private static let monthSpacing: CGFloat = 18
    /// Two months side by side.
    private static let stripWidth = monthWidth * 2 + monthSpacing
    private static let weekdays = ["Mo", "Tu", "We", "Th", "Fr", "Sa", "Su"]
    /// "December 2026", regardless of the system language.
    private static let monthTitle: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "LLLL yyyy"
        return formatter
    }()

    init(period: Binding<HistoryPeriod>, now: Date, calendar: Calendar, firstDictation: Date?,
         close: @escaping () -> Void) {
        _period = period
        self.now = now
        self.calendar = calendar
        self.firstDictation = firstDictation
        self.close = close
        // The month where the period ends (this month at the latest) on the right, the month before it on the left.
        let end = min(period.wrappedValue.dates(now: now, calendar: calendar).to, now)
        let months = MonthGrid.scrollMonths(firstDictation: firstDictation, periodEnd: end, now: now, calendar: calendar)
        self.months = months
        years = MonthGrid.years(of: months, calendar: calendar)
        let right = MonthGrid.month(of: end, calendar: calendar)
        let left = calendar.date(byAdding: .month, value: -1, to: right) ?? right
        _leftMonth = State(initialValue: MonthGrid.clampedLeft(left, in: months))
    }

    private var rightMonth: Date {
        let left = leftMonth ?? months.first ?? MonthGrid.month(of: now, calendar: calendar)
        return calendar.date(byAdding: .month, value: 1, to: left) ?? left
    }

    /// The days shown as selected: the range being picked (from the first click to the hovered day), or the period.
    private var shown: ClosedRange<Date>? {
        if let anchor {
            let other = hovered ?? anchor
            return min(anchor, other)...max(anchor, other)
        }
        if period == .preset(.all) { return nil }
        let dates = period.dates(now: now, calendar: calendar)
        let first = calendar.startOfDay(for: dates.from)
        let last = calendar.startOfDay(for: min(dates.to, now))
        return first <= last ? first...last : nil
    }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 1) {
                ForEach(HistoryRange.allCases) { range in
                    Button {
                        period = .preset(range)
                        close()
                    } label: {
                        HStack {
                            Text(range.title)
                            Spacer(minLength: 8)
                            if period == .preset(range) {
                                Image(systemName: "checkmark").font(.caption.weight(.semibold))
                            }
                        }
                    }
                    .buttonStyle(PresetRowStyle())
                }
            }
            .padding(8)
            .frame(width: 150)

            Divider()

            VStack(spacing: 8) {
                yearStrip
                monthStrip
                VStack(spacing: 2) {
                    // "All time" has no days marked in the calendar: its days are written here.
                    if anchor == nil, period == .preset(.all) {
                        Text(allTimeText).foregroundStyle(.primary)
                    }
                    Text(anchor == nil ? "Click the first day, then the last one." : "Now click the last day.")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            .padding(10)
        }
    }

    /// "All time: 20 Nov – 3 Dec 2026", from the day of the first dictation to today.
    private var allTimeText: String {
        guard let firstDictation else { return "All time: no dictations yet" }
        return "All time: " + HistoryPeriod.days(first: firstDictation, last: now).title(calendar: calendar)
    }

    /// The years of the strip; the year of the month on the right is highlighted, and a click shows the same months
    /// in another year. It scrolls too, when there are more years than fit.
    private var yearStrip: some View {
        let shownYear = calendar.component(.year, from: rightMonth)
        return ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: 4) {
                    ForEach(years, id: \.self) { year in
                        Button {
                            if let left = MonthGrid.leftMonth(showing: year, sameMonthAs: rightMonth, in: months,
                                                              calendar: calendar) {
                                withAnimation { leftMonth = left }
                            }
                        } label: {
                            // Verbatim: an Int in Text would get a thousands separator ("2,026").
                            Text(verbatim: String(year))
                        }
                        .buttonStyle(YearChipStyle(selected: year == shownYear))
                        .id(year)
                    }
                }
                .frame(minWidth: Self.stripWidth)
            }
            .scrollIndicators(.never)
            .frame(width: Self.stripWidth)
            .onAppear { proxy.scrollTo(shownYear, anchor: .center) }
            .onChange(of: shownYear) { _, year in
                withAnimation { proxy.scrollTo(year, anchor: .center) }
            }
        }
    }

    /// The months in a row, two in view: two fingers on the trackpad (or Shift + the mouse wheel) scroll them, and
    /// the scrolling stops on whole months.
    private var monthStrip: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: Self.monthSpacing) {
                    ForEach(months, id: \.self) { month in
                        monthView(month)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollIndicators(.never)
            .scrollTargetBehavior(.viewAligned)
            .scrollPosition(id: $leftMonth)
            .frame(width: Self.stripWidth)
            .onAppear {
                if let leftMonth { proxy.scrollTo(leftMonth, anchor: .leading) }
            }
        }
    }

    private func pick(_ day: Date) {
        guard let anchor else {
            anchor = day
            return
        }
        period = .days(first: min(anchor, day), last: max(anchor, day))
        self.anchor = nil
        close()
    }

    private func monthView(_ month: Date) -> some View {
        VStack(spacing: 4) {
            Text(Self.monthTitle.string(from: month))
                .font(.headline)
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(30), spacing: 0), count: 7), spacing: 2) {
                ForEach(Self.weekdays, id: \.self) { name in
                    Text(name).font(.caption2).foregroundStyle(.secondary)
                }
                // Always six weeks: every month is as tall, so the calendar doesn't change height while scrolling.
                ForEach(Array(MonthGrid.sixWeeks(of: month, calendar: calendar).enumerated()), id: \.offset) { _, day in
                    if let day {
                        dayCell(day)
                    } else {
                        Color.clear.frame(width: 30, height: 24)
                    }
                }
            }
            .frame(width: Self.monthWidth)
        }
    }

    private func dayCell(_ day: Date) -> some View {
        let future = day > now
        let range = shown
        let isEnd = range.map { day == $0.lowerBound || day == $0.upperBound } ?? false
        let inside = range?.contains(day) ?? false
        let today = calendar.isDate(day, inSameDayAs: now)
        return Text("\(calendar.component(.day, from: day))")
            .font(.callout.monospacedDigit())
            .fontWeight(today ? .bold : .regular)
            .foregroundStyle(isEnd ? Color.white : future ? Color.secondary.opacity(0.5) : Color.primary)
            .frame(width: 30, height: 24)
            .background {
                if isEnd {
                    RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.accentColor)
                } else if inside {
                    Rectangle().fill(Color.accentColor.opacity(0.18))
                } else if hovered == day && !future {
                    RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.primary.opacity(0.08))
                }
            }
            .overlay {
                if today && !isEnd {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(Color.accentColor.opacity(0.7), lineWidth: 1)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture {
                if !future { pick(day) }
            }
            .onHover { isHovering in
                if isHovering {
                    hovered = day
                } else if hovered == day {
                    hovered = nil
                }
            }
    }
}

/// A year in the calendar's strip: the year shown in the accent color, the others with a background on hover.
private struct YearChipStyle: ButtonStyle {
    let selected: Bool

    func makeBody(configuration: Configuration) -> some View {
        YearChip(configuration: configuration, selected: selected)
    }
}

private struct YearChip: View {
    let configuration: ButtonStyleConfiguration
    let selected: Bool
    @State private var hovering = false

    var body: some View {
        configuration.label
            .font(.callout.monospacedDigit().weight(selected ? .semibold : .regular))
            .foregroundStyle(selected ? Color.white : Color.primary)
            .padding(.horizontal, 10)
            .padding(.vertical, 3)
            .background(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(selected ? Color.accentColor
                          : Color.primary.opacity(configuration.isPressed ? 0.16 : hovering ? 0.09 : 0))
            )
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
    }
}

/// A row of the presets list: full width, with a background on hover and on press.
private struct PresetRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        PresetRow(configuration: configuration)
    }
}

private struct PresetRow: View {
    let configuration: ButtonStyleConfiguration
    @State private var hovering = false

    var body: some View {
        configuration.label
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(Color.primary.opacity(configuration.isPressed ? 0.16 : hovering ? 0.09 : 0))
            )
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
    }
}

/// The search box: the final text, the raw transcript and the window title, regardless of case and diacritics.
private struct HistorySearchField: View {
    @Binding var text: String

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField("Search the text or the window title", text: $text)
                .textFieldStyle(.plain)
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help("Clear the search")
            }
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.primary.opacity(0.06)))
        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Color.primary.opacity(0.12)))
        .frame(minWidth: 150, maxWidth: .infinity)
    }
}

/// The typing speed: four digits wide, the number on the right, in the search field's style. Only digits, and ↑ / ↓
/// step it (NumberField).
private struct TypingSpeedField: View {
    @Binding var value: Int
    let help: String

    var body: some View {
        // A hidden "0000" sets the width to four digits at the row's font size; the field covers it.
        Text(verbatim: "0000")
            .hidden()
            .overlay {
                NumberField(value: $value, range: TimeSaved.typingSpeedRange, toolTip: help)
            }
            .monospacedDigit()
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color.primary.opacity(0.06)))
            .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(Color.primary.opacity(0.12)))
    }
}

/// The time saved compared with typing: green when dictating was faster, red when typing would have been. Boxed like
/// the other fields (the CPM one next to it, the search), in the size of the text around it: small in a dictation's
/// card, as tall as the CPM field in the totals.
private struct SavedChip: View {
    let seconds: Double
    /// For the total: room for the widest total (five digits of hours), the text on the right, so the chip keeps its
    /// width while the CPM changes. Off: as wide as its text.
    var steadyWidth = false

    var body: some View {
        ZStack(alignment: .trailing) {
            if steadyWidth {
                ForEach(TimeSaved.widestTexts, id: \.self) { text in
                    Text(verbatim: text).hidden().accessibilityHidden(true)
                }
            }
            Text(TimeSaved.format(seconds))
                .foregroundStyle(seconds >= 0 ? Color.green : Color.red)
        }
        .fontDesign(.monospaced)
        .fontWeight(.semibold)
        .padding(.horizontal, 5)
        .padding(.vertical, 2)
        .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color.primary.opacity(0.06)))
        .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(Color.primary.opacity(0.12)))
        .fixedSize()
    }
}

/// "Delete…": the dictations older than some months, or all of them (months nil), counted before asking.
private struct OldDictations {
    let months: Int?
    let cutoff: Date
    let count: Int

    init(months: Int?, entries: [HistoryEntry], calendar: Calendar, now: Date) {
        // A local constant: the closure below may not capture self before all its properties are set.
        let cutoff: Date
        if let months {
            cutoff = calendar.date(byAdding: .month, value: -months, to: calendar.startOfDay(for: now)) ?? now
        } else {
            cutoff = .distantFuture
        }
        self.months = months
        self.cutoff = cutoff
        count = entries.filter { $0.date < cutoff }.count
    }

    static func title(months: Int) -> String {
        months == 12 ? "1 year" : months == 1 ? "1 month" : "\(months) months"
    }

    /// "3 Sep 2026", regardless of the system language.
    static let day: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "d MMM yyyy"
        return formatter
    }()
}
