#ifndef W3C_VOICE_H
#define W3C_VOICE_H

/* Proximity voice chat (docs/tickets/m9-voice.md). Nothing exists (no thread, microphone, XAudio2 or Opus state) until the
 * first mode other than 0; then one thread and the audio engine stay until the process exits. */

/* W3C_Voice, from the script thread. mode: 0 off, 1 push-to-talk, 2 open microphone, 3 loopback (the capture plays locally,
 * nothing is sent); key: Windows VK code (1..254) of push-to-talk; volume: 25..100 percent; mute: bit (1 << id) per muted
 * player id 1..W3C_MAX_PLAYERS. Returns 1 when the values are in range and taken, else 0 (nothing changes). */
int voice_set(int mode, int key, int volume, int mute);

/* W3C_VoiceCleared, from the script thread: mute bits (1 << id) the plugin dropped because another player took the slot;
 * the page toggle of such a player must go off. */
int voice_cleared(void);

/* W3C_Listener, from the script thread every frame: the camera heading in degrees. */
void voice_listener(float heading);

#endif
