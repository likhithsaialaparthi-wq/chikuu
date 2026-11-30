// The Sarvam voice of the friend on screen for live talk over the debug-only
// /dev/tts route (dev_talk_backend.dart). The safe /talk/tts route picks the
// voice on the server.
import 'package:chikuu_core/chikuu_core.dart';

/// Voices for the four siblings, UNTIL content/characters.json has them (it
/// has voices only for surya and vennela). Picked from content/voices.json
/// (bulbul:v4-flash). voices.json does not state gender: the girl/boy choice
/// is by the speaker's name and should be checked by ear.
const Map<String, FriendVoice> kSiblingVoices = {
  'akka': FriendVoice(
    speakers: {'te': 'pooja_te_conversation', 'kn': 'suchitra_kn_narration', 'hi': 'shreya_hi_conversational', 'en': 'aditi_en_stories'},
    pitch: 0.05,
  ),
  'younger_sister': FriendVoice(
    speakers: {'te': 'pooja_te_conversation', 'kn': 'suchitra_kn_narration', 'hi': 'chhavi_hi_kids', 'en': 'nupur_en_kids'},
    pitch: 0.25,
  ),
  'elder_brother': FriendVoice(
    speakers: {'te': 'tarun_te_narration', 'kn': 'chetan_kn_conversation', 'hi': 'kabir_hi_conversational', 'en': 'dev_en_conversational'},
  ),
  'younger_brother': FriendVoice(
    speakers: {'te': 'tarun_te_narration', 'kn': 'chetan_kn_conversation', 'hi': 'kunal_hi_kids', 'en': 'kalpit_en_edtech'},
    pitch: 0.2,
  ),
};

/// The registry's voice (characters.json + the parent's settings) when it
/// has speakers, else the sibling voice above, else the standard voice.
FriendVoice talkVoiceFor(String friendId, FriendVoice? registryVoice) {
  if (registryVoice != null && registryVoice.speakers.isNotEmpty) return registryVoice;
  return kSiblingVoices[friendId] ?? registryVoice ?? FriendVoice.standard;
}
