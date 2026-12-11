# Calls

Voice calls in Nabd: WebRTC audio, signalled through the relay you already run.
No second service, no account, no payment.

## What a call is

- Audio only. One microphone, one speaker, an audio track each way.
- Media travels **phone to phone** over WebRTC, encrypted with DTLS-SRTP, which
  WebRTC always does for an audio track. The relay never carries audio; a TURN
  relay, if you configure one, only forwards ciphertext it cannot read.
- Signalling is not a new channel. An offer, an answer, an ICE candidate, a
  decline and a hang-up are ordinary payloads inside the same Double Ratchet
  session as your text messages, sealed on the device and posted to the relay as
  opaque envelopes.

## The signals

Inside the ratchet, a call payload is:

```json
{ "k": "call", "c": "<chat id>", "id": "<call id>", "s": "<signal>", "d": { } }
```

| `s` | Direction | `d` |
| --- | --- | --- |
| `offer` | caller → callee | `{"sdp": "...", "turn": true|false}` |
| `answer` | callee → caller | `{"sdp": "..."}` |
| `ice` | both ways | `{"candidate": "...", "mid": "...", "line": 0}` |
| `decline` | callee → caller | `{"reason": "busy"}` (optional) |
| `hangup` | both ways | `{"reason": "hangup"|"missed"|"failed"}` |

A signal this version does not know is ignored, not fatal, so a newer peer
cannot break an older one. `turn` tells the other side whether a relay was
available on this end, which is what the call screen uses to say honestly
whether a relayed call was even possible.

## The states

| State | What is happening | Leaves on |
| --- | --- | --- |
| dialing | microphone open, offer sent | answer, decline, hang-up, 40 s timeout |
| ringing | offer received, nothing captured yet | accept, decline, caller hang-up, 40 s timeout |
| connecting | descriptions exchanged, ICE and DTLS coming up | connected, failure, 25 s timeout |
| connected | audio flowing both ways | either side hangs up |
| ended | the end screen, one call row written | the person closes it |

Nothing is captured on the callee side until the person answers: the microphone
opens on accept. On the caller side the microphone opens when the call is placed,
because ICE needs a media section to gather for.

A call that is not answered is written down as a missed call on the side that was
called and as an unanswered call on the side that called. A call that never
connected is written down as a failed call. The row is a local record on each
phone, not a message sent between them.

## Free only: STUN by default, TURN only if you run it

Calls ship with **STUN only**, because that is the only free option that exists
today without an account or a card:

- `stun:stun.cloudflare.com:3478` and `stun:stun.l.google.com:19302`, both free
  and unlimited, both verified to answer.
- Cloudflare Realtime TURN has a 1,000 GB/month free tier, but enabling Realtime
  asks for a card or PayPal. This project does not add one.
- The old public TURN credentials at `openrelay.metered.ca` are dead: a real ICE
  gatherer returns zero relay candidates on UDP :80 and TCP :443 (checked
  2026-12-11). Metered's own docs now require an account and a key.

What that costs, plainly: **two phones behind symmetric or carrier-grade NAT
cannot reach each other.** That is common on mobile data. Such a call rings, then
fails after about 25 seconds with "could not connect". Wi-Fi to Wi-Fi, and
usually Wi-Fi to mobile data, works.

If you want relayed calls, run your own TURN and put it in Settings → Calls:

```
docker compose --profile turn up -d
```

That starts `coturn` next to the relay (see `server/docker-compose.yml`), free
because it is your server. Then in the app: Settings → Calls → relay address,
username, password. The app adds it as an ICE server; the call screen then says a
relay is set instead of warning that none is.

## What is proven

| Claim | Level | Evidence |
| --- | --- | --- |
| The call state machine, both sides: dial, ring, answer, connect, mute, speaker, hang up, decline, missed, failure, one row per side | L1 | `test/call/call_controller_test.dart`, 6 cases, two controllers wired to each other with a fake microphone |
| The signalling payloads and the ICE configuration (STUN only, TURN added, several relay addresses) | L1 | `test/call/call_signals_test.dart`, 9 cases |
| A real WebRTC call connecting between two identities through the relay | L1 → L2 on the emulator run | `integration_test/call_test.dart`, run by `.github/workflows/call-emulator.yml`; the job's log carries one `NABD-CALL` line per stage |
| A call between two phones | L0 | needs two devices and a person on each end |

The emulator run is one process holding both ends. It proves the real WebRTC
stack connects, real DTLS-SRTP comes up, media crosses, and the app's own
signalling carries it through the relay. It does not prove two phones on two
networks, which is what a call between two people needs.
