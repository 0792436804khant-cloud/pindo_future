/// Who is who in a LiveKit room. Identities are written by the server into each token
/// (`teacher_12`, `student_42`, `recorder_...`), so a participant cannot change theirs.
///
/// Since speaking mode, a student whose microphone the teacher opened is allowed to publish too:
/// "may publish" no longer means "is the teacher".
library;

bool isStudentIdentity(String identity) => identity.startsWith('student_');

/// The class host (the teacher, or another server-issued host): never a student, even a student
/// whose microphone is open.
bool isHostParticipant(String identity, {required bool canPublish}) =>
    identity.startsWith('teacher_') || (canPublish && !isStudentIdentity(identity));

/// LiveKit's TrackSource.MICROPHONE (livekit_models.proto).
const int kMicrophoneTrackSource = 2;

/// Whether these LiveKit permissions let a student publish their microphone.
/// An empty source list with `canPublish` means every source is allowed.
bool microphoneAllowedBy({required bool canPublish, required Iterable<int> sources}) =>
    canPublish && (sources.isEmpty || sources.contains(kMicrophoneTrackSource));
