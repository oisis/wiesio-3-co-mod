# Protocol security: traffic encryption (T50 decision record)

Status: ACCEPTED by the owner on 2026-12-15. T51 implements it as protocol version 9. Reviewed by the
`security-auditor` on 2026-12-15; its findings are folded in. Protocol 10 (T73, 2026-12-15) adds the instance echo of
section 4, which closes the replay rows of section 1; decision 4 of section 8 records the rest of T73.

## 1. Threat model

Today (protocol 8) everything on the wire is plaintext. Two parties can read it without being a player:

- An on-path observer: the same Wi-Fi, an ISP, or a host between a player and the relay.
- The relay operator: anyone who runs the public relay or a copy of it.

Both see the session code (the header's low half and the JOIN_COOKIE's high half), every member token, and every
STATE and LOOK: positions, heading, area, mount and swim state, and equipment. Knowing the code is enough to join the
session and receive the same data from then on.

The design protects members' STATE and LOOK contents from both parties, keeps the session code out of the relay's
hands, and stops a relay from passing one member's packets off as another's. These remain out of scope, each with
its remedy where there is one:

| Not protected | Why, and the remedy |
|---|---|
| Who plays with whom, when, from which IP, and packet sizes and timing | The relay must route. It sees that an EVENT was sent, its size and timing. The target is sealed and the relay broadcasts every EVENT, but the reply pattern (the receiver's ACK some 20 ms + RTT later) reveals it. Hiding metadata would need padding and cover traffic, which costs too much for a game. |
| Denial of service: a relay that drops or delays packets, an observer that floods | Encryption cannot stop either. Rate limits (T67) and the cookie handshake stay. |
| A member spoofing its own position (cheating) | A peer always sees what other peers send. PvP rule 6 (the host decides hits) handles fairness. |
| A member claiming impossible duel hits (cheating) | The host checks each claim against its own view (reach, height, line, pace) and counts the points; a modded client gains what those checks allow. Limits per hit kind: `docs/m7-design.md`, sections 2, 8 and 9. |
| Client-to-relay signalling: JOIN, CHALLENGE, JOIN_COOKIE, PING, PONG, LEAVE and member tokens | These carry no game data. An on-path observer who sees a token can spoof a LEAVE or PING for that member (a kick), and a forged relay LEAVE hides a peer for 10 s; a forged PONG (protocol 24 carries the session's membership generations) can end a peer's membership until its next STATE (the PONG, 48 bytes, answers a 28-byte PING only to the member's own address and token, so it amplifies nothing toward a third party). Accepted (decision 4): an attacker on the path can drop the packets anyway, and one who can only inject already delays joins through the frozen JOIN frame (a forged REJECT version holds a join for up to 30 s per packet, a forged CHALLENGE). An off-path attacker does not see the token. |
| Members are not authenticated to each other | The key is shared by the session. Someone who knows the code and sees a receiver's token (tokens are plaintext) can inject a STATE under any member's id. We trust that whoever has the code is a player. Remedy: NewSession. |
| Former members | Anyone who once knew the code reads the session until NewSession. |
| No forward secrecy | Traffic captured today is readable by whoever learns the code later (an ini file, a screenshot, a chat). Remedy: NewSession. |
| Replay of a recording made before the receiver's membership | Closed in protocol 10 (T73): a new instance binds only when its STATE echoes the receiver's own instance (section 4), which is random per membership, so a recording of an earlier day, or of an earlier membership of the receiver, never binds and never displaces a present or silent member. Left: an injected old stream can take the slot's candidate and so delay the binding of a real new member (denial of service), and a 4-byte prefix matches by chance with probability 2^-32 per try, which an attacker cannot choose. |
| Replay during the receiver's current membership | A stream recorded after it began echoes the receiver's current instance. Its counters are already accepted while the real member is there; once it has left (its instance stays bound, LEAVE retires nothing) or been replaced (retired; the receiver remembers the last 256 replaced instances), the replay is dropped. Left: a relay that held back the newest packets of a member can deliver them after its LEAVE with a newer generation, which shows the member's real recent moves once more, and the same holds for the first packets of a member the receiver never bound, held back and delivered late; a relay that held back a whole membership the receiver never saw and plays it later is the denial of service of the row above. A re-join through the options page always draws a new instance, even when the relay hands back the same token. |
| Offline guessing of a code by someone who captured traffic or a routing id | See 2. |
| An open world's code (protocol 28, M9) | Owner decision 2026-12-18, ACCEPTED: a session its host opens publishes its code in plaintext (OPEN) to the relay, to anyone on the path and to every player who lists the worlds. They can read and join it until New session, also after it is closed to the list. Remedy: open a world only to people you would give the code to; New session. Section 4a. |
| Strangers in an open world | A stranger who joins an open world is a full member under the trust model above, with every accepted member capability (forged STATE under another id, unsolicited gold, nest blows that reach saves, and as world authority MOBHITs and QUEST notices). There is no kick. Remedy: New session. Section 4a. |
| Listing impersonation | The relay does not bind the code in an OPEN to the opener's session (it links no crypto), and a tag is 16 bits of the code, which an opener chooses freely. A member can list a code whose tag and area copy a real open world, with its own session's player count; a joiner cannot tell the two entries apart and lands in the impostor's world. A stranger who joined an open world can also send its own code from there, and the session's entry shows whichever opener comes first in the relay's table; and anyone who knows a closed session's code (a former member) can join it and list it. A relay-side check (the routing id derived from the code equals the opener's session) would stop the last two, not a chosen tag; the relay links no crypto, so it is not made. Remedy: join only worlds you were told about; the README warns. Section 4a. |
| Voice metadata and reach (protocol 29, M9) | The relay and an on-path observer learn who talks, when and for how long (sizes are constant, the content is sealed). Every member receives all voice of the session: distance is only a playback gain on the receiver, not a filter on the sender or the relay. A code holder can inject VOICE under another member's id, as with a STATE (members are not authenticated to each other, existing accepted limit). A stranger who joins an open world (4a) hears every member's voice from then on; open mic shows its notice again at every session change. A mute holds a player id, not a person: a muted member who leaves and joins again (a new membership in the slot) is no longer muted. |
| Shared quest experience (protocol 30, M11) | The world authority can claim any reward name the member's game knows, at any time, so a modded authority can give members experience for quests they never did with it. Each member's own game takes the amount from its own reward definitions, gives only experience (no gold, items or achievements), at most once per reward name per save, only near the authority after 60 s together in the last 10 minutes, and stops at two levels above the level of its first join in the game run. A member can turn it off (SharedXP). The saves are copied before the first grant. A reward is sent once: a member whose stream is full (32 events unacknowledged) misses it. Section 4c. |
| Giving items (protocol 31, M12) | What arrives is the giver's word, as with gold: a modified client can give a willing or unwilling partner any item its game knows, with any crafted abilities from the game's own list (up to 16 names, 255 in all) and any durability, one gift after another (there is no rate limit and receiving cannot be turned off, as with gold). Each receiver's own game builds the item from its own definitions and rolls the values inside each ability's range. A gift and its refund (30 s without the receiver, or a changed stream key) can both happen when a stream changes between the receiver's add and the GOT reaching the giver (the gold window: a copy). Every pass between players, and every refund, rolls the values again inside the same ranges. Section 4d. |
| Fast travel offers and map marks (protocol 32, M13) | A code holder can send any member a FASTTRAVEL offer or a PING for any position inside the protocol's bounds, as with a STATE: a modified client can claim a fast travel it never made or mark any spot. An offer does nothing until the member turns on Follow, which runs the same gated travel as Travel to a player (M10: refused in combat, on a horse or boat, swimming, in a scene or a duel, where the game blocks fast travel, to a world travel cannot reach; safe spot or undo) and writes no save. Follow takes the newest live offer, so another member (or a code holder under any id) can replace the target just before the member turns Follow on; that is no more than a forged STATE already does to Travel to a player. A ping is drawn on the world map for 2 minutes, one per sender, and shown as a notice; our code never adds it as a user pin and nothing of it is saved. The relay's EVENT limit bounds the rate; the receiver shows at most one offer notice and one mark notice per sender every 3 s and drops a sender's entries when its membership changes. Turning Share map marks off also ignores incoming marks; offers cannot be turned off (as gold and items). Section 4e. |
| Opus decoder input (protocol 29, M9) | Only VOICE bodies that passed the MAC reach `opus_decode`, so only code holders can feed it, with at most 160 bytes per frame. libopus is built with `ENABLE_HARDENING` (the upstream default): an internal decoder assert aborts witcher3.exe instead of corrupting memory, so a decoder bug reachable from a malicious member would end every listener's game. Owner decision 2026-12-18, ACCEPTED: an abort over silent corruption. The decode call is fuzzed in `client/voice_test.c` (random, bit-flipped, every TOC byte, truncated packets). |

## 2. Key source

The session code is the only secret the players already share, and the Co-op options enter it as 16 hex digits
(T60). A second secret in the ini file would add a setup step for every player and a way to get it wrong. Decision:
derive all key material from the 64-bit session code, with domain separation:

```
code8   = the session code, u64 little-endian (8 bytes)
key     = crypto_blake2b_keyed(hash_size = 32, key = code8, message = "w3c-coop v9 key")
routing = bytes 0..7 of crypto_blake2b_keyed(hash_size = 32, key = code8, message = "w3c-coop v9 routing"),
          read as u64 little-endian: its low half (bytes 0..3) goes in the header, its high half in JOIN_COOKIE
```

`hash_size` is 32 in both: a BLAKE2b with `hash_size = 8` gives a different value. Known-answer vectors are computed
independently with Python's `hashlib.blake2b(message, key = code8, digest_size = 32)`.

Strength. 64 bits hold only for a code drawn by NewSession (BCryptGenRandom). A code typed by hand can be much
weaker; the README says so. Every code used with protocol 8 went over the wire in plaintext, and v8 logs hold its top
16 bits, so v8 codes count as known: the v9 release notes tell players to draw a new code (NewSession) after the
update. The cheapest oracle for guessing is the routing id, one BLAKE2b compression per guess. A GPU does on the order
of 10^10 a second, so 2^63 guesses on average take about 30 years on one GPU and weeks on a large cluster. A routing id
does not pin the code down uniquely (about one other code matches on average), but one sealed packet confirms a
guess. That is acceptable for game positions, and NewSession resets the clock. A slow KDF such as Argon2 would raise
the cost per guess; it also delays every join and every NewSession on slow machines. Decision: no slow KDF in v9.

Session password (M14). The launcher can derive the code from a password, so players need not type 16 hex digits:
`code = u64 little-endian of crypto_argon2(hash_size = 8, Argon2id, 65536 blocks (64 MiB), 3 passes, 1 lane,
password = the UTF-8 bytes with leading and trailing ASCII whitespace removed, salt = "witcher3-coop session v1")`,
0 mapped to 1 (launcher/core.c, `core_password_code`; known-answer vectors: RFC 9106 §5.3 for the primitive and our
own vector in launcher/core_test.c). The salt is fixed because every player must derive the same code from the same
password; it only separates this use from other Argon2 uses. The plugin, the protocol and the relay do not change: the
launcher writes `session=` into witcher3-coop.ini and never stores or logs the password. Strength now rests on the
password: the routing id still confirms a guess offline, but each guess costs one Argon2id run with 64 MiB (0.11 s on
one Zen 5 core; on a GPU memory bandwidth limits it to roughly hundreds to a few thousand guesses a second, an
estimate, not measured). The length is the player's choice (owner, 2026-12-19: any password of 1 to 128 bytes, a game
session is no bank account): a short one falls to an offline search against the routing id in seconds to hours. **Random password**
draws 6 of 256 words with the system CSPRNG (BCryptGenRandom, getrandom): 48 bits. The salt is fixed and the space of
random passwords is known, so an attacker who sees many routing ids (the relay operator) attacks them all at once:
with N sessions the first hit needs about 2^48 / N guesses (N = 1000: on the order of 10^11, years on one GPU at
1000 a second, weeks on a rented cluster of a few hundred), and a table of all 2^48 codes is thousands of GPU-years.
With 5 words (40 bits) that table was about 35 GPU-years, within reach of a cluster, which is why the launcher uses 6.
A password a person makes up, such as a phrase or a name with a year, can be far weaker and fall to a dictionary in
hours. The plugin log and the launcher's report carry the top 16 bits of the routing id (`session=xxxx...`, kept so
two players can compare sessions); for such a password that is an offline filter that leaves about one dictionary
word in 65536 to try against the relay with JOIN. howto says to prefer Random password, share it privately and not to
post logs publicly. A per-group random salt would stop the shared table but needs a second value to share; the code
digits remain for players who want the full 64 bits.

Session password typed in the game (M15). The plugin derives the code with the same function as the launcher (`shared/password.h`)
and joins it; the protocol and the relay do not change. While the player types, the plugin's window procedure keeps
the text in one static buffer (the UTF-8 bytes, and the code points the script draws). Enter hands it to a hashing
thread, which copies the bytes, wipes the buffer, wipes its copy after the hash and joins the code; Esc, a failure and
the next start wipe the buffer too. No log line of a normal game holds the text or its length (the test scenario
`pw_input` logs the typed length of its fixed test password when it fails). The script reads the characters through
`W3C_PwChar` to build the on-screen message, again every 0.1 s while typing, and drops it when typing ends; the engine
does not wipe script strings, and the HUD keeps its own copy of the message, so the text can stay in the game's memory
until the space is reused. The message shows the password on the screen, so a stream or a recording shows it too. On
Steam Big Picture or a Steam Deck the text may come from Steam's text input, which runs in Steam's own process; the
plugin copies it into a stack buffer and the typing buffer and wipes the stack copy at once. Only the one dismissed
callback after our own request counts, so another text input of the game cannot become the password. The password never goes on the wire
and is never written to the ini or the settings: only the joined code is, as with New session.

`key` lives in the plugin's memory only and is never logged. It is wiped with `crypto_wipe` on leave and on a code
change. The wipe is cheap and protects little, since the code the key comes from stays in memory (the network
thread, the config, the options page).

## 3. What the relay reads

The relay routes by `routing` in place of the session code: the same 64 bits in the same places as today. The relay
never sees the code or the key. It still sees and writes:

- the header (magic, protocol and mod version, type, player id, routing id, seq);
- JOIN, CHALLENGE, JOIN_COOKIE, JOIN_ACK, JOIN_REJECT, PING, PONG and LEAVE, which are unchanged and unencrypted;
- the plaintext trailer of STATE and LOOK: the membership generation it stamps and the member token it checks and
  replaces.

The sealed part of a STATE or LOOK goes through the relay byte for byte. The relay forwards it, counts it against the
rate limit (T67), and checks only its length: field validation (finite floats, speed not negative, time of day at most
`W3C_DAY_SECONDS`, LOOK slot, printable ASCII then zero bytes) moves from `w3c_decode` to the client, after
decryption.

Someone who learns a routing id but not the code can join the relay session and occupy a slot (up to five members,
`--max-per-ip`). Its packets fail authentication at every member and are dropped. Members receive nothing from it, and
it can read nothing.

## 4. AEAD, nonces and replay

Cipher: XChaCha20-Poly1305 (`crypto_aead_lock` / `crypto_aead_unlock`), key 32 bytes, nonce 24 bytes, MAC 16 bytes.

Each STATE, LOOK, MOBS and EVENT body is sealed by its sender:

```
nonce (24)   = instance (16) || counter (8, u64 little-endian)
instance     = 16 random bytes, new for every member token (see below)
counter      = 1, 2, 3, ... per instance, one sequence shared by STATE, LOOK, MOBS and EVENT, never reused; a receiver keeps
               the highest counter it accepted per type (EVENT has its own slot and never binds an instance), so a reordered MOBS of another slot can be dropped until the
               next round (200 ms with 4 packs, as LOOK)
ad           = protocol version (u16) || type (u8) || sender's player id (u8) || routing id (u64)
sealed       = nonce (24) || ciphertext (body) || mac (16)
```

Instance lifetime. The instance and its counter belong to the member token of the JOIN_ACK. A new token (a new
membership) means a new instance and a counter from 1. A repeated ACK with the same token, which the relay sends when
a client re-joins within its 10 s timeout after losing PONGs for 5 s, keeps the instance and the counter running.
Without that, peers pinned to the old instance would drop the member after a short network hiccup.

Randomness. The instance comes from BCryptGenRandom (plugin) or getrandom (fakeclient), with no fallback: a
predictable or repeated instance reuses nonces, which leaks the XOR of plaintexts and lets an attacker forge MACs. If
the random source fails, the plugin logs it and does not join (as `net_new_session` does today), and the fakeclient
exits.

Player id in the AD. The sender knows its id from JOIN_ACK, and the relay stamps the same value into the header of
every packet it forwards. The receiver uses the header's id in the AD, so a relay that relabels member A's packets
with B's id fails the MAC. The generation is not in the AD: the sender does not know it (clients send 0, the relay
stamps it). Neither is the token, which the relay replaces for every recipient.

Receiver state, per instance (not per player id and generation):

- An instance is bound to the slot (player id) of its first authenticated packet. A packet whose instance is bound to
  another slot, or is on the retired list, is dropped. A slot's instance is retired when another instance takes the
  slot; the list keeps the last 256 per session (16 before T73: forced re-joins could push an instance out and let its recording back). While the slot's instance has a packet accepted within the peer
  timeout (10 s), another instance takes the slot only with a newer membership generation than the one it was bound
  with, so a delayed packet of an earlier occupant cannot displace it, also after a LEAVE. Taking the slot ends the
  old member's presence and look.
- Neither a LEAVE nor a timeout retires an instance. A LEAVE is not authenticated: if it retired the instance, one
  spoofed LEAVE would lock a member out for its whole membership, where v8 hid it for 10 s (the LEAVE mark). A late
  LEAVE of the previous occupant would do the same to its successor. A timeout would lock out a member back from a
  loading screen longer than 10 s, which sends PINGs but no STATE. The instance and its counters stay, so a replay is
  still dropped.
- The highest accepted counter is kept per instance and per type: STATE is latest-wins, and LOOK is latest-wins per
  member, so no sliding window is needed and a LOOK overtaken by a later STATE still counts. A packet whose counter is
  not higher than the highest of its type is dropped.
- Ordering uses the counter, not the unauthenticated header seq: `on_state` orders by it, and the scripts get its low
  32 bits where they get `net_peer_seq` today.

Freshness: the instance echo (protocol 10, T73). Each STATE body carries `echo[5]`: for player ids 1..5, the
first 4 bytes (a u32) of the instance of the latest authenticated STATE the sender received from that slot (its
candidate), 0 for none and for its own slot. A receiver binds a new instance to a slot only from a STATE whose echo for
the receiver's slot equals the first 4 bytes of the receiver's own current instance (`own_echo`). That instance is
random and new for every member token, so only a peer that heard this membership can echo it: a recording made before
it never binds. No clock is needed, and a player's wrong clock cannot hide anyone. Both sides record each other's
candidate before either binds, so a mutual start costs one STATE. A LOOK never binds; it is dropped until its
instance is bound. A candidate that authenticates but does not echo us for 10 s is logged once (it does not hear us,
or it is a replay).

Check order, cheapest first, and state changes only after a good MAC:

1. length, routing id, the recipient's own token, player id in range;
2. instance retired or bound to another slot, a LOOK of an instance that is not the slot's bound one, counter not
   higher than the last of its type, a new instance while the bound one was heard within 10 s without a newer
   generation;
3. `crypto_aead_unlock`;
4. validate the body fields;
5. a STATE records its instance as the slot's candidate (the only change before the next step);
6. a new instance needs our echo, or the packet is dropped;
7. only now: bind the instance, store the counter, refresh last-heard.

A forged packet therefore cannot change any state, and an authentic but stale one changes only the candidate. A forged
counter of 2^64 − 1 that failed the MAC cannot lock a sender out.

Packet sizes (payload after the 20-byte header):

| Type | v8 | v9 | v10 | Layout v10 |
|---|---|---|---|---|
| STATE | 48 | 88 | 108 | sealed: nonce 24, body 56 (x, y, z, yaw, speed, area, flags (v17: bit 3 down, bits 8..15 health % + 1; v18: bits 16..19 action kind, 20..27 action counter; v20: bit 4 in a scene), time, weather, echo 5 × u32), mac 16; then u32 generation, u64 token |
| LOOK | 64 | 104 | 104 | sealed: nonce 24, body 52 (slot, name 48, 3 zero bytes), mac 16; then u32 generation, u64 token |
| MOBS | – | – | 284 (v14..v20; 252 v11..v13) | sealed: nonce 24, body 232 (u32 encounter, u8 slot 0..3, u8 count 1..8, u16 0, 8 records of 28 bytes: u16 id, u8 template, u8 hp, f32 x, y, z, yaw, speed, u8 state bits (knockdown, burning, bleeding, poison; unknown bits refused), 3 zero bytes; records past count all zero), mac 16; then u32 generation, u64 token |
| EVENT | – | – | 120 (v30; 80 v12..v29) | sealed: nonce 24, body 68 (u8 to, u8 kind, u16 0, u32 echo, u32 seq, u32 ack, 3 × u32 arg, v30: 40 byte name, zero except kind 8 REWARD: 1..40 of [A-Za-z0-9_] and v31 kind 9 ITEM GIVE and PART: 1..40 of [A-Za-z0-9_ ] not starting with a space, then zeros; v19: kind 5 QUEST; v23: kind 7 GOLD; v30: kind 8 REWARD; v31: kind 9 ITEM; v32: kind 10 PING, kind 11 FASTTRAVEL, no name), mac 16; then u32 generation, u64 token |
| VOICE | – | – | 216 (v29) | sealed: nonce 24, body 164 (u16 frame seq, u16 Opus length 1..160, 160 bytes of Opus data, zero after the length; fixed size, so the relay learns nothing from packet sizes), mac 16; then u32 generation, u64 token. 236 bytes with the header, 25 a second while a member talks. Own relay bucket (30 a second). |

At 20 STATE and 5 LOOK a second per member, v9 added about 1 KB/s per member per peer and the echo 0.4 KB/s more.
Protocol 11 added MOBS (Sprint 33): one MOBS per 50 ms per member, the packs it owns in turn, which made W3C_MAX_PACKET
272. The KDF labels keep their "v9" text: they are labels, not a version check (the AD carries the
protocol version).
Decryption costs little: the client's socket is connected to the relay only, the token is checked before the unlock,
and the relay forwards at most 60 STATE, LOOK and MOBS a second per member (T67, raised for MOBS), so a client decrypts at
most about 300 packets a second of those. EVENTs have a bucket of their own, 60 a second per member (a client sends at
most 50); every member gets every EVENT and opens it before it reads `to`, so up to 4 senders add at most 240 more a second.

MOBS trust. Any member can send MOBS; only the scripts decide whose they use: the world authority's (the lowest player
id whose STATE carries a time of day, `scripts/w3c_world.ws`). A member can claim that role as it can claim the clock
today, so MOBS is display state only: hits and damage are decided by the host in M4. The scripts spawn only known
template codes and only within 120 m of the player.

EVENT trust and streams. An EVENT carries a reliable, ordered stream between two members (shared/reliable.h): `to`, a
per-pair `seq` and a cumulative `ack`. The stream is identified by the pair (the receiver's instance prefix, the
sender's instance prefix): `echo` in the body is the receiver's prefix as the sender has it bound, and the receiver
drops an EVENT unless `echo` is its own, so a seq and an ack belong to exactly one pair of instances. A change of
either instance restarts both streams with that peer and drops the events in flight (counted, logged by the plugin). So
delivery is exactly once and in order within one pair of memberships, and at most once across them. The relay can
delay, drop or duplicate an EVENT but cannot forge one (it has no key) or replay one into a new membership (the echo no
longer matches). Withholding acks only makes the sender retransmit, at most 50 packets a second (the pace, one EVENT
packet per 20 ms for all peers, not the window, sets the rate; the relay sends each to every member). A full window of 32
takes 640 ms to go out once, longer than the 300 ms RTO, so a burst that fills it sees its oldest events resent before
the last go out: more delay, not more load. A full receive ring
stops acknowledging (backpressure, the sender retransmits). A HIT is a request: the authority's scripts validate it
(T106, rule 6: the host decides hits). Members are still not authenticated to each other (section 1). The counter of
EVENT is latest-wins like the others, so an EVENT the network reorders behind a later one is dropped and comes back
by retransmission (one RTO, 300 ms); the receive window of shared/reliable.h then only fills holes left by losses. The
delivered events of all senders share one ring of 32: the reader (the scripts) must empty it every tick, or one sender
holds back the others.

HIT checks and limits (`scripts/w3c_mob.ws`, T106). The host applies a HIT only if all hold, else it logs the reason and
drops it: we are the authority, in a world and in the session (`not-authority`); the sender is still a member with a state
(`absent`: a member that left keeps its stream, its late events must not act); the damage is at least 1 (`damage`: an
honest client never sends less, and a 0 would still start a hit reaction); the encounter is one of our packs
(`unknown-pack`); the mob id is a live monster of that pack that the player may attack (`unknown-mob`; a quest can make a monster
unattackable, `isAttackableByPlayer`, which vanilla checks only for a player attacker); the sender's last state is in our area and its position within 30 m
(2D) of the monster (`reach`: melee ~3 m, plus the sender's puppet here trailing up to ~5 m, plus crossbow and signs; a
bound against a client hitting from across the map, not a hit test). The damage is the client's claim: it is clamped to
the monster's maximum health (never refused, an overkill is legitimate), so one HIT kills at most one monster. The rate
is the relay's EVENT bucket (60 a second per member, burst 120); the log lines of applied and refused HITs are
rate-limited (the first three, then one per 5 s), the counters are not. The reach uses the position the sender claims in
its STATE, so a modified client passes it; it stops an honest client's stale or misrouted HIT.

Known limit, accepted for PvE co-op: because the damage is clamped to the maximum health and not to what the sender's
weapon can do, a modified client can kill any monster of the pack with one HIT, up to 60 a second through the relay's
bucket. PvP needs a host-side cap, for example damage the host computes from the attacker's weapon and stats.

EFFECT (kind 2, protocol 13, T110). A member's hit that carries an effect (Aard's knockdown, Igni's burning) sends one
EFFECT per effect that passes the game's roll on the sender's puppet (the sign's power against the monster's resistance,
or the effect's apply chance; a failed Aard is a stagger, as in vanilla): mob id, encounter, a code from `enum w3c_effect` (knockdown, burning, bleeding, poison, stagger). The
plugin refuses any other code on both ends (`w3c_event_valid`), so a v12 peer, which would drop the unknown kind and stall
the stream behind it, cannot join a v13 session (the protocol version is the check). The host runs the HIT checks above
except the damage one, refuses a code it cannot map (`effect`, unreachable through the plugin), and puts the game's
default effect of that type on its monster, with the sender's puppet as the creator, NULL without one (the default strength does not
depend on the creator, `docs/re/witcherscript-api.md`). It shares the HIT's EVENT bucket and its refusal log; applied
EFFECTs have their own rate-limited log line. The host applies one
effect of a kind per monster per 3 s, from all members together (T121, refusal `cooldown`; knockdown and stagger
count as one kind, a denied effect does not count), so a modified client gets at most one knockdown on a monster every 3 s instead of up to 60 a second; whether
the monster gets up in between depends on the knockdown's length, not verified. Known limit, accepted for PvE co-op: it can still put each effect on every 3 s regardless of
its roll; PvP needs the roll on the host (the chance on the wire). Since protocol 14
(T116) the authority's MOBS carries what its monster has on it as state bits, and a client puts the same effect on its
puppet while the bit is set (the puppet's wrap swallows the burning's damage). A forged bit only changes how a puppet
looks on the receivers' screens; only members can send MOBS, and receivers use the world authority's. A modified
authority toggling the bits with every MOBS (up to 60 a second, the relay's shared STATE/LOOK/MOBS bucket, 8 records
each) costs the receivers effect calls and a log line per change, nothing in their game state. The largest packet is a full MOBS, 304 bytes since v14 (`W3C_MAX_PACKET`). Known limit: a sender keeps at most 32 unacknowledged events per peer (`W3C_REL_WINDOW`, a sweep
over a pack of 8 with a HIT and 3 EFFECTs each). A burst past that (fast hits with effects while acks are slow or lost)
is not queued: the script drops the HIT or EFFECT,
counts it and logs `W3C mob hit refused by the plugin, <n> dropped` (once per 5 s), so lost damage shows in the log.

NEST (kind 3, protocol 15, T128/T129): a blown monster nest, its one argument the hash of the nest's linked encounter (not
0; the other two are 0, `w3c_event_valid`). A member sends it to the world authority when its player blew the nest; the
authority sends its own, and each one it accepts, to every other member. The authority takes it only from a member
present in its own area and looks for the nest within 50 m of that member's last STATE (`FindGameplayEntitiesInSphere`;
the bomb goes off ~4 s after the player can run again), so an honest member far from the nest cannot blow it, and a flood
costs a 50 m search per event within the EVENT bucket;
otherwise `reach` or `unknown-nest`. A nest already blown is refused (`blown`), so a NEST is acted on once. A member takes
it only from the world authority (`not-authority`), not while it has no world (`loading`), and looks for the nest within 4000 m of its player (the nests found are kept for a
second, so a flood costs one wide search a second). Blowing a nest for a NEST runs the vanilla explosion (with the no-save lock the player's bomb takes)
without the player's animation and without its XP: only the player who set the bomb gets the nest's XP. Refusals are
logged as HIT refusals (`W3C nest refused <reason> <hash> from <id>, <n> refused`: the first three, the first of each
reason, then once per 5 s); an honest peer sends at most one per blown nest. Known limit, accepted for PvE co-op: the member's position is its own STATE, so a modified
client can claim it stands at any nest and blow it for the whole session (in each game the nest's saved state, its quest
facts and the destroyed-nests statistic change as for a real blow, with no XP), and a member whose game has not loaded
the nest keeps it intact. A NEST the reliable window has no room for is kept and sent again every frame until queued
or its member leaves. A pack of a blown nest taken over from the authority leaves the nest's encounter off when it is
released or saved.

**MOBHIT (EVENT kind 4, protocol 16, T134).** Rule 6: the authority decides a monster's hit on a member, never the
member. Every frame the authority checks each monster of its packs: alive, within 2.5 m of a member's last STATE in its
area and facing it (60°), at most one MOBHIT per monster per 2.5 s, to one member; the damage is what the monster's
weapon deals before armour. A monster within 15 m of a member and 3 m nearer it than the authority's player is taken
off its AI and driven at that member (T134b); it turns to another member only one 2 m nearer, and gets its AI back
when no member is within 20 m, the authority's player comes within 1 m of the member's distance, it dies, its pack
is no longer the authority's, or a save starts. A monster stays in either state at least 2 s, so a STATE that jumps
about cannot toggle its AI every frame; chase lines are logged the first ten, then once per 5 s. The member takes a
MOBHIT only from the world authority (`not-authority`, also while it is the authority itself), for a live puppet it
has of that pack and id (`unknown-mob`), with damage at least 1 (`damage`), at most one per puppet per 2 s
(`cooldown`: faster ones would keep it in a hit reaction), and applies it to its player through the vanilla damage
pipeline (its armour, its Quen). Refusals are logged as HIT refusals (`W3C mobhit refused <reason> from <id>, <n>
refused`: the first three, the first of each reason, then once per 5 s). Known limits: a modified authority can hurt
a member at will, up to the damage field, as it can by running the monsters at all (PvE; a cap would not change
that); a member's parry and dodge are not consulted (PvP will need the victim's checks, section 4.2 of
docs/re/witcherscript-api.md); a MOBHIT the reliable window has no room for is dropped (the monster's next swing comes
2.5 s later). The chase and the hits follow the position a member reports in its STATE: a modified member can dodge
every MOBHIT, or pull a monster off the authority's player (up to 20 m from where the member claims to be), as
section 1 accepts for spoofed positions; the authority's player gets it back by stepping near.

**Health and down in STATE (protocol 17, T138, T139).** Each player reports only its own health (flags bits 8..15,
percent + 1; 0 or above 101 = unknown) and whether it is knocked out (`W3C_STATE_DOWN`), as it reports its own
position. A receiver only keeps it per peer (the player puppet has no health stat and no damage path), and no one
decides a hit, a death or a revive from it. Rule 6 is unchanged:
the authority decides monsters' hits on members (MOBHIT), each player's own game applies them and decides its own
knock-out. A modified client can report any health or none, as it can any position (section 1).

**Actions in STATE (protocol 18, T123, T124).** Each player reports the kind of its own last combat action (flags bits
16..19: sword, sign, throw or shot) and a counter that changes with each (bits 20..27). A receiver only plays an
animation on that player's puppet when the counter changes, at most one per 0.4 s per puppet, and not while the puppet
rides, swims, sails or is knocked out. Nothing decides a hit from it: hits stay HIT and MOBHIT EVENTs (rule 6). A
modified client can make its puppet swing, cast or throw at that rate on the others' screens, as it can walk anywhere.

**A drawn sword, in STATE (protocol 33, 83e).** Each player reports whether its steel (`W3C_STATE_STEEL`, bit 5) or
silver (`W3C_STATE_SILVER`, bit 6) sword is in hand. A receiver puts that sword of the player's look in the puppet's hand
(the other on its back), at most once a second per puppet. Nothing decides a hit from it (rule 6): a puppet's swing with
a sword in hand reaches our `ProcessAction` wrap, which drops its damage as before. A modified client can show its puppet
with a sword drawn when it has none, or both bits at once (read as steel).

**In a scene, in STATE (protocol 20, T168).** Each player reports whether it is in a dialog or cutscene
(`W3C_STATE_SCENE`, flags bit 4), as it reports its own position. A receiver only shows "Player N is talking to <NPC>"
when the bit comes on, at most once per 10 s per player; the NPC is the one with an interaction scene nearest to that
player's position in the receiver's own world (within 4 m, same area; otherwise "is in a conversation"), queued behind
other notices. The search and the `scene on` / `scene off` log lines come only with a notice, so a peer flipping the bit
on every STATE costs one search and two lines per 10 s. Nothing in the receiver's game, quests or scenes changes (T166,
`docs/m6-design.md` 2a). A modified client can claim a talk it is not in, as it can any position (section 1): a notice
every 10 s.

**QUEST (EVENT kind 5, protocol 19, T164).** The world authority's journal changes go to every member as (quest title
string id, objective title string id or 0, status 1..3); `w3c_event_valid` drops other values. A member shows it as a
notice only when it comes from the world authority (`not-authority`, also while it is the authority itself) and both
ids have a localized string in its game (`unknown-title`); refusals and shown notices are logged the first three, then
once per 5 s. The authority sends no QUEST for an objective without a title (it would read as the quest's status).
Notices are queued (a new quest comes as the quest and its first objective in one frame), at most 4 in 5 s; later
ones replace the one shown, so a flood cannot grow the queue. A QUEST that arrives before the authority's first STATE
with its world (right after a join or a lead change) is refused as `not-authority`: that notice is lost. The one
QUEST the authority sends a member on its own (its tracked quest when the member comes or the authority changes,
T170) waits for that reason until the member has been there 3 s and the authority has led 12 s out of loading
screens (longer than the plugin's 10 s peer timeout, so no member still sees a departed host), and not while a lower
player is only quiet. It is sent once per membership (a loading screen is not leaving; a re-join is a new one), so a
member provokes another only by re-joining, each costing a handshake. A member
never writes it into its journal, its facts or its save (`docs/m6-design.md`, `docs/re/witcherscript-api.md` 6.2a), and
nothing else reads it. Known limits: a modified authority can show any of the game's localized strings in a member's
notices, as often as EVENTs go (one every 20 ms); a QUEST the reliable window has no room for is dropped (a notice is
lost, nothing else).

**GOLD (EVENT kind 7, protocol 23).** A player gives gold to another: GIVE (transfer id, amount) goes from the giver to
the receiver, GOT (same id, amount) comes back once the receiver has the gold. `w3c_event_valid` takes only op 1..2, an
id 1..INT32_MAX and an amount 1..5000. The EVENT channel is exactly-once and ordered within a membership pair, so
one GIVE is applied once. A new pair never replays an old one: the stream is keyed by the giver's own echo and the
peer's instance, and a key change drops what was in flight. The giver takes the gold only after the GIVE is queued and
refunds it when that stream key changes or the receiver has not been a member of the session (seen and not left; the
relay's LEAVE ends it) for 30 s, never on STATE silence alone (STATEs stop in a menu), so a lost GIVE returns the gold
and never destroys it. The receiver keeps one entry per sender and drops it only when the giver's stream key changes. The stream key is captured
with the event when it is popped (`W3C_EventField(4)`); GOT is queued only on the gift's own stream
(`W3C_SendEventOn`: the key is compared with the GIVE's atomically with the queue, else not queued and no gold) and the giver when GOT is accepted. The relay's LEAVE is one
unacknowledged packet; if it is lost, the PONG's membership generations end the receiver's membership in our view within about 1-2 s after the relay drops
it (its generation is not listed, and it was last heard strictly before the PING that PONG answers; it gets the same left mark as on a LEAVE), and the 30 s rule counts from then.
The accepted window: when the receiver applied a GIVE and the stream changed before the GOT reached the giver (about
one round trip), the giver refunds a gift that was also delivered, so the gold exists twice. That is a refund instead
of a loss; a long outage that ends in a re-join, and an on-path attacker that forges LEAVEs, can do the same
(docs/m5-design.md 3a). Two players who agree can do the same with a save, and nothing here prevents it. The amount
and the id are the sender's word: a modified client can send any amount up to the limit that the giver never had, .
There is no consent: a member can send unwanted gold to anyone; one pending gift per sender and 5000 per gift bound
it. The receiver drops an amount that would overflow its gold. The game's own gold of the giver is not touched by the
receiver's side. The relay
reads nothing of it: it forwards a sealed EVENT it cannot open.

**Bombs in duels (protocol 26, T213 to T215).** A bomb hit is a duel claim (EVENT kind 6, op 6) with the sign 5..10 in
bits 8.. of arg 3; `w3c_event_valid` takes signs 0..10. Known limits: a modified client can claim a bomb hit anywhere
within about 32 m of its STATE (the host's cap of 25 m throw, 5 m blast and 2 m of movement, so practically the whole
duel), once a second (the gap it shares with signs), without having a bomb, and with the bomb type of its choice. The
host sees only that the attacker noted an action of kind 3 within the last 4 s (2 s for signs). It is bounded by that pace,
by the 3 s cooldown per effect group on the victim and by the ten points a knock-out takes (about 10 s at the earliest).
The check is weaker than for signs, whose reach is at most 8 m, under the same trust model: a member's claims are
checked for possibility, not proven.

**Crossbow bolts in duels (protocol 27, T227).** A bolt hit is a duel claim with the sign 11; `w3c_event_valid` takes
signs 0..11. The same limits as bombs: within 32 m of the attacker's STATE (the bombs' cap, which an Explosive Bolt's blast needs),
under the same 1 s gap and the action of kind 3 within 4 s, which the host cannot tell from a bomb throw. A bolt has no
effect on the victim, so only the ten points bound it.

## 4a. Open worlds (protocol 28, M9)

Status: owner decision 2026-12-18, ACCEPTED, with the design `docs/tickets/m9-open-worlds.md` (local) and its critique.

What an open world publishes. A host turns on **Open world** in the Co-op options. While its player is the host and the
session's code is the very one it opened (the plugin latches it, below), each PING is followed by an OPEN: the 64-bit
session code in plaintext, the area code and the member token. The relay keeps the entry for 3 s after the last OPEN and
drops it at once when the member leaves or times out. Anyone with the same protocol and mod version sends a LIST and gets
one WORLDS page of at most 4 entries: code, area, player count. A joiner derives the key and the routing id from the code
as for a typed code.

What that gives away, for open worlds only:
- The relay operator, anyone on the path and everyone who listed the world learn its code. They can read the session's
  traffic, including traffic recorded earlier (no forward secrecy), and join it, until New session. Closing the world
  only takes it off the list.
- A stranger who joins is a full member (section 1, "Members are not authenticated to each other"): every member limit
  accepted in this document applies to it, nest blows that change saved state and gold included, and as the world
  authority (the lowest id with a time of day, for example after the host leaves) MOBHITs and QUEST notices. There is
  no kick: New session is the remedy, after which friends need the new code.
- Listing impersonation: the relay does not check that an OPEN's code belongs to the opener's session, and a tag is the
  code's top 16 bits, chosen by the opener. An impostor can duplicate a real entry's tag and area.

What stays as before, for closed sessions. An unmodified client never sends an OPEN for them; the host-only rule and
the latch live in the client, and the relay takes an OPEN from any member with its token, so a member who wants to
publish a code can do so, as it could paste the code anywhere today. The plugin latches the code on opening
(`open_code` = the session's code, set only while joined); it sends OPEN only while the session's code equals that latch,
and any join, New session or other session change clears it, so a stale toggle cannot publish a friend's code after a
handover or at the next launch. The script also turns **Open world** off when it refuses a player that is not the host,
at every session code change and once at every launch. The relay still sees only the routing id of a closed session;
the `capture` net case finds no code in a closed session's traffic, and `list-closed` finds no OPEN from it.

Abuse. LIST is answered only to the same protocol and mod version, never larger than the request (LIST is padded to the
WORLDS size, a compile-time assert), and under one global token bucket (a per-address limit means nothing behind
Traefik, where every player has the same source address); drops are logged as `limit-list`. A flood can starve browsing
for everyone: a denial of service on the list only, accepted and logged. A page holds 4 worlds and has no paging: the
relay starts each LIST at the next slot of its table, so with more than 4 open worlds successive Browses show different
ones, and a few cheap open sessions cannot keep the others off the list for good. WORLDS carries no address: only the
relay sees who lists and who opens. Building a page costs one pass over the table
per open member it looks at, at most 16 of them; open sessions that are full count against those 16, so someone who
fills 16 open sessions hides the worlds behind them in the table (a denial of service on the list, as above). List spam by many open sessions is bounded by the member limits (`--max-per-ip`,
`--max-members`; 256 together behind the proxy).

## 4b. Travel to a partner (M10)

No new packet. Travel (Co-op options, a player picked in **Travel to**) starts only on the local player's own action and reads a
partner's last authenticated STATE: its position and area code, both untrusted. The area code must be on a fixed list of
open-world areas (`W3CFindWorldPath`, `scripts/w3c_find.ws`) whose world path comes from the game's own table, never
from peer data; the position must be finite and within ±20 km (±5 km in height); and the player lands only on a spot
the game's navigation finds within 5 m of it (behind a black screen and invulnerable meanwhile, at most 15 s, ended on every way out of the
travel: the first teleport goes to the raw position, which may be in the air; a save load spawns a player without it); otherwise they are put back where they came from, or after a world change
stay where the game's own load placed them. A save loaded meanwhile cancels the travel (the travel remembers the
player it moves). Travel is refused in combat and while a duel runs or a duel challenge is open (ours or to us), so it is no way out of
a fight. A member can lure a player who
chooses to travel to them only to a reachable spot of an open world, which they could walk to anyway.

## 4c. Shared quest experience (protocol 30, M11)

EVENT kind 8 REWARD carries one reward name (1 to 40 of `[A-Za-z0-9_]`, the rest of the 40-byte field zero) and three
zero arguments; any other kind must have the name field all zero. The world authority sends one to every member when
the game hands it a quest or contract reward (a name of `q`, `mq`, `sq` or `mh` and a digit) that has experience, while
it plays Geralt (the `CR4Game.OnGiveReward` wrap, `scripts/w3c_xp.ws`). Neither an
amount nor a source travels: a member looks the name up in its own game (`GetReward`) and gives itself only the
experience, through the vanilla `OnGiveReward`, so the game's own scaling applies.

A member refuses a REWARD, and logs `W3C xp refused <reason>`, in this order: `not-authority` (the sender is not the
world authority), `off` (SharedXP off), `backup-failed` (this game run's save backup failed: nothing until the game restarts), `backup` (the backup is not done
yet), `not-geralt` (the member plays Ciri), `unknown` (no such reward or
none with experience in its game), `not-quest` (only names of `q`, `mq`, `sq` or `mh` and a digit are shared: other
rewards repeat under one name, as `lw_rescuetown_nml` for every place freed, or come from what a player does alone), `own`
(it got that reward itself while joined), `granted` (co-op gave it before),
`world` (not in the authority's world), `far` (more than 50 m from the authority's last STATE), `presence` (less than
60 s within that range in the last 10 minutes, counted in whole minutes, near this membership of the sender), `budget`
(already two levels above the level of its first join in this game run; the check is before a grant, so one large
reward can end above that). Both "once" facts (`w3c_xpg_<name>`, `w3c_xpo_<name>`) are gameplay facts, saved with the save: a member who
gets a reward co-op already gave has its experience zeroed. `own` knows only rewards the member got while joined with its
backup done: a quest it did alone, or before it installed the mod, gives its experience once more when the authority
finishes it (accepted: the game keeps no record of which rewards a save already got).

Positions and presence come from what each player says, so a modded authority can still give out experience within
these limits. That is a co-op rule, not a protection: whoever plays with a modded authority accepts its world. The
plugin copies the newest five saves to `Documents\The Witcher 3\witcher3-coop-backup\<stamp>` once per game run, at
its first join, and grants nothing (quest experience and kill credit) until that copy is done; it never deletes a copy.
Gold from another player and a nest the authority blew wait for the copy too (a gift is held without its GOT, so the
giver keeps its gold locked meanwhile; a NEST is refused `backup`). Health changes (MOBHIT, duels) are not gated: they are
combat state, which the member's own monsters change the same way.

## 4d. Giving items (protocol 31, M12)

EVENT kind 9 ITEM carries op | x << 8 | y << 16, a transfer id and a third argument (`shared/protocol.h`): PART (an
ability name and its count 1..255, its index 1..16), GIVE (the item name, durability percent + 1, the number of PARTs
0..16, the quantity 1..1000), GOT and BACK (no name, the quantity echoed). Names are 1 to 40 of `[A-Za-z0-9_ ]`, not
starting with a space; GOT and BACK carry none. The giver sends its PARTs, then GIVE, on one stream, and takes the item
only when all of them are queued; it runs the gold handshake (`scripts/w3c_gift.ws`): one pending gift, the no-save lock
`w3c_item`, a refund on a changed stream key or 30 s without the receiver, and on BACK. A refund rebuilds the item by
the same path the receiver uses, so it rolls again too; a refund whose rebuild does not match keeps the item as it came
out (`refund incomplete`), so the giver never loses it.

The receiver accepts a GIVE only with exactly the PARTs it announced (since index 1, in order, same id), waits for the
save backup, checks the PARTs as the giver does (at most 16 names, 255 abilities in all, none with a quantity above 1),
refuses a singleton (`AddAnItem` would hand back the copy it already has), adds the item by name, checks the id is valid
and named as sent (an unknown name gives an invalid id, not an empty list), strips and adds crafted abilities to the
sent ones (linear in their count), sets the durability, and answers GOT. An item that joined a stack the player already
had is never rebuilt; with PARTs it is refused (`merged`). It answers BACK, and keeps nothing, when any of that fails
(`parts`, `stack`, `singleton`, `unknown` for a DLC it lacks, `merged`, `rebuild`). If GOT cannot be queued it removes
exactly the quantity it added and tries again 1 s later; while the giver has no stream (it left) nothing is added. So a modified giver changes nothing the receiver already owns.

The giver sends no attribute values. Per-instance values (damage, armour, enhancement strengths) roll inside each
ability's range in the receiver's game, at the level the crafted abilities give, never the receiver's level
(docs/re/witcherscript-api.md §8.4: there is no setter for them). Passing an item back and forth re-rolls it within its
range each time; that is accepted for co-op. The giver refuses quest and NoDrop items, alchemy items, singletons, Gwent
cards, hidden items, what is equipped, upgraded, enchanted or dyed (none of that is carried), names the wire cannot
carry, and rolled items in a stack. A modified client skips those checks on its own side only: it can still only give.
There is no consent and no rate limit, as with gold: one pending gift per sender means one at a time, and the next
GIVE comes once the last is answered, so a modified member can fill a partner's inventory (and saves) with what its
game knows. Remedy: New session. The relay forwards sealed EVENTs it cannot open.

## 4e. Fast travel together and map marks (protocol 32, M13)

EVENT kind 10 PING carries a world code 1..255 and x, y in whole metres as int32 within 20000; kind 11 FASTTRAVEL the
destination's world code | the world it leaves (1..255) << 8 | z << 16 (int16 within 5000) and x, y as PING (`shared/protocol.h`). Neither
carries a name. The sender of a FASTTRAVEL is whoever fast travels from a signpost: a wrap of each
`Perform*FastTravelTeleport` computes the landing spot with vanilla's own `GetFastTravelPointPosition` before vanilla
moves the player (docs/re/witcherscript-api.md §8.5) and sends it to every member, not while sailing, and only to a
world travel can reach. The sender's own fast travel and its autosave are vanilla's.

The receiver keeps one offer per sender for 60 s when the world it says it left is the receiver's (a filter for what
makes sense to follow, not a check: it is the sender's word), and shows a notice. It does not use the sender's STATE: a
receiver with a menu or the map open reads its events late, when that STATE may already be in the destination.
Nothing moves until the player turns on Follow: it takes the newest live offer and runs M10's travel
(`W3CFindTravelGo`) with its gates, safe spot, undo and world allow list. The position is untrusted, as a partner's
STATE is for Travel to a player. No save is written for it. Offers and pings are stored with the stream key they came
on; one from an earlier membership in the same slot is dropped, never shown as the new member's. Positions outside the
range the travel accepts (`W3CFindPosOk`) are dropped on arrival.

A PING is sent after vanilla set a user pin, when a pin now exists at that spot (a click that removed one sends
nothing; there is no retract, a mark runs out), while Share map marks is on. The receiver, with Share map marks on, keeps one per sender
for 120 s, drops it when the sender's membership ends, and pushes it to the world map from the `UpdateEntityPins` wrap only on the map of its world, as a
notice board pin. It never calls `ToggleUserMapPin`, so nothing of a partner's mark reaches the save. Whether a click on
that pin makes the receiver's own pin is UNKNOWN (release scenario D18); if it does, that is the receiver's own action.
A modified client can send marks and offers as fast as the relay's EVENT limit lets it; each replaces its previous
one, and the receiver shows at most one notice per sender and kind every 3 s.

## 5. The frozen JOIN frame and the cookie handshake

Nothing changes in either. JOIN (type 1, no payload) and JOIN_REJECT (type 3, one reason byte) keep the frozen
handshake frame: a v9 relay still answers a v8 client "version mismatch" in its own version, and the reverse. The
session fields carried an opaque 64-bit id; in v9 that id is the routing id instead of the code. The cookie is a
SipHash of the sender's address under the relay's secret (server/cookie.h) and does not involve the code. A v8 and a
v9 party never share a session, because protocol versions must match (`W3C_REJECT_VERSION`). JOIN_ACK is not part of
the frozen frame, so a later version can still add the generation to it if the AD ever needs it.

## 6. Crypto implementation

Decision: Monocypher, committed as source in a tracked directory, `third_party/monocypher/` (`monocypher.c`,
`monocypher.h`, `LICENCE.md`; not the optional Ed25519 file). `vendor/` is gitignored and holds the installer's
downloads, and `tools/third_party.txt` describes binary archives the installers fetch, so neither fits. Hard rule 3
of CLAUDE.md is about binaries. The version, the release URL and the sha256 of the release tarball the files came
from go into `third_party/monocypher/VERSION`, and T51 checks the tarball against the official release before
committing. Checked on 2026-12-15; the tarball's sha256 and sha512 are in `third_party/monocypher/VERSION`:

| Check | Result |
|---|---|
| Name and source | Monocypher by Loup Vaillant, github.com/LoupVaillant/Monocypher, monocypher.org |
| Version | 4.0.3, released 2026-06-15: https://github.com/LoupVaillant/Monocypher/releases/tag/4.0.3 (fixes a timing leak in EdDSA, which we do not use). A plain web search still shows 4.0.2 (2023-08-24) as the latest; the release page above is the source. Last commit on master 2026-11-29 (read by a web fetch, not checked a second time) |
| License | CC0-1.0 OR BSD-2-Clause (changelog 2.0.2; T51 confirms in LICENCE.md). Both are compatible with MIT. |
| API we use | `crypto_aead_lock`, `crypto_aead_unlock` (returns -1 on a bad MAC, compares in constant time), `crypto_blake2b_keyed`, `crypto_wipe` |
| Language | C99, two files, no allocation, no RNG of its own: we supply the random bytes |
| Builds with zig for x86_64-windows-gnu and x86_64-linux-musl | VERIFIED 2026-12-15 (zig 0.17.1): it compiles for both targets, even with our `-Wall -Wextra -Werror`. The XChaCha20-Poly1305 vector of draft-irtf-cfrg-xchacha, A.3.1, gives the published tag `c0875924c1c7987947deafd8780acf49`, and the ciphertext matches an independent Python implementation; a flipped bit fails `crypto_aead_unlock`; `crypto_blake2b_keyed` matches `hashlib.blake2b` |

Our own ChaCha20-Poly1305 code was rejected: hand-written crypto needs a review this project cannot provide. libsodium
was also rejected: it is a large build with platform code, and zig would have to build it for both targets. Monocypher
needs only the two files.

The relay does not link Monocypher: it never decrypts. Only the plugin, the fakeclient and the unit tests do.

## 7. What T51 must cover

- Known-answer vectors for the derivation (code → key, routing id), computed with Python's hashlib, and for one
  sealed STATE.
- Dropped packets: a flipped bit in the sealed part, a replayed packet, a lower counter per type, a wrong key (a forged
  one: finding another code with the same routing id is infeasible), an instance bound to another slot, a retired
  instance, a packet relabelled with another player id, and a forged counter of 2^64 − 1 that leaves the sender's
  state unchanged.
- A PONG gap between 5 and 10 s: the re-joined member keeps its instance and its peers see it again.
- A net case captures one session's traffic and finds neither the code nor a plaintext STATE in it.
- A client with another code never sees peers.
- Logging: never the key or the code; 16 bits of the routing id replace the code hint in the three places that log it
  today (client/net.c twice, `SESSION_HINT` in server/relay.c). An authentication failure is logged once per peer and
  at most once a second: with a different code the routing id differs, so in normal play it never happens.
- Stale comments about the relay dropping STATE in client/net.c.
- README: the "Traffic is not encrypted yet" paragraph, what stays visible (section 1), and "draw a new code after the
  update".
- In game: `connect`, `ghost`, `relay_restart`, `version_mismatch`.

## 8. Decisions

Decided by the owner on 2026-12-15.

1. DECIDED: the key comes from the 64-bit session code alone, with no second secret. A second password would make
   joining harder, and 64 bits are enough against a passive eavesdropper on a game session. Only codes from NewSession
   have that strength.
2. DECIDED: signalling (JOIN, PING, LEAVE, tokens) stays unauthenticated, which matches today's threat level. An
   on-path observer can still kick a member, members are not authenticated to each other, and a malicious relay can
   replay an old recording to a player who never saw it. Authenticating signalling is a separate backlog ticket.
3. DECIDED: Monocypher 4.0.3 is accepted as a dependency, committed as source under `third_party/`. Its license is
   compatible with MIT, it is one C file with its header, and it needs no system libraries.
4. DECIDED (T73, 2026-12-15, the owner delegated the choice): a replayed recording is stopped by the instance echo of
   section 4, not by a timestamp. A wall clock with a window would hide a real player whose clock is off (dual boot
   with the RTC in local time, a flat CMOS battery, a hand-set clock) and would still let a replay through inside the
   window. The relay generation in the AD says when a membership began, not when a packet was sent. The kick by a
   forged LEAVE or PING stays an accepted risk: an on-path attacker can drop packets anyway, the same passive injector
   already delays joins through the frozen JOIN frame, and authenticating signalling after the join (an X25519 key
   per member, or a hash chain the relay checks) would put crypto or per-member chains into the relay and only move
   the attack to the join. Revisit with X25519 if a public relay serves many players on shared networks.
