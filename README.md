# Hue Party 🎉

A cute little Mac app for Philips Hue lights: lava lamps, slow dusk drifts and music sync with Spotify.

## What it does

| Mode | What the lights do |
|---|---|
| **Solid** | One steady look in the colours you pick |
| **Lava** | Each light bubbles between colours and fades on its own rhythm |
| **Dusk** | A very slow night-time drift that never switches a light off |
| **Music** | Swells with the bass of whatever Spotify is playing on this Mac, even through Bluetooth speakers |

- Colour sets (Ruby, Dusk, Night light, Molten, Speakeasy, Cyberpunk, Twilight), your own colour, or the
  current Spotify album cover.
- A brightness cap that every mode respects (30% to start with).
- Give each light a job: **Dance** (moves with the music), **Glow** (stays calm) or **Off** (left dark).
  Lights with "ceiling" in their name start as Off.
- **Auto-tune** measures how late your speakers and lights are, using the Mac's microphone and camera, and
  sets the music timing for you.
- A menu bar button for switching modes without opening the window.

## Build and run

Needs macOS 14 or later, Xcode (or its command line tools), and a Hue bridge with at least one light.

```sh
./scripts/build.sh
open "build/Hue Party.app"
```

On first launch the app finds your bridge; press **Pair with bridge**, then the round button on the bridge.

## Permissions

macOS asks the first time each is needed.

| Permission | Why |
|---|---|
| Local Network | Talking to the bridge |
| Screen & System Audio Recording | Hearing Spotify's sound for Music mode. Only Spotify's audio is captured; the picture is ignored |
| Automation (Spotify) | The album cover address, for the "Album art" colours |
| Microphone and Camera | Auto-tune only |

Nothing you hear or see is recorded or saved. Everything stays on your network, apart from downloading album
covers from Spotify.

If you build without an Apple Development certificate, the app is signed ad hoc and macOS may ask for these
again after each build.

## Good to know

- Music mode reacts a little behind the beat: the app can only act after it hears a sound, and the bridge
  accepts about ten light commands a second.
- Music playing on a phone or another speaker system can't be heard; play it on the Mac.
- Effects stop when the app quits or the Mac sleeps.
- The bridge key is kept in `~/Library/Application Support/HueParty/bridge.json`, readable only by you. Revoke
  it any time in the Hue app.

## Code

- `Sources/HuePartyCore`: colours, effects, audio and timing maths, with tests (`swift test`).
- `Sources/HueParty`: the SwiftUI app, bridge client, Spotify capture and auto-tune.
- `scripts/`: app build and icon.

The earlier Python command line controller is in this repository's history.

Plus Jakarta Sans is bundled under the SIL Open Font License (`Resources/PlusJakartaSans-OFL.txt`).
