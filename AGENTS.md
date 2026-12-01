# Breeze

LAN-only iOS air-conditioner app. No cloud, no MQTT. The wire protocol is Broadlink `ac_db` (typical type `0x4E2A`), not python-broadlink and not other Broadlink device types.

- `docs/PROTOCOL.md`: frames, crypto, checksums, masks, §8 vectors, discovery appendix A. If it disagrees with memory, follow it. If it is silent, stop and ask.
- `docs/REQUIREMENTS.md`: product behavior. Not a progress log.
- `Packages/BreezeCore`: protocol library. `BreezeApp` calls it and does not reimplement framing.
- `BreezeApp`: SwiftUI. Entry `BreezeApp.swift`. One `BroadlinkACSession` actor per device, shared through `ACSessionCenter`. UI state stays in the view model.

## Commands

- Core tests: `swift test --package-path Packages/BreezeCore`
- One test: `swift test --package-path Packages/BreezeCore --filter TestName`
- After any `BreezeCore` change, run the suite and do not report done until it passes.
- App project: edit `project.yml`, then from the repo root run `xcodegen generate --spec project.yml`. Do not hand-edit `project.pbxproj`. Added or removed `BreezeApp` Swift files are not compiled until that regenerate.
- Scheme is `Breeze`. Do not claim a simulator or device result without an actual `xcodebuild` or Xcode run. If only SwiftPM tests ran, say so.

## Package layout

`Packages/BreezeCore/Package.swift` sets the target `path` to `.` and `sources` to `Crypto`, `Protocol`, and `Network` only. A new source directory is not compiled until it is added there. Tests are `Tests/BreezeCoreTests`.

No third-party dependency in `BreezeCore` unless the user explicitly approves it. `Info.plist` is `BreezeApp/Info.plist` (`GENERATE_INFOPLIST_FILE` is NO). It must keep `NSLocalNetworkUsageDescription`.

## Protocol traps

Details and vectors are in `PROTOCOL.md`. These are the choices that look reasonable and are wrong:

- AES-128-CBC via CommonCrypto `CCCrypt` only, `options = 0`. Do not use CryptoKit. Zero-pad with `0x00` only when `count % 16 != 0`. Do not strip trailing `0x00` after decrypt.
- New CBC context per datagram. IV is fixed for the session; only the key changes after `0x65`.
- Outer checksum starts at `0xBEAF`, adds each byte, keeps 16 bits, little-endian. Payload checksum covers plaintext and is written at `0x34` before encryption. Packet checksum covers the finished datagram while `0x20–0x21` are still zero. It depends on count, MAC, id, and ciphertext. Do not hard-code it.
- Inner checksum (`checksum_func`, comments say CRC) is the Internet checksum, not CRC-16: big-endian 16-bit words, one end-around carry, bitwise NOT, high byte first. Do not loop the fold.
- Query plaintext is the fixed 16-byte blobs (length byte `0x0C`). Control plaintext is 32 bytes (length byte `0x19`); checksum sits at offsets 25–26, after the 23-byte block. Do not unify those length rules. Do not let the checksum overwrite state byte 22.
- Horizontal swing is inner byte 11, bits 7–5. `ac_db.get_ac_states` reading byte 10 is a bug; match the encoder.
- `ifeel` (byte 15 bit 3) is decoded only. The encoder leaves it 0.
- Ambient temperature is inner byte 15, low 5 bits, after dropping the 2-byte header. No scale and no offset. Zero means do not replace the saved value.
- Do not "fix" quirks `PROTOCOL.md` §7.4 says to reproduce.
- Config MAC is already on-wire order. Reverse only the discovery field at `0x3A–0x3F`.
- No UDP broadcast and no multicast entitlement. Discovery bytes stay in appendix A. Do not invent them.

## Session and UI

- Control and debug both take the session from `ACSessionCenter`. A second `BroadlinkACSession` for the same host, port, and MAC rotates the device key out from under the other screen.
- Debug reset calls `invalidateAuthentication()` on that actor. Do not drop the cached instance and allocate another.
- Increment `packetCount` before each send. Retry a timed-out send 2–3 times. On session failure, authenticate again with `0x65`. The Python reference does neither.
- A control write sends the full state block: read current state, then change one field.
- Temperature writes debounce 400 ms. `temperatureGeneration` increments only for temperature and is what clears `hasPendingTemperatureWrite`. `writeGeneration` increments for every control, including temperature, so an in-flight poll can be discarded. Clearing the pending-temperature flag by comparing `writeGeneration` leaves polling paused after the next non-temperature control.
- Pause status polling while a write or a pending temperature debounce is in flight.

## Changes

- Crypto, framing, the inner checksum, or `ACState` mask changes need tests in the same change: bounds, `PROTOCOL.md` §8 vectors, and encode/decode round-trips.
- Comment each binary offset and bit mask with the field name from `PROTOCOL.md`.
- Do not add app UI for behavior that `BreezeCore` does not already cover with a passing test.
- Ask before changing a protocol assumption or a package boundary.

## Commits

Commit messages are English, even when the conversation is Chinese. Use Conventional Commits:

`type(scope): imperative summary`

- Types: `feat` (user-facing behavior), `fix` (bug), `docs`, `test`, `refactor`, `chore`. Do not invent another type, and do not write a Chinese subject.
- Scope is optional and short: `core`, `app`, `protocol`, `docs`.
- Subject is imperative, lowercase, and has no trailing period. Keep it to one line. Add an English body only when the reason is not obvious from the subject.
