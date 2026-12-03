//
// DocumentView.swift
//
// The note as a working document: letterhead, ruled sections, unfiled
// statements, signature block. Every sentence carries a margin reference so it
// can be traced to what was said.
//

import AppKit
import SwiftUI

struct DocumentView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Group {
            if let encounter = model.selectedEncounter,
               let note = encounter.note,
               let transcript = encounter.transcript {
                ScrollView {
                    // Lazy, like the evidence margin. Every section and sentence
                    // in the note used to be built eagerly inside the scroll view,
                    // so a long consult paid for rows nobody had scrolled to.
                    LazyVStack(alignment: .leading, spacing: 0) {
                        Letterhead(model: model, encounter: encounter, note: note)
                        if model.showsNoteModelPrompt {
                            NoteModelPrompt(model: model)
                        }
                        ForEach(note.sections) { section in
                            SectionBlock(section: section, model: model)
                        }
                        if let checks = encounter.transcript?.nameChecks, !checks.isEmpty {
                            NameCheckBlock(checks: checks, model: model)
                        }
                        if !note.unassigned.isEmpty || !(note.excluded ?? []).isEmpty {
                            UnfiledBlock(model: model, items: note.unassigned, excluded: note.excluded ?? [])
                        }
                        SignatureBlock(model: model, note: note)
                    }
                    .frame(
                        minWidth: KlinoteMetrics.documentMeasureMin,
                        idealWidth: KlinoteMetrics.documentMeasure,
                        maxWidth: KlinoteMetrics.documentMeasure,
                        alignment: .leading
                    )
                    .padding(KlinoteMetrics.space32)
                    .background(KlinoteColor.document)
                    .clipShape(RoundedRectangle(cornerRadius: KlinoteMetrics.radiusDocument, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: KlinoteMetrics.radiusDocument, style: .continuous)
                            .strokeBorder(KlinoteColor.hairline, lineWidth: 1)
                    )
                    .shadow(color: .black.opacity(0.06), radius: 8, y: 2)
                    .padding(KlinoteMetrics.space32)
                    // Explicitly centred. Left-aligned in a pane-filling frame
                    // left roughly four times as much dead desk on the right as
                    // on the left, which reads as an accident in a product
                    // whose argument is that it was made carefully.
                    .frame(maxWidth: .infinity, alignment: .center)
                    .environment(\.openURL, OpenURLAction { _ in .handled })
                    .id(transcript.encounterId)
                    .animation(.easeOut(duration: KlinoteMetrics.motionAssemble), value: transcript.encounterId)
                }
                .background(KlinoteColor.desk)
            } else if let error = model.lastError {
                EmptyState(title: "Could not write this note", message: error)
                    .padding(KlinoteMetrics.space48)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(KlinoteColor.desk)
            } else {
                EmptyState(
                    title: "Paste what was said, or record the next session.",
                    message: "A transcript you already have is enough — no download. Recording needs listening, once.",
                    action: ("Paste a transcript", { model.isPasting = true }),
                    secondary: ("Record this session", { model.startRecording() })
                )
                .padding(KlinoteMetrics.space48)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(KlinoteColor.desk)
            }
        }
    }
}

// MARK: - Letterhead

struct Letterhead: View {
    @ObservedObject var model: AppModel
    let encounter: Encounter
    let note: ClinicalNote

    private var canSwap: Bool {
        !encounter.isSyntheticDemo && (encounter.transcript?.speakers.count ?? 0) >= 2
    }

    var body: some View {
        VStack(alignment: .leading, spacing: KlinoteMetrics.space12) {
            BrandMark()
            HStack(alignment: .firstTextBaseline) {
                Text(templateTitle)
                    .font(KlinoteFont.documentTitle())
                    .foregroundStyle(KlinoteColor.primary)
                Spacer(minLength: KlinoteMetrics.space16)
                Text(encounter.patientRef)
                    .font(KlinoteFont.data())
                    .foregroundStyle(KlinoteColor.secondary)
            }

            HStack(spacing: KlinoteMetrics.space24) {
                Field(label: "Recorded", value: EncounterSpine.time(encounter.startedAt))
                Field(label: "Duration", value: durationLabel)
                Field(label: "Status", value: readinessLabel)
                if let held = encounter.transcript?.heldMs, held > 0 {
                    Field(
                        label: "Held",
                        value: RecordingStripView.clock(Double(held) / 1000)
                    )
                }
                if let save = saveField {
                    Field(label: "Saved", value: save.word)
                }
            }

            ProvisionanceLine(
                model: model,
                note: note,
                isSynthetic: encounter.isSyntheticDemo
            )

            if canSwap {
                Button {
                    model.swapSpeakersAndRedraft()
                } label: {
                    Text(model.isSwapping ? "Swapping voices…" : "Voices look wrong? Swap therapist and client")
                }
                .buttonStyle(.plain)
                .font(KlinoteFont.caption())
                .foregroundStyle(KlinoteColor.ink)
                .disabled(model.isSwapping)
                .help("⌥⌘S")
            }

            LetterheadRule()
                .padding(.top, KlinoteMetrics.space4)
        }
        .padding(.bottom, KlinoteMetrics.space24)
    }

    private var templateTitle: String {
        if let name = model.noteTemplates.first(where: { $0.id == note.templateId })?.name {
            return name
        }
        return note.templateId == "psychology" ? "Therapy session note" : "Progress note"
    }

    private var durationLabel: String {
        guard let ms = encounter.durationMs else { return "—" }
        return RecordingStripView.clock(Double(ms) / 1000)
    }

    /// Conversational leftovers must not mask readiness: a consult with seven
    /// "how are you today?" lines in unfiled is still ready to copy.
    /// One rule, one implementation. This was a second copy of the precedence
    /// in Readiness, which is how the two could drift apart unnoticed.
    private var readinessLabel: String {
        model.readiness(for: encounter).label
    }

    /// The persistence status of this session, only when it has something to
    /// say. A save that failed is the one thing worse than a missing section,
    /// because the screen is the only copy; it is shown as a word, in the
    /// same row as the other facts, and the reason is in the error banner.
    private var saveField: SaveStatus? {
        switch model.saveOutcomes[encounter.id] {
        case .failed:
            .unsaved("the store refused this save")
        case .saved:
            // A steady "Saved" on every letter is noise; silence is the
            // saved state. The word appears only when it is missing.
            nil
        case nil:
            nil
        }
    }
}

struct Field: View {
    let label: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: KlinoteMetrics.inline2) {
            FieldLabel(text: label)
            Text(value)
                .font(KlinoteFont.data())
                .foregroundStyle(KlinoteColor.primary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(label): \(value)")
    }
}

/// Always visible. If the text is synthetic, the document says so.
struct ProvisionanceLine: View {
    @ObservedObject var model: AppModel
    let note: ClinicalNote
    let isSynthetic: Bool

    private var isDocument: Bool {
        model.documentTemplates.contains { $0.id == note.templateId }
    }

    /// Set only when Quire was actually tried on this consult and failed, so
    /// it is a reason the app has, not one it is guessing (see below). A draft
    /// Quire did write never shows one.
    private var quireFailure: QuireFailure? {
        LocalLlm.wrote(note) ? nil : model.quireFailures[note.encounterId]
    }

    /// A letter written by the built-in rules is a rough draft, and saying so
    /// is more useful than letting the clinician discover it.
    private var engineLine: String {
        if let quireFailure {
            return quireFailure.sentence
        }
        if note.wasWrittenByRules {
            // A rule-based *note* used to read exactly like a model-written one:
            // only documents admitted it. So the note a clinician actually signs
            // was the one place the app did not say it had been written the
            // cheap way.
            // It must not say *why* the model did not write it. The first
            // version read "Quire is not installed", which was wrong the moment
            // the prompt learned to offer a rewrite on a machine that has Quire
            // — the paste path reaches here with the model sitting on disk.
            return isDocument
                ? "Rough draft from the built-in rules. Quire writes this document better."
                : "Written on this Mac by the built-in rules. Quire did not write this one."
        }
        return "Written on this Mac. Nothing left the device."
    }

    var body: some View {
        VStack(alignment: .leading, spacing: KlinoteMetrics.inline2) {
            Text(engineLine)
                .font(KlinoteFont.label())
                .foregroundStyle(
                    quireFailure != nil || (note.wasWrittenByRules && isDocument)
                        ? KlinoteColor.caution
                        : KlinoteColor.tertiary
                )
            if isSynthetic {
                Text("Sample text — not a real session.")
                    .font(KlinoteFont.label())
                    .foregroundStyle(KlinoteColor.caution)
            }
            // The "click a sentence" hint moved to the evidence margin, which
            // is what it is about. It was the sixth stacked line in the
            // letterhead, competing with the title for the first glance.
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(isSynthetic ? "\(engineLine) Sample text, not a real session." : engineLine)
    }
}

// MARK: - Sections

/// Ask for the note model at the moment it matters.
///
/// Not in Settings, which is where it lived: a clinician has to go looking, and
/// nothing tells them the note in front of them would have been better. Here it
/// is offered next to the note it is about, with the size, what it changes, and
/// what happens to the consultation they have already recorded.
///
/// It rewrites the note in place. The audio is long gone — it is discarded as
/// soon as it is transcribed — but the transcript is kept, and the transcript is
/// all the model ever needed.
struct NoteModelPrompt: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var downloader = ModelDownloader.shared

    var body: some View {
        VStack(alignment: .leading, spacing: KlinoteMetrics.space8) {
            Text("This note was written without the note model")
                .font(KlinoteFont.emphasis())
                .foregroundStyle(KlinoteColor.primary)
                .fixedSize(horizontal: false, vertical: true)

            Text(detail)
                .font(KlinoteFont.caption())
                .foregroundStyle(KlinoteColor.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if model.isRedrafting {
                HStack(spacing: KlinoteMetrics.space8) {
                    ProgressView().controlSize(.small)
                    Text("Writing this note again…")
                        .font(KlinoteFont.label())
                        .foregroundStyle(KlinoteColor.secondary)
                }
            } else {
                switch downloader.noteState {
                case .downloading(let fraction):
                    ProgressView(value: fraction)
                        .frame(maxWidth: 260)
                case .failed(let message):
                    Text(message)
                        .font(KlinoteFont.label())
                        .foregroundStyle(KlinoteColor.caution)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Try the download again") { downloader.startNote() }
                        .controlSize(.small)
                case .ready:
                    // The model is here; it simply was not asked. The paste path
                    // used to be the one way in that never asked it.
                    Button("Write this note again with Quire") {
                        Task { await model.redraftWithNoteModel(announceFailure: true) }
                    }
                    .buttonStyle(KlinotePrimaryButtonStyle())
                default:
                    Button("Download Quire (1.9 GB) and write this note again") {
                        model.requestRewriteWithNoteModel()
                    }
                    .buttonStyle(KlinotePrimaryButtonStyle())
                }
            }
        }
        .padding(KlinoteMetrics.space12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(KlinoteColor.caution.opacity(0.10))
        .clipShape(RoundedRectangle(cornerRadius: KlinoteMetrics.radiusModule, style: .continuous))
        .padding(.bottom, KlinoteMetrics.space24)
    }

    private var detail: String {
        if model.isRedrafting {
            return "Quire is writing this note again from the transcript. The words are already saved — nothing has to be recorded again."
        }
        switch downloader.noteState {
        case .downloading:
            return "Downloading once, and it stays on this Mac. This note will be written again from the saved transcript the moment it arrives."
        case .failed:
            return "The download did not finish. This note is unchanged and still safe to copy."
        case .ready:
            return "Quire is already on this Mac — it just was not asked to write this one, because a pasted transcript is written by the built-in rules. It reads the same saved words."
        default:
            return "Quire writes a fuller note from the same recording. It downloads once, stays on this Mac, and costs nothing per note. The transcript is already saved, so this note is written again from it — you do not have to record the session again."
        }
    }
}

struct SectionBlock: View {
    let section: NoteSection
    @ObservedObject var model: AppModel
    @State private var isAdding = false
    @Environment(\.klinoteReduceMotion) private var reduceMotion

    /// The refusal sheet's "Write the … section" jump lands here: the editor
    /// opens on arrival, so the way past a refusal is one click from the
    /// refusal itself.
    var body: some View {
        sectionBody
            .onAppear {
                if model.focusedSectionKey == section.key {
                    isAdding = true
                    model.focusedSectionKey = nil
                }
            }
            .onChange(of: model.focusedSectionKey) { _, newValue in
                if newValue == section.key {
                    isAdding = true
                    model.focusedSectionKey = nil
                }
            }
    }

    private var sectionBody: some View {
        VStack(alignment: .leading, spacing: KlinoteMetrics.space12) {
            SectionHeader(title: section.title, state: state)

            if section.sentences.isEmpty {
                HStack(alignment: .firstTextBaseline, spacing: KlinoteMetrics.space12) {
                    Text("Not documented.")
                        .font(KlinoteFont.document())
                        .foregroundStyle(KlinoteColor.tertiary)
                    Spacer(minLength: 0)
                    if !isAdding {
                        Button("Write this section") { isAdding = true }
                            .controlSize(.small)
                            .accessibilityLabel("Write the \(section.title) section")
                    }
                }
                if !isAdding {
                    // Say why it is empty, so an empty section does not read as
                    // a failure. Quire writes from the recording; whatever the
                    // consult did not cover has to come from the clinician.
                    Text("Quire writes what it heard. Whatever this session did not cover, write here.")
                        .font(KlinoteFont.label())
                        .foregroundStyle(KlinoteColor.tertiary)
                        .fixedSize(horizontal: false, vertical: true)
                    if isRequiredSection {
                        // The one honest completion when the consult genuinely
                        // never covered a required field — Risk above all. The
                        // machine never writes it: the words are the
                        // clinician's, authored as such, and the section stops
                        // being missing only when a person has said so.
                        Button("The session did not cover this — record that") {
                            model.addSentence(
                                toSection: section.key,
                                text: "Not discussed this session."
                            )
                        }
                        .controlSize(.small)
                        .accessibilityLabel(
                            "Record that \(section.title) was not discussed this session"
                        )
                    }
                }
            } else {
                LazyVStack(alignment: .leading, spacing: KlinoteMetrics.inline2) {
                    ForEach(Array(section.sentences.enumerated()), id: \.element.id) { index, sentence in
                        if model.editingSentenceID == sentence.id {
                            SentenceEditor(sentence: sentence, model: model)
                        } else {
                            SentenceRow(
                                model: model,
                                sentence: sentence,
                                number: index + 1,
                                isSelected: model.selectedSentenceID == sentence.id,
                                sectionKey: section.key,
                                sectionTitles: model.selectedEncounter?.note?.sections.map { ($0.key, $0.title) } ?? [],
                                task: model.task(
                                    for: encounterID,
                                    sentence: sentence.text
                                ),
                                onToggleTask: { task in
                                    model.setTask(task, done: !task.done)
                                },
                                onEdit: { model.editingSentenceID = sentence.id }
                            ) {
                                model.selectedSentenceID =
                                    model.selectedSentenceID == sentence.id ? nil : sentence.id
                            }
                        }
                    }
                }
                if !isAdding {
                    Button("Add a line") { isAdding = true }
                        .controlSize(.small)
                        .accessibilityLabel("Add a line to \(section.title)")
                }
            }

            if isAdding {
                AddedLineEditor(section: section, model: model) { isAdding = false }
            }
        }
        .padding(.bottom, KlinoteMetrics.space32)
    }

    private var state: SectionState {
        if section.complete { return .filled }
        // Emptiness is only "missing" when the template says this section is
        // required. An optional section the consult did not cover is optional,
        // not a caution chip.
        return isRequiredSection ? .missingRequired : .emptyOptional
    }

    /// Whether the template marks this section required — the "not discussed"
    /// affordance only belongs on a section whose emptiness blocks the note.
    private var isRequiredSection: Bool {
        model.selectedEncounter.map { model.requiredKeys(for: $0).contains(section.key) } ?? false
    }

    private var encounterID: String { model.selectedEncounter?.id ?? "" }
}

/// A sentence with its margin reference. The reference is a number, not a
/// colour, so it survives a monochrome display and a colour-blind reader.
/// Correct one sentence. ⌘↩ saves, Escape cancels.
struct SentenceEditor: View {
    let sentence: NoteSentence
    @ObservedObject var model: AppModel
    @State private var draft: String
    @FocusState private var focused: Bool

    init(sentence: NoteSentence, model: AppModel) {
        self.sentence = sentence
        self.model = model
        _draft = State(initialValue: sentence.text)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: KlinoteMetrics.space8) {
            TextEditor(text: $draft)
                .font(KlinoteFont.document())
                .focused($focused)
                .frame(minHeight: 56)
                .padding(KlinoteMetrics.space8)
                .background(KlinoteColor.document)
                .clipShape(RoundedRectangle(cornerRadius: KlinoteMetrics.radiusModule, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: KlinoteMetrics.radiusModule, style: .continuous)
                        .strokeBorder(KlinoteColor.ink.opacity(0.4), lineWidth: 1)
                )
            HStack(spacing: KlinoteMetrics.space8) {
                Text("Correcting one sentence. The words in the margin are unchanged.")
                    .font(KlinoteFont.label())
                    .foregroundStyle(KlinoteColor.tertiary)
                Spacer(minLength: 0)
                Button("Cancel") { model.editingSentenceID = nil }
                    .controlSize(.small)
                    .keyboardShortcut(.cancelAction)
                Button("Save") { model.commitSentenceEdit(sentence.id, to: draft) }
                    .controlSize(.small)
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(.vertical, KlinoteMetrics.space4)
        .padding(.horizontal, KlinoteMetrics.inline6)
        .onAppear { focused = true }
    }
}

/// The editor for a line the clinician adds. Deliberately plainer than the
/// correction editor: nothing was said, so there is no original to preserve and
/// no margin to point at.
struct AddedLineEditor: View {
    let section: NoteSection
    @ObservedObject var model: AppModel
    var onClose: () -> Void

    @State private var draft = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: KlinoteMetrics.space8) {
            TextEditor(text: $draft)
                .font(KlinoteFont.document())
                .focused($focused)
                .frame(minHeight: 56)
                .padding(KlinoteMetrics.space8)
                .background(KlinoteColor.document)
                .clipShape(RoundedRectangle(cornerRadius: KlinoteMetrics.radiusModule, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: KlinoteMetrics.radiusModule, style: .continuous)
                        .strokeBorder(KlinoteColor.ink.opacity(0.4), lineWidth: 1)
                )
            HStack(spacing: KlinoteMetrics.space8) {
                Text("Your words. The margin will say you wrote them.")
                    .font(KlinoteFont.label())
                    .foregroundStyle(KlinoteColor.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Button("Cancel") { onClose() }
                    .controlSize(.small)
                    .keyboardShortcut(.cancelAction)
                Button("Add") {
                    if model.addSentence(toSection: section.key, text: draft) {
                        draft = ""
                        onClose()
                    }
                }
                .controlSize(.small)
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(.vertical, KlinoteMetrics.space4)
        .padding(.horizontal, KlinoteMetrics.inline6)
        .onAppear { focused = true }
    }
}

struct SentenceRow: View {
    @ObservedObject var model: AppModel
    let sentence: NoteSentence
    let number: Int
    let isSelected: Bool
    /// The section this row lives in, and every section's key/title — the
    /// move menu's source and destinations.
    let sectionKey: String
    let sectionTitles: [(key: String, title: String)]
    /// Present when this sentence is work to do — the consult's checklist.
    var task: ConsultTask?
    var onToggleTask: (ConsultTask) -> Void = { _ in }
    var onEdit: () -> Void = {}
    let onSelect: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: KlinoteMetrics.space8) {
            if let task {
                Button {
                    onToggleTask(task)
                } label: {
                    Image(systemName: task.done ? "checkmark.square.fill" : "square")
                        .font(.system(size: KlinoteMetrics.iconRegular))
                        .foregroundStyle(task.done ? KlinoteColor.ink : KlinoteColor.tertiary)
                }
                .buttonStyle(.borderless)
                .help(task.done ? "Done. Click to reopen." : "Tick when you have done this.")
                .accessibilityLabel(task.done ? "Task done" : "Task not done")
            }
            Text(sentence.ambiguous ? "\(number)?" : "\(number)")
                .font(KlinoteFont.microNumber())
                .foregroundStyle(isSelected ? KlinoteColor.ink : KlinoteColor.tertiary)
                .frame(width: 18, alignment: .trailing)

            Text(sentence.text)
                .font(KlinoteFont.document(weight: isSelected ? .semibold : .regular))
                .foregroundStyle(sentence.isExcluded ? KlinoteColor.tertiary : KlinoteColor.primary)
                .strikethrough(task?.done == true, color: KlinoteColor.tertiary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)

            // Independent, not `else if`. A sentence can carry shorthand the
            // client would have to decode *and* a figure nobody said, and the
            // old pair hid the second one: the flag whose whole job is "this
            // number did not come from the room" vanished from exactly the
            // sentences with most to look at.
            if sentence.isJargon {
                FlagChip(
                    label: "check wording",
                    help: "Clinical shorthand the client would have to decode. Expanding it here could change an instruction."
                )
            }
            if sentence.isUnverified {
                FlagChip(
                    label: "check source",
                    help: "A figure or drug name here is not in the words that were heard."
                )
            }
            // Visible on hover, so correcting a line does not depend on
            // discovering a double-click. The context menu keeps the same
            // action for muscle memory and for VoiceOver.
            if hovering && !sentence.isExcluded {
                Button("Edit", action: onEdit)
                    .buttonStyle(.plain)
                    .font(KlinoteFont.flag())
                    .foregroundStyle(KlinoteColor.ink)
                    .help("Correct this sentence")
                    .accessibilityLabel("Edit this sentence")
            }
        }
        .padding(.vertical, KlinoteMetrics.inline2)
        .padding(.horizontal, KlinoteMetrics.inline6)
        .background(
            isSelected
                ? KlinoteColor.accent.opacity(0.14)
                : hovering ? KlinoteColor.accent.opacity(0.06) : Color.clear
        )
        .overlay(alignment: .leading) {
            Rectangle()
                .fill(isSelected ? KlinoteColor.ink : hovering ? KlinoteColor.ink.opacity(0.35) : Color.clear)
                .frame(width: KlinoteMetrics.ruleWidth)
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(count: 2, perform: onEdit)
        .onTapGesture(perform: onSelect)
        .contextMenu {
            Button("Correct this sentence…", action: onEdit)
            Button("Show the words behind it", action: onSelect)
            Menu("Move to section…") {
                ForEach(sectionTitles, id: \.key) { section in
                    if section.key != sectionKey {
                        Button(section.title) {
                            model.moveSentence(sentence.id, toSection: section.key)
                        }
                    }
                }
            }
            if sentence.isPresent {
                Button("Exclude from note", role: .destructive) {
                    model.excludeSentence(sentence.id)
                }
            } else {
                Button("Restore to note") {
                    model.restoreSentence(sentence.id)
                }
            }
        }
        .animation(.easeOut(duration: KlinoteMetrics.motionState), value: isSelected)
        .animation(.easeOut(duration: 0.12), value: hovering)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(spokenSentenceText(number: number, sentence: sentence))
        .accessibilityHint("Shows the words this sentence came from. Double-click to correct it.")
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }
}

/// What a VoiceOver user hears for one sentence.
///
/// An explicit label *replaces* whatever `.accessibilityElement(children:
/// .combine)` gathered from the row, so it has to carry the row's whole meaning
/// itself. It used to say only "Sentence 3" — a clinician who cannot see the note
/// heard a number where they should have heard the line they are about to sign,
/// and no flag at all: ambiguity was announced, a failed source check was not.
///
/// A free function rather than an inline expression because the chained string
/// this began as is something the type-checker cannot resolve in reasonable time
/// on a row this wide, and a build that does not compile is not an accessibility
/// improvement.
private func spokenSentenceText(number: Int, sentence: NoteSentence) -> String {
    var parts = ["Sentence \(number).", sentence.text]
    if sentence.isExcluded {
        parts.append("Excluded from the note. It is not copied.")
    }
    if sentence.isAuthored {
        parts.append("Written by you.")
    }
    if sentence.ambiguous {
        parts.append("Source unclear: this cites more than one thing that was said.")
    }
    if sentence.isJargon {
        parts.append("Check wording.")
    }
    if sentence.isUnverified {
        parts.append("Check source: a figure or drug name here is not in the words that were heard.")
    }
    return parts.joined(separator: " ")
}

// MARK: - Sentence flags

/// One word telling the clinician to look at this sentence before they sign.
///
/// Its own view because there are two kinds and they must not drift, and because
/// they now render together: a sentence can be both shorthand and ungrounded.
///
/// Deliberately an *outlined* chip, not a filled one. DESIGN.md specified filled
/// chips, and filled amber pills inside a 14 pt serif letter turn a clinical
/// record into a dashboard; the row already carries a rule, a weight and a
/// number, so the chip only has to catch the eye once. That is a spec change,
/// made here rather than discovered later — DESIGN.md now says outlined.
///
/// The word carries the meaning and the colour only draws attention, which is
/// what keeps the state legible to a colour-blind clinician and on a printed
/// page. `help` is the tooltip; the sentence's `accessibilityLabel` repeats it,
/// because tooltips are not reliably spoken.
private struct FlagChip: View {
    let label: String
    let help: String

    var body: some View {
        Text(label)
            .font(KlinoteFont.flag())
            .foregroundStyle(KlinoteColor.caution)
            .padding(.horizontal, KlinoteMetrics.radiusChip)
            .padding(.vertical, KlinoteMetrics.inline2)
            .overlay(
                RoundedRectangle(cornerRadius: KlinoteMetrics.radiusChip, style: .continuous)
                    .strokeBorder(KlinoteColor.caution.opacity(0.55), lineWidth: 1)
            )
            .help(help)
            .fixedSize()
    }
}

// MARK: - Unfiled statements

/// Above the signature block, never below it and never hidden: these are what
struct NameCheckBlock: View {
    let checks: [NameCheck]
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: KlinoteMetrics.space12) {
            SectionHeader(title: "Check these names", state: .missingRequired)
            Text("Heard in the session. Not replaced until you say so.")
                .font(KlinoteFont.caption())
                .foregroundStyle(KlinoteColor.secondary)
            ForEach(checks) { check in
                HStack(alignment: .firstTextBaseline, spacing: KlinoteMetrics.space8) {
                    Text("\(check.heard) → \(check.suggest)")
                        .font(KlinoteFont.documentMinor())
                        .foregroundStyle(KlinoteColor.primary)
                    Spacer(minLength: 0)
                    Button("Use \(check.suggest)") {
                        model.applyNameCheck(heard: check.heard, suggest: check.suggest)
                    }
                    .controlSize(.small)
                }
            }
        }
        .padding(.bottom, KlinoteMetrics.space32)
    }
}

/// the clinician must resolve before signing.
struct UnfiledBlock: View {
    @ObservedObject var model: AppModel
    let items: [UnassignedStatement]
    /// Statements the clinician already excluded. Shown collapsed-by-word so
    /// the decision is visible and reversible, never a silent disappearance.
    let excluded: [ExcludedStatement]
    @State private var showingExcluded = false

    var body: some View {
        VStack(alignment: .leading, spacing: KlinoteMetrics.space12) {
            SectionHeader(title: "Not filed to a section", state: .missingRequired)
            Text("Heard, not placed. File each one where it belongs, or exclude it — excluded statements are kept and can be restored.")
                .font(KlinoteFont.caption())
                .foregroundStyle(KlinoteColor.secondary)
                .fixedSize(horizontal: false, vertical: true)
            ForEach(items) { item in
                UnfiledRow(model: model, item: item)
            }
            if !excluded.isEmpty {
                Button(showingExcluded ? "Hide excluded" : "Excluded: \(excluded.count)") {
                    showingExcluded.toggle()
                }
                .buttonStyle(.plain)
                .font(KlinoteFont.label())
                .foregroundStyle(KlinoteColor.tertiary)
                if showingExcluded {
                    ForEach(excluded) { item in
                        HStack(alignment: .firstTextBaseline, spacing: KlinoteMetrics.space8) {
                            Text(item.speakerRole.uppercased())
                                .font(KlinoteFont.micro())
                                .foregroundStyle(KlinoteColor.tertiary)
                                .frame(width: 62, alignment: .leading)
                            Text(item.text)
                                .font(KlinoteFont.documentMinor())
                                .foregroundStyle(KlinoteColor.tertiary)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                            Button("Restore") { model.restoreUnfiled(item.id) }
                                .controlSize(.small)
                        }
                    }
                }
            }
        }
        .padding(.bottom, KlinoteMetrics.space32)
    }
}

/// One unfiled statement with its resolutions. "Show source" jumps the
/// margin to the words that were said — the same trust move as the rest of
/// the product: the clinician decides with the evidence in view.
private struct UnfiledRow: View {
    @ObservedObject var model: AppModel
    let item: UnassignedStatement
    @State private var isChoosingSection = false

    var body: some View {
        VStack(alignment: .leading, spacing: KlinoteMetrics.inline2) {
            HStack(alignment: .firstTextBaseline, spacing: KlinoteMetrics.space8) {
                Text(item.speakerRole.uppercased())
                    .font(KlinoteFont.micro())
                    .foregroundStyle(KlinoteColor.tertiary)
                    .frame(width: 62, alignment: .leading)
                Text(item.text)
                    .font(KlinoteFont.documentMinor())
                    .foregroundStyle(KlinoteColor.primary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Menu("File to…") {
                    ForEach(model.selectedEncounter?.note?.sections ?? []) { section in
                        Button(section.title) {
                            model.fileUnfiled(item.id, toSection: section.key)
                        }
                    }
                }
                .controlSize(.small)
                .fixedSize()
                Button("Exclude") { model.excludeUnfiled(item.id) }
                    .controlSize(.small)
                Button("Show source") { model.showSource(of: item) }
                    .controlSize(.small)
                    .help("The words behind this statement, in the margin")
            }
        }
        .padding(.vertical, KlinoteMetrics.space4)
    }
}

// MARK: - Signature block

struct SignatureBlock: View {
    @ObservedObject var model: AppModel
    let note: ClinicalNote

    private var isReviewed: Bool { model.selectedEncounter?.state == .approved }

    /// A note that says "reviewed by you" is not signed. Name the clinician,
    /// and their registration if they gave one, so a printed letter and a
    /// shared practice Mac both identify who is accountable.
    private var signatureLine: String {
        let name = model.clinicianName.trimmingCharacters(in: .whitespacesAndNewlines)
        let registration = model.clinicianRegistration
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let who = name.isEmpty ? nil : name
        guard isReviewed else {
            return who.map { "Not yet reviewed — \($0)" } ?? "Not yet reviewed"
        }
        guard let who else { return "Reviewed on this Mac" }
        return registration.isEmpty
            ? "Reviewed by \(who)"
            : "Reviewed by \(who) · \(registration)"
    }

    /// The copied revision, when the clipboard provably holds one. Review
    /// and copy are different claims: this is the copy fact, next to the
    /// review fact above, and neither implies the other.
    private var copiedLine: String? {
        guard let encounter = model.selectedEncounter,
              let note = encounter.note,
              let receipt = model.copiedReceipts[encounter.id]
        else { return nil }
        if receipt.isCurrent(for: note) {
            return "Copied this revision."
        }
        return "The clipboard holds an older revision — copy again after your edits."
    }

    var body: some View {
        VStack(alignment: .leading, spacing: KlinoteMetrics.space16) {
            Hairline()

            HStack(alignment: .bottom, spacing: KlinoteMetrics.space24) {
                VStack(alignment: .leading, spacing: KlinoteMetrics.space4) {
                    Text(signatureLine)
                        .font(KlinoteFont.label())
                        .foregroundStyle(KlinoteColor.secondary)
                    Text(isReviewed ? "On this Mac. Not in the record until you paste." : "Paste into the record. Then mark reviewed here.")
                        .font(KlinoteFont.document())
                        .foregroundStyle(KlinoteColor.tertiary)
                    if let copiedLine {
                        Text(copiedLine)
                            .font(KlinoteFont.label())
                            .foregroundStyle(KlinoteColor.ink)
                    }
                }

                Spacer(minLength: 0)

                VStack(alignment: .trailing, spacing: KlinoteMetrics.space8) {
                    Text(model.completenessLine)
                        .font(KlinoteFont.caption())
                        .foregroundStyle(
                            model.isPasteReady ? KlinoteColor.secondary : KlinoteColor.caution
                        )
                        .multilineTextAlignment(.trailing)

                    HStack(spacing: KlinoteMetrics.space8) {
                        Button {
                            model.fileSelectedNote()
                        } label: {
                            Text(model.isFiling ? "Saving…" : "Mark as reviewed")
                        }
                        .controlSize(.small)
                        .disabled(model.isFiling || isReviewed)
                        .help("Local only. Does not send anything (⌘↩)")
                        Button {
                            model.copySelectedNote()
                        } label: {
                            Text(model.isCopying ? "Copied" : "Copy note")
                        }
                        .buttonStyle(KlinotePrimaryButtonStyle())
                        .controlSize(.small)
                        .help("Copy the note to paste into the record (⌘⇧C)")
                    }
                }
            }

            Text("Double-click any sentence to correct it. Copy note is the path into the record; mark as reviewed stays on this Mac.")
                .font(KlinoteFont.label())
                .foregroundStyle(KlinoteColor.tertiary)
        }
        .padding(.top, KlinoteMetrics.space8)
    }
}
