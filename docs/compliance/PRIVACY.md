# Privacy and data handling

**This document is an engineering statement of intent, not legal advice.** It
describes what the software does with data and what must be true before it is
used with real patients. Compliance with HIPAA, GDPR, the UK GDPR, the
Australian Privacy Act or any other regime is a separate assessment that has
**not** been performed.

## Data map

| Data | Where it lives | Notes |
|---|---|---|
| Audio | A temporary WAV in the app's container while the session is recorded and the note is written. **This file is not encrypted.** Deleted after a successful note, on a handled failure, and on a normal quit. If the app crashes, is force-quit or loses power mid-session, the file survives until the next launch, which deletes it before anything can record (`TemporaryAudio.sweepLeftovers`). On a failed capture, the audio is sealed into the recovery vault for up to 24 hours, and a retry unseals a temporary plaintext copy that the same rules remove. | Never uploaded. The vault's audio is AES-GCM sealed. Between a crash and the next launch, the session exists in plaintext in the container. Writing the capture encrypted from the first buffer would close that window; it is not built. |
| Recovery words | The recovery vault (`Recovery/*.segments`, sealed) | When recognition succeeded but drafting failed, the timed segments are kept sealed so a retry does not re-run the microphone. Removed after a successful retry, an explicit discard, or 24 hours. |
| Transcript | SQLite (`transcripts.json`) in the local app database | Contains clinical content. |
| Note | SQLite (`notes.json`) in the local app database | Contains clinical content and template structure. |
| Encounter metadata | SQLite (`encounters`), including `patient_ref` | `patient_ref` is an opaque pseudonym. |
| Audit log | SQLite (`audit_log`), append-only | Actor, action, subject, timestamp. No clinical content. |
| Logs | Local stderr / shell logs | Must never contain clinical content or identifiers. |

Nothing on this list is transmitted anywhere. The Rust engine contains no
network code (enforced in CI). The **only** inbound network in the product is the
Swift shell's first-use download of the open-source note model it calls Quire
(`quire.gguf`, from Hugging Face). Audio and notes never leave the Mac.

Speech recognition uses the system's own model through `SpeechAnalyzer`. Klinote
makes no request for it, but be precise about what that means: the **operating
system** may fetch that speech asset on the user's behalf, once, through
`AssetInventory`. So the honest claim is the narrow, checkable one — *Klinote
contains no networking code outside the note-model download, and issues no
request to obtain speech recognition* — rather than "no network, ever". The
first-use download is also the only reason the app still carries the
`com.apple.security.network.client` entitlement.

## Identifiers

`Encounter::patient_ref` **must be an opaque pseudonym** — a random code minted
per encounter. It must never be:

- a name, initials, or any part of a name
- an MRN, NHS number, Medicare number, or insurance identifier
- a date of birth, or a date precise enough to identify
- an address, phone number, email or national ID

The mapping from pseudonym to patient lives **outside this system**, in the
clinic's own record system or an encrypted volume, and is never stored in this
repository or in the app database.

`clinician_ref` and `site_ref` are treated the same way: opaque codes.

## In place

| Property | How |
|---|---|
| **Encryption at rest** | SQLCipher. Key in the Keychain (`one.klinote.mac` / `sqlite-key`). The recovery vault has its own Keychain key (`capture-vault-key`); every vault file, including the recognised words and metadata, is AES-GCM sealed. Teaching-era plaintext files are renamed `*.unencrypted-bak` and a new ciphertext database is created. |
| **Retention policy** | Per practice: keep forever, or 3 / 12 / 36 months. Expired notes are purged at launch, and the setting says which. |
| **Real delete** | The row delete and its audit entry commit in one transaction; `VACUUM` then reclaims the freed pages so they are not left in the database file. The audit records the count and cutoff, never the content. A test reads the database file to check that the text is actually gone; a failed audit rolls the delete back rather than reporting failure after the row is gone. |
| **Sandboxed** | The app runs inside `~/Library/Containers/one.klinote.mac` with three entitlement keys: the app sandbox, the microphone, and the network client used for the note-model download. It exists because Klinote reads input it does not control with a large C++ parser — llama.cpp on a downloaded GGUF, in the `scribe-llm` helper — and the sandbox is what limits what a memory-safety bug there can reach. That is now the *only* such parser in the bundle: audio no longer goes through whisper.cpp, and speech recognition is the system's own. Verified by running it: the store opens with its existing Keychain key, and the `scribe-llm` helper spawns. |

## What is missing, and blocks real patient data

| Gap | Why it matters | Fix |
|---|---|---|
| **No access control beyond the key** | Any process running as the user can read the database once the Keychain has released the key. | Consider per-practice database files, and a review of the Keychain access policy. |
| **No export/portability story** | Clinicians have a right to their data. | Documented export format and a one-command backup. |
| **No BAA/DPA position** | Even though no data is processed by us, some practices require paperwork. | Written data-handling statement; counsel review before enterprise sales. |
| **Notarization** | Done as of 0.1.7, and for 0.1.8 via `scripts/sign-ci-build.sh` (`klinote` notary profile). Keep it in the release script; a lapse returns this gap. | [`RELEASING.md`](../engineering/RELEASING.md) |

### Upgrading an install from 0.1.x

A sandboxed build cannot read `~/Library/Application Support/Klinote` or
`~/Library/Preferences/one.klinote.mac.plist`, which is what 0.1.x used. Run
[`scripts/move-into-container.sh`](../../scripts/move-into-container.sh) once
before opening the new build: it copies the database, the models and the
settings into the container, item by item, and never overwrites anything. The
originals are left in place.

## Concierge-sprint rules

During validation we handle real
consultations, so:

1. Mint a fresh random `patient_ref` per encounter; keep the mapping in an
   encrypted volume outside this repo, and destroy it at the end of the pilot.
2. Store pilot databases outside the repository, in an encrypted volume.
3. Delete recordings and transcripts at the end of each encounter's review
   unless the clinician explicitly asks us to keep them.
4. Never paste clinical content, transcripts or notes into this repository, a
   chat tool, an issue tracker or an email thread longer than necessary to
   deliver the note.
5. Prefer transcripts over audio wherever the encounter permits it.

## Telemetry

None. No analytics, no crash reporting, no usage statistics, no "phone home on
first launch". The absence is a product feature and is enforced by
[ADR 0002](../engineering/ADR/0002-local-only-privacy-posture.md).

## Incident response

If a device holding pilot data is lost or compromised:

1. Document what was on it, in what form, and whether it was encrypted.
2. Notify affected clinicians promptly and honestly.
3. Rotate any credentials that touched the device.
4. Record the incident and the fix in this document.

## Before any enterprise or practice-level sale

- [x] Encryption at rest implemented and verified.
- [x] Retention and deletion implemented. The *policy wording* for practices —
      what to choose and why — is still to write.
- [ ] Written data-handling statement reviewed by counsel.
- [ ] Security review of the app's entitlements, update mechanism and signing.
- [ ] A clear answer to "who can see the data?" — which must be "nobody but the
      clinician".
