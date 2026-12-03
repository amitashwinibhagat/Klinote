//
// LocalLlm.swift
//
// Dedicated local instruct GGUF (llama.cpp) for SOAP drafts. Runs as a sibling
// process so ggml does not clash with Whisper.
// Phlox extract → refine, with evidence indices. Nothing leaves the Mac.
//

import Foundation

enum LocalLlm {
    /// The engine id `scribe-llm` stamps on a Quire draft: the model file's
    /// stem (`quire`) plus `-phlox`. See `crates/scribe-llm/src/main.rs`.
    static func wrote(_ note: ClinicalNote) -> Bool {
        note.engine.hasSuffix("-phlox")
    }

    static var binary: URL? {
        Bundle.main.url(forAuxiliaryExecutable: "scribe-llm")
            ?? Bundle.main.bundleURL
                .appendingPathComponent("Contents/MacOS/scribe-llm")
    }

    static var isReady: Bool {
        FileManager.default.fileExists(atPath: ModelDownloader.noteFile.path)
            && (binary.map { FileManager.default.isExecutableFile(atPath: $0.path) } ?? false)
    }

    static func draft(
        transcript: Transcript,
        template: TemplateSummary
    ) throws -> ClinicalNote {
        guard let binary else { throw QuireFailure.missingHelper }
        let model = ModelDownloader.noteFile
        guard FileManager.default.fileExists(atPath: model.path) else {
            throw QuireFailure.notDownloaded
        }
        // Integrity at use, not only at download: llama.cpp is about to parse
        // this file. A failure removes it, so Settings offers the download again.
        do {
            try ModelDownloader.verifyForUse(at: model)
        } catch {
            throw QuireFailure.failedIntegrityCheck
        }

        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        var transcript = transcript
        if transcript.createdAt == nil {
            transcript.createdAt = ISO8601DateFormatter().string(from: Date())
        }
        let transcriptObject = try JSONSerialization.jsonObject(with: encoder.encode(transcript))
        let sections: [[String: Any]] = template.sections.map {
            [
                "key": $0.key,
                "title": $0.title,
                "required": $0.required,
            ]
        }
        let payload: [String: Any] = [
            "transcript": transcriptObject,
            "template": [
                "id": template.id,
                "name": template.name,
                "voice": template.voice ?? "",
                "render": template.render ?? "sections",
                "audience": template.audience ?? "clinical",
                "sections": sections,
            ],
        ]
        let stdin = try JSONSerialization.data(withJSONObject: payload)

        let process = Process()
        process.executableURL = binary
        process.arguments = ["--model", model.path]
        let inPipe = Pipe()
        let outPipe = Pipe()
        process.standardInput = inPipe
        process.standardOutput = outPipe
        process.standardError = FileHandle.nullDevice
        try process.run()
        inPipe.fileHandleForWriting.write(stdin)
        try inPipe.fileHandleForWriting.close()

        let deadline = Date().addingTimeInterval(180)
        while process.isRunning, Date() < deadline {
            Thread.sleep(forTimeInterval: 0.2)
        }
        if process.isRunning {
            process.terminate()
            throw QuireFailure.timedOut
        }
        let data = outPipe.fileHandleForReading.readDataToEndOfFile()
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        // No envelope at all means the helper died before answering (a crash,
        // or killed by the system), which is a different fact from an error it
        // reported.
        guard let envelope = try? decoder.decode(NoteEnvelope.self, from: data) else {
            throw QuireFailure.stoppedUnexpectedly
        }
        guard envelope.ok, let note = envelope.note else {
            throw QuireFailure.from(helperError: envelope.error)
        }
        return note
    }
}
