# AGENTS.md — Local Clinical Scribe

Read this first. It is the durable briefing for any agent or session working in
this repo. Deep detail lives in `docs/`; this file gives the map, the
invariants, the commands, and the gotchas.

## What this is

**Klinote** — on-device ambient clinical documentation for macOS. A recording goes
in; a structured, template-matched clinical note comes out, with every sentence
traceable to what was said. Nothing leaves the Mac.

- **Public name:** Klinote. Internal crate names stay `scribe-*` (the same
  convention as WriteAmp over `WriteAmpTyping`).
- **Engine:** Rust, Cargo workspace under `crates/`. Complete and tested.
- **Shell:** Swift/SwiftUI under `apps/Klinote/`. M1 complete: menu bar, recording
  strip, review window with evidence margin, settings. Builds and launches.
- **Status:** speech recognition is the system's `SpeechAnalyzer` (Klinote ships
  no speech model; macOS may fetch its asset once), SQLCipher at rest, Quire on
  device, sandboxed and notarized. Latest release is **v0.1.8** (build 9,
  2026-12-03), published on GitHub and linked from the site. A quick check with
  a real microphone through the installed app worked; a full session has not
  been run yet, and should be before recruiting. Concierge
  validation is still outstanding, now recast to therapists
  (`docs/product/PRODUCT-TRUTH.md`).
- **Marketing site:** `apps/klinote-web/` — the public page at
  [klinote.one](https://klinote.one). TanStack Start on Netlify, a separate
  surface with a separate deploy. It is the only code in this repository allowed
  to use the network, and it never sees patient data.

**Design first.** Before changing anything visual in the *product*, read
`PRODUCT.md`, `DESIGN.md` and `docs/design/UX-PLAN.md`. They are the source of
truth; if product code disagrees with `DESIGN.md`, the code is wrong. The
marketing site is a different surface: it follows the Pelmatech spec and
`docs/marketing/LANDING-COPY.md`, and `DESIGN.md` does not govern it.

## THE CONTRACTS (do not weaken, ever)

**1. Local-only.**
There is no networking code in the product, and there must never be one.
No analytics, no crash reporting, no telemetry, no "anonymous usage stats". If a
feature seems to need a network call, it is the wrong feature. This is the
product's entire reason to exist.

**Scope, because the old wording was too broad.** This contract governs the
product: `crates/` and `apps/Klinote/`. It does not describe the repository as a
whole, and an earlier version of this paragraph saying "no networking code in
this workspace" was false from the day `apps/klinote-web/` landed. The marketing
site does use the network, in three named places: it hot-links its images from
`qclay.design`, and `src/server/contact.ts` emails an enquiry through Resend and
writes it to Netlify Blobs. That is the website, not the product. It must never
carry patient data either, and it has no path to any.

The distinction is enforced rather than trusted. `check-network-surface.sh` scans
only `apps/Klinote/Sources` and the Rust dependency graph, so product networking
cannot be laundered through the web app, and the web app's own network use
cannot mask a product call. When you touch the product the contract is absolute;
when you touch the site, keep its network use to the list above and say so here
if you add a fourth.

There are exactly two named outbound paths in the product, both downloads and
both checked: the Swift shell downloads the note model once, on first use, in
`Sources/Core/ModelDownloader.swift`, and asks macOS to fetch its speech asset
once in `Sources/Core/Transcriber.swift`. `scripts/check-network-surface.sh`
fails the build if either API appears in another file, if any other network
primitive appears, or if anything ever uploads.
**The note model is permanent**, decided 2026-09-15: it is what polishes a draft,
and the app does not try to do without it. So this is not a temporary state to be
engineered away, and nobody should propose removing it without reading
`docs/engineering/LLM-BENCH.md` first. Audio, transcripts and notes never leave
the Mac, before or after the download. An earlier version of this file said
"no model downloads at runtime", which was never true and is now settled the
other way.

**2. Traceability.**
Nothing enters a note unless it can be traced to a transcript segment.
`NoteSection::evidence` carries the segment ids. A generator that cannot cite
its source must leave the section empty and let it be reported as missing.

**3. Nothing is silently dropped.**
Text the generator cannot confidently route goes into
`ClinicalNote::unassigned`, not into the bin. An unfiled sentence is a clinical
risk; surfacing it is the point. `never_drops_transcript_content` in
`crates/scribe-note/src/rule_based.rs` is the regression test for this.

**4. A machine never approves a note.**
`ReviewState` starts at `Draft`. Only an explicit human action moves it to
`Edited` or `Approved`. No code path may set `Approved` automatically.
`ClinicalNote::machine_generated` records provenance.

**5. No direct patient identifiers.**
`Encounter::patient_ref` is an opaque pseudonym. No names, MRNs, NHS numbers,
dates of birth, addresses or free-text identifiers anywhere in the core, in
logs, in error messages, or in this repository. The shell owns the mapping and
keeps it out of the Rust side.

**6. Templates are validated, not trusted.**
`Template::validate()` runs on every template, built-in or on disk. A malformed
template is a hard error, never a silent skip — a broken required section means
a clinician signs an incomplete note.

## Commands

```bash
./scripts/gate.sh                              # fmt, clippy, tests, guards, Swift — the only local "did it work"
./scripts/observe.sh                           # after mutating anything outside the repo; read the output

cargo check --workspace --all-targets          # fast feedback
cargo test --workspace                         # no model needed
cargo clippy --workspace --all-targets -- -D warnings   # must stay clean
cargo fmt --all

# Run the engine
cargo run -p scribe-cli -- templates
cargo run -p scribe-cli -- note --transcript fixtures/sample-transcript.txt
cargo run -p scribe-cli -- note --transcript - --db ./scribe.db   # stdin
cargo run -p scribe-cli -- audit --db ./scribe.db --subject <note-id>

# Build the macOS app (XcodeGen generates the project; do not commit it)
cd apps/Klinote && xcodegen generate
xcodebuild -project Klinote.xcodeproj -scheme Klinote \
  -configuration Release -derivedDataPath /tmp/klinote-dd build CODE_SIGNING_ALLOWED=NO
```

**Releasing.** `scripts/release.sh` builds, signs and notarizes in one go, but
needs full Xcode, and the release Mac currently has Command Line Tools only.
The working path since 0.1.8 splits it: GitHub builds, this Mac signs.

```bash
# bump MARKETING_VERSION and CURRENT_PROJECT_VERSION in apps/Klinote/project.yml, commit, push
gh workflow run build-app.yml && gh run watch <id>      # unsigned Release build on macos-26
gh run download <id> -n Klinote-unsigned -D /tmp/kl-ci
NOTARY_PROFILE=klinote scripts/sign-ci-build.sh /tmp/kl-ci/Klinote-unsigned.zip
#   -> dist/Klinote-<version>.zip, notarized, stapled, Gatekeeper-checked
```

The certificate (Developer ID, DataDab LLP, team `THC77ZVYVB`) and the notary
profile `klinote` never leave this Mac; CI holds no signing secrets. The script
mirrors the shipped signature (helper: runtime + timestamp, no entitlements;
app: the same plus `Klinote.entitlements`) and stops at the first check that
fails. Publishing (a GitHub release, the site's download link) is a separate,
deliberate step.

The marketing site is a separate app with its own toolchain; nothing in
`./scripts/gate.sh` touches it. Its gate is `.github/workflows/site.yml`:
`npm ci`, typecheck, build, a check that the two copies of the CSP agree, and
`npm audit --omit=dev --audit-level=high`.

```bash
cd apps/klinote-web
npm run typecheck                      # tsc, part of the build
npm run build                          # emits dist/client and the SSR function
netlify deploy --prod --site 23f9c904-a146-464e-96eb-3d9db3fd15e0   # --site is mandatory
npm run enquiries                      # read stored contact enquiries (site is pinned inside)
```

**Never run a bare `netlify deploy --prod`.** `netlify.toml` does not identify
the site, so the CLI drops into an interactive picker; on 2026-10-27 that put a
different product on klinote.one for nine days. After any deploy, check that
`https://klinote.one/` has a title starting `Klinote` and `/contact` returns 200.
See `apps/klinote-web/README.md`.

Env changes do not reach the deployed function until the next deploy, so
`netlify env:set` is always followed by a `--site` deploy as above. Contact
notification is configured with `RESEND_API_KEY`, `CONTACT_TO` and
`CONTACT_FROM`; see `apps/klinote-web/README.md`.

The app's build phase compiles the Rust core and links
`libscribe_core_ffi.a` **statically** from `target/klinote-link/`. Never link the
`.dylib`: the linker prefers it, and the bundle then points at an absolute path
in `target/` and cannot run anywhere else.

CI and `cargo test --workspace` must pass with no model, no network and no
audio device. The app downloads Quire on first run into the container; it is not
in the repository or the release zip. Speech recognition has no model **from
Klinote**: it is the system's `SpeechAnalyzer`, in `Sources/Core/Transcriber.swift`.
On a Mac that has never used dictation, the app asks macOS to fetch its speech asset
once (`AssetInventory`); audio is never uploaded.

## How we know a change worked

A command exiting 0 means the command ran. It does not mean the thing you
wanted happened. In one day that was the entire defect, five times:

1. `echo "clippy clean"` ran unconditionally after clippy.
2. Tests passed against `Readiness` / `CopyGuard` the product never called.
3. `cp` from the wrong directory left a test stub in place and printed nothing.
4. `cargo test | grep passed | awk sum` counted 80 passes while the process
   exited 101.
5. `defaults delete one.klinote.mac` reported success, left the old plist, and
   emptied the sandboxed app's real settings.

Rules, mechanical:

- The only local "did it work" for this repo is `./scripts/gate.sh`. It uses
  exit codes, not greps. Do not invent a counting pipeline beside it.
- After mutating anything outside the repo, run `./scripts/observe.sh` and read
  it before claiming success. It prints the *container* — what the product
  reads — not `~/Library/Preferences`.
- `./scripts/check-wired.sh` (in the gate and in CI) fails if a Domain type
  that Tests mention has no call site in the app.
- A CI run that is green proves nothing until you have seen its steps run. Read
  `gh run view <id>` for step results and, for tests, the counts in the log
  (`Executed N tests`). A run that was queued and then cancelled ran nothing.
- After `cp` / `mv` / `rm`, read the destination. After `defaults`, `plutil -p`
  the container plist. Never `echo` success as a separate command.

The same lesson, once more, on the site. Building the contact form, a
submission that was silently discarded still returned **200 with a success
page**, so every check that looked at the status code passed while the message
was gone. Netlify Forms did this to every browser submission — eleven attempts,
five stored — and it was caught only by reading what actually arrived, not by
trusting the response. Two rules came out of it:

- **A status code is not proof of receipt.** When something is captured for a
  human to read, verify the thing the human reads: the stored record, the
  delivered email, the file on disk. `res.ok` proves a request completed.
- **Ask who is supposed to see it before building the capture.** The first
  version of the form stored enquiries and told nobody, which is not a contact
  form. Storage is not the feature; being told is.

## Repo layout

| Path | What | Notes |
|---|---|---|
| `crates/scribe-core/` | Domain model: ids, encounter, transcript, template, note | **No I/O, no models, no platform code.** Keep it dependency-light (`serde`, `chrono`, `uuid`, `thiserror`). |
| `crates/scribe-audio/` | WAV ingest, mono downmix, linear resample, energy VAD | `hound` only. No ML. |
| `crates/scribe-asr/` | `AsrEngine` trait + `MockAsrEngine` | Real engines implement the trait; see `docs/engineering/ASR.md`. |
| `crates/scribe-diarize/` | `Diarizer` trait + `TurnTakingDiarizer` | A labelled heuristic. Do not present it as more. |
| `crates/scribe-note/` | `TemplateLibrary` + `RuleBasedGenerator` | Templates embedded via `include_str!` from `templates/`. |
| `crates/scribe-pipeline/` | `ScribePipeline` — the only orchestration point | CLI and FFI both go through here. Do not assemble stages by hand elsewhere. |
| `crates/scribe-store/` | SQLite (rusqlite, bundled) + append-only `audit_log` | JSON blobs for transcripts/notes. |
| `crates/scribe-ffi/` | C ABI, JSON envelopes | `crate-type = ["staticlib","cdylib","rlib"]`. |
| `crates/scribe-cli/` | `scribe` binary | Also the concierge tool. |
| `crates/scribe-llm/` | Quire GGUF drafter (`scribe-llm` helper) | llama.cpp; separate binary so ggml does not clash with whisper.cpp. |
| `crates/scribe-asr-whisper/` | whisper.cpp engine | `scribe-cli` only; never linked into the app. |
| `apps/Klinote/` | Swift/SwiftUI shell | `project.yml` is the source of truth; the `.xcodeproj` is generated and gitignored. |
| `apps/klinote-web/` | Marketing site at klinote.one | TanStack Start + Tailwind v4 on Netlify. Its own README covers deploy, the contact form, and two traps. **Not part of the product's Cargo build.** |
| `templates/` | TOML note templates | Add a discipline here, then register it in `TemplateLibrary::BUILTIN`. |
| `fixtures/` | Synthetic transcripts | **Never real patient data.** |
| `docs/design/` | UX-PLAN (shape brief + direction contract) | Read before any UI change. |
| `docs/product/` | PRODUCT-TRUTH, ROADMAP, MONETISATION | |
| `docs/engineering/` | ARCHITECTURE, ASR, ADR/ | |
| `docs/marketing/` | LANDING-COPY | The site's copy and the reasoning, governed by PRODUCT-TRUTH. |
| `docs/compliance/` | PRIVACY | Encryption-at-rest and retention gaps are tracked here. |
| `PRODUCT.md`, `DESIGN.md` | Product truth and the visual system | `DESIGN.md` wins over code. |

## How to change things

- **Add a template** → write `templates/<id>.toml`, add it to `BUILTIN` in
  `crates/scribe-note/src/templates.rs`, run `cargo test -p scribe-note`
  (`builtins_parse_and_validate` covers every template).
- **Tune routing for a discipline** → edit the `cues` array in the TOML, not
  the Rust. Cues are the clinician-editable surface; the scoring algorithm is
  not.
- **Add a real ASR engine** → implement `AsrEngine`, wire it with
  `ScribePipeline::with_asr`. Do not change the pipeline. **The app does not use
  this path:** it recognises in Swift with `SpeechAnalyzer`
  (`apps/Klinote/Sources/Core/Transcriber.swift`) and hands timed segments to
  `ScribePipeline::process_segments`. Whisper is now `scribe-cli` only, and
  nothing in `scribe-ffi` may depend on it.
- **Add a model-backed generator** → implement `NoteGenerator`, wire it with
  `ScribePipeline::with_generator`. It must satisfy the traceability and
  no-silent-drop contracts. `RuleBasedGenerator` stays as the no-model fallback.
- **Change the site's words** → edit `docs/marketing/LANDING-COPY.md` first,
  then the component. Everything claimable is bounded by
  `docs/product/PRODUCT-TRUTH.md`: no accuracy, no time saved, no compliance,
  no EHR integration, and no testimonial that does not exist. The page currently
  carries four checkable facts instead of social proof, on purpose.
- **Change what the site looks like** → the Pelmatech spec, not `DESIGN.md`.
  Accessibility floor still applies: keyboard focus, reduced motion, real
  contrast.
- **Extend the FFI** → add a function in `crates/scribe-ffi/src/lib.rs`, keep
  the `{"ok":...,"error":...}` envelope, and free strings with
  `scribe_string_free`. When the boundary needs real state (streaming sessions,
  callbacks, model handles), migrate to `uniffi` and delete the JSON envelopes.

## Gotchas

- **Rust 2024 edition:** `#[no_mangle]` must be `#[unsafe(no_mangle)]`, and
  `unsafe fn` bodies are not implicitly unsafe — use explicit `unsafe {}`
  blocks (clippy `not_unsafe_ptr_arg_deref` will catch the missing marker).
- **Paths contain a space** (`Local Clinical Scribe`). Cargo is fine with it;
  third-party build scripts and shell one-liners may not be. Quote paths.
- **`cargo test` must pass without any model, network or audio device.** If a
  test needs a model, it belongs behind a feature flag and off by default.
- **The store is SQLCipher, keyed from the Keychain.** Still: no real patient
  identifiers in this repository, in fixtures, or in logs. See
  `docs/compliance/PRIVACY.md`.
- **`ReviewState::Approved` must never be reachable from generated code.** In the
  shell, only the `File note` action (⌘↩) writes it.
- **The app must label synthetic output.** If `MockAsrEngine` or the bundled
  sample produced the draft, the document says so, in `caution`. Do not ship a
  build where a clinician could mistake sample text for a transcription.
- **Never link the Rust dylib.** Xcode's linker prefers it over the static
  library, and the app bundle then depends on an absolute path under `target/`.
  The pre-build script copies the `.a` into `target/klinote-link/` for this reason.
- **After upgrading Xcode, clear the cached build dirs for anything that uses
  cmake** — `llama-cpp-sys-2` and `whisper-rs-sys` here:

  ```bash
  rm -rf target/release/build/llama-cpp-sys-2-* target/release/build/whisper-rs-sys-*
  ```

  Those crates cache an **absolute path to the SDK** in a generated
  `CMakeCache.txt` (`CMAKE_OSX_SYSROOT:PATH=…/MacOSX26.5.sdk`). A new Xcode
  deletes the old SDK directory, so the stale cache hands clang a sysroot that
  no longer exists and every compile fails with:

  ```
  fatal error: 'cstdio' file not found
  fatal error: 'arpa/inet.h' file not found
  ```

  Nothing in that message mentions the SDK, cmake, or Xcode, and a plain
  `clang++ -c` of the same headers succeeds — which is what makes it worth
  writing down. Hit for real going from Xcode 26.6 to 27.0 on 2026-09-15.

- **Never set `style` on `<html>` before hydration.** The site hydrates the
  whole document (`hydrateRoot(document, …)`), so an inline style applied by a
  script is an attribute mismatch React throws #418 on. A global `zoom` to fit a
  1728 px composition onto a phone was removed for this reason and because it
  made the page unreadable; use breakpoints, never document-wide scaling.
- **`~/.netlify/netlify.toml` is inherited by every project run below `$HOME`.**
  The global file's `publish` was leaking the home directory into unrelated
  deploys; that key is deliberately absent there. Keep project config in the
  project's own `netlify.toml`.
- **This folder is linked to the wrong Netlify project.** From the repo root,
  `netlify status` reports `nse-swing-scanner`. Deploys take `--site`; the
  `blobs:*` commands have no `--site` flag, so they need
  `NETLIFY_SITE_ID=23f9c904-a146-464e-96eb-3d9db3fd15e0` in the environment, or
  they read the other project's empty store. `npm run enquiries` pins it
  itself; until 2026-12-03 it did not, and printed "No enquiries." regardless.
- **The site's security headers come from the server, not `netlify.toml`.**
  Netlify applies `[[headers]]` to static files only; every page is an SSR
  function response. `src/security-headers.ts` is the source of truth, applied
  in `src/server.ts`. `netlify.toml` keeps a copy for static files and
  `site.yml` fails if the CSPs differ. Check a change with
  `curl -sI https://klinote.one/`, not `/og.png`.
- **Do not add `src/start.ts` to the site to set headers or middleware.** When
  it exists, its `requestMiddleware` replaces TanStack Start's default CSRF
  middleware for server functions, which would unprotect the contact form. If
  it is ever needed, add `createCsrfMiddleware` to it explicitly and check that
  a cross-origin POST to `/_serverFn/…` still returns 403.
- **What starts CI, and what does not.** `ci.yml` runs on pushes to `main` and
  on pull requests, never on tag pushes, and skips changes that cannot affect a
  check: `*.md`, `docs/`, the site, the other workflows, `LICENSE`, `NOTICE`,
  `.gitignore`. `site.yml` runs only for `apps/klinote-web/`. A new directory
  that a test or guard reads is covered automatically; a new prose-only
  directory should be added to the ignore list. Superseded runs on the same
  branch are cancelled, and every job has a time cap.
- **CI runs on `macos-26`, the arm64 image.** `macos-26-arm64` is the image's
  name, not a label: with it, every run sat queued for 24 hours and was
  cancelled, so until 2026-12-03 CI had never run at all. A
  queued-then-cancelled run means the label did not resolve; it is not a pass.
- **Recordings start as plaintext WAVs in the container's `tmp/`.**
  `TemporaryAudio.sweepLeftovers()` deletes any left by a crash, first thing at
  launch. A new temporary audio file must use a prefix from `TemporaryAudio`, or
  the sweep will not find it.
- **Never show or log `scribe-llm`'s raw error text.** One of its errors quotes
  up to 180 characters of the model's output, which comes from the session.
  Map it through `QuireFailure` (`Sources/Domain/QuireFailure.swift`).
- **Netlify Forms is not used here, and should not be reintroduced.** It
  returned success while discarding browser submissions. The site owns its
  submission path instead. `apps/klinote-web/README.md` has the full account.
- **The site's images are hot-linked from `qclay.design`**, so the page depends
  on a third-party host. Fine for a marketing page, worth vendoring before it
  matters.

## Doc map

| Document | Read it when |
|---|---|
| `PRODUCT.md` | You need product truth: users, positioning, brand commitments, accessibility bar. |
| `DESIGN.md` | You are changing anything visual. It wins over code. |
| `docs/design/UX-PLAN.md` | You are working on a surface: direction contract, states, keyboard map, anti-goals. |
| `docs/product/PRODUCT-TRUTH.md` | You need to know what may and may not be claimed externally. |
| `docs/product/ROADMAP.md` | You are deciding what to build next. |
| `docs/engineering/ARCHITECTURE.md` | You are touching crate boundaries or the Swift boundary. |
| `docs/engineering/ASR.md` | You are wiring a real speech engine. |
| `docs/engineering/ADR/` | You wonder why a decision was made. |
| `docs/compliance/PRIVACY.md` | You are dealing with real patient data. |
| `apps/klinote-web/README.md` | You are touching the marketing site: deploy, contact form, and its two traps. |
| `docs/marketing/LANDING-COPY.md` | You are changing site copy, or wondering why it declines a claim. |
| `docs/product/MONETISATION.md` | You are deciding what to charge for, or why validation is free. |
