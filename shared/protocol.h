/* The only wire protocol definition. Header-only; included by client, relay, fakeclient and tests.
 * Build must define W3C_VERSION_MAJOR / _MINOR / _PATCH (tools/build.sh does, from VERSION).
 *
 * Header, little-endian, 20 bytes:
 *   off  size  field
 *     0    4   magic (W3C_MAGIC; bytes "W3CO" on the wire)
 *     4    2   protocol version (W3C_PROTOCOL_VERSION)
 *     6    1   type (enum w3c_type)
 *     7    1   player id (0 = none)
 *     8    4   mod version (W3C_MOD_VERSION)
 *    12    4   routing id, low half (the session code is never on the wire: the routing id is derived from it, shared/seal.h)
 *    16    4   seq (JOIN, JOIN_COOKIE: join request id, a new one per JOIN; JOIN_ACK and JOIN_REJECT carry the
 *                  seq of the JOIN or JOIN_COOKIE they answer, PONG that of its PING; CHALLENGE: the cookie)
 * Join handshake: JOIN → CHALLENGE (the relay's cookie for the sender's address, nothing stored) → JOIN_COOKIE (that
 * cookie, sent once per CHALLENGE) → JOIN_ACK or JOIN_REJECT. A wrong or expired cookie gets no reply, so a spoofed
 * source address cannot join or fill the table. Reply sizes: CHALLENGE (20) ≤ JOIN (20), JOIN_ACK (28) and
 * JOIN_REJECT (21) ≤ JOIN_COOKIE (28); only REJECT version to a JOIN (21 to 20, frozen frame) is one byte larger.
 * A JOIN_COOKIE from an address that is a member of another session gets no reply: it moves only after its LEAVE or
 * timeout.
 * Handshake frame, frozen across protocol versions: this header, JOIN = 1 with no payload and JOIN_REJECT = 3 with one
 * reason byte. Decode accepts these two from any protocol version, so a relay can tell a client of another version
 * "version mismatch" in that client's own version.
 * Payload after the header:
 *   JOIN, CHALLENGE: none
 *   JOIN_COOKIE: u32 cookie (from CHALLENGE), u32 routing id high half (the header field is the low half); 8 bytes
 *   JOIN_REJECT: u8 reason (enum w3c_reject)
 *   JOIN_ACK, PING: u64 member token; 8 bytes
 *   PONG: u32 membership generation for each player id 1..W3C_MAX_PLAYERS in order (0 = no member with that id in the sender's session),
 *     u64 member token; 28 bytes
 *   LEAVE: u32 membership generation, u64 member token; 12 bytes
 *   OPEN (member to relay, no reply; docs/protocol-security.md, "Open worlds"): u64 session code (not 0, PLAINTEXT: an open
 *     world publishes its code), u8 area (the STATE area code, 0..255), 3 zero bytes, u64 member token; 20 bytes. Only sent
 *     by a member whose player turned on Open world for that very session.
 *   LIST (anyone to relay): W3C_LIST_SIZE zero bytes, padding so that the answer is never larger than the request.
 *   WORLDS (relay to the LIST's source; header seq and session echo the LIST's): u8 count (0..W3C_WORLDS_MAX), 3 zero
 *     bytes, then W3C_WORLDS_MAX entries of 12 bytes: u64 code (not 0), u8 area, u8 players (1..W3C_MAX_PLAYERS - 1), u16
 *     zero; the entries from count on are all zero. W3C_WORLDS_SIZE bytes.
 *   STATE, LOOK, MOBS, EVENT, VOICE: the sealed part, then u32 membership generation, u64 member token (plaintext, the relay stamps both).
 *     STATE 108 bytes, LOOK 104 bytes, MOBS 284 bytes, EVENT 120 bytes, VOICE 216 bytes. The sealed part is nonce (24: instance 16, counter u64) || ciphertext of the body ||
 *     mac (16), XChaCha20-Poly1305 (shared/seal.h); the relay forwards it byte for byte and checks only the length.
 *     STATE body, 56 bytes: f32 x, y, z, yaw (degrees), speed (m/s, never negative), then u32 area code, u32 flags
 *       (W3C_STATE_*; bits 8..15 health, W3C_STATE_HEALTH_SHIFT; bits 16..27 the last action, W3C_STATE_ACTION_*), u32 time of day (game seconds since midnight + 1, at most W3C_DAY_SECONDS; 0 = unknown), u32
 *       weather code (1 + the index into the weather table of scripts/w3c_world.ws; 0 = unknown). Floats are IEEE-754
 *       bits, little-endian. A mounted player sends the horse's position, heading and speed, a sailing one its boat's.
 *       Then u32 echo[5], little-endian: for player id 1..5, the first 4 bytes (as a u32) of the instance the sender last
 *       heard in an authenticated STATE from that slot; 0 = nothing heard, and 0 in the sender's own slot. A receiver binds a
 *       new instance only if the echo for its own slot is the prefix of its own instance (docs/protocol-security.md).
 *     LOOK body, 52 bytes: u8 slot (enum w3c_look_slot), 48 bytes item name (printable ASCII, then zero bytes; all zero =
 *       nothing in that slot), 3 zero bytes. A member sends its slots in turn, so a lost LOOK is repeated within one round.
 *     MOBS body, 232 bytes: u32 encounter (not 0), u8 slot (0..W3C_MOB_SLOTS-1), u8 count (1..W3C_MOB_MAX), u16 zero, then
 *       W3C_MOB_MAX records of 28 bytes: u16 id (not 0 within count), u8 template (not 0 within count), u8 hp (0 = dead),
 *       f32 x, y, z, yaw, speed (finite, speed never negative), u8 state (W3C_MOB_* bits, T116), 3 zero bytes. Records
 *       from index count on are all zero. Any member may
 *       send it (scripts only use the world authority's); a sender has up to W3C_MOB_SLOTS encounters (slots) in turn,
 *       and the latest MOBS of a slot replaces the previous one. Like LOOK it never binds an instance.
 *     EVENT body, 68 bytes: u8 to (player id 1..W3C_MAX_PLAYERS), u8 kind (enum w3c_event_kind), u16 zero, u32 echo (the
 *       receiver's instance prefix as the sender has it bound, not 0), u32 seq (0 for ACK), u32 ack (the next seq expected from
 *       `to`, cumulative), u32 arg[3] (HIT: mob id 1..0xffff, encounter not 0, damage 0..INT32_MAX; EFFECT: mob id
 *       1..0xffff, encounter not 0, effect 1..W3C_EFFECT_STAGGER, enum w3c_effect; NEST: the blown nest's encounter, not
 *       0, then 0, 0; MOBHIT, the authority's monster hits `to`: as HIT, the monster's mob id, its encounter, the damage
 *       before `to`'s armour; QUEST, the world authority's journal changed: its quest's title string id 1..INT32_MAX, its
 *       objective's title string id 0..INT32_MAX (0: the quest itself), the status 1..3 (the game's EJournalStatus: active,
 *       success, failed); DUEL, M7 (docs/m7-design.md section 3): op (enum w3c_duel_op), then per op: CHALLENGE, ACCEPT,
 *       START, FORFEIT, CANCEL the other player 1..W3C_MAX_PLAYERS, 0; END the winner 0..W3C_MAX_PLAYERS (0: none), the
 *       reason (enum w3c_duel_reason); CLAIM the victim 1..W3C_MAX_PLAYERS, the action counter 0..255 | enum w3c_duel_sign << 8
 *       (the swing, the sign cast, the bomb or the bolt); HIT the attacker 1..W3C_MAX_PLAYERS, the victim's duel points left 1..W3C_DUEL_POINTS - 1
 *       | the effect << 8: 0, W3C_EFFECT_BURNING (Igni), W3C_EFFECT_STAGGER (Aard, Axii) or W3C_EFFECT_SLOWDOWN (Yrden));
 *       GOLD: op (enum w3c_gold_op: GIVE giver to receiver, GOT receiver to giver), the transfer id 1..INT32_MAX, the amount
 *       1..W3C_GOLD_MAX; REWARD, protocol 30: the arg are all 0 and the name field below carries a reward name; ITEM,
 *       protocol 31 (docs/tickets M12): arg 0 the op (enum w3c_item_op) | x << 8 | y << 16, arg 1 the transfer id
 *       1..INT32_MAX, arg 2 per op: GIVE giver to receiver, x the durability percent + 1 (0..101, 0: none), y the number
 *       of PARTs sent before it on the same stream (0..W3C_ITEM_PARTS), arg 2 the quantity 1..W3C_ITEM_MAX, the name the
 *       item's; PART giver to receiver, before its GIVE, one crafted ability: x its count 1..255, y 0, arg 2 its index
 *       1..W3C_ITEM_PARTS (1 starts a gift's parts), the name the ability's; GOT and BACK receiver to giver (the item is
 *       in, or could not be added), x and y 0, arg 2 the GIVE's quantity); PING, protocol 32 (docs/tickets M13), a mark the
 *       sender set on its world map: arg 0 the map's world (area code 1..255), arg 1 and arg 2 x and y in whole metres as
 *       int32, |v| <= W3C_MAP_MAX; FASTTRAVEL, protocol 32, the sender fast travels (an offer to follow): arg 0 the
 *       destination's world (1..255) | the world it leaves (1..255) << 8 | z << 16 (z in whole metres as int16,
 *       |z| <= W3C_MAP_Z), arg 1 and arg 2 x and y as PING. Then a 40 byte name field: REWARD, ITEM GIVE
 *       and ITEM PART only (REWARD 1..W3C_EVENT_NAME characters of [A-Za-z0-9_]; ITEM also spaces, not the first), then
 *       zero bytes; all zero for every other kind and op. A reliable, ordered
 *       channel per pair of instances (shared/reliable.h). The relay forwards it to every member; only `to` uses it, and only
 *       with its own echo. Like LOOK it never binds an instance.
 *     VOICE body, 164 bytes, protocol 29: u16 frame seq (per sender, +1 per W3C_VOICE_FRAME_MS), u16 Opus length (1..W3C_VOICE_OPUS_MAX),
 *       W3C_VOICE_OPUS_MAX bytes of Opus data, zero after the length (fixed size: no length leak). The relay forwards it to
 *       every member; proximity is a playback gain only. Like LOOK it never binds an instance.
 *     w3c_decode checks only the length of STATE, LOOK, MOBS, EVENT and VOICE; w3c_body_get validates a body after decryption.
 * Member token: the relay draws a random one per membership and sends it in JOIN_ACK; the member puts it into every
 * PING, STATE, LOOK, MOBS, EVENT, VOICE and LEAVE, and the relay ignores those with another token (a spoofed source address alone is not
 * enough). Every STATE, LOOK, MOBS, EVENT, VOICE, LEAVE and PONG the relay sends carries the recipient's token, and the client drops those with
 * another one (a spoofed relay source alone is not enough either). A sender's token is never forwarded.
 * Membership generation: the relay gives every membership (a JOIN that adds an address to a session) a new value,
 * increasing (wrap-safe compare), and stamps the sender's into every STATE, LOOK, MOBS, EVENT, VOICE and LEAVE it forwards; clients send 0. A
 * client drops a STATE of a generation it has seen leave, and a LEAVE of an older generation than the current one.
 */
#ifndef W3C_PROTOCOL_H
#define W3C_PROTOCOL_H

#include <math.h>
#include <stddef.h>
#include <stdint.h>
#include <string.h>

#if !defined(W3C_VERSION_MAJOR) || !defined(W3C_VERSION_MINOR) || !defined(W3C_VERSION_PATCH)
#error "define W3C_VERSION_MAJOR, W3C_VERSION_MINOR and W3C_VERSION_PATCH"
#endif
#define W3C_MOD_VERSION \
    (((uint32_t)(W3C_VERSION_MAJOR) << 16) | ((uint32_t)(W3C_VERSION_MINOR) << 8) | (uint32_t)(W3C_VERSION_PATCH))

#define W3C_MAGIC 0x4F433357u
#define W3C_PROTOCOL_VERSION 33
#define W3C_DEFAULT_PORT 40100
#define W3C_DEFAULT_RELAY "w3pvp.oisis.pl" /* the public relay, used when the ini has no relay= */
#define W3C_MAX_PLAYERS 5

#define W3C_HEADER_SIZE 20
#define W3C_TOKEN_SIZE 8
#define W3C_JOIN_COOKIE_SIZE 8
#define W3C_DAY_SECONDS 86400u
#define W3C_LEAVE_SIZE 12
#define W3C_OPEN_SIZE (8 + 4 + W3C_TOKEN_SIZE) /* u64 code, u8 area, 3 zero, u64 token */
#define W3C_WORLDS_MAX 4                       /* entries in a WORLDS: one page, the notices show 4 at a time */
#define W3C_WORLD_ENTRY 12                     /* u64 code, u8 area, u8 players, u16 zero */
#define W3C_WORLDS_SIZE (4 + W3C_WORLDS_MAX * W3C_WORLD_ENTRY)
#define W3C_LIST_SIZE W3C_WORLDS_SIZE /* padding: a LIST is never smaller than its answer (no amplification) */
_Static_assert(W3C_WORLDS_SIZE <= W3C_LIST_SIZE, "WORLDS must not be larger than LIST");
#define W3C_PONG_SIZE (4 * W3C_MAX_PLAYERS + W3C_TOKEN_SIZE) /* u32 member generation per player id, u64 token */
#define W3C_LOOK_NAME 48 /* item name bytes in a LOOK */
#define W3C_INSTANCE_SIZE 16 /* random per membership; with the u64 counter it is the 24-byte nonce */
#define W3C_NONCE_SIZE 24
#define W3C_MAC_SIZE 16
#define W3C_STATE_BODY (36 + 4 * W3C_MAX_PLAYERS) /* nine 4-byte fields, then the echo */
#define W3C_LOOK_BODY (1 + W3C_LOOK_NAME + 3)
#define W3C_MOB_MAX 8   /* records in a MOBS */
#define W3C_MOB_SLOTS 4 /* encounters a member sends in turn */
/* MOBS record state bits: what the authority's monster has on it (T116) */
#define W3C_MOB_KNOCKDOWN 1u
#define W3C_MOB_BURNING 2u
#define W3C_MOB_BLEEDING 4u
#define W3C_MOB_POISON 8u
#define W3C_MOB_STATES 15u
#define W3C_MOB_RECORD 28
#define W3C_MOBS_BODY (8 + W3C_MOB_MAX * W3C_MOB_RECORD)
#define W3C_EVENT_NAME 40 /* name bytes in an EVENT (REWARD, ITEM) */
#define W3C_EVENT_BODY (28 + W3C_EVENT_NAME)
#define W3C_EVENT_INTERVAL_MS 20 /* the pace of a member's EVENT packets */
#define W3C_VOICE_FRAME_MS 40    /* one Opus frame */
#define W3C_VOICE_OPUS_MAX 160   /* Opus bytes in a VOICE */
#define W3C_VOICE_BODY (2 + 2 + W3C_VOICE_OPUS_MAX) /* u16 frame seq, u16 opus length, opus data zero padded */
#define W3C_SIZE_MAX2(a, b) ((a) > (b) ? (a) : (b))
#define W3C_BODY_MAX                                                                                           \
    W3C_SIZE_MAX2(W3C_SIZE_MAX2(W3C_SIZE_MAX2(W3C_STATE_BODY, W3C_LOOK_BODY), W3C_SIZE_MAX2(W3C_MOBS_BODY, W3C_EVENT_BODY)), \
                  W3C_VOICE_BODY)
#define W3C_SEALED_MAX (W3C_NONCE_SIZE + W3C_BODY_MAX + W3C_MAC_SIZE)
#define W3C_TRAILER_SIZE (4 + W3C_TOKEN_SIZE) /* generation and token behind the sealed part */
#define W3C_STATE_SIZE (W3C_NONCE_SIZE + W3C_STATE_BODY + W3C_MAC_SIZE + W3C_TRAILER_SIZE)
#define W3C_LOOK_SIZE (W3C_NONCE_SIZE + W3C_LOOK_BODY + W3C_MAC_SIZE + W3C_TRAILER_SIZE)
#define W3C_MOBS_SIZE (W3C_NONCE_SIZE + W3C_MOBS_BODY + W3C_MAC_SIZE + W3C_TRAILER_SIZE)
#define W3C_EVENT_SIZE (W3C_NONCE_SIZE + W3C_EVENT_BODY + W3C_MAC_SIZE + W3C_TRAILER_SIZE)
#define W3C_VOICE_SIZE (W3C_NONCE_SIZE + W3C_VOICE_BODY + W3C_MAC_SIZE + W3C_TRAILER_SIZE)
#define W3C_MAX_PACKET \
    (W3C_HEADER_SIZE + W3C_SIZE_MAX2(W3C_SIZE_MAX2(W3C_STATE_SIZE, W3C_LOOK_SIZE), W3C_SIZE_MAX2(W3C_MOBS_SIZE, W3C_EVENT_SIZE)))
_Static_assert(W3C_HEADER_SIZE + W3C_VOICE_SIZE == 236, "VOICE packet is 236 bytes");
_Static_assert(W3C_HEADER_SIZE + W3C_VOICE_SIZE <= W3C_MAX_PACKET, "W3C_MAX_PACKET covers VOICE");

#define W3C_STATE_MOUNTED 1u  /* STATE flags: rides a horse */
#define W3C_STATE_SWIMMING 2u /* swims (the puppet floats at swimming depth); not with MOUNTED */
#define W3C_STATE_SAILING 4u  /* in a boat (the puppet stands at its helm); not with MOUNTED or SWIMMING */
#define W3C_STATE_DOWN 8u     /* knocked out (a death in a session, T139); the player gets up again */
#define W3C_STATE_SCENE 16u   /* in a dialog or cutscene (T168): shown to the others, changes nothing in their game */
#define W3C_STATE_STEEL 32u   /* protocol 33: the steel sword is drawn (in hand); not with SILVER */
#define W3C_STATE_SILVER 64u  /* protocol 33: the silver sword is drawn (in hand); not with STEEL */
#define W3C_STATE_HEALTH_SHIFT 8 /* bits 8..15: health in percent + 1 (1..101); 0 = unknown, above 101 = unknown */
#define W3C_STATE_HEALTH_MASK 0xff00u
/* Bits 16..19: the kind of the player's last combat action (W3C_ACTION_*; 0 = none yet), bits 20..27 a counter that
 * changes with each action (latest wins: a receiver shows an action when the counter changes). For display only: hits
 * stay EVENTs. */
#define W3C_STATE_ACTION_SHIFT 16
#define W3C_STATE_ACTION_MASK 0xf0000u
#define W3C_STATE_ACTION_SEQ_SHIFT 20
#define W3C_STATE_ACTION_SEQ_MASK 0xff00000u
#define W3C_ACTION_SWORD 1u /* a sword or fist swing */
#define W3C_ACTION_SIGN 2u  /* a sign */
#define W3C_ACTION_THROW 3u /* a bomb throw or a crossbow shot */

enum w3c_type {
    W3C_JOIN = 1,
    W3C_JOIN_ACK,
    W3C_JOIN_REJECT,
    W3C_LEAVE,
    W3C_STATE,
    W3C_PING,
    W3C_PONG,
    W3C_CHALLENGE,
    W3C_JOIN_COOKIE,
    W3C_LOOK,
    W3C_MOBS,
    W3C_EVENT,
    W3C_OPEN,  /* 13, protocol 28 */
    W3C_LIST,  /* 14 */
    W3C_WORLDS, /* 15 */
    W3C_VOICE   /* 16, protocol 29 */
};
/* LOOK slots: what a puppet wears (docs/re/witcherscript-api.md, "Puppet appearance"). Append only. */
enum w3c_look_slot {
    W3C_LOOK_ARMOR,
    W3C_LOOK_PANTS,
    W3C_LOOK_BOOTS,
    W3C_LOOK_GLOVES,
    W3C_LOOK_STEEL_SWORD,
    W3C_LOOK_SILVER_SWORD,
    W3C_LOOK_HAIR,
    W3C_LOOK_STEEL_SCABBARD,
    W3C_LOOK_SILVER_SCABBARD,
    W3C_LOOK_SLOTS
};

/* EVENT kinds. ACK is a bare acknowledgement (never acknowledged itself). Append only. */
enum w3c_event_kind { W3C_EVENT_ACK = 0, W3C_EVENT_HIT = 1, W3C_EVENT_EFFECT = 2, W3C_EVENT_NEST = 3, W3C_EVENT_MOBHIT = 4, W3C_EVENT_QUEST = 5, W3C_EVENT_DUEL = 6, W3C_EVENT_GOLD = 7, W3C_EVENT_REWARD = 8, W3C_EVENT_ITEM = 9, W3C_EVENT_PING = 10, W3C_EVENT_FASTTRAVEL = 11 };

/* GOLD ops (arg 0): the giver sends GIVE, the receiver answers GOT once it has the gold. */
enum w3c_gold_op { W3C_GOLD_GIVE = 1, W3C_GOLD_GOT, W3C_GOLD_OP_COUNT };
#define W3C_GOLD_MAX 5000 /* the most one transfer carries */

/* ITEM ops (arg 0 bits 0..7), the layout above: the giver sends its PARTs, then GIVE; the receiver answers GOT or BACK. */
enum w3c_item_op { W3C_ITEM_GIVE = 1, W3C_ITEM_GOT, W3C_ITEM_BACK, W3C_ITEM_PART, W3C_ITEM_OP_COUNT };
#define W3C_ITEM_MAX 1000 /* the most one transfer carries */
#define W3C_ITEM_PARTS 16 /* crafted abilities (distinct names) one item carries */

/* PING and FASTTRAVEL positions (whole metres): the furthest a world reaches from its centre, and in height. */
#define W3C_MAP_MAX 20000
#define W3C_MAP_Z 5000

/* DUEL ops (arg 0), docs/m7-design.md section 3. */
enum w3c_duel_op {
    W3C_DUEL_CHALLENGE = 1,
    W3C_DUEL_ACCEPT,
    W3C_DUEL_START,
    W3C_DUEL_END,
    W3C_DUEL_FORFEIT,
    W3C_DUEL_CLAIM,
    W3C_DUEL_HIT,
    W3C_DUEL_CANCEL,
    W3C_DUEL_OP_COUNT
};

/* Why a duel or a challenge ended (END's arg 2). Append only. */
enum w3c_duel_reason {
    W3C_DUEL_KNOCKOUT = 1,
    W3C_DUEL_FORFEITED,
    W3C_DUEL_CANCELLED,
    W3C_DUEL_LEFT,
    W3C_DUEL_DISTANCE,
    W3C_DUEL_AREA,
    W3C_DUEL_MOUNT,
    W3C_DUEL_QUIET,
    W3C_DUEL_PACK,
    W3C_DUEL_DOWN,
    W3C_DUEL_BUSY,
    W3C_DUEL_FAR,
    W3C_DUEL_LAPSED,
    W3C_DUEL_SELF,
    W3C_DUEL_REASON_COUNT
};

/* What a CLAIM's hit was made with (bits 8.. of its arg 3), docs/m7-design.md section 8. Append only. */
enum w3c_duel_sign {
    W3C_DUEL_SIGN_NONE = 0,
    W3C_DUEL_SIGN_AARD,
    W3C_DUEL_SIGN_IGNI,
    W3C_DUEL_SIGN_YRDEN,
    W3C_DUEL_SIGN_AXII,
    W3C_DUEL_SIGN_GRAPESHOT, /* 5..10: a bomb (protocol 26) */
    W3C_DUEL_SIGN_DANCING_STAR,
    W3C_DUEL_SIGN_PUFFBALL,
    W3C_DUEL_SIGN_SAMUM,
    W3C_DUEL_SIGN_NORTHERN_WIND,
    W3C_DUEL_SIGN_DRAGONS_DREAM,
    W3C_DUEL_SIGN_BOLT, /* 11: a crossbow bolt (protocol 27) */
    W3C_DUEL_SIGN_COUNT
};
#define W3C_DUEL_SIGN_SHIFT 8 /* CLAIM: counter | sign << 8; HIT: points | effect << 8 */

#define W3C_DUEL_POINTS 10 /* each player's at the start; a HIT carries what is left, the last one ends the duel */

/* EFFECT codes: what a hit of a member puts on the authority's monster (scripts/w3c_mob.ws maps them to the game's).
 * SLOWDOWN is a duel HIT's effect only (Yrden); a monster's EFFECT event stops at STAGGER. */
enum w3c_effect {
    W3C_EFFECT_KNOCKDOWN = 1,
    W3C_EFFECT_BURNING,
    W3C_EFFECT_BLEEDING,
    W3C_EFFECT_POISON,
    W3C_EFFECT_STAGGER,
    W3C_EFFECT_SLOWDOWN,
    W3C_EFFECT_COUNT
};

enum w3c_reject { W3C_REJECT_VERSION = 1, W3C_REJECT_FULL = 2 };

enum w3c_err {
    W3C_ERR_SHORT = -1,
    W3C_ERR_MAGIC = -2,
    W3C_ERR_PROTOCOL = -3,
    W3C_ERR_TYPE = -4,
    W3C_ERR_LENGTH = -5,
    W3C_ERR_VALUE = -6
};

struct w3c_mobs {
    uint32_t encounter;
    uint8_t slot, count;
    struct {
        uint16_t id;
        uint8_t template, hp;
        float x, y, z, yaw, speed;
        uint8_t state; /* W3C_MOB_* bits */
    } rec[W3C_MOB_MAX];
};

struct w3c_event {
    uint8_t to, kind;
    uint32_t echo, seq, ack;
    uint32_t arg[3]; /* HIT: mob id, encounter, damage (whole points); EFFECT: mob id, encounter, enum w3c_effect;
                        NEST: the nest's encounter, 0, 0; MOBHIT: as HIT; QUEST: quest title id, objective title id
                        or 0, status 1..3; DUEL: op, then as the layout above;
                        GOLD: op, transfer id, amount; REWARD: 0, 0, 0; ITEM: op | x << 8 | y << 16, transfer id,
                        quantity or part index */
    char name[W3C_EVENT_NAME + 1]; /* NUL-terminated; REWARD: the reward name, ITEM GIVE/PART the item or ability, else "" */
};

static inline int w3c_duel_valid(uint32_t op, uint32_t a, uint32_t b)
{
    int player = a >= 1 && a <= W3C_MAX_PLAYERS;

    switch (op) {
    case W3C_DUEL_END:
        return a <= W3C_MAX_PLAYERS && b >= 1 && b < W3C_DUEL_REASON_COUNT;
    case W3C_DUEL_CLAIM:
        return player && (b >> W3C_DUEL_SIGN_SHIFT) < W3C_DUEL_SIGN_COUNT;
    case W3C_DUEL_HIT: /* the effects a sign hit gives (m7-design section 8): none, burning (Igni), stagger (Aard, Axii), slowdown (Yrden) */
        return player && (b & 0xff) >= 1 && (b & 0xff) < W3C_DUEL_POINTS &&
               ((b >> W3C_DUEL_SIGN_SHIFT) == 0 || (b >> W3C_DUEL_SIGN_SHIFT) == W3C_EFFECT_BURNING ||
                (b >> W3C_DUEL_SIGN_SHIFT) == W3C_EFFECT_STAGGER || (b >> W3C_DUEL_SIGN_SHIFT) == W3C_EFFECT_SLOWDOWN);
    case W3C_DUEL_CHALLENGE:
    case W3C_DUEL_ACCEPT:
    case W3C_DUEL_START:
    case W3C_DUEL_FORFEIT:
    case W3C_DUEL_CANCEL:
        return player && b == 0;
    default:
        return 0;
    }
}

/* An ITEM GIVE or PART: the ops that carry a name. */
static inline int w3c_item_named(const struct w3c_event *e)
{
    return e->kind == W3C_EVENT_ITEM && ((e->arg[0] & 0xff) == W3C_ITEM_GIVE || (e->arg[0] & 0xff) == W3C_ITEM_PART);
}

/* The name is [A-Za-z0-9_] (ITEM also ' ', not first) up to the first NUL, zero bytes after: REWARD, ITEM GIVE and ITEM
 * PART 1..W3C_EVENT_NAME of them, every other kind and op none. */
static inline int w3c_event_name_valid(const struct w3c_event *e)
{
    int space = e->kind == W3C_EVENT_ITEM;
    size_t n = 0;
    while (n < W3C_EVENT_NAME) {
        char c = e->name[n];
        if (!((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '_' || (space && n && c == ' ')))
            break;
        n++;
    }
    for (size_t i = n; i <= W3C_EVENT_NAME; i++)
        if (e->name[i] != '\0')
            return 0; /* a bad character, or a byte after the end of the name */
    return e->kind == W3C_EVENT_REWARD || w3c_item_named(e) ? n >= 1 : n == 0;
}

static inline int w3c_item_valid(uint32_t a, uint32_t id, uint32_t c)
{
    uint32_t op = a & 0xff, x = a >> 8 & 0xff, y = a >> 16;

    if (id < 1 || id > INT32_MAX)
        return 0;
    switch (op) {
    case W3C_ITEM_GIVE:
        return x <= 101 && y <= W3C_ITEM_PARTS && c >= 1 && c <= W3C_ITEM_MAX;
    case W3C_ITEM_PART:
        return x >= 1 && y == 0 && c >= 1 && c <= W3C_ITEM_PARTS;
    case W3C_ITEM_GOT:
    case W3C_ITEM_BACK:
        return x == 0 && y == 0 && c >= 1 && c <= W3C_ITEM_MAX;
    default:
        return 0;
    }
}

/* A world map position: an area code 1..255 (bits 0..7 of a), x and y as int32 within W3C_MAP_MAX. */
static inline int w3c_map_valid(uint32_t a, uint32_t x, uint32_t y)
{
    int32_t sx = (int32_t)x, sy = (int32_t)y;

    return (a & 0xff) >= 1 && sx >= -W3C_MAP_MAX && sx <= W3C_MAP_MAX && sy >= -W3C_MAP_MAX && sy <= W3C_MAP_MAX;
}

static inline int w3c_event_valid(const struct w3c_event *e)
{
    if (!w3c_event_name_valid(e))
        return 0;
    if (e->kind == W3C_EVENT_REWARD)
        return !e->arg[0] && !e->arg[1] && !e->arg[2];
    if (e->kind == W3C_EVENT_ACK)
        return e->seq == 0 && !e->arg[0] && !e->arg[1] && !e->arg[2];
    if (e->kind == W3C_EVENT_HIT || e->kind == W3C_EVENT_MOBHIT)
        return e->arg[0] >= 1 && e->arg[0] <= 0xffff && e->arg[1] != 0 && e->arg[2] <= INT32_MAX;
    if (e->kind == W3C_EVENT_EFFECT)
        return e->arg[0] >= 1 && e->arg[0] <= 0xffff && e->arg[1] != 0 && e->arg[2] >= 1 && e->arg[2] <= W3C_EFFECT_STAGGER;
    if (e->kind == W3C_EVENT_NEST)
        return e->arg[0] != 0 && !e->arg[1] && !e->arg[2];
    if (e->kind == W3C_EVENT_QUEST)
        return e->arg[0] >= 1 && e->arg[0] <= INT32_MAX && e->arg[1] <= INT32_MAX && e->arg[2] >= 1 && e->arg[2] <= 3;
    if (e->kind == W3C_EVENT_DUEL)
        return w3c_duel_valid(e->arg[0], e->arg[1], e->arg[2]);
    if (e->kind == W3C_EVENT_GOLD)
        return e->arg[0] >= 1 && e->arg[0] < W3C_GOLD_OP_COUNT && e->arg[1] >= 1 && e->arg[1] <= INT32_MAX &&
               e->arg[2] >= 1 && e->arg[2] <= W3C_GOLD_MAX;
    if (e->kind == W3C_EVENT_ITEM)
        return w3c_item_valid(e->arg[0], e->arg[1], e->arg[2]);
    if (e->kind == W3C_EVENT_PING)
        return e->arg[0] <= 0xff && w3c_map_valid(e->arg[0], e->arg[1], e->arg[2]);
    if (e->kind == W3C_EVENT_FASTTRAVEL) {
        int32_t z = (int16_t)(e->arg[0] >> 16);
        return (e->arg[0] & 0xff00) != 0 && z >= -W3C_MAP_Z && z <= W3C_MAP_Z && w3c_map_valid(e->arg[0], e->arg[1], e->arg[2]);
    }
    return 0;
}

/* Types with a sealed part (nonce, ciphertext, mac) and a trailer. */
static inline int w3c_is_sealed(uint8_t t)
{
    return t == W3C_STATE || t == W3C_LOOK || t == W3C_MOBS || t == W3C_EVENT || t == W3C_VOICE;
}

struct w3c_packet {
    uint16_t protocol; /* decode: the sender's protocol version; encode: 0 = W3C_PROTOCOL_VERSION */
    uint8_t type, player;
    uint32_t mod_version, session, seq; /* session: routing id, low half */
    uint32_t gen;   /* STATE, LOOK, MOBS, EVENT, VOICE, LEAVE */
    uint32_t member_gen[W3C_MAX_PLAYERS]; /* PONG: generation of the member with player id i + 1; 0 = none */
    uint64_t token; /* JOIN_ACK, PING, PONG, STATE, LOOK, MOBS, EVENT, VOICE, LEAVE, OPEN */
    uint32_t cookie, session_hi; /* JOIN_COOKIE */
    uint8_t sealed[W3C_SEALED_MAX]; /* STATE, LOOK, MOBS, EVENT, VOICE: nonce || ciphertext || mac, as on the wire */
    union {
        uint8_t reason;
        struct {
            float x, y, z, yaw, speed;
            uint32_t area, flags, time, weather;
            uint32_t echo[W3C_MAX_PLAYERS]; /* slot i + 1: the instance prefix heard from it */
        } state; /* STATE, LOOK: the body, filled by w3c_body_get (after decryption) */
        struct {
            uint8_t slot;
            char name[W3C_LOOK_NAME + 1]; /* NUL-terminated; "" = empty slot */
        } look;
        struct w3c_mobs mobs; /* MOBS: the body, filled by w3c_body_get; records from count on are zero */
        struct w3c_event event; /* EVENT: the body, filled by w3c_body_get */
        struct {
            uint16_t seq, len;
            uint8_t data[W3C_VOICE_OPUS_MAX]; /* from len on: zero */
        } voice; /* VOICE: the body, filled by w3c_body_get */
        struct {
            uint64_t code;
            uint8_t area;
        } open; /* OPEN */
        struct {
            uint8_t count;
            struct {
                uint64_t code;
                uint8_t area, players;
            } entry[W3C_WORLDS_MAX]; /* from count on: zero */
        } worlds; /* WORLDS */
    };
};

static inline void w3c_put_u16(uint8_t *b, uint16_t v)
{
    b[0] = (uint8_t)v;
    b[1] = (uint8_t)(v >> 8);
}

static inline void w3c_put_u32(uint8_t *b, uint32_t v)
{
    b[0] = (uint8_t)v;
    b[1] = (uint8_t)(v >> 8);
    b[2] = (uint8_t)(v >> 16);
    b[3] = (uint8_t)(v >> 24);
}

static inline uint16_t w3c_get_u16(const uint8_t *b)
{
    return (uint16_t)(b[0] | (b[1] << 8));
}

static inline void w3c_put_u64(uint8_t *b, uint64_t v)
{
    w3c_put_u32(b, (uint32_t)v);
    w3c_put_u32(b + 4, (uint32_t)(v >> 32));
}

static inline uint32_t w3c_get_u32(const uint8_t *b)
{
    return (uint32_t)b[0] | ((uint32_t)b[1] << 8) | ((uint32_t)b[2] << 16) | ((uint32_t)b[3] << 24);
}

static inline void w3c_put_f32(uint8_t *b, float f)
{
    uint32_t v;
    memcpy(&v, &f, sizeof v);
    w3c_put_u32(b, v);
}

static inline uint64_t w3c_get_u64(const uint8_t *b)
{
    return (uint64_t)w3c_get_u32(b) | (uint64_t)w3c_get_u32(b + 4) << 32;
}

static inline float w3c_get_f32(const uint8_t *b)
{
    uint32_t v = w3c_get_u32(b);
    float f;
    memcpy(&f, &v, sizeof f);
    return f;
}

/* Payload size of a type, or -1 if the type is unknown. */
static inline int w3c_payload_size(uint8_t type)
{
    switch (type) {
    case W3C_JOIN:
    case W3C_CHALLENGE:
        return 0;
    case W3C_JOIN_COOKIE:
        return W3C_JOIN_COOKIE_SIZE;
    case W3C_JOIN_ACK:
    case W3C_PING:
        return W3C_TOKEN_SIZE;
    case W3C_PONG:
        return W3C_PONG_SIZE;
    case W3C_JOIN_REJECT:
        return 1;
    case W3C_LEAVE:
        return W3C_LEAVE_SIZE;
    case W3C_STATE:
        return W3C_STATE_SIZE;
    case W3C_LOOK:
        return W3C_LOOK_SIZE;
    case W3C_MOBS:
        return W3C_MOBS_SIZE;
    case W3C_EVENT:
        return W3C_EVENT_SIZE;
    case W3C_VOICE:
        return W3C_VOICE_SIZE;
    case W3C_OPEN:
        return W3C_OPEN_SIZE;
    case W3C_LIST:
        return W3C_LIST_SIZE;
    case W3C_WORLDS:
        return W3C_WORLDS_SIZE;
    default:
        return -1;
    }
}

/* Sealed bytes of a STATE, LOOK, MOBS, EVENT or VOICE: nonce, ciphertext, mac. */
static inline size_t w3c_sealed_size(uint8_t type)
{
    return (size_t)w3c_payload_size(type) - W3C_TRAILER_SIZE;
}

/* The plaintext body of a sealed packet (p->state / p->look / p->mobs / p->event), the bytes that get sealed. */
static inline void w3c_body_put(const struct w3c_packet *p, uint8_t *b)
{
    if (p->type == W3C_STATE) {
        w3c_put_f32(b, p->state.x);
        w3c_put_f32(b + 4, p->state.y);
        w3c_put_f32(b + 8, p->state.z);
        w3c_put_f32(b + 12, p->state.yaw);
        w3c_put_f32(b + 16, p->state.speed);
        w3c_put_u32(b + 20, p->state.area);
        w3c_put_u32(b + 24, p->state.flags);
        w3c_put_u32(b + 28, p->state.time);
        w3c_put_u32(b + 32, p->state.weather);
        for (int i = 0; i < W3C_MAX_PLAYERS; i++)
            w3c_put_u32(b + 36 + 4 * i, p->state.echo[i]);
    } else if (p->type == W3C_MOBS) {
        memset(b, 0, W3C_MOBS_BODY);
        w3c_put_u32(b, p->mobs.encounter);
        b[4] = p->mobs.slot;
        b[5] = p->mobs.count;
        for (int i = 0; i < W3C_MOB_MAX; i++) {
            uint8_t *r = b + 8 + W3C_MOB_RECORD * i;
            w3c_put_u16(r, p->mobs.rec[i].id);
            r[2] = p->mobs.rec[i].template;
            r[3] = p->mobs.rec[i].hp;
            w3c_put_f32(r + 4, p->mobs.rec[i].x);
            w3c_put_f32(r + 8, p->mobs.rec[i].y);
            w3c_put_f32(r + 12, p->mobs.rec[i].z);
            w3c_put_f32(r + 16, p->mobs.rec[i].yaw);
            w3c_put_f32(r + 20, p->mobs.rec[i].speed);
            r[24] = p->mobs.rec[i].state;
        }
    } else if (p->type == W3C_EVENT) {
        memset(b, 0, W3C_EVENT_BODY);
        b[0] = p->event.to;
        b[1] = p->event.kind;
        w3c_put_u32(b + 4, p->event.echo);
        w3c_put_u32(b + 8, p->event.seq);
        w3c_put_u32(b + 12, p->event.ack);
        for (int i = 0; i < 3; i++)
            w3c_put_u32(b + 16 + 4 * i, p->event.arg[i]);
        for (size_t i = 0; i < W3C_EVENT_NAME && p->event.name[i] != '\0'; i++)
            b[28 + i] = (uint8_t)p->event.name[i];
    } else if (p->type == W3C_VOICE) {
        memset(b, 0, W3C_VOICE_BODY);
        w3c_put_u16(b, p->voice.seq);
        w3c_put_u16(b + 2, p->voice.len);
        memcpy(b + 4, p->voice.data, p->voice.len <= W3C_VOICE_OPUS_MAX ? p->voice.len : W3C_VOICE_OPUS_MAX);
    } else {
        memset(b, 0, W3C_LOOK_BODY);
        b[0] = p->look.slot;
        for (size_t i = 0; i < W3C_LOOK_NAME && p->look.name[i] != '\0'; i++)
            b[1 + i] = (uint8_t)p->look.name[i];
    }
}

/* Reads and validates a decrypted body into p->state, p->look, p->mobs, p->event or p->voice (p is unchanged on error): 0 or W3C_ERR_VALUE. */
static inline int w3c_body_get(struct w3c_packet *p, const uint8_t *b)
{
    if (p->type == W3C_STATE) {
        float x = w3c_get_f32(b), y = w3c_get_f32(b + 4), z = w3c_get_f32(b + 8), yaw = w3c_get_f32(b + 12);
        float speed = w3c_get_f32(b + 16);
        uint32_t time = w3c_get_u32(b + 28);
        if (!isfinite(x) || !isfinite(y) || !isfinite(z) || !isfinite(yaw) || !isfinite(speed) || speed < 0.0f ||
            time > W3C_DAY_SECONDS)
            return W3C_ERR_VALUE;
        p->state.x = x;
        p->state.y = y;
        p->state.z = z;
        p->state.yaw = yaw;
        p->state.speed = speed;
        p->state.area = w3c_get_u32(b + 20);
        p->state.flags = w3c_get_u32(b + 24);
        p->state.time = time;
        p->state.weather = w3c_get_u32(b + 32);
        for (int i = 0; i < W3C_MAX_PLAYERS; i++)
            p->state.echo[i] = w3c_get_u32(b + 36 + 4 * i);
        return 0;
    }
    if (p->type == W3C_MOBS) {
        uint8_t count = b[5];
        if (w3c_get_u32(b) == 0 || b[4] >= W3C_MOB_SLOTS || count < 1 || count > W3C_MOB_MAX || w3c_get_u16(b + 6) != 0)
            return W3C_ERR_VALUE;
        for (int i = 0; i < W3C_MOB_MAX; i++) {
            const uint8_t *r = b + 8 + W3C_MOB_RECORD * i;
            if (i >= count) {
                for (int k = 0; k < W3C_MOB_RECORD; k++)
                    if (r[k] != 0)
                        return W3C_ERR_VALUE;
                continue;
            }
            float speed = w3c_get_f32(r + 20);
            if (w3c_get_u16(r) == 0 || r[2] == 0 || !isfinite(w3c_get_f32(r + 4)) || !isfinite(w3c_get_f32(r + 8)) ||
                !isfinite(w3c_get_f32(r + 12)) || !isfinite(w3c_get_f32(r + 16)) || !isfinite(speed) || speed < 0.0f || (r[24] & ~W3C_MOB_STATES) || r[25] ||
                r[26] || r[27])
                return W3C_ERR_VALUE;
        }
        p->mobs.encounter = w3c_get_u32(b);
        p->mobs.slot = b[4];
        p->mobs.count = count;
        for (int i = 0; i < W3C_MOB_MAX; i++) {
            const uint8_t *r = b + 8 + W3C_MOB_RECORD * i;
            p->mobs.rec[i].id = w3c_get_u16(r);
            p->mobs.rec[i].template = r[2];
            p->mobs.rec[i].hp = r[3];
            p->mobs.rec[i].x = w3c_get_f32(r + 4);
            p->mobs.rec[i].y = w3c_get_f32(r + 8);
            p->mobs.rec[i].z = w3c_get_f32(r + 12);
            p->mobs.rec[i].yaw = w3c_get_f32(r + 16);
            p->mobs.rec[i].speed = w3c_get_f32(r + 20);
            p->mobs.rec[i].state = r[24];
        }
        return 0;
    }
    if (p->type == W3C_EVENT) {
        struct w3c_event e = {.to = b[0], .kind = b[1], .echo = w3c_get_u32(b + 4), .seq = w3c_get_u32(b + 8),
                              .ack = w3c_get_u32(b + 12), .arg = {w3c_get_u32(b + 16), w3c_get_u32(b + 20), w3c_get_u32(b + 24)}};
        memcpy(e.name, b + 28, W3C_EVENT_NAME);
        if (e.to < 1 || e.to > W3C_MAX_PLAYERS || w3c_get_u16(b + 2) != 0 || e.echo == 0 || !w3c_event_valid(&e))
            return W3C_ERR_VALUE;
        p->event = e;
        return 0;
    }
    if (p->type == W3C_VOICE) {
        uint16_t len = w3c_get_u16(b + 2);
        if (len < 1 || len > W3C_VOICE_OPUS_MAX)
            return W3C_ERR_VALUE;
        for (size_t i = len; i < W3C_VOICE_OPUS_MAX; i++)
            if (b[4 + i] != 0)
                return W3C_ERR_VALUE;
        p->voice.seq = w3c_get_u16(b);
        p->voice.len = len;
        memcpy(p->voice.data, b + 4, W3C_VOICE_OPUS_MAX);
        return 0;
    }
    if (b[0] >= W3C_LOOK_SLOTS || b[1 + W3C_LOOK_NAME] || b[2 + W3C_LOOK_NAME] || b[3 + W3C_LOOK_NAME])
        return W3C_ERR_VALUE;
    char name[W3C_LOOK_NAME + 1] = {0};
    size_t n = 0;
    while (n < W3C_LOOK_NAME && b[1 + n] >= 0x20 && b[1 + n] <= 0x7e) {
        name[n] = (char)b[1 + n];
        n++;
    }
    for (size_t i = n; i < W3C_LOOK_NAME; i++)
        if (b[1 + i] != 0)
            return W3C_ERR_VALUE; /* not printable ASCII, or a byte after the end of the name */
    p->look.slot = b[0];
    memcpy(p->look.name, name, sizeof name);
    return 0;
}

/* Returns bytes written; 0 if cap is too small or the type is unknown. */
static inline size_t w3c_encode(const struct w3c_packet *p, uint8_t *buf, size_t cap)
{
    int payload = w3c_payload_size(p->type);
    if (payload < 0)
        return 0;
    size_t len = W3C_HEADER_SIZE + (size_t)payload;
    if (cap < len)
        return 0;
    w3c_put_u32(buf, W3C_MAGIC);
    w3c_put_u16(buf + 4, p->protocol ? p->protocol : W3C_PROTOCOL_VERSION);
    buf[6] = p->type;
    buf[7] = p->player;
    w3c_put_u32(buf + 8, p->mod_version);
    w3c_put_u32(buf + 12, p->session);
    w3c_put_u32(buf + 16, p->seq);
    if (p->type == W3C_JOIN_REJECT) {
        buf[20] = p->reason;
    } else if (w3c_is_sealed(p->type)) {
        size_t sealed = w3c_sealed_size(p->type);
        memcpy(buf + W3C_HEADER_SIZE, p->sealed, sealed);
        w3c_put_u32(buf + W3C_HEADER_SIZE + sealed, p->gen);
    } else if (p->type == W3C_LEAVE) {
        w3c_put_u32(buf + 20, p->gen);
    } else if (p->type == W3C_PONG) {
        for (int i = 0; i < W3C_MAX_PLAYERS; i++)
            w3c_put_u32(buf + 20 + 4 * i, p->member_gen[i]);
    } else if (p->type == W3C_JOIN_COOKIE) {
        w3c_put_u32(buf + 20, p->cookie);
        w3c_put_u32(buf + 24, p->session_hi);
    } else if (p->type == W3C_OPEN) {
        w3c_put_u64(buf + 20, p->open.code);
        buf[28] = p->open.area;
        memset(buf + 29, 0, 3);
    } else if (p->type == W3C_LIST) {
        memset(buf + 20, 0, W3C_LIST_SIZE);
    } else if (p->type == W3C_WORLDS) {
        memset(buf + 20, 0, W3C_WORLDS_SIZE);
        buf[20] = p->worlds.count;
        for (int i = 0; i < p->worlds.count && i < W3C_WORLDS_MAX; i++) {
            uint8_t *e = buf + 24 + W3C_WORLD_ENTRY * i;
            w3c_put_u64(e, p->worlds.entry[i].code);
            e[8] = p->worlds.entry[i].area;
            e[9] = p->worlds.entry[i].players;
        }
    }
    if (p->type == W3C_JOIN_ACK || p->type == W3C_PING || p->type == W3C_PONG || p->type == W3C_LEAVE ||
        p->type == W3C_OPEN || w3c_is_sealed(p->type))
        w3c_put_u64(buf + len - W3C_TOKEN_SIZE, p->token);
    return len;
}

/* Returns 0 or a negative enum w3c_err. Does not check the mod version (the relay does). A JOIN or JOIN_REJECT of
 * another protocol version (1..65535) decodes (handshake frame) with p->protocol set; such a JOIN_REJECT reads as a version
 * mismatch whatever its reason byte. */
static inline int w3c_decode(const uint8_t *buf, size_t len, struct w3c_packet *p)
{
    if (len < W3C_HEADER_SIZE)
        return W3C_ERR_SHORT;
    if (w3c_get_u32(buf) != W3C_MAGIC)
        return W3C_ERR_MAGIC;
    uint16_t protocol = w3c_get_u16(buf + 4);
    int foreign = protocol != W3C_PROTOCOL_VERSION;
    if (protocol == 0 || (foreign && buf[6] != W3C_JOIN && buf[6] != W3C_JOIN_REJECT)) /* 0: encode's default */
        return W3C_ERR_PROTOCOL;
    int payload = w3c_payload_size(buf[6]);
    if (payload < 0)
        return W3C_ERR_TYPE;
    if (len != W3C_HEADER_SIZE + (size_t)payload)
        return W3C_ERR_LENGTH;

    struct w3c_packet out;
    memset(&out, 0, sizeof out);
    out.protocol = protocol;
    out.type = buf[6];
    out.player = buf[7];
    out.mod_version = w3c_get_u32(buf + 8);
    out.session = w3c_get_u32(buf + 12);
    out.seq = w3c_get_u32(buf + 16);
    if (out.type == W3C_JOIN_REJECT && foreign) {
        out.reason = W3C_REJECT_VERSION;
    } else if (out.type == W3C_JOIN_REJECT) {
        out.reason = buf[20];
        if (out.reason != W3C_REJECT_VERSION && out.reason != W3C_REJECT_FULL)
            return W3C_ERR_VALUE;
    } else if (w3c_is_sealed(out.type)) {
        size_t sealed = w3c_sealed_size(out.type);
        memcpy(out.sealed, buf + W3C_HEADER_SIZE, sealed);
        out.gen = w3c_get_u32(buf + W3C_HEADER_SIZE + sealed);
    } else if (out.type == W3C_LEAVE) {
        out.gen = w3c_get_u32(buf + 20);
    } else if (out.type == W3C_PONG) {
        for (int i = 0; i < W3C_MAX_PLAYERS; i++)
            out.member_gen[i] = w3c_get_u32(buf + 20 + 4 * i);
    } else if (out.type == W3C_JOIN_COOKIE) {
        out.cookie = w3c_get_u32(buf + 20);
        out.session_hi = w3c_get_u32(buf + 24);
    } else if (out.type == W3C_OPEN) {
        out.open.code = w3c_get_u64(buf + 20);
        out.open.area = buf[28];
        if (out.open.code == 0 || buf[29] || buf[30] || buf[31])
            return W3C_ERR_VALUE;
    } else if (out.type == W3C_LIST) {
        for (size_t i = 0; i < W3C_LIST_SIZE; i++)
            if (buf[20 + i])
                return W3C_ERR_VALUE;
    } else if (out.type == W3C_WORLDS) {
        out.worlds.count = buf[20];
        if (out.worlds.count > W3C_WORLDS_MAX || buf[21] || buf[22] || buf[23])
            return W3C_ERR_VALUE;
        for (int i = 0; i < W3C_WORLDS_MAX; i++) {
            const uint8_t *e = buf + 24 + W3C_WORLD_ENTRY * i;
            uint64_t code = w3c_get_u64(e);
            if (i >= out.worlds.count) {
                for (int k = 0; k < W3C_WORLD_ENTRY; k++)
                    if (e[k])
                        return W3C_ERR_VALUE;
                continue;
            }
            if (code == 0 || e[9] < 1 || e[9] >= W3C_MAX_PLAYERS || e[10] || e[11])
                return W3C_ERR_VALUE;
            out.worlds.entry[i].code = code;
            out.worlds.entry[i].area = e[8];
            out.worlds.entry[i].players = e[9];
        }
    }
    if (out.type == W3C_JOIN_ACK || out.type == W3C_PING || out.type == W3C_PONG || out.type == W3C_LEAVE ||
        out.type == W3C_OPEN || w3c_is_sealed(out.type))
        out.token = w3c_get_u64(buf + len - W3C_TOKEN_SIZE);
    *p = out;
    return 0;
}

#endif
